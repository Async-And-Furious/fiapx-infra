terraform {
  # Terraform 1.11+ suporta o lockfile nativo do backend S3.
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Bucket, key e lock são injetados pelo bootstrap em runtime/backend.hcl.
  backend "s3" {}
}
