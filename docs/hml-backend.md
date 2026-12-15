# HML e Terraform

Este repositório guarda somente a infraestrutura da Fase 5. O HML usa a região
`us-east-2` e um bucket próprio, `fiapx-tfstate-<account-id>`. O bucket mantém
versionamento, criptografia SSE-S3 e bloqueio de acesso público. Não use o bucket
nem as chaves de state da Fase 4.

| Diretório | Chave S3 | Ciclo de vida |
|---|---|---|
| `base/` | `fiapx-infra/base/terraform.tfstate` | Persistente |
| `runtime/` | `fiapx-infra/runtime/terraform.tfstate` | Aplicado e destruído separadamente |

As duas raízes rejeitam overrides de ambiente e região: apenas `hml` em
`us-east-2` é aceito.

Ambos usam `use_lockfile = true` (Terraform 1.11 ou mais recente), sem tabela
DynamoDB. A configuração `backend "s3" {}` é parcial para manter compatibilidade
com `base/` da PR #1; o script gera bucket, chave, região e lock em um arquivo
local ignorado pelo Git.

## Bootstrap e uso local

O bootstrap precisa da AWS CLI e de uma sessão AWS já configurada para a conta
FIAP X. Na primeira preparação, um operador com autorização administrativa pode
criar e configurar o bucket dedicado executando:

```bash
AWS_REGION=us-east-2 scripts/bootstrap-backend.sh base
```

O modo `create` é o padrão. Se o bucket ainda não existir, o script o cria; em
qualquer execução desse modo, inclusive para um bucket existente, ele habilita
versionamento, configura criptografia SSE-S3 e ativa os quatro bloqueios de
acesso público. Portanto, `create` altera configurações do bucket existente e
deve ser usado somente por quem está autorizado a fazer essa preparação. A
identidade precisa de `sts:GetCallerIdentity` e `s3:ListBucket` para consultar a
conta e verificar o bucket; quando ele não existe, precisa também de
`s3:CreateBucket`, além de `s3:PutBucketVersioning`,
`s3:PutEncryptionConfiguration` e `s3:PutBucketPublicAccessBlock` para criar e
configurar os controles. O comando grava `base/backend.hcl`; o fluxo abaixo
revalida o bucket em modo `existing` antes de inicializar Terraform.

No modo `existing`, usado pelos scripts de planejamento e desligamento, o
bootstrap não cria nem altera o bucket: confirma que ele existe e lê seus
controles antes de gerar a configuração. Requer `sts:GetCallerIdentity`,
`s3:ListBucket`, `s3:GetBucketVersioning`,
`s3:GetEncryptionConfiguration` e `s3:GetBucketPublicAccessBlock`. Nenhum modo
cria roles IAM ou aplica Terraform.
Antes de executar `plan` em `base/`, configure externamente `TF_VAR_ses_sender_email`
e, quando necessário, `TF_VAR_ses_test_emails`.

```bash
scripts/plan-root.sh base
scripts/plan-root.sh runtime
```

O script valida `TF_WORKSPACE`, a seleção persistida em `.terraform/environment`
da raiz escolhida (ou em `$TF_DATA_DIR/environment`) e recusa `TF_DATA_DIR`
relativo antes de chamar AWS ou Terraform. Depois fixa `TF_WORKSPACE=default`,
verifica o bucket existente sem alterá-lo, gera o backend da raiz selecionada,
executa `init -reconfigure` com essa chave fixa e então `plan`. Isso evita que
uma seleção antiga de workspace leve o plano a outro state. Não executa `apply`.
Execute `base` antes de `runtime`. O comando de desligamento é destrutivo: após
autorização para destruir o HML, a frase literal `DESTROY HML` permite que o
script execute `terraform destroy -auto-approve`, sem uma segunda confirmação
interativa. O alvo configurado é somente o diretório/state `runtime`, workspace
`default`; `base` fica fora da seleção do script e sua preservação efetiva deve
ser homologada:

```bash
scripts/destroy-runtime.sh 'DESTROY HML'
```

O script rejeita qualquer outro texto antes de chamar a AWS CLI ou Terraform.
Como o fluxo de plano, recusa `TF_WORKSPACE` diferente de `default` e uma
seleção diferente persistida na raiz `runtime` antes de consultar a AWS.
Caminhos relativos em `TF_DATA_DIR` são recusados para evitar ambiguidade com
`-chdir`. As duas chamadas Terraform recebem explicitamente
`TF_WORKSPACE=default`. O modo de desligamento
exige que o bucket de state já exista; não cria o bucket nem altera seus
controles. Não existe opção para selecionar `base` como alvo do fluxo.

Para usar `existing`, a identidade precisa consultar a conta
(`sts:GetCallerIdentity`), verificar o bucket (`s3:ListBucket` para `HeadBucket`)
e ler `s3:GetBucketVersioning`, `s3:GetEncryptionConfiguration` e
`s3:GetBucketPublicAccessBlock`. Falta de permissão ou controle
ausente/inadequado causa falha segura antes do Terraform. O bootstrap
administrativo de criação ainda precisa de `s3:CreateBucket`,
`s3:PutBucketVersioning`, `s3:PutEncryptionConfiguration` e
`s3:PutBucketPublicAccessBlock`.

## Permissões do Terraform no backend

Além das consultas do modo `existing`, a identidade AWS do operador local que
executa `plan` ou `down` precisa das permissões do backend S3. Restrinja
`s3:ListBucket` ao bucket e as ações de objeto às chaves abaixo. Isso cobre
ambos os `plan`; o `down` opera somente no state e no lock de `runtime`.

Substitua `<account-id>` pelos 12 dígitos da conta AWS FIAP X.

| Recurso S3 | Ações necessárias |
|---|---|
| `arn:aws:s3:::fiapx-tfstate-<account-id>` | `s3:ListBucket` |
| `arn:aws:s3:::fiapx-tfstate-<account-id>/fiapx-infra/base/terraform.tfstate` | `s3:GetObject`, `s3:PutObject` |
| `arn:aws:s3:::fiapx-tfstate-<account-id>/fiapx-infra/runtime/terraform.tfstate` | `s3:GetObject`, `s3:PutObject` |
| `arn:aws:s3:::fiapx-tfstate-<account-id>/fiapx-infra/base/terraform.tfstate.tflock` | `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` |
| `arn:aws:s3:::fiapx-tfstate-<account-id>/fiapx-infra/runtime/terraform.tfstate.tflock` | `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` |

`DeleteObject` é necessário nos objetos `.tflock` para liberar o lock, não nos
objetos de state. A identidade futura do CI precisa dos mesmos direitos de
state/lock, limitados às raízes usadas pelos workflows que forem aprovados. As
permissões efetivas dependem da policy aplicada na AWS e não foram homologadas
neste incremento. Consulte também a
[documentação do backend S3 do Terraform](https://developer.hashicorp.com/terraform/language/backend/s3#permissions-required).

Essa checagem confirma apenas a existência legível do bucket, versionamento
habilitado, criptografia SSE-S3 (`AES256`) e os quatro bloqueios públicos. Ela
não valida políticas IAM, ownership, retenção, acesso de terceiros, nem prova
isolamento efetivo em AWS. A separação das chaves e do nome do bucket evita
referências à configuração da Fase 4 neste código; uma policy IAM restrita ao
bucket e às chaves da Fase 5 ainda precisa ser configurada e verificada fora
deste incremento. Buckets SSE-KMS não são aceitos pelo modo `existing` nesta
versão.

## CI e decisões de acesso pendentes

`.github/workflows/ci.yml` valida formatação e configuração Terraform sem acesso à
AWS e executa os testes simulados de segurança do backend, plano e desligamento.
`.github/workflows/trivy.yml` reprova achados `CRITICAL`; severidades inferiores
não reprovam por severidade. O SARIF usa o mesmo filtro do gate e, quando gerado,
é preservado como artefato por sete dias, inclusive após falha do scan. O passo
do artefato não exclui forks; sua execução real em PR de fork ainda não foi
validada remotamente. A publicação no Code Scanning é uma etapa separada: é
ignorada em PRs de fork pela condição do workflow e, nos demais eventos elegíveis,
suas falhas ficam visíveis como falhas de publicação, distintas do resultado de
severidade. O limiar `CRITICAL` foi aprovado para este incremento; atualizar o
Epic #7 e exigir o check na proteção da `main` são pendências externas. O plan
remoto e os workflows `up`/`down` ainda dependem da decisão sobre credenciais
da AWS e do acesso do CI à API do EKS; nenhum método de autenticação é escolhido
neste incremento.

Pendências para liberar a execução na AWS:

- **OIDC ou chaves:** o Epic #7 registra que o SCP pode negar a criação do
  provedor OIDC. A decisão sobre a alternativa ainda está aberta. O bootstrap
  local usa a sessão AWS configurada pelo operador, sem credenciais no código.
  Quando a identidade de CI for decidida, conceda os direitos de state/lock da
  seção acima, limitados às raízes usadas pelos workflows aprovados. Nenhuma
  role ou policy IAM é criada aqui.
- **Acesso do CI ao EKS:** o endpoint privado não é aberto pelo CI neste
  incremento. A proposta de liberar o IP `/32` do runner precisa de decisão.
- **Proteção de merge:** o gate Trivy falha no limiar aprovado, mas só bloqueia
  merge se `config-scan` for configurado como check obrigatório na proteção da
  `main`; isso não foi alterado nem validado remotamente.

As variáveis SES da PR #1 continuam externas: `TF_VAR_ses_sender_email` e
`TF_VAR_ses_test_emails` devem vir de configuração do GitHub, nunca de valores
versionados no repositório. A etapa manual de configuração da AWS e a forma de
autenticação do CI serão documentadas depois que a decisão de acesso for tomada.

### Sobreposição prevista na integração com a PR #1

`base/variables.tf` é adicionado tanto por este incremento como pela PR #1,
partindo da mesma base. Ao integrar, resolver a sobreposição mantendo as
validações `hml`/`us-east-2` daqui e as variáveis `ses_sender_email` e
`ses_test_emails` da PR. As variáveis SES permanecem externas via `TF_VAR_*`;
este incremento não altera o contrato SES.
