terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # State lives in an encrypted, versioned S3 bucket created by ./bootstrap, so it survives
  # the loss of this machine and anyone with the AWS credentials works on the same state.
  # use_lockfile (in backend.hcl) stops two "terraform apply" runs from overlapping.
  # The bucket name is account-specific, so it comes from backend.hcl (written by bootstrap):
  #   terraform init -backend-config=backend.hcl
  backend "s3" {}
}

provider "aws" {
  region = var.aws_region

  # Tags on every resource make the project's resources and costs easy to find.
  default_tags {
    tags = {
      Project   = var.project
      ManagedBy = "terraform"
      Repo      = "DevOps-Depi-Project/Automated-E-Commerce-Platform"
    }
  }
}
