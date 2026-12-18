# Identidades de e-mail (endereço individual). O SES envia um e-mail de
# verificação para cada uma; só vale depois do clique.
resource "aws_sesv2_email_identity" "email" {
  for_each = toset(concat([var.ses_sender_email], var.ses_test_emails))

  email_identity = each.value
}
