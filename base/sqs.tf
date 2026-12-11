locals {
  # Filas de trabalho e visibility timeout em segundos (ADR-0003 §2 e §4).
  # Standard, não FIFO. Retenção de 14 dias (máximo do SQS) e maxReceiveCount
  # = 5 (redrive para a DLQ na 6ª entrega), em todas as filas.
  filas = {
    video-jobs = {
      visibility_timeout = 300
    }
    video-results = {
      visibility_timeout = 60
    }
  }
}

resource "aws_sqs_queue" "dlq" {
  for_each = local.filas

  name                      = "${local.prefix}-${each.key}-dlq"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "fila" {
  for_each = local.filas

  name                       = "${local.prefix}-${each.key}"
  visibility_timeout_seconds = each.value.visibility_timeout
  message_retention_seconds  = 1209600
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq[each.key].arn
    maxReceiveCount     = 5
  })
}

# Só a fila de origem pode usar esta DLQ. Não é política de acesso: o acesso
# das apps vem das roles do Pod Identity (#12).
resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  for_each = local.filas

  queue_url = aws_sqs_queue.dlq[each.key].id
  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.fila[each.key].arn]
  })
}
