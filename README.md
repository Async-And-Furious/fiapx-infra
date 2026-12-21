# fiapx-infra

Infraestrutura de homologação da Fase 5, limitada à região `us-east-2`. O
Terraform fica separado em `base` (persistente) e `runtime` (temporário).

## Planejamento local

Configure uma sessão AWS para a conta FIAP X e forneça `TF_VAR_ses_sender_email`
e `TF_VAR_newrelic_account_id` fora do repositório antes de planejar `base`. Consulte
[`docs/hml-backend.md`](docs/hml-backend.md) para o bootstrap e as permissões do
backend.

Planeje na ordem abaixo; o segundo state pode depender dos outputs do primeiro:

```bash
scripts/plan-root.sh base
scripts/plan-root.sh runtime
```

Esses comandos apenas inicializam e planejam; não aplicam mudanças.

## Cognito no base (#12)

O User Pool fica no state persistente `base`, fora do alvo do `down` do
`runtime`. O e-mail é obrigatório no cadastro e serve para o login.
Administradores podem criar usuários para os testes. O autocadastro usa
`SignUp` com confirmação por e-mail. A senha exige ao menos 8 caracteres,
com maiúscula, minúscula, número e símbolo.
[ADR-0005](https://github.com/Async-And-Furious/fiapx-video-api/blob/main/docs/adr/0005-autenticacao-cognito-e-borda.md)

O app client público usa `USER_PASSWORD_AUTH` sem segredo. A CLI e as
integrações usam as saídas `cognito_user_pool_id` e `cognito_user_pool_client_id`.

Em um checkout isolado, inicialize o Terraform sem backend e rode o teste
com o provider simulado.

```bash
terraform -chdir=base init -backend=false -input=false -lockfile=readonly
terraform -chdir=base test -filter=tests/cognito.tftest.hcl
```

## base: integração AWS da New Relic (fiapx-video-api#28)

`base/newrelic.tf` cria a role `fiapx-hml-newrelic-integracao`, que a New Relic assume
para ler no CloudWatch as métricas das 4 filas (mensagens visíveis, idade da mais antiga,
DLQs). Fica no `base` porque as filas também ficam: o `down` não apaga a integração.

- **Trust:** conta AWS da New Relic (`newrelic_aws_account_id`, padrão `754728514883`), com
  External ID = id da conta New Relic (`TF_VAR_newrelic_account_id`).
- **Permissões:** a lista mínima da New Relic para API polling (CloudWatch, Config,
  Resource Groups Tagging, `sqs:ListQueues`), mais `GetQueueAttributes`/`ListQueueTags`
  só nas filas da FIAP X. Não usa o `ReadOnlyAccess`.

**Vínculo (uma vez, manual, depois do apply do `base`):** na New Relic, *Infrastructure* →
*AWS* → *Add an AWS account* → *API Polling*. Confira se a conta AWS mostrada na tela
é a do `newrelic_aws_account_id`, informe a saída `newrelic_role_arn`, dê o nome
`fiapx-hml` e deixe só a integração **SQS**, na região `us-east-2`. Os dados chegam
como `QueueSample` (`provider = 'SqsQueue'`) em até ~10 min. Confira os nomes dos
atributos com `SELECT * FROM QueueSample SINCE 30 minutes ago LIMIT 1`.

## Destruição do runtime em HML

Use o comando abaixo somente após autorização para destruir o HML. Ele destrói
os recursos gerenciados pelo state `runtime` no workspace `default`. A frase
`DESTROY HML` é a confirmação exigida pelo script; depois de fornecê-la, não há
outra confirmação interativa. O alvo configurado exclui `base`, mas a
preservação efetiva desse state ainda precisa ser homologada:

```bash
scripts/destroy-runtime.sh 'DESTROY HML'
```

## Acesso do CI

O CI valida Terraform sem usar o backend e roda testes simulados. O Trivy reprova
achados `CRITICAL`; severidades inferiores não reprovam por severidade. Quando
gerado, o SARIF é preservado como artefato por sete dias. Os workflows AWS
remotos de `plan`, `up` e `down` ainda não foram implementados. A forma de
autenticação AWS do GitHub Actions e o acesso do CI à API do EKS aguardam decisão
do grupo. O SCP da conta pode bloquear a criação do provedor OIDC; a alternativa
também não foi escolhida. O bootstrap OIDC específico permanece pendente até
essa decisão. O `scripts/plan-root.sh` documentado acima planeja localmente e
não configura acesso remoto do CI.
Segredos não entram neste repositório.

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
