data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id    = data.aws_caller_identity.current.account_id
  partition     = data.aws_partition.current.partition
  pipeline_name = "${var.project_name}-pipeline"
  plan_project  = "${var.project_name}-security-plan"
  deploy_proj   = "${var.project_name}-deploy"
  ssm_param_arn = "arn:${local.partition}:ssm:${var.aws_region}:${local.account_id}:parameter${var.grafana_password_ssm_param}"
  state_arn     = "arn:${local.partition}:s3:::${var.state_bucket_name}"
}

# ---------------------------------------------------------------- Source
resource "aws_codecommit_repository" "this" {
  # checkov:skip=CKV2_AWS_37: Single-developer portfolio demo repository does not require multi-reviewer PR approval rules
  repository_name = var.repository_name
  description     = "KubePulse DevSecOps source repository"
}

# ---------------------------------------------------------------- KMS (artifacts + SNS)
data "aws_iam_policy_document" "kms" {
  # checkov:skip=CKV_AWS_111: In a KMS key policy "resources = *" means "this key"; it cannot reference other resources.
  # checkov:skip=CKV_AWS_356: Same as above - key policies require Resource "*" and apply only to this key.
  # checkov:skip=CKV_AWS_109: The root-account statement is the standard KMS admin pattern; it keeps the key manageable via IAM.
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid = "AllowCodePipelineAndSns"
    #tfsec:ignore:aws-iam-no-policy-wildcards GenerateDataKey* variants are required by S3 SSE-KMS/CodePipeline; scoped to this single CMK.
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com", "sns.amazonaws.com"]
    }
  }
}

resource "aws_kms_key" "cicd" {
  description             = "${var.project_name} CI/CD artifacts and approval topic"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.kms.json

  # checkov:skip=CKV_AWS_111: Key policy Resource "*" refers only to this key (see data.aws_iam_policy_document.kms).
  # checkov:skip=CKV_AWS_356: Key policy Resource "*" refers only to this key.
  # checkov:skip=CKV_AWS_109: Root-account admin statement is the standard KMS pattern.
}

resource "aws_kms_alias" "cicd" {
  name          = "alias/${var.project_name}-cicd"
  target_key_id = aws_kms_key.cicd.key_id
}

# ---------------------------------------------------------------- Artifact bucket
resource "aws_s3_bucket" "artifacts" {
  bucket        = "${var.project_name}-pipeline-artifacts-${local.account_id}-${var.aws_region}"
  force_destroy = true # clean terraform destroy; artifacts are disposable

  # checkov:skip=CKV_AWS_18: access logging adds a second bucket; artifacts are short-lived (7d) in a demo
  # checkov:skip=CKV_AWS_144: cross-region replication not needed for disposable artifacts
  # checkov:skip=CKV2_AWS_62: event notifications not needed
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.cicd.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  rule {
    id     = "expire-artifacts"
    status = "Enabled"
    filter {}

    expiration {
      days = 7
    }
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }
}

data "aws_iam_policy_document" "artifacts_bucket" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.artifacts.arn,
      "${aws_s3_bucket.artifacts.arn}/*",
    ]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  policy = data.aws_iam_policy_document.artifacts_bucket.json

  depends_on = [aws_s3_bucket_public_access_block.artifacts]
}

# ---------------------------------------------------------------- SNS approval topic
resource "aws_sns_topic" "approval" {
  name              = "kubepulse-pipeline-approval"
  kms_master_key_id = aws_kms_key.cicd.id
}

resource "aws_sns_topic_subscription" "approval_email" {
  topic_arn = aws_sns_topic.approval.arn
  protocol  = "email"
  endpoint  = var.approval_email # you must click the confirmation link in the email
}

# ---------------------------------------------------------------- IAM: assume-role helper docs
data "aws_iam_policy_document" "codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "codepipeline_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "events_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

# Shared by both CodeBuild roles: logs, artifacts, KMS, state bucket, Grafana password.
data "aws_iam_policy_document" "codebuild_common" {
  statement {
    sid     = "Logs"
    actions = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [
      "arn:${local.partition}:logs:${var.aws_region}:${local.account_id}:log-group:/aws/codebuild/${var.project_name}-*",
      "arn:${local.partition}:logs:${var.aws_region}:${local.account_id}:log-group:/aws/codebuild/${var.project_name}-*:*",
    ]
  }

  statement {
    sid     = "Artifacts"
    actions = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject"]
    #tfsec:ignore:aws-iam-no-policy-wildcards Object-level S3 actions need /*; limited to the single artifact bucket.
    resources = ["${aws_s3_bucket.artifacts.arn}/*"]
  }

  statement {
    sid       = "ArtifactBucketMeta"
    actions   = ["s3:GetBucketLocation", "s3:ListBucket"]
    resources = [aws_s3_bucket.artifacts.arn]
  }

  statement {
    sid = "ArtifactKms"
    #tfsec:ignore:aws-iam-no-policy-wildcards GenerateDataKey* variants are needed for SSE-KMS artifacts; scoped to the single CI/CD CMK.
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = [aws_kms_key.cicd.arn]
  }

  statement {
    sid     = "TerraformStateObjects"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    #tfsec:ignore:aws-iam-no-policy-wildcards State object + native lockfile live under this bucket; limited to the single state bucket.
    resources = ["${local.state_arn}/*"]
  }

  statement {
    sid       = "TerraformStateBucket"
    actions   = ["s3:ListBucket"]
    resources = [local.state_arn]
  }

  statement {
    sid       = "GrafanaPassword"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = [local.ssm_param_arn]
  }
}

# ---------------------------------------------------------------- IAM: security + plan role (read-only + ECR push)
resource "aws_iam_role" "plan" {
  name               = "${var.project_name}-codebuild-plan-role"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/ReadOnlyAccess"
}

data "aws_iam_policy_document" "plan_extra" {
  statement {
    sid       = "EcrAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPush"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:CompleteLayerUpload",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
    ]
    resources = [var.ecr_repository_arn]
  }
}

resource "aws_iam_role_policy" "plan_common" {
  name   = "common"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.codebuild_common.json
}

resource "aws_iam_role_policy" "plan_extra" {
  name   = "ecr-push"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan_extra.json
}

# ---------------------------------------------------------------- IAM: deploy role
# checkov:skip=CKV_AWS_274: The deploy role applies the entire stack (IAM, EKS, VPC, CodePipeline itself).
# AdministratorAccess is a deliberate demo trade-off; the role is only assumable by the deploy
# CodeBuild project, which runs only after a human approves the reviewed plan. Scope down for production.
resource "aws_iam_role" "deploy" {
  name               = "${var.project_name}-codebuild-deploy-role"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}

resource "aws_iam_role_policy_attachment" "deploy_admin" {
  role       = aws_iam_role.deploy.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AdministratorAccess"
}

# ---------------------------------------------------------------- CodeBuild
resource "aws_cloudwatch_log_group" "plan" {
  name              = "/aws/codebuild/${local.plan_project}"
  retention_in_days = var.log_retention_days # checkov:skip=CKV_AWS_338: 7-day retention is a deliberate cost control for a short-lived demo
  kms_key_id        = null                   # checkov:skip=CKV_AWS_158: default CloudWatch encryption is sufficient for build logs in a demo
}

resource "aws_cloudwatch_log_group" "deploy" {
  name              = "/aws/codebuild/${local.deploy_proj}"
  retention_in_days = var.log_retention_days # checkov:skip=CKV_AWS_338: 7-day retention is a deliberate cost control for a short-lived demo
  kms_key_id        = null                   # checkov:skip=CKV_AWS_158: default CloudWatch encryption is sufficient for build logs in a demo
}

locals {
  common_env = {
    AWS_ACCOUNT_ID           = local.account_id
    ECR_REPO_URL             = var.ecr_repository_url
    STATE_BUCKET             = var.state_bucket_name
    STATE_KEY                = "kubepulse/terraform.tfstate"
    CLUSTER_NAME             = var.cluster_name
    TF_VERSION               = var.terraform_version
    TFSEC_VERSION            = var.tfsec_version
    TRIVY_VERSION            = var.trivy_version
    TF_VAR_approval_email    = var.approval_email # from gitignored terraform.tfvars
    TF_VAR_github_owner      = var.github_owner   # from gitignored terraform.tfvars
    TF_VAR_state_bucket_name = var.state_bucket_name
  }
}

resource "aws_codebuild_project" "plan" {
  name           = local.plan_project
  description    = "Stage 1: Checkov/tfsec, docker build, Trivy, ECR push, terraform plan"
  service_role   = aws_iam_role.plan.arn
  build_timeout  = 30
  encryption_key = aws_kms_key.cicd.arn

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspecs/buildspec-security-plan.yml"
  }

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = "aws/codebuild/standard:7.0"
    type            = "LINUX_CONTAINER"
    privileged_mode = true # required for docker build # checkov:skip=CKV_AWS_316: privileged mode is required to run the Docker daemon for image builds

    dynamic "environment_variable" {
      for_each = local.common_env
      content {
        name  = environment_variable.key
        value = environment_variable.value
      }
    }

    environment_variable {
      name  = "TF_VAR_grafana_admin_password"
      type  = "PARAMETER_STORE"
      value = var.grafana_password_ssm_param
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.plan.name
    }
  }

  depends_on = [aws_iam_role_policy.plan_common]
}

resource "aws_codebuild_project" "deploy" {
  name           = local.deploy_proj
  description    = "Stage 2: terraform apply + kubectl deploy"
  service_role   = aws_iam_role.deploy.arn
  build_timeout  = 60
  encryption_key = aws_kms_key.cicd.arn

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspecs/buildspec-deploy.yml"
  }

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/standard:7.0"
    type         = "LINUX_CONTAINER"

    dynamic "environment_variable" {
      for_each = local.common_env
      content {
        name  = environment_variable.key
        value = environment_variable.value
      }
    }

    environment_variable {
      name  = "TF_VAR_grafana_admin_password"
      type  = "PARAMETER_STORE"
      value = var.grafana_password_ssm_param
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.deploy.name
    }
  }
}

# ---------------------------------------------------------------- CodePipeline
resource "aws_iam_role" "pipeline" {
  name               = "${var.project_name}-codepipeline-role"
  assume_role_policy = data.aws_iam_policy_document.codepipeline_assume.json
}

data "aws_iam_policy_document" "pipeline" {
  statement {
    sid     = "Artifacts"
    actions = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketVersioning"]
    #tfsec:ignore:aws-iam-no-policy-wildcards Object-level S3 actions need /*; limited to the single artifact bucket.
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
  }

  statement {
    sid = "Kms"
    #tfsec:ignore:aws-iam-no-policy-wildcards GenerateDataKey* variants are needed for SSE-KMS artifacts; scoped to the single CI/CD CMK.
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = [aws_kms_key.cicd.arn]
  }

  statement {
    sid = "CodeCommitSource"
    actions = [
      "codecommit:GetBranch",
      "codecommit:GetCommit",
      "codecommit:GetRepository",
      "codecommit:UploadArchive",
      "codecommit:GetUploadArchiveStatus",
      "codecommit:CancelUploadArchive",
    ]
    resources = [aws_codecommit_repository.this.arn]
  }

  statement {
    sid       = "CodeBuild"
    actions   = ["codebuild:BatchGetBuilds", "codebuild:StartBuild"]
    resources = [aws_codebuild_project.plan.arn, aws_codebuild_project.deploy.arn]
  }

  statement {
    sid       = "ApprovalNotify"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.approval.arn]
  }
}

resource "aws_iam_role_policy" "pipeline" {
  name   = "pipeline"
  role   = aws_iam_role.pipeline.id
  policy = data.aws_iam_policy_document.pipeline.json
}

resource "aws_codepipeline" "this" {
  name     = local.pipeline_name
  role_arn = aws_iam_role.pipeline.arn

  artifact_store {
    type     = "S3"
    location = aws_s3_bucket.artifacts.bucket

    encryption_key {
      id   = aws_kms_key.cicd.arn
      type = "KMS"
    }
  }

  stage {
    name = "Source"
    action {
      name             = "CodeCommit"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeCommit"
      version          = "1"
      output_artifacts = ["source_out"]

      configuration = {
        RepositoryName       = aws_codecommit_repository.this.repository_name
        BranchName           = "main"
        PollForSourceChanges = "false" # triggered by EventBridge rule below
      }
    }
  }

  stage {
    name = "Security_Build_Plan"
    action {
      name             = "ScanBuildPlan"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source_out"]
      output_artifacts = ["plan_out"]

      configuration = {
        ProjectName = aws_codebuild_project.plan.name
      }
    }
  }

  stage {
    name = "Manual_Approval"
    action {
      name     = "ApproveInfrastructureChanges"
      category = "Approval"
      owner    = "AWS"
      provider = "Manual"
      version  = "1"

      configuration = {
        NotificationArn = aws_sns_topic.approval.arn
        CustomData      = "Review the terraform plan in the Security_Build_Plan CodeBuild logs, then approve to run terraform apply and deploy KubePulse to EKS."
      }
    }
  }

  stage {
    name = "Deploy"
    action {
      name            = "TerraformApplyAndDeploy"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      input_artifacts = ["source_out", "plan_out"]

      configuration = {
        ProjectName   = aws_codebuild_project.deploy.name
        PrimarySource = "source_out"
      }
    }
  }
}

# ---------------------------------------------------------------- Trigger on push to main
resource "aws_iam_role" "events" {
  name               = "${var.project_name}-events-role"
  assume_role_policy = data.aws_iam_policy_document.events_assume.json
}

data "aws_iam_policy_document" "events" {
  statement {
    actions   = ["codepipeline:StartPipelineExecution"]
    resources = [aws_codepipeline.this.arn]
  }
}

resource "aws_iam_role_policy" "events" {
  name   = "start-pipeline"
  role   = aws_iam_role.events.id
  policy = data.aws_iam_policy_document.events.json
}

resource "aws_cloudwatch_event_rule" "push_to_main" {
  name        = "${var.project_name}-codecommit-main"
  description = "Start the pipeline when main changes"

  event_pattern = jsonencode({
    source        = ["aws.codecommit"]
    "detail-type" = ["CodeCommit Repository State Change"]
    resources     = [aws_codecommit_repository.this.arn]
    detail = {
      event         = ["referenceCreated", "referenceUpdated"]
      referenceType = ["branch"]
      referenceName = ["main"]
    }
  })
}

resource "aws_cloudwatch_event_target" "pipeline" {
  rule      = aws_cloudwatch_event_rule.push_to_main.name
  target_id = "start-pipeline"
  arn       = aws_codepipeline.this.arn
  role_arn  = aws_iam_role.events.arn
}
