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

variable "ses_sender_email" {
  description = "E-mail remetente do SES. Vem de TF_VAR_ses_sender_email."
  type        = string
}

variable "ses_test_emails" {
  description = "E-mails de teste verificados no SES (sandbox). Vem de TF_VAR_ses_test_emails."
  type        = list(string)
  default     = []
}

variable "newrelic_account_id" {
  description = "Id da conta New Relic, usado como External ID da role da integração AWS. Vem de TF_VAR_newrelic_account_id."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+$", var.newrelic_account_id))
    error_message = "newrelic_account_id must be the numeric New Relic account id."
  }
}

variable "newrelic_aws_account_id" {
  description = "Conta AWS da New Relic que assume a role. Confira o valor na tela de vínculo da New Relic."
  type        = string
  default     = "754728514883"
}
