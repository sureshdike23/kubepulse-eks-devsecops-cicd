# Remote state in S3 so CodeBuild (fresh container each run) shares state with your laptop.
# The bucket is created manually (see README runbook) so `terraform destroy` can't delete its own state.
# Bucket/key/region are passed at init time, keeping account-specific names out of git:
#   terraform init -backend-config="bucket=<STATE_BUCKET>" \
#                  -backend-config="key=kubepulse/terraform.tfstate" \
#                  -backend-config="region=ap-south-1"
terraform {
  backend "s3" {
    encrypt      = true
    use_lockfile = true # S3 native locking (Terraform >= 1.10), no DynamoDB table
  }
}
