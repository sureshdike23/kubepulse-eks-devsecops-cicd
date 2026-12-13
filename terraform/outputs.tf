output "vpc_id" {
  description = "VPC ID."
  value       = module.vpc.vpc_id
}

output "public_subnet_ids" {
  description = "Public subnet IDs."
  value       = module.vpc.public_subnet_ids
}

output "private_subnet_ids" {
  description = "Private subnet IDs."
  value       = module.vpc.private_subnet_ids
}

output "ecr_repository_url" {
  description = "ECR repository URL."
  value       = module.ecr.repository_url
}

output "eks_cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "EKS API endpoint."
  value       = module.eks.cluster_endpoint
}

output "kubeconfig_command" {
  description = "Run this to configure kubectl."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}

output "grafana_url_command" {
  description = "Run after apply to print the Grafana load balancer hostname."
  value       = "kubectl -n ${module.observability.namespace} get svc ${module.observability.grafana_service_name} -o jsonpath='http://{.status.loadBalancer.ingress[0].hostname}'"
}

output "app_url_command" {
  description = "Run after the app is deployed to print the KubePulse URL."
  value       = "kubectl -n kubepulse get svc kubepulse -o jsonpath='http://{.status.loadBalancer.ingress[0].hostname}'"
}

output "codecommit_clone_url_http" {
  description = "CodeCommit HTTPS clone URL."
  value       = module.cicd.codecommit_clone_url_http
}

output "github_remote_url" {
  description = "GitHub portfolio remote."
  value       = module.cicd.github_remote_url
}

output "pipeline_name" {
  description = "CodePipeline name."
  value       = module.cicd.pipeline_name
}

output "approval_topic_arn" {
  description = "SNS topic for manual approvals."
  value       = module.cicd.sns_topic_arn
}
