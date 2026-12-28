# fiapx-infra

Infraestrutura de homologação da Fase 5, limitada à região `us-east-2`. O
Terraform fica separado em `base` (persistente) e `runtime` (temporário).

## Planejamento local

Configure a [sessão AWS de HML](docs/hml-backend.md#sessão-aws-de-hml) e exporte
`FIAPX_HML_ACCOUNT_ID` com o ID esperado da conta. Deixe `TF_DATA_DIR` vazio
para cada raiz usar seu próprio diretório de dados. Forneça
`TF_VAR_ses_sender_email` e `TF_VAR_newrelic_account_id` fora do repositório
antes de planejar `base`.

Planeje na ordem abaixo; o segundo state pode depender dos outputs do primeiro:

```bash
scripts/plan-root.sh base
scripts/plan-root.sh runtime
```

Esses comandos apenas inicializam e planejam; não aplicam mudanças.

## base: registro de imagens ECR

O `base/ecr.tf` configura os repositórios privados `fiapx-hml-video-api` e
`fiapx-hml-video-worker` em `us-east-2`, com tags de imagem imutáveis e
varredura a cada push. A política retém as 10 imagens mais recentes por
repositório. Esse limite é a proposta para HML em revisão na
[#9](https://github.com/Async-And-Furious/fiapx-video-api/issues/9).
Os dois repositórios pertencem ao state `base` e ficam fora do `down` de
`runtime`.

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

Use a mesma sessão AWS com `FIAPX_HML_ACCOUNT_ID` exportado. Execute o comando
abaixo somente após autorização para destruir o HML. Ele destrói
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
gerado, o SARIF é preservado como artefato por sete dias. A
[proposta de operação HML](docs/hml-backend.md#proposta-de-workflow-hml) cobre
`bootstrap`, `plan`, `up` e `down`, com um ambiente protegido por operação.
O candidato está inativo. `up` e `down` ficam bloqueados até aprovar e testar a
recuperação do estado e a retomada. `down` também exige aprovação independente
no ambiente `hml-down`. A ativação depende dos controles em GitHub e AWS e de
autorização para homologação.
Faça a [verificação de OIDC em HML](docs/hml-backend.md#verificar-oidc-em-hml).
O guia descreve a [configuração manual pela CLI](docs/hml-backend.md#configuração-manual-de-oidc-em-hml),
reservada a administradores autorizados, e os controles da restauração do
acesso ao EKS.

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

## base: armazenamento de vídeos e ZIPs

`base/s3.tf` configura o bucket privado `fiapx-hml-videos-<conta>` em
`us-east-2`. O sufixo vem da conta usada pelo provider AWS. O bucket bloqueia
acesso público, desabilita ACLs e usa criptografia padrão SSE-S3 (AES256).
O bucket pertence ao state persistente `base`. O `down` atua apenas no
state `runtime`, sem atingir o bucket ou os objetos.

Os ZIPs em `zips/` não expiram. A proposta de expirar apenas os originais em
`videos/` após 1 dia aguarda decisão do grupo no
[épico #7](https://github.com/Async-And-Furious/fiapx-video-api/issues/7).
Enquanto isso, o bucket fica sem regra de expiração. A validação do acesso
anônimo e da permanência dos objetos após `down` segue no
[card #10](https://github.com/Async-And-Furious/fiapx-video-api/issues/10).

## runtime: roles de Pod Identity (fiapx-video-api#54)

`runtime/pod_identity.tf` cria as roles `fiapx-hml-video-api-pod` e
`fiapx-hml-video-worker-pod`, com trust em `pods.eks.amazonaws.com` e as
permissões listadas na
[#12](https://github.com/Async-And-Furious/fiapx-video-api/issues/12), cada
uma restrita aos ARNs da Fase 5. Os ARNs saem dos nomes fixos do `base`
(bucket, filas e User Pool `fiapx-hml-users`), então o plano do `runtime`
exige o Cognito do `base` já aplicado. O segredo do RDS se chama
`fiapx-hml-db`. A associação com as ServiceAccounts `video-api` e
`video-worker` entra junto do cluster EKS
([#9](https://github.com/Async-And-Furious/fiapx-video-api/issues/9)).
