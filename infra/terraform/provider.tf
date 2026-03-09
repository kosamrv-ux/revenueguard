terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # State stored in S3 with DynamoDB locking.
  # Bucket and table are bootstrapped separately (infra/terraform/bootstrap/).
  backend "s3" {
    bucket         = "revenueguard-terraform-state"
    key            = "revenueguard/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "revenueguard-terraform-locks"
    kms_key_id     = "alias/revenueguard-terraform"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "revenueguard"
      Environment = var.environment
      ManagedBy   = "terraform"
      Repository  = "github.com/revenueguard/revenueguard"
    }
  }
}
