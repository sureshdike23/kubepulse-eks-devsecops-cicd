output "codecommit_clone_url_http" {
  value = aws_codecommit_repository.this.clone_url_http
}

output "codecommit_repository_name" {
  value = aws_codecommit_repository.this.repository_name
}

output "github_remote_url" {
  description = "Portfolio GitHub remote, built from var.github_owner."
  value       = "https://github.com/${var.github_owner}/${var.repository_name}.git"
}

output "pipeline_name" {
  value = aws_codepipeline.this.name
}

output "sns_topic_arn" {
  value = aws_sns_topic.approval.arn
}

output "plan_role_arn" {
  value = aws_iam_role.plan.arn
}

output "deploy_role_arn" {
  value = aws_iam_role.deploy.arn
}
