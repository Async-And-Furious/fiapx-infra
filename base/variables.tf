variable "aws_region" {
  description = "Região AWS do ambiente."
  type        = string
  default     = "us-east-2"
}

variable "environment" {
  description = "Nome do ambiente: prefixo dos recursos e tag Environment."
  type        = string
  default     = "hml"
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
