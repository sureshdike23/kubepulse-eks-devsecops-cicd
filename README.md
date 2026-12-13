# KubePulse – AWS EKS DevSecOps & Observability Pipeline

KubePulse is a small FastAPI app (a Kubernetes pod cost-efficiency and SRE health dashboard) deployed to **Amazon EKS** through a fully AWS-native, security-gated CI/CD pipeline, with **Prometheus, Loki and Grafana** for observability. Everything is Terraform, region **ap-south-1 (Mumbai)**, and designed to be created and destroyed in minutes.

## Executive Overview: What Is KubePulse?

**KubePulse** is an automated cloud cost-optimization (**FinOps**) and service reliability platform built on **Amazon Web Services (AWS)**. It monitors containerized workloads running on Kubernetes (**Amazon EKS**), identifies wasted cloud compute capacity in real time, and delivers application and infrastructure updates through a fully automated, security-gated release pipeline.

### Real-World Business Benefits

| Business Goal | How KubePulse Solves It |
| :--- | :--- |
| **Lower Cloud Spending (FinOps)** | Engineering teams often over-provision CPU and memory "just to be safe," paying for idle compute. KubePulse compares allocated capacity against actual utilization and calculates exact hourly dollar waste so teams can right-size workloads and reduce cloud spend. |
| **Faster, Safer Software Releases** | Every change passes automated infrastructure and container vulnerability gates before deployment—blocking critical security risks before production while eliminating error-prone manual releases. |
| **Built-In Governance & Audit Control** | A mandatory human approval gate pauses deployments and notifies stakeholders via email before live changes occur, satisfying enterprise change-management and compliance policies. |
| **Reduced Downtime & Faster Root-Cause Analysis** | Unified observability dashboards combine live traffic metrics and structured logs in a single view, helping teams detect latency spikes or bottlenecks in seconds. |
| **Repeatable, Zero-Waste Environments** | 100% of the cloud stack is defined as code, enabling teams to spin up identical environments in minutes and tear them down cleanly afterward to prevent forgotten cloud bills. |

### How to Use KubePulse (3 Simple Steps)

1. **Analyze Cloud Efficiency & Savings (KubePulse Web UI):** Open the KubePulse dashboard to inspect active workloads, CPU efficiency percentages, and hourly idle cost—and adjust the interactive resource sliders to model projected savings before resizing.
2. **Validate System Resilience (Fault & Load Simulation):** Trigger **Simulate Traffic Spike** or **Inject Latency** controls to safely test alerting, autoscaling, and response times under simulated stress.
3. **Monitor Live Telemetry & Logs (Grafana Observability):** Open the **KubePulse Overview** dashboard in Grafana to track request throughput, latency histograms, cost trends, and searchable application logs in real time.

---

## Contents
1. [Architecture](#architecture)
2. [What you get](#what-you-get)
3. [Prerequisites & cost control](#prerequisites--cost-control)
4. [Deployment walkthrough](#deployment-walkthrough)
5. [Troubleshooting](#troubleshooting)
6. [Teardown](#teardown-stop-all-costs)
7. [Security highlights](#security-highlights)
8. [Repository layout](#repository-layout)

## Architecture

```mermaid
flowchart LR
    Dev([Developer]) -->|git push| CC[AWS CodeCommit]
    CC -->|EventBridge trigger| CP{{CodePipeline}}
    CP --> SEC["CodeBuild: Security + Plan<br/>fmt / validate / Checkov / tfsec<br/>Docker build / Trivy / push to ECR<br/>terraform plan"]
    SEC --> ECR[(Amazon ECR)]
    SEC --> APP{{Manual approval}}
    APP -.->|SNS email| Mail([Approver email])
    APP -->|approved| DEP["CodeBuild: Deploy<br/>terraform apply + kubectl apply"]
    DEP --> EKS
    subgraph EKS["Amazon EKS 1.32 (ap-south-1)"]
        K[KubePulse app]
        P[Prometheus]
        L[Loki + Promtail]
        G[Grafana]
        K -- /metrics --> P
        K -- stdout JSON logs --> L
        P --> G
        L --> G
    end
    Dev -->|git push| GH[(GitHub portfolio repo)]
```

## What you get
- **VPC**: 2 public + 2 private subnets, single NAT gateway (cost saver).
- **EKS 1.32**: managed node group (2x `t3.medium`), OIDC provider, EBS CSI add-on.
- **ECR**: private repo, scan-on-push, keeps the last 5 images.
- **CI/CD**: CodeCommit, CodeBuild, CodePipeline, SNS manual-approval email.
- **Observability**: kube-prometheus-stack (Prometheus + Grafana) and Loki stack via Helm, with a custom *KubePulse Overview* dashboard.

## Prerequisites & cost control

### Tools
| Tool | Notes |
|---|---|
| AWS CLI v2 | `aws --version` |
| Terraform >= 1.10 | S3 native state locking needs 1.10+ |
| kubectl, Helm | for checking the cluster |
| git | plus `git-remote-codecommit` (`pip install git-remote-codecommit`) |

### AWS account setup
1. Create an IAM user for yourself with permissions to create VPC, EKS, ECR, CodeBuild/CodePipeline/CodeCommit, IAM roles, S3, SNS, SSM and CloudWatch resources.
2. Configure it: `aws configure --profile <YOUR_PROFILE>` then `export AWS_PROFILE=<YOUR_PROFILE>`.
3. Verify: `aws sts get-caller-identity`.

### Estimated cost (ap-south-1, approximate, check current pricing)
| Item | ~Cost |
|---|---|
| EKS control plane | ~$0.10 / hour |
| 2x t3.medium nodes | ~$0.09 / hour |
| NAT gateway | ~$0.05 / hour + data |
| Load balancers (app + Grafana) | ~$0.05 / hour |
| EBS volumes, ECR, S3, logs | small |

Roughly **$0.30-0.40 per hour (about $8-10 per day)**. This is a demo: **destroy it as soon as you are done** (see [Teardown](#teardown-stop-all-costs)). Everything is tagged `Project=kubepulse` to make leftovers easy to find.

## Deployment walkthrough

Replace `sureshdike23`, `<YOUR_APPROVAL_EMAIL>` and `<ACCOUNT_ID>` with your own values. Never commit them.

### 1. Clone
```bash
git clone https://github.com/sureshdike23/kubepulse-eks-devsecops-cicd.git
cd kubepulse-eks-devsecops-cicd
```

### 2. Create the Terraform state bucket (one time, manual)
It is created outside Terraform so `terraform destroy` cannot delete its own state.
```bash
export STATE_BUCKET=kubepulse-tfstate-<ACCOUNT_ID>-ap-south-1
aws s3api create-bucket --bucket "$STATE_BUCKET" --region ap-south-1 \
  --create-bucket-configuration LocationConstraint=ap-south-1
aws s3api put-bucket-versioning --bucket "$STATE_BUCKET" \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$STATE_BUCKET" \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

### 3. Store the Grafana password in SSM (one time, manual)
```bash
aws ssm put-parameter --region ap-south-1 --name /kubepulse/grafana_admin_password \
  --type SecureString --value '<CHOOSE_A_STRONG_PASSWORD>'
export TF_VAR_grafana_admin_password='<CHOOSE_A_STRONG_PASSWORD>'
```

### 4. Configure variables
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # gitignored
```
Edit `terraform.tfvars`:
```hcl
approval_email    = "<YOUR_APPROVAL_EMAIL>"
github_owner      = "sureshdike23"
state_bucket_name = "kubepulse-tfstate-<ACCOUNT_ID>-ap-south-1"
```
`eks_version` already defaults to `1.32`.

### 5. Provision
```bash
terraform init \
  -backend-config="bucket=$STATE_BUCKET" \
  -backend-config="key=kubepulse/terraform.tfstate" \
  -backend-config="region=ap-south-1"
terraform plan -out=tfplan
terraform apply tfplan          # EKS takes ~15 minutes
```

### 6. Push the code to CodeCommit to trigger the pipeline
```bash
cd ..
git remote add codecommit "$(terraform -chdir=terraform output -raw codecommit_clone_url_http)"   # skip if it exists
git push codecommit main
```

### 7. Approve
1. Open the **"AWS Notification - Subscription Confirmation"** email sent to `<YOUR_APPROVAL_EMAIL>` and confirm the SNS subscription (first time only).
2. After the Security + Plan stage passes, you get an approval email. Open CodePipeline in the console, review, and click **Approve**.
3. The Deploy stage applies Terraform and the Kubernetes manifests.

### 8. Open the app and Grafana
```bash
$(terraform -chdir=terraform output -raw kubeconfig_command)
$(terraform -chdir=terraform output -raw app_url_command)       # KubePulse URL
$(terraform -chdir=terraform output -raw grafana_url_command)   # Grafana URL
```
Grafana login: user `admin`, password from step 3. Open the **KubePulse Overview** dashboard. Loki logs are in *Explore*. If a load balancer hostname is empty, wait 2-3 minutes. Alternative: `kubectl -n monitoring port-forward svc/<grafana-service> 3000:80`.

## Troubleshooting

### Node group fails to create / nodes not joining on EKS 1.32
- Kubernetes 1.32 is **not supported on Amazon Linux 2 (AL2) AMIs**; use **Amazon Linux 2023** (`AL2023_x86_64_STANDARD`) for managed node groups. If you pinned an old `ami_type` (for example `AL2_x86_64`) or a custom AMI, switch it.
- Keep the node group version equal to (or within the allowed skew of) the control plane version.
- List supported versions in your region: `aws eks describe-cluster-versions --region ap-south-1`.
- Check node group health: `aws eks describe-nodegroup --cluster-name kubepulse-eks --nodegroup-name <name> --query nodegroup.health`.

### PersistentVolumeClaims stuck in `Pending` (Prometheus, Loki, Grafana)
EKS does not always ship a usable default StorageClass. Create a **default gp3** class backed by the EBS CSI driver:
```bash
cat <<'EOF' | kubectl apply -f -
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: gp3
  annotations:
    storageclass.kubernetes.io/is-default-class: "true"
provisioner: ebs.csi.aws.com
parameters:
  type: gp3
volumeBindingMode: WaitForFirstConsumer
allowVolumeExpansion: true
EOF
# make sure gp2 is no longer the default
kubectl patch storageclass gp2 -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"false"}}}'
kubectl get storageclass
```
Then delete the pending pods/PVCs so they are recreated: `kubectl -n monitoring delete pvc --all && kubectl -n monitoring delete pod --all`. If volumes still do not attach, confirm the EBS CSI add-on is `ACTIVE`: `aws eks describe-addon --cluster-name kubepulse-eks --addon-name aws-ebs-csi-driver`.

### Other common issues
| Symptom | Fix |
|---|---|
| `terraform init` asks for backend settings | Pass the three `-backend-config` flags from step 5. |
| Helm release times out | Usually PVCs pending (see above) or nodes not ready: `kubectl get nodes,pods -A`. |
| Load balancer URL empty | Wait a few minutes; check `kubectl get svc -A`. |
| Trivy / Checkov fails the build | Read the CodeBuild log; fix the finding or add a documented skip. |
| CodeBuild cannot reach the cluster | Do not narrow `eks_public_access_cidrs` to your IP only; CodeBuild needs API access. |
| `ExpiredToken` / access denied | Re-run `aws sts get-caller-identity` and refresh credentials. |

## Teardown (stop all costs)

Run from the repo root with the same profile and environment variables you used to deploy.

```bash
export AWS_PROFILE=<YOUR_PROFILE>
export STATE_BUCKET=kubepulse-tfstate-<ACCOUNT_ID>-ap-south-1
export TF_VAR_grafana_admin_password='<YOUR_GRAFANA_PASSWORD>'
aws sts get-caller-identity

# 1. Remove LoadBalancer services first so ELBs/ENIs do not block VPC deletion
aws eks update-kubeconfig --region ap-south-1 --name kubepulse-eks
kubectl delete svc --all -n kubepulse
kubectl -n monitoring get svc        # note any LoadBalancer services
kubectl delete pvc --all -n monitoring

# 2. Destroy everything Terraform created
cd terraform
terraform init \
  -backend-config="bucket=$STATE_BUCKET" \
  -backend-config="key=kubepulse/terraform.tfstate" \
  -backend-config="region=ap-south-1"
terraform destroy
```
Type `yes` when prompted. It takes about 10-15 minutes. If it fails on the VPC, re-run the leftover check below, delete the stray load balancers/ENIs, then run `terraform destroy` again.

### Leftover check (every command should return empty or nothing project-related)
```bash
R="--region ap-south-1"
aws eks list-clusters $R
aws ec2 describe-instances $R --filters Name=instance-state-name,Values=running,pending --query 'Reservations[].Instances[].InstanceId'
aws ec2 describe-nat-gateways $R --filter Name=state,Values=available,pending --query 'NatGateways[].NatGatewayId'
aws elbv2 describe-load-balancers $R --query 'LoadBalancers[].LoadBalancerName'
aws elb describe-load-balancers $R --query 'LoadBalancerDescriptions[].LoadBalancerName'
aws ec2 describe-volumes $R --filters Name=status,Values=available --query 'Volumes[].VolumeId'
aws ec2 describe-addresses $R --query 'Addresses[].AllocationId'
aws ec2 describe-vpcs $R --filters Name=tag:Project,Values=kubepulse --query 'Vpcs[].VpcId'
aws ecr describe-repositories $R --query 'repositories[].repositoryName'
aws codecommit list-repositories $R
aws codepipeline list-pipelines $R
aws codebuild list-projects $R
aws sns list-topics $R
aws logs describe-log-groups $R --query 'logGroups[].logGroupName'
aws s3 ls
```

### Remove the manually created items (Terraform does not manage these)
```bash
aws ssm delete-parameter --region ap-south-1 --name /kubepulse/grafana_admin_password

# Empty all versions in the state bucket, then delete it
aws s3api delete-objects --bucket "$STATE_BUCKET" --delete "$(aws s3api list-object-versions --bucket "$STATE_BUCKET" --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}' --output json)"
aws s3api delete-objects --bucket "$STATE_BUCKET" --delete "$(aws s3api list-object-versions --bucket "$STATE_BUCKET" --query '{Objects: DeleteMarkers[].{Key:Key,VersionId:VersionId}}' --output json)"
aws s3 rb "s3://$STATE_BUCKET"
```
(If a delete command says there is nothing to delete, that part is already empty.) Finally, check **Billing > Cost Explorer** the next day to confirm costs have stopped.

## Security highlights
- **Shift-left scanning** in CodeBuild: `terraform fmt -check`, `terraform validate`, **Checkov / tfsec** on the IaC, **Trivy** on the container image (fails on CRITICAL).
- **Manual approval gate** with SNS email before any apply.
- Non-root, multi-stage container; ECR scan-on-push and lifecycle policy.
- Remote encrypted Terraform state with native locking; secrets via SSM SecureString and environment variables, never committed (`*.tfvars`, `.env`, keys are gitignored).
- Personal values (email, GitHub user, bucket) are variables without defaults.

## Repository layout
```text
app/          FastAPI app + Dockerfile
k8s/base/     Namespace, Deployment, Service, HPA
k8s/monitoring/  Helm values, ServiceMonitor, Grafana dashboard
buildspecs/   Stage 1 (security + plan) and Stage 2 (deploy)
terraform/    Root module + modules: vpc, eks, ecr, cicd, observability
```
