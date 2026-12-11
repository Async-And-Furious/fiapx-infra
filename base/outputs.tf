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
