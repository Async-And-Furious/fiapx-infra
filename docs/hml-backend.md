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
DynamoDB. O script completa a configuração `backend "s3" {}` com bucket,
chave, região, lock e conta permitida em um arquivo local ignorado pelo Git.

## Sessão AWS de HML

Confirme com o responsável pelo HML o ID de 12 dígitos da conta FIAP X e
exporte-o em `FIAPX_HML_ACCOUNT_ID`. Use o ID confirmado como referência
independente da sessão. Para uma sessão local por perfil, exporte também
`AWS_PROFILE` e verifique se o shell está livre de credenciais de outra sessão.
Quando o runner já exportar credenciais, mantenha essas credenciais como única
fonte. A consulta OIDC, o bootstrap, o plano e o desligamento devem herdar a
mesma configuração, sem alternar perfis entre comandos ou usar `--profile`
só na consulta. [Precedência das credenciais na AWS CLI][credenciais]

O bootstrap compara a conta retornada por [`aws sts get-caller-identity`][sts]
com `FIAPX_HML_ACCOUNT_ID` antes de acessar o S3. O plano e o desligamento
passam pelo mesmo bootstrap antes de iniciar o Terraform. Se a variável
estiver ausente ou inválida, se o STS falhar ou se a conta divergir, o fluxo
para sem gravar o backend. O backend gerado também usa `allowed_account_ids`
para que o próprio Terraform valide a conta das credenciais que resolver.
[Configuração do backend S3][backend-s3]

O provider AWS de `base` também usa `allowed_account_ids`, com o mesmo ID
esperado. `scripts/plan-root.sh base` repassa `FIAPX_HML_ACCOUNT_ID` como
`hml_account_id`. Para operações autorizadas diretamente no Terraform de
`base`, informe `-var="hml_account_id=${FIAPX_HML_ACCOUNT_ID:?}"`.

## Bootstrap e uso local

O bootstrap precisa da AWS CLI e da [sessão de HML](#sessão-aws-de-hml). Na
primeira preparação, um administrador autorizado pode criar e configurar o
bucket dedicado:

```bash
AWS_REGION=us-east-2 scripts/bootstrap-backend.sh base
```

O modo `create` é o padrão. Se o bucket ainda não existir, o script o cria; em
qualquer execução desse modo, inclusive para um bucket existente, ele habilita
versionamento, configura criptografia SSE-S3 e ativa os quatro bloqueios de
acesso público. Portanto, `create` altera configurações do bucket existente e
deve ser usado somente por quem está autorizado a fazer essa preparação. A
identidade usa `s3:ListBucket` para verificar o bucket. Quando ele não existe,
precisa também de
`s3:CreateBucket`, além de `s3:PutBucketVersioning`,
`s3:PutEncryptionConfiguration` e `s3:PutBucketPublicAccessBlock` para criar e
configurar os controles. O comando grava `base/backend.hcl`; o fluxo abaixo
revalida o bucket em modo `existing` antes de inicializar Terraform.

No modo `existing`, usado pelos scripts de planejamento e desligamento, o
bootstrap não cria nem altera o bucket: confirma que ele existe e lê seus
controles antes de gerar a configuração. Requer `s3:ListBucket`, `s3:GetBucketVersioning`,
`s3:GetEncryptionConfiguration` e `s3:GetBucketPublicAccessBlock`. Nenhum modo
cria roles IAM ou aplica Terraform.
Antes de executar `plan` em `base/`, configure externamente
`TF_VAR_ses_sender_email` e `TF_VAR_newrelic_account_id`. Se precisar de
endereços de teste do SES, configure também `TF_VAR_ses_test_emails`.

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

Falta de permissão no modo `existing` ou controle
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

## CI e acesso à AWS

`.github/workflows/ci.yml` valida formatação e configuração Terraform sem acesso à
AWS e executa os testes simulados de segurança do backend, plano e desligamento.
`.github/workflows/trivy.yml` reprova achados `CRITICAL`; severidades inferiores
não reprovam por severidade. O SARIF usa o mesmo filtro do gate e, quando gerado,
é preservado como artefato por sete dias, inclusive após falha do scan. O passo
do artefato não exclui forks; sua execução real em PR de fork ainda não foi
validada remotamente. A publicação no Code Scanning é uma etapa separada: é
ignorada em PRs de fork pela condição do workflow e, nos demais eventos elegíveis,
suas falhas ficam visíveis como falhas de publicação, distintas do resultado de
severidade. Para bloquear o merge no `fiapx-infra`, um administrador do
repositório deve exigir o check exibido como `Terraform configuration scan`
na proteção da `main` e confirmar esse nome no PR. A proteção por PR e
checagens do CI nos três repositórios ainda precisa de evidência.
[Regras de checagens obrigatórias do GitHub][checks]

O `plan` remoto e os workflows `up`/`down` dependem da autenticação em HML.
O `up` aplica `base` antes de `runtime`. O `down` é restrito a `runtime`.

As variáveis SES `TF_VAR_ses_sender_email` e `TF_VAR_ses_test_emails` devem vir
da configuração do GitHub, fora do código versionado.

### Acesso temporário ao EKS

Para um job aprovado que precise acessar o EKS, mantenha o endpoint privado
ativo e serialize as aberturas por cluster, inclusive entre repositórios.
Antes de abrir, registre a configuração privada de referência e o responsável
pela recuperação. Durante o job, autorize somente o IPv4 público do runner
como `/32`. Aguarde o sucesso da atualização pelo ID retornado pelo EKS e
confira a configuração efetiva antes de acessar o cluster. Use permissões AWS
limitadas à atualização desse cluster de HML e valide separadamente as
permissões necessárias no Kubernetes. [Configuração de endpoints do EKS][eks]

Ao terminar, restaure a configuração registrada, inclusive após falha ou
cancelamento. Defina um prazo de abertura e um responsável autorizado fora
do job, com acesso para recuperar o endpoint se o runner desaparecer ou a
limpeza não rodar. Aguarde o sucesso da restauração e verifique com
`DescribeCluster` que o endpoint voltou ao estado privado e que o `/32` não
está mais autorizado. Registre essa evidência antes de liberar outra abertura.
Comprove a restauração na homologação após sucesso, falha e um cancelamento
que impeça a limpeza do próprio job.

### Verificar OIDC em HML

Use a AWS CLI v2 com a [sessão AWS de HML](#sessão-aws-de-hml) já autenticada
e autorizada a ler o provedor. A consulta ao IAM só roda depois de o STS
confirmar a conta esperada.

```bash
(
  if [[ ! ${FIAPX_HML_ACCOUNT_ID:-} =~ ^[0-9]{12}$ ]]; then
    echo 'Informe o ID de 12 dígitos da conta AWS de homologação.' >&2
    exit 1
  fi

  account_id=$(aws sts get-caller-identity --query Account --output text) || exit $?
  if [[ "$account_id" != "$FIAPX_HML_ACCOUNT_ID" ]]; then
    echo 'O STS não retornou a conta AWS esperada de HML.' >&2
    exit 1
  fi

  aws iam get-open-id-connect-provider --no-cli-pager --no-cli-auto-prompt \
    --open-id-connect-provider-arn "arn:aws:iam::$account_id:oidc-provider/token.actions.githubusercontent.com" \
    --query 'contains(ClientIDList, `"sts.amazonaws.com"`)' --output json
)
```

- `true` confirma que o provedor existe com a audiência esperada. A role e a
  autenticação pelo GitHub Actions ainda precisam ser verificadas.
- `false` confirma que o provedor existe sem `sts.amazonaws.com` como audiência.
- `NoSuchEntity` indica que o provedor está ausente. `AccessDenied` impede a
  consulta. O bloqueio à criação, citado no [épico #7][epico], exige evidência
  da política da conta para `iam:CreateOpenIDConnectProvider`.

### Configuração manual de OIDC em HML

Procedimento reservado a administradores autorizados da conta HML e dos
repositórios. A consulta acima é o ponto de partida. Confirme a conta com
STS novamente na sessão administrativa antes de qualquer alteração.

1. Se o provedor estiver ausente e a criação estiver autorizada, use
   [`aws iam create-open-id-connect-provider`][criar-provedor] com
   `--url https://token.actions.githubusercontent.com` e
   `--client-id-list sts.amazonaws.com`. Se existir sem essa audiência, a
   mudança autorizada é [`aws iam add-client-id-to-open-id-connect-provider`][adicionar-audiencia].
   Em caso de `AccessDenied` na consulta, confirme o estado do provedor com
   o administrador antes de decidir. Repita a consulta para comprovar a audiência.
2. Revise a política de confiança conforme o [guia de OIDC do GitHub][oidc].
   Use `sts:AssumeRoleWithWebIdentity` com o provedor dessa conta e
   `StringEquals` para `token.actions.githubusercontent.com:aud` igual a
   `sts.amazonaws.com` e para o `sub` exato de cada repositório autorizado.
   Os três repositórios, `fiapx-infra`, `fiapx-video-api` e
   `fiapx-video-worker`, foram criados depois de 15/07/2026 e usam por padrão
   o [formato imutável do GitHub][sub-imutavel], com o ID numérico da
   organização e o ID numérico de cada repositório.

   | Contexto do job autorizado | Formato padrão do `sub` |
   |---|---|
   | Branch `main`, sem ambiente e fora de PR | `repo:Async-And-Furious@<org-id>/<repo>@<repo-id>:ref:refs/heads/main` |
   | Com ambiente `hml` | `repo:Async-And-Furious@<org-id>/<repo>@<repo-id>:environment:hml` |

   Substitua os marcadores pelos nomes e IDs confirmados no GitHub. Antes
   de aplicar a política, confirme o valor de `sub` efetivamente emitido
   para cada job autorizado e use o valor exato em `StringEquals`, sem
   curingas. Registre apenas as informações necessárias à conferência,
   sem imprimir ou guardar o token. Se o valor divergir do esperado,
   confira a configuração OIDC do repositório antes de prosseguir.
   Com `hml`, o `sub` identifica o ambiente e omite a branch. Nas
   [regras de deploy do ambiente][ambientes], permita apenas a branch
   `main` exata, sem tags. Limite o job autenticado a eventos aprovados
   de `refs/heads/main`, mantenha eventos e código de PR fora desse job
   e inclua na política somente os contextos de que a role precisa.
3. Use [`aws iam create-role`][criar-role] com `--assume-role-policy-document`
   apontando para a política revisada, ou
   [`aws iam update-assume-role-policy`][atualizar-role] com `--policy-document`
   para uma role existente. Limite a política de permissões aos recursos e
   ações exigidos pelo fluxo, incluindo as chaves de state e lock aplicáveis.
   Somente os jobs OIDC autorizados devem receber `id-token: write` e usar
   `aws-actions/configure-aws-credentials` com `role-to-assume` para obter
   credenciais temporárias.

Se houver bloqueio confirmado à criação do provedor, a alternativa condicionada
é um usuário IAM dedicado exclusivamente ao HML. Limite as ações aos
recursos do job e ao bucket e chaves de state e lock que ele usa. Reserve
a criação do bucket e seus controles ao fluxo que precise dessa permissão.
Guarde a chave somente nos segredos do ambiente `hml` do repositório autorizado,
com a mesma restrição à `main`. Defina quem gira e revoga a chave e retire-a ao
adotar OIDC. [Boas práticas de IAM][iam]

Para aceitar o acesso, comprove que um job autorizado da `main` autentica
na conta esperada e que outra branch e um PR de fork ficam sem role e sem
acesso à chave. No caminho OIDC, confirme a ausência de chaves guardadas.
O desenho e a execução de um `plan` em PR que precise de state real seguem
pendentes de decisão para preservar essas restrições.

[epico]: https://github.com/Async-And-Furious/fiapx-video-api/issues/7
[oidc]: https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws
[sub-imutavel]: https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims
[credenciais]: https://docs.aws.amazon.com/cli/latest/userguide/cli-chap-configure.html#configure-precedence
[sts]: https://docs.aws.amazon.com/cli/latest/reference/sts/get-caller-identity.html
[backend-s3]: https://developer.hashicorp.com/terraform/language/backend/s3
[checks]: https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/troubleshooting-rules#troubleshooting-required-status-checks
[eks]: https://docs.aws.amazon.com/eks/latest/userguide/config-cluster-endpoint.html
[criar-provedor]: https://docs.aws.amazon.com/cli/latest/reference/iam/create-open-id-connect-provider.html
[adicionar-audiencia]: https://docs.aws.amazon.com/cli/latest/reference/iam/add-client-id-to-open-id-connect-provider.html
[ambientes]: https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments
[criar-role]: https://docs.aws.amazon.com/cli/latest/reference/iam/create-role.html
[atualizar-role]: https://docs.aws.amazon.com/cli/latest/reference/iam/update-assume-role-policy.html
[iam]: https://docs.aws.amazon.com/IAM/latest/UserGuide/best-practices.html
