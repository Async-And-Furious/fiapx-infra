variable "aws_region" {
  description = "Região AWS do ambiente."
  type        = string
  default     = "us-east-2"

  validation {
    condition     = var.aws_region == "us-east-2"
    error_message = "The FIAP X HML environment must use us-east-2."
  }
}

variable "environment" {
  description = "Nome do ambiente: prefixo dos recursos e tag Environment."
  type        = string
  default     = "hml"

  validation {
    condition     = var.environment == "hml"
    error_message = "This repository provisions HML only."
  }
}
