# Project Specification: KubePulse — End-to-End AWS EKS DevSecOps & Observability Pipeline

## 1. Project Overview & Portfolio Goal
- **Repository Name:** `kubepulse-eks-devsecops-cicd`
- **Target GitHub Account:** `https://github.com` (Public Repository: `https://github.com`)
- **AWS Region:** `ap-south-1` (Mumbai) ONLY
- **IAM Execution User (`samu_d`):** NOT pre-configured locally. Because Claude Code's sandbox blocks `~/.aws`, `~/.ssh`, and `~/.config/gh`, Claude Code MUST pause and guide the user step-by-step with exact manual Terminal commands whenever AWS CLI (`samu_d`), GitHub CLI/Git push, or `terraform apply` / `terraform destroy` needs to be run.
- **Cost Strategy:** Designed for AWS Free Tier credits / short-lived demo deployment with single-command `terraform destroy` cleanup to keep net cost near \$0.

## 2. Application Specification: KubePulse FinOps & SRE Analyzer
- **Purpose:** Lightweight, real-time Kubernetes pod cost-efficiency and SRE health analyzer dashboard.
- **Tech Stack:** Python 3.11 (FastAPI + Uvicorn) backend + single-page HTML5/TailwindCSS/Chart.js frontend (no heavy Node build step required).
- **Required Endpoints:**
  - `GET /` — Interactive FinOps & SRE dashboard (pod waste calculator, simulated traffic spike & latency fault injection buttons).
  - `GET /healthz` — Kubernetes Liveness & Readiness probe returning HTTP 200 JSON.
  - `GET /metrics` — Prometheus-compatible metrics endpoint (`kubepulse_requests_total`, `kubepulse_simulated_cost_usd`, `kubepulse_pod_cpu_efficiency`).
- **Logging:** Structured JSON logs written to `stdout` for Promtail/Loki ingestion.
- **Containerization:** Multi-stage `Dockerfile` using `python:3.11-slim`, running as non-root user (`uid 1000`), image size < 60 MB.

## 3. Repository & Modular Terraform Directory Structure
```text
kubepulse-eks-devsecops-cicd/
├── CLAUDE.md
├── PROJECT_SPEC.md
├── README.md                          # Step-by-step deployment guide + Mermaid architecture diagram
├── app/
│   ├── main.py
│   ├── requirements.txt
│   ├── Dockerfile
│   └── static/index.html
├── k8s/
│   ├── base/                          # Namespace, Deployment, ClusterIP/LoadBalancer Service, HPA
│   └── monitoring/                    # Grafana dashboards & Loki/Prometheus values
├── buildspecs/
│   ├── buildspec-security-plan.yml    # Stage 1: Checkov/tfsec + Trivy + Docker build + Terraform Plan
│   └── buildspec-deploy.yml           # Stage 2: Terraform Apply + kubectl/Helm EKS deploy
└── terraform/
    ├── backend.tf                     # Local or S3 state config
    ├── providers.tf                   # AWS provider locked to ap-south-1
    ├── variables.tf
    ├── main.tf                        # Root module orchestrating all child modules
    ├── outputs.tf                     # App URL, Grafana URL, CodeCommit clone URL, ECR URL
    └── modules/
        ├── vpc/                       # VPC, 2 Public + 2 Private Subnets (ap-south-1a, ap-south-1b), Single NAT Gateway (cost saver)
        ├── ecr/                       # Private ECR repo with lifecycle policy (keep last 5 images) & scan-on-push
        ├── eks/                       # EKS Cluster (v1.30+), Managed Node Group (2x t3.medium), OIDC provider, EBS CSI addon
        ├── cicd/                      # CodeCommit repo, S3 artifact bucket, CodeBuild projects, SNS approval topic, CodePipeline
        └── observability/             # Helm releases via Terraform: kube-prometheus-stack (Prometheus + Grafana) & loki-stack
```

## 4. End-to-End CI/CD Pipeline Workflow (AWS Native)
1. **Source Stage (`AWS CodeCommit`):**
   - Repository: `kubepulse-eks-devsecops-cicd` on branch `main`.
2. **Security, Build & Plan Stage (`AWS CodeBuild` — `buildspec-security-plan.yml`):**
   - Run `terraform fmt -check`, `terraform validate`, and `checkov` / `tfsec` static security scan on `/terraform`.
   - Build Docker image, run `trivy image --exit-code 1 --severity CRITICAL` vulnerability scan, and push tagged image to **Amazon ECR**.
   - Execute `terraform plan -out=tfplan` and save plan artifact to S3.
3. **Manual Approval Stage (`AWS CodePipeline` + `Amazon SNS`):**
   - Pipeline pauses before infrastructure/cluster changes.
   - Sends email notification to `<YOUR_APPROVAL_EMAIL>` via SNS topic (`kubepulse-pipeline-approval`).
4. **Deploy Stage (`AWS CodeBuild` — `buildspec-deploy.yml`):**
   - Runs `terraform apply -auto-approve tfplan` (provisions/updates EKS & Helm observability stack).
   - Updates `kubeconfig` and deploys `KubePulse` Kubernetes manifests (`kubectl apply -f k8s/base/`).
   - Outputs live **KubePulse Web App URL** and **Grafana Dashboard URL**.

## 5. Observability Stack Requirements (Deployed on EKS)
- **Prometheus:** Scrapes Kubernetes node/pod metrics and KubePulse `/metrics` endpoint via ServiceMonitor.
- **Loki + Promtail:** Collects container `stdout` JSON logs from the `kubepulse` namespace.
- **Grafana:** Exposed via AWS LoadBalancer (or documented port-forward) pre-configured with Prometheus & Loki data sources and a custom **KubePulse Overview Dashboard**.

## 6. Documentation & GitHub Portfolio Deliverables
Once all code and manifests are created and verified:
1. Generate a comprehensive, beginner-friendly **`README.md`** containing:
   - **Visual Architecture Diagram** (clean Mermaid.js flowchart showing Developer -> CodeCommit -> CodeBuild [Security + Plan] -> Manual Approval -> EKS [App + Prometheus + Loki + Grafana] -> GitHub).
   - **Prerequisites & Cost-Control Guide** (AWS CLI setup for `samu_d`, estimated hourly cost, and exact `terraform destroy` cleanup steps).
   - **Step-by-Step Deployment Walkthrough** (from cloning to triggering the pipeline, approving via email, and accessing the App & Grafana).
   - **Troubleshooting & Security Highlights** (Shift-left DevSecOps checks implemented).
2. Stage and commit all files cleanly and guide the user to push to `https://github.com`.

