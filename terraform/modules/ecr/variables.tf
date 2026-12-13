variable "repository_name" {
  description = "ECR repository name."
  type        = string
}

variable "image_retention_count" {
  description = "Number of images to retain."
  type        = number
  default     = 5
}
