output "filas_url" {
  description = "URL de cada fila de trabalho, por nome lógico (video-jobs, video-results)."
  value       = { for nome, fila in aws_sqs_queue.fila : nome => fila.url }
}

output "filas_arn" {
  description = "ARN de cada fila de trabalho, por nome lógico."
  value       = { for nome, fila in aws_sqs_queue.fila : nome => fila.arn }
}

output "dlqs_url" {
  description = "URL de cada DLQ, por nome lógico da fila de origem."
  value       = { for nome, fila in aws_sqs_queue.dlq : nome => fila.url }
}

output "dlqs_arn" {
  description = "ARN de cada DLQ, por nome lógico da fila de origem."
  value       = { for nome, fila in aws_sqs_queue.dlq : nome => fila.arn }
}

output "ses_remetente" {
  description = "E-mail remetente do SES."
  value       = var.ses_sender_email
}

output "newrelic_role_arn" {
  description = "ARN da role a informar no vínculo da conta AWS na New Relic (API polling)."
  value       = aws_iam_role.newrelic.arn
}

output "cognito_user_pool_id" {
  description = "ID do User Pool persistente do Cognito."
  value       = aws_cognito_user_pool.fiapx.id
}

output "cognito_user_pool_client_id" {
  description = "ID do app client público do Cognito."
  value       = aws_cognito_user_pool_client.cli.id
}
