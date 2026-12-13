# KubePulse: Ultra-Simple Setup, Architecture & Cleanup Guide

> **For Beginners & Students:** Every step below is explained in plain English with exact locations (**Mac Terminal** vs. **Web Browser**) so anyone can deploy this cloud project from scratch and delete everything cleanly afterward so it costs **$0**.

---

## 1. How the Whole System Works (Architecture Flow)

```mermaid
flowchart TB
    subgraph LOCAL["1. Your Computer (Mac Terminal)"]
        CODE["App + Terraform + K8s Code"]
        TF_BOOT["Bootstrap: terraform apply"]
    end

    subgraph AWS_CICD["2. AWS Automated Security & CI/CD Pipeline (ap-south-1)"]
        CC["AWS CodeCommit (Git Repo)"]
        EB["Amazon EventBridge (Auto-Trigger)"]
        CB1["CodeBuild Stage 1: Security & Plan<br/>- Checkov & tfsec (IaC Security)<br/>- Docker Build & Trivy (CVE Scan)<br/>- Push Image to Amazon ECR<br/>- Terraform Plan"]
        SNS["Stage 2: Manual Approval<br/>(Email Notification via Amazon SNS)"]
        CB2["CodeBuild Stage 3: Deploy<br/>- Terraform Apply + kubectl Apply"]
    end

    subgraph AWS_EKS["3. Amazon EKS Kubernetes Cluster (2x t3.medium)"]
        APP["KubePulse Web App<br/>(FastAPI + FinOps Dashboard)"]
        PROM["Prometheus<br/>(Collects Metrics)"]
        LOKI["Loki + Promtail<br/>(Collects JSON Logs)"]
        GRAF["Grafana<br/>(Live Charts & Logs UI)"]
    end

    CODE -->|"git push"| CC --> EB --> CB1 --> SNS -->|"You Click Approve"| CB2 --> APP
    APP -->|"/metrics"| PROM --> GRAF
    APP -->|"stdout logs"| LOKI --> GRAF
```

---

## 2. Plain-English Tool Stack

| Tool | What It Does (In Simple Words) |
| :--- | :--- |
| **Python + FastAPI** | Runs the KubePulse web dashboard and `/metrics` endpoint. |
| **Docker** | Packages the Python app into a tiny, secure 46 MB container image. |
| **Terraform** | Creates all AWS networks, servers, and pipelines automatically from code. |
| **tfsec & Checkov** | Security scanners that check Terraform code for mistakes before deployment. |
| **Trivy** | Security scanner that blocks container images with critical vulnerabilities. |
| **AWS CodeCommit / CodeBuild / CodePipeline** | Automatically builds, scans, asks for your email approval, and deploys updates. |
| **Amazon EKS (Kubernetes)** | Runs the KubePulse app and monitoring tools across 2 cloud virtual machines. |
| **Prometheus, Loki & Grafana** | Records app speed/cost numbers, collects logs, and displays live graphs. |

---

## 3. Step-by-Step Deployment Walkthrough

### Step 1: Install Local CLI Tools (Mac Terminal)
```bash
brew install awscli kubectl helm gh trivy tfsec checkov
brew tap hashicorp/tap && brew install hashicorp/tap/terraform
brew install --cask docker
```

### Step 2: Configure AWS CLI & Create State Bucket + Secret (Mac Terminal)
```bash
aws configure --profile samu_d   # Region: ap-south-1, Output: json
export AWS_PROFILE=samu_d AWS_REGION=ap-south-1 AWS_DEFAULT_REGION=ap-south-1
ACCOUNT_ID=\$(aws sts get-caller-identity --query Account --output text)
STATE_BUCKET="kubepulse-tfstate-\${ACCOUNT_ID}-ap-south-1"

aws s3api create-bucket --bucket "\$STATE_BUCKET" --create-bucket-configuration LocationConstraint=ap-south-1
aws s3api put-bucket-versioning --bucket "\$STATE_BUCKET" --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "\$STATE_BUCKET" --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

read -rs "GRAFANA_PW?Enter Grafana password (no commas): "; echo
aws ssm put-parameter --name /kubepulse/grafana_admin_password --type SecureString --value "\$GRAFANA_PW"
unset GRAFANA_PW
export TF_VAR_grafana_admin_password="\$(aws ssm get-parameter --name /kubepulse/grafana_admin_password --with-decryption --query Parameter.Value --output text)"
```

### Step 3: Bootstrap Terraform & Confirm SNS Email (Mac Terminal + Gmail)
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # Fill in approval_email, github_owner, state_bucket_name
terraform init -backend-config="bucket=\$STATE_BUCKET" -backend-config="key=kubepulse/terraform.tfstate" -backend-config="region=ap-south-1"
terraform apply
```
*(Open your email inbox and click **Confirm subscription** on the AWS SNS email.)*

### Step 4: Set Default `gp3` StorageClass & Push to AWS CodeCommit (Mac Terminal)
```bash
aws eks update-kubeconfig --region ap-south-1 --name kubepulse-eks
kubectl apply -f - << 'YAML'
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: gp3
  annotations:
    storageclass.kubernetes.io/is-default-class: "true"
provisioner: ebs.csi.aws.com
volumeBindingMode: WaitForFirstConsumer
allowVolumeExpansion: true
parameters:
  type: gp3
YAML

cd ..
pip3 install git-remote-codecommit
git add -A && git commit -m "Deploy KubePulse EKS DevSecOps platform"
git remote add codecommit codecommit::ap-south-1://samu_d@kubepulse-eks-devsecops-cicd
git push codecommit main
```

### Step 5: Approve Pipeline & Get Live URLs (AWS Console + Mac Terminal)
1. Open **AWS CodePipeline -> `kubepulse-pipeline`** (`ap-south-1`), wait for **Stage 1 (`Security_Build_Plan`)** to pass, and click **Review -> Approve** on **Stage 2 (`Manual_Approval`)**.
2. Once **Stage 3 (`Deploy`)** finishes, get your live URLs:
```bash
echo "KubePulse App URL: \$(kubectl -n kubepulse get svc kubepulse -o jsonpath='http://{.status.loadBalancer.ingress[0].hostname}')"
echo "Grafana URL:       \$(kubectl -n monitoring get svc kps-grafana -o jsonpath='http://{.status.loadBalancer.ingress[0].hostname}')"
```

---

## 4. Complete Cleanup Guide (How to Delete Everything & Stop All Charges)

> **Important:** Always run **Step A** before **Step B** so Kubernetes deletes the AWS LoadBalancers before Terraform destroys the VPC network.

### Step A: Delete Kubernetes LoadBalancers First (Mac Terminal)
```bash
export AWS_PROFILE=samu_d AWS_REGION=ap-south-1 AWS_DEFAULT_REGION=ap-south-1
aws eks update-kubeconfig --region ap-south-1 --name kubepulse-eks

kubectl delete namespace kubepulse --ignore-not-found
kubectl delete svc kps-grafana -n monitoring --ignore-not-found
sleep 30
```

### Step B: Destroy All Terraform AWS Resources (~10–15 minutes, Mac Terminal)
```bash
export TF_VAR_grafana_admin_password="\$(aws ssm get-parameter --name /kubepulse/grafana_admin_password --with-decryption --query Parameter.Value --output text)"
cd terraform
terraform destroy -auto-approve
cd ..
```

### Step C: Delete the Manual SSM Secret & S3 State Bucket (Mac Terminal)
```bash
ACCOUNT_ID=\$(aws sts get-caller-identity --query Account --output text)
STATE_BUCKET="kubepulse-tfstate-\${ACCOUNT_ID}-ap-south-1"

aws ssm delete-parameter --name /kubepulse/grafana_admin_password

python3 -c "
import boto3
s3 = boto3.resource('s3', region_name='ap-south-1')
b = s3.Bucket('\$STATE_BUCKET')
b.object_versions.delete()
b.delete()
print('Deleted bucket:', '\$STATE_BUCKET')
"
```

### Step D: Final $0 Cost Verification Check (Mac Terminal)
All 4 commands must return `[]` (empty list):
```bash
aws eks list-clusters --region ap-south-1
aws ec2 describe-nat-gateways --region ap-south-1 --filter Name=state,Values=available,pending --query 'NatGateways[].NatGatewayId'
aws elbv2 describe-load-balancers --region ap-south-1 --query 'LoadBalancers[].LoadBalancerName'
aws elb describe-load-balancers --region ap-south-1 --query 'LoadBalancerDescriptions[].LoadBalancerName'
```
