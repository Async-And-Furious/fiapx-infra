# fiapx-infra

## base: filas SQS e SES (#11)

Filas de `base/sqs.tf`, conforme a [ADR-0003](https://github.com/Async-And-Furious/fiapx-video-api/blob/main/docs/adr/0003-mensageria-e-processamento-assincrono.md) (§2 e §4):

| Fila | Visibility timeout | DLQ | `maxReceiveCount` | Retenção | Criptografia |
|---|---|---|---|---|---|
| `fiapx-hml-video-jobs` | 300 s | `fiapx-hml-video-jobs-dlq` | 5 | 14 dias | SSE-SQS |
| `fiapx-hml-video-results` | 60 s | `fiapx-hml-video-results-dlq` | 5 | 14 dias | SSE-SQS |

Standard, não FIFO. A DLQ usa o visibility padrão (o worker envia o próprio timeout). Não há `aws_sqs_queue_policy`: o acesso vem das roles do Pod Identity (#12).

**Variáveis sensíveis:** `TF_VAR_ses_sender_email` e `TF_VAR_ses_test_emails` vêm de secrets/variables do GitHub. Este repo é público, então nenhum e-mail real entra no código.

**SES:** a identidade só vale depois do clique no e-mail de verificação. Em sandbox, só entrega para endereços verificados.

### Teste da DLQ (manual, AWS CLI)

```bash
JOBS=$(aws sqs get-queue-url --queue-name fiapx-hml-video-jobs --query QueueUrl --output text)
JOBS_DLQ=$(aws sqs get-queue-url --queue-name fiapx-hml-video-jobs-dlq --query QueueUrl --output text)

aws sqs send-message --queue-url "$JOBS" --message-body '{"teste":"dlq"}'

# 6 recepções sem apagar: visibility 0 devolve a mensagem na hora.
# O long polling (--wait-time-seconds) evita recepção vazia, que não conta.
for i in $(seq 6); do
  aws sqs receive-message --queue-url "$JOBS" --visibility-timeout 0 --wait-time-seconds 5 \
    --attribute-names ApproximateReceiveCount --query 'Messages[0].Attributes'
done

# Espere alguns segundos e confira
aws sqs get-queue-attributes --queue-url "$JOBS_DLQ" --attribute-names ApproximateNumberOfMessages
```

As 5 primeiras recepções mostram `ApproximateReceiveCount` de 1 a 5; a 6ª volta vazia, porque a mensagem foi movida para a DLQ. O contador da DLQ deve dar `1`.

### Teste do SES

```bash
aws sesv2 send-email \
  --from-email-address "$SES_REMETENTE" \
  --destination 'ToAddresses=<endereco-verificado>' \
  --content 'Simple={Subject={Data=Teste FIAP X},Body={Text={Data=Teste SES}}}'
```

`$SES_REMETENTE` é a saída `ses_remetente` do `base`. O e-mail tem que chegar a um endereço verificado.
