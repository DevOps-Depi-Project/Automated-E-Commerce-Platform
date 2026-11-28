# One-time setup: the S3 bucket that stores the main configuration's Terraform state.
#
# Chicken-and-egg: the bucket must exist before ../ can keep its state in it, so this small
# configuration keeps its own (tiny) state locally in this folder. Run it once per AWS account:
#
#   terraform -chdir=terraform/bootstrap init
#   terraform -chdir=terraform/bootstrap apply
#
# It also writes ../backend.hcl, which "terraform init -backend-config=backend.hcl" reads.
# Destroying the application (terraform destroy in ../) never touches this bucket.

terraform {
  required_version = ">= 1.10" # use_lockfile (S3-native state locking) needs 1.10+

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

variable "project" {
  description = "Name prefix, the same as in ../variables.tf."
  type        = string
  default     = "depi-ecommerce"
}

variable "aws_region" {
  description = "Region of the state bucket (the same region as the application)."
  type        = string
  default     = "eu-north-1"
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Repo      = "DevOps-Depi-Project/Automated-E-Commerce-Platform"
    }
  }
}

# Bucket names are global across all AWS accounts, so the account ID keeps ours unique.
data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "tfstate" {
  bucket = "${var.project}-tfstate-${data.aws_caller_identity.current.account_id}"

  tags = { Name = "${var.project}-tfstate" }
}

# Every change of the state file keeps the previous version, so a broken state can be restored.
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

# State files can contain secrets: encrypt them at rest.
resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# The state must never be reachable from the internet.
resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket                  = aws_s3_bucket.tfstate.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Old state versions are only needed for a while; drop them after 90 days to keep the bucket small.
resource "aws_s3_bucket_lifecycle_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }

  depends_on = [aws_s3_bucket_versioning.tfstate]
}

# Backend settings for the main configuration (ignored by Git: it names the account's bucket).
resource "local_file" "backend_config" {
  filename        = "${path.module}/../backend.hcl"
  file_permission = "0644"
  content         = <<-EOT
    # Written by terraform/bootstrap. Used by: terraform init -backend-config=backend.hcl
    bucket       = "${aws_s3_bucket.tfstate.bucket}"
    key          = "ecommerce/terraform.tfstate"
    region       = "${var.aws_region}"
    encrypt      = true
    use_lockfile = true
  EOT
}

output "state_bucket" {
  description = "S3 bucket that holds the application's Terraform state."
  value       = aws_s3_bucket.tfstate.bucket
}
