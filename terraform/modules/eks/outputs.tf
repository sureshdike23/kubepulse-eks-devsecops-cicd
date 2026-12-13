output "cluster_name" {
  value = aws_eks_cluster.this.name
}

output "cluster_endpoint" {
  value = aws_eks_cluster.this.endpoint
}

output "cluster_ca_data" {
  value = aws_eks_cluster.this.certificate_authority[0].data
}

output "oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.this.arn
}

output "node_role_arn" {
  value = aws_iam_role.node.arn
}

# Lets dependents wait until nodes and the EBS CSI driver are ready.
output "ready" {
  value = [aws_eks_node_group.this.id, aws_eks_addon.ebs_csi.id, aws_eks_addon.coredns.id]
}
