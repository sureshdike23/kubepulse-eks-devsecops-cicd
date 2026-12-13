variable "cluster_name" {
  description = "EKS cluster name."
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version."
  type        = string
  default     = "1.32"
}

variable "vpc_id" {
  description = "VPC ID."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets for nodes and control-plane ENIs."
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "Public subnets (for load balancers; included in cluster subnet list)."
  type        = list(string)
}

variable "public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint. Narrow this to your IP for anything beyond a demo."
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

variable "log_retention_days" {
  description = "CloudWatch retention for control-plane logs."
  type        = number
  default     = 7
}

variable "access_entries" {
  description = "Extra principals granted cluster access, keyed by a short name. policy_arn is an EKS access policy ARN."
  type = map(object({
    principal_arn = string
    policy_arn    = string
  }))
  default = {}
}
