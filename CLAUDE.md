# Project Rules & Engineering Standards

Build an end-to-end AWS DevSecOps & Observability portfolio project in `ap-south-1` (Mumbai) strictly following `PROJECT_SPEC.md`.

- **Plan-First Rule (Mandatory):** Always present a step-by-step plan and wait for explicit user approval BEFORE creating files, modifying code, or running any commands.
- **Infrastructure & Cost:** Write modular Terraform (`vpc`, `eks`, `ecr`, `cicd`, `observability`). Enforce `tfsec`/`checkov` and `trivy` scans. Use cost-optimized `t3.medium` nodes and tag everything for clean `terraform destroy`.
- **Manual Steps:** Guide the user step-by-step for AWS CLI (`samu_d`), `terraform apply`, and `git push`.

