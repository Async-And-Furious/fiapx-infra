provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.hml_account_id]

  default_tags {
    tags = {
      Project     = "fiapx"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
