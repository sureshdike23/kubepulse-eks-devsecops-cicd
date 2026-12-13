variable "aws_region" {
  description = "AWS region. This project is locked to ap-south-1 (Mumbai)."
  type        = string
  default     = "ap-south-1"

  validation {
    condition     = var.aws_region == "ap-south-1"
    error_message = "Only ap-south-1 (Mumbai) is allowed for this project."
  }
}

variable "project_name" {
  description = "Project name used for naming and tagging."
  type        = string
  default     = "kubepulse"
}

variable "environment" {
  description = "Environment name used for tagging."
  type        = string
  default     = "demo"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "Availability zones (exactly two)."
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}

variable "public_subnet_cidrs" {
  description = "CIDRs for the public subnets, one per AZ."
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

variable "private_subnet_cidrs" {
  description = "CIDRs for the private subnets, one per AZ."
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24"]
}

variable "cluster_name" {
  description = "EKS cluster name (used for subnet discovery tags)."
  type        = string
  default     = "kubepulse-eks"
}

variable "ecr_repo_name" {
  description = "Name of the private ECR repository."
  type        = string
  default     = "kubepulse"
}

variable "ecr_image_retention_count" {
  description = "Number of images to keep in ECR."
  type        = number
  default     = 5
}

variable "eks_version" {
  description = "EKS Kubernetes version (default 1.32; spec requires 1.30+)."
  type        = string
  default     = "1.32"
}

variable "eks_public_access_cidrs" {
  description = "CIDRs allowed to reach the EKS public API endpoint. Narrow to your IP/32 when possible."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "node_instance_type" {
  description = "Managed node group instance type."
  type        = string
  default     = "t3.medium"
}

variable "node_desired_size" {
  type    = number
  default = 2
}

variable "node_min_size" {
  type    = number
  default = 2
}

variable "node_max_size" {
  type    = number
  default = 3
}

variable "grafana_admin_password" {
  description = "Grafana admin password. Supply via TF_VAR_grafana_admin_password."
  type        = string
  sensitive   = true
}

# ---- Personal values: no defaults. Set them in terraform.tfvars (gitignored).
variable "approval_email" {
  description = "Email that receives pipeline approval notifications."
  type        = string
}

variable "github_owner" {
  description = "Your GitHub username/org, used to build the portfolio remote URL."
  type        = string
}

variable "state_bucket_name" {
  description = "S3 bucket for Terraform state (created manually before the first apply)."
  type        = string
}

variable "grafana_password_ssm_param" {
  description = "SSM SecureString parameter name holding the Grafana admin password (created manually)."
  type        = string
  default     = "/kubepulse/grafana_admin_password"
}
