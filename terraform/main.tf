module "vpc" {
  source = "./modules/vpc"

  name                 = var.project_name
  cluster_name         = var.cluster_name
  vpc_cidr             = var.vpc_cidr
  azs                  = var.azs
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
}

module "ecr" {
  source = "./modules/ecr"

  repository_name       = var.ecr_repo_name
  image_retention_count = var.ecr_image_retention_count
}

module "eks" {
  source = "./modules/eks"

  cluster_name        = var.cluster_name
  cluster_version     = var.eks_version
  vpc_id              = module.vpc.vpc_id
  private_subnet_ids  = module.vpc.private_subnet_ids
  public_subnet_ids   = module.vpc.public_subnet_ids
  public_access_cidrs = var.eks_public_access_cidrs
  node_instance_type  = var.node_instance_type
  node_desired_size   = var.node_desired_size
  node_min_size       = var.node_min_size
  node_max_size       = var.node_max_size

  # CI/CD roles get cluster access so the pipeline's helm/kubectl steps work.
  access_entries = {
    cicd_plan = {
      principal_arn = module.cicd.plan_role_arn
      policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminViewPolicy"
    }
    cicd_deploy = {
      principal_arn = module.cicd.deploy_role_arn
      policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
    }
  }
}

module "observability" {
  source = "./modules/observability"

  grafana_admin_password = var.grafana_admin_password
  monitoring_config_dir  = "${path.root}/../k8s/monitoring"

  # Wait for nodes + EBS CSI so PVCs can bind.
  depends_on = [module.eks]
}

module "cicd" {
  source = "./modules/cicd"

  project_name               = var.project_name
  aws_region                 = var.aws_region
  cluster_name               = var.cluster_name
  ecr_repository_arn         = module.ecr.repository_arn
  ecr_repository_url         = module.ecr.repository_url
  state_bucket_name          = var.state_bucket_name
  grafana_password_ssm_param = var.grafana_password_ssm_param
  approval_email             = var.approval_email
  github_owner               = var.github_owner
}
