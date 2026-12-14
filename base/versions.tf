terraform {
  # 1.11+ para lock nativo no S3 (use_lockfile); sem tabela DynamoDB.
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Configuração parcial: bucket, key e lock vêm do backend.hcl gerado pela
  # pipeline (#8). Bucket fiapx-tfstate-<conta>; key
  # fiapx-infra/base/terraform.tfstate (ADR-0006 §2); use_lockfile = true.
  backend "s3" {}
}
