# Integração AWS da New Relic por API polling (fiapx-video-api#28): a New Relic
# assume esta role para ler no CloudWatch as métricas das filas e DLQs (a cada
# 5 min). O vínculo da conta é feito uma vez na UI da New Relic (README).

data "aws_iam_policy_document" "newrelic_assumir" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.newrelic_aws_account_id}:root"]
    }

    # External ID = id da conta New Relic: só ela assume a role.
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.newrelic_account_id]
    }
  }
}

# Política mínima documentada pela New Relic para API polling, mais as ações do SQS,
# no lugar do ReadOnlyAccess da conta inteira que ela sugere.
data "aws_iam_policy_document" "newrelic_leitura" {
  statement {
    sid = "MetricasETags"
    actions = [
      "cloudwatch:GetMetricData",
      "cloudwatch:GetMetricStatistics",
      "cloudwatch:ListMetrics",
      "config:BatchGetResourceConfig",
      "config:ListDiscoveredResources",
      "tag:GetResources",
      "sqs:ListQueues",
    ]
    # Essas ações não aceitam restrição por recurso.
    resources = ["*"]
  }

  statement {
    sid     = "FilasDaFiapx"
    actions = ["sqs:GetQueueAttributes", "sqs:ListQueueTags"]
    resources = concat(
      [for fila in aws_sqs_queue.fila : fila.arn],
      [for fila in aws_sqs_queue.dlq : fila.arn],
    )
  }
}

resource "aws_iam_role" "newrelic" {
  name               = "${local.prefix}-newrelic-integracao"
  description        = "Lida pela integracao AWS da New Relic (API polling): metricas do SQS."
  assume_role_policy = data.aws_iam_policy_document.newrelic_assumir.json
}

resource "aws_iam_role_policy" "newrelic" {
  name   = "leitura-metricas"
  role   = aws_iam_role.newrelic.id
  policy = data.aws_iam_policy_document.newrelic_leitura.json
}
