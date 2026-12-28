# Roles de Pod Identity da video-api e do video-worker (fiapx-video-api#54,
# parte da #12). O SCP da conta nega iam:*Provider*, então não há IRSA.
# A associação com as ServiceAccounts entra junto do cluster EKS (#9).

locals {
  # Nomes fixos do state base: bucket (base/s3.tf), filas (base/sqs.tf) e
  # User Pool (base/cognito.tf). A conta é a mesma travada no provider.
  bucket_videos_arn = "arn:aws:s3:::${local.prefix}-videos-${var.hml_account_id}"
  fila_arn = {
    for nome in ["video-jobs", "video-jobs-dlq", "video-results"] :
    nome => "arn:aws:sqs:${var.aws_region}:${var.hml_account_id}:${local.prefix}-${nome}"
  }

  # Segredo do RDS (#10). O Secrets Manager acrescenta 6 caracteres ao ARN.
  db_secret_name = "${local.prefix}-db"
  db_secret_arn  = "arn:aws:secretsmanager:${var.aws_region}:${var.hml_account_id}:secret:${local.db_secret_name}-??????"

  # O SES autoriza pela identidade remetente; as identidades verificadas
  # ficam no base (base/ses.tf).
  ses_identidades_arn = "arn:aws:ses:${var.aws_region}:${var.hml_account_id}:identity/*"

  pod_identity_policies = {
    video-api = [
      {
        Sid      = "ObjetosDoBucket"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject"]
        Resource = "${local.bucket_videos_arn}/*"
      },
      {
        # Sem ListBucket, HeadObject de chave inexistente devolve 403.
        Sid      = "ListarBucket"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = local.bucket_videos_arn
      },
      {
        Sid      = "PublicarJobs"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = local.fila_arn["video-jobs"]
      },
      {
        Sid      = "ConsumirResultados"
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:ChangeMessageVisibility"]
        Resource = local.fila_arn["video-results"]
      },
      {
        Sid      = "EnviarEmail"
        Effect   = "Allow"
        Action   = "ses:SendEmail"
        Resource = local.ses_identidades_arn
      },
      {
        Sid      = "LerUsuario"
        Effect   = "Allow"
        Action   = "cognito-idp:AdminGetUser"
        Resource = one(data.aws_cognito_user_pools.fiapx.arns)
      },
      {
        Sid      = "LerSegredoDoBanco"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = local.db_secret_arn
      },
    ]

    video-worker = [
      {
        # GetObject em zips/ autoriza o HeadObject da idempotência (ADR-0003 §7).
        Sid      = "LerVideosEZips"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = ["${local.bucket_videos_arn}/videos/*", "${local.bucket_videos_arn}/zips/*"]
      },
      {
        Sid      = "GravarZips"
        Effect   = "Allow"
        Action   = "s3:PutObject"
        Resource = "${local.bucket_videos_arn}/zips/*"
      },
      {
        Sid      = "ListarBucket"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = local.bucket_videos_arn
      },
      {
        Sid      = "ConsumirJobs"
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:ChangeMessageVisibility"]
        Resource = [local.fila_arn["video-jobs"], local.fila_arn["video-jobs-dlq"]]
      },
      {
        Sid      = "PublicarResultados"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = local.fila_arn["video-results"]
      },
    ]
  }
}

data "aws_cognito_user_pools" "fiapx" {
  name = "${local.prefix}-users"
}

resource "aws_iam_role" "pod" {
  for_each = local.pod_identity_policies

  name = "${local.prefix}-${each.key}-pod"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
    }]
  })
}

resource "aws_iam_role_policy" "pod" {
  for_each = local.pod_identity_policies

  name   = "${local.prefix}-${each.key}-acesso"
  role   = aws_iam_role.pod[each.key].id
  policy = jsonencode({ Version = "2012-10-17", Statement = each.value })

  lifecycle {
    precondition {
      condition     = length(data.aws_cognito_user_pools.fiapx.arns) == 1
      error_message = "Expected exactly one Cognito User Pool named ${local.prefix}-users; apply base first."
    }
  }
}

output "pod_identity_role_arn" {
  description = "ARN da role de Pod Identity de cada serviço (video-api, video-worker)."
  value       = { for servico, role in aws_iam_role.pod : servico => role.arn }
}
