variable "name" {
  description = "Name prefix for resources."
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name for subnet discovery tags."
  type        = string
}

variable "vpc_cidr" {
  type = string
}

variable "azs" {
  type = list(string)
}

variable "public_subnet_cidrs" {
  type = list(string)
}

variable "private_subnet_cidrs" {
  type = list(string)
}

variable "flow_log_retention_days" {
  description = "CloudWatch retention for VPC flow logs."
  type        = number
  default     = 7
}
