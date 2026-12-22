variable "hml_account_id" {
  description = "ID esperado da conta AWS de HML, definido em FIAPX_HML_ACCOUNT_ID."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{12}$", var.hml_account_id))
    error_message = "hml_account_id must be the expected 12-digit HML account ID."
  }
}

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
