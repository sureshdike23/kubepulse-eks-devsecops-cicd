variable "project_name" {
  description = "Name prefix for resources."
  type        = string
}

variable "aws_region" {
  type = string
}

variable "repository_name" {
  description = "CodeCommit repository name."
  type        = string
  default     = "kubepulse-eks-devsecops-cicd"
}

variable "cluster_name" {
  description = "EKS cluster name (string; not an eks module output, to avoid a dependency cycle)."
  type        = string
}

variable "ecr_repository_arn" {
  type = string
}

variable "ecr_repository_url" {
  type = string
}

variable "state_bucket_name" {
  description = "S3 bucket holding Terraform state (created out-of-band)."
  type        = string
}

variable "grafana_password_ssm_param" {
  description = "Name of the SSM SecureString parameter holding the Grafana admin password (created out-of-band)."
  type        = string
}

variable "approval_email" {
  description = "Email that receives manual-approval notifications. Supply via terraform.tfvars (gitignored)."
  type        = string

  validation {
    condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.approval_email))
    error_message = "approval_email must be a valid email address."
  }
}

variable "github_owner" {
  description = "GitHub username/org used to build the portfolio remote URL. Supply via terraform.tfvars (gitignored)."
  type        = string

  validation {
    condition     = length(var.github_owner) > 0
    error_message = "github_owner must not be empty."
  }
}

variable "terraform_version" {
  description = "Terraform version installed in CodeBuild (>= 1.10 for S3 native locking)."
  type        = string
  default     = "1.10.5"
}

variable "tfsec_version" {
  type    = string
  default = "1.28.11"
}

variable "trivy_version" {
  type    = string
  default = "0.58.1"
}

variable "log_retention_days" {
  type    = number
  default = 7
}
