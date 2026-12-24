
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "aws-terraform-github-actions"
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}
