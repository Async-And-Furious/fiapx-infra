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

Os providers AWS de `base` e `runtime` também usam `allowed_account_ids`.
Os fluxos repassam `FIAPX_HML_ACCOUNT_ID` como `hml_account_id`. Para operações
autorizadas diretamente no Terraform, informe `-var="hml_account_id=${FIAPX_HML_ACCOUNT_ID:?}"`.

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

Na primeira habilitação do versionamento, registre a hora da confirmação do
S3 e aguarde **pelo menos 15 minutos** antes de liberar o primeiro `PUT` ou
`DELETE` de objetos no bucket, inclusive locks `.tflock` e arquivos de state.
Um retorno `Enabled` confirma a configuração e ainda pode ocorrer durante
a propagação. Se não houver evidência da hora da habilitação, mantenha as
escritas suspensas e conte 15 minutos a partir da primeira confirmação de
`Enabled` após a mudança. Após a espera, execute a checagem de leitura
`scripts/bootstrap-backend.sh base base/backend.hcl existing` com a conta
aprovada. Ela deve confirmar proprietário, região, versionamento, SSE-S3 e
bloqueio de acesso público antes da primeira escrita. Mantenha os escritores
bloqueados se a checagem falhar. Confirme o padrão de criptografia autorizado antes
de usar o modo `create` sobre um bucket existente. [AWS S3][versionamento]

O bootstrap confere o proprietário esperado e a região `us-east-2`. Os dois
modos conferem os controles antes de gravar a configuração. O modo `existing`,
usado em `plan`, `up` e `down`, apenas consulta o bucket. Para as consultas,
a identidade precisa de `s3:ListBucket`, `s3:GetBucketLocation`,
`s3:GetBucketVersioning`, `s3:GetEncryptionConfiguration` e
`s3:GetBucketPublicAccessBlock`.
Antes de executar `plan` em `base/`, configure externamente
`TF_VAR_ses_sender_email` e `TF_VAR_newrelic_account_id`. Se precisar de
endereços de teste do SES, configure também `TF_VAR_ses_test_emails`.

```bash
scripts/plan-root.sh base
scripts/plan-root.sh runtime
```

O script valida `TF_WORKSPACE` e a seleção persistida em `.terraform/environment`.
Recusa `TF_DATA_DIR` não vazio, overrides por `TF_CLI_ARGS*` e caminhos
simbólicos de backend antes de chamar AWS ou Terraform. Depois fixa `TF_WORKSPACE=default`,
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
O `TF_DATA_DIR` deve ficar vazio para impedir compartilhamento de metadados
entre as raízes. As duas chamadas Terraform recebem explicitamente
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
objetos de state. O plano local acima usa o lock. Os direitos do candidato
remoto estão definidos abaixo por operação. Consulte também a
[documentação do backend S3 do Terraform](https://developer.hashicorp.com/terraform/language/backend/s3#permissions-required).

Essa checagem confirma o proprietário e a região, versionamento habilitado,
criptografia SSE-S3 (`AES256`) e os quatro bloqueios públicos. Retenção, acesso
de terceiros e isolamento efetivo dependem da policy e da homologação.
A separação das chaves e do nome do bucket evita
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

### Proposta de workflow HML

A [proposta](../.github/hml/hml.candidate.yml) está fora de
`.github/workflows`. Preserve essa localização até a aprovação de publicação,
a confirmação de OIDC/SCP e a validação dos controles AWS e GitHub. Configure
previamente os quatro ambientes, restritos à branch `main` exata e sem tags.
Exija PR e checagens do CI nas três branches `main` e audite a ausência de chaves
AWS estáticas. O indicador `ref_protected` do job cobre apenas a existência de
proteção. [Regras de ambientes do GitHub][ambientes]

| Operação | Ambiente | Sufixo do subject | Permissões mínimas da role |
|---|---|---|---|
| `BOOTSTRAP` | `hml-bootstrap` | `:environment:hml-bootstrap` | Consultas de controles e `s3:CreateBucket`, `s3:PutBucketVersioning`, `s3:PutEncryptionConfiguration` e `s3:PutBucketPublicAccessBlock`, somente no bucket dedicado. Sem ações de objetos ou de infraestrutura. |
| `PLAN` | `hml-plan` | `:environment:hml-plan` | Consultas de controles, `s3:GetObject` nas duas chaves de state e APIs de leitura necessárias aos recursos do código revisado. Sem escrita de state, objeto de lock ou recurso. |
| `UP` | `hml-up` | `:environment:hml-up` | Consultas de controles, leitura e escrita nas duas chaves de state, locks das duas raízes e somente as ações necessárias à criação e atualização dos recursos de HML de ambas as raízes. |
| `DOWN` | `hml-down` | `:environment:hml-down` | Consultas de controles, leitura e escrita na chave de state de `runtime`, lock de `runtime` e somente as ações necessárias à remoção dos recursos de `runtime`. Sem acesso a state, lock ou recursos de `base`, incluindo ECR e S3 de dados. |

- Use o [procedimento de OIDC](#configuração-manual-de-oidc-em-hml) para
  fixar `aud=sts.amazonaws.com` e o subject completo, exato e exclusivo de
  cada ambiente. Valide as quatro sessões e confirme que o subject de
  `hml-plan` não assume as roles das demais operações. Configure
  `FIAPX_HML_ACCOUNT_ID` fora da sessão e cada `FIAPX_HML_<OPERAÇÃO>_ROLE_ARN`
  apenas no ambiente correspondente, sem valor alternativo no repositório
  ou na organização. Habilite `FIAPX_HML_OIDC_ENABLED=true` no ambiente somente
  após a validação e a autorização. Para `PLAN` e `UP`, configure
  `SES_SENDER_EMAIL`, `SES_TEST_EMAILS` (JSON opcional) e `NEWRELIC_ACCOUNT_ID`
  como segredos dos ambientes que os usam.
- As consultas de controles são as do modo `existing`. Em roles de escrita
  Terraform, use `GetObject` e `PutObject` somente nas chaves de state autorizadas
  e `GetObject`, `PutObject` e `DeleteObject` somente nos locks correspondentes.
  Restrinja as ações de serviço ao inventário da versão e à conta e região de
  HML, inclusive quando uma ação de listagem exigir recurso amplo. Confirme
  na AWS que policies de role, bucket e SCP em conjunto preservam essas fronteiras,
  inclusive a ausência de acesso ao bucket da Fase 4. Simulação local valida
  o fluxo, enquanto permissões efetivas precisam de prova administrativa.
- `PLAN` usa `default`, `init -reconfigure` e `plan -lock=false` em
  `base` e depois `runtime`. O resumo contém apenas contagens das ações
  planejadas por raiz. Uma substituição conta uma vez. Planos salvos e
  JSON podem conter segredos e ficam privados no runner. Coordene a janela
  de leitura sem escritores externos concorrentes, pois a concorrência
  do workflow só cobre suas próprias execuções. Se um plano futuro
  precisar de lock, trate isso em revisão separada. A permissão de escrita
  nesse desenho se limitaria aos dois objetos `.tflock`, após a propagação
  do versionamento, e manteria state e recursos somente leitura.
  [Lock de Terraform][plan-lock] · [Permissões S3][backend-s3]
- `UP` e `DOWN` falham no despacho, em job sem credenciais, e ficam fora
  da condição do job que pede OIDC. A remoção desse bloqueio exige revisão
  de código após a prova de recuperação e retomada abaixo. Para `DOWN`,
  configure antes o ambiente `hml-down` com revisor obrigatório,
  **Prevent self-review** e bypass administrativo desabilitado. Comprove
  que o solicitante não aprova a própria execução e que a aprovação de outra
  pessoa ocorre antes de emitir o token. Se a configuração não estiver
  disponível no plano ou repositório, mantenha `DOWN` bloqueado. A frase
  `DESTROY HML` é confirmação adicional e o alvo é `runtime/default`.
  [Revisão independente no GitHub][ambientes]

### Plano sintético em PR

O check `Format and validate Terraform` roda `terraform test` em modo `plan`
para `base` e `runtime`. Cada raiz usa um provider AWS simulado, variáveis
fictícias e state de teste vazio em memória. `base` planeja a criação dos
recursos com os dados de teste. `runtime` pode retornar sem mudanças enquanto
estiver sem recursos. Falhas de configuração ou de isolamento reprovam o check.

O CI inicializa os providers com os lockfiles e `-backend=false`. O runner
`ubuntu-24.04` usa `sudo -n` para criar um namespace de rede vazio com
`unshare --net`. Antes de executar o Terraform, `setpriv` volta ao UID e GID
do runner, remove grupos suplementares e capacidades e impede que o processo
ganhe privilégios. O plano roda com ambiente limpo, sem credenciais AWS e sem
rede IP. Se o isolamento ou a redução de privilégios falhar, o passo termina
antes de executar o plano. Para reproduzir, inicialize as duas raízes com os
comandos do CI e rode o passo `Plan base and runtime with synthetic data
(PR only)` como usuário comum em Linux com `sudo -n`, `unshare` e `setpriv`.

O resultado sintético aparece no log do PR. O `PLAN` real compara código com o
state de HML e permanece no candidato manual e inativo, restrito à `main`
protegida quando for autorizado. A abertura do endpoint do EKS depende do
cluster e de autorização própria.

### Recuperação após falha ao gravar estado

Antes de liberar `UP` ou `DOWN`, aprove e comprove, inclusive em cancelamento
ou perda do runner, como um operador autorizado recupera uma cópia do estado
fora do runner efêmero. Defina armazenamento privado criptografado, acesso
temporário e auditado restrito à equipe de recuperação, retenção e descarte
aprovados. A identidade da operação regular não deve poder restaurar state
arbitrário. A recuperação não usa logs do GitHub, `GITHUB_STEP_SUMMARY` nem
artefatos comuns.

Se o Terraform falhar ao persistir, o candidato indica operação, raiz, etapa
e presença do arquivo local `errored.tfstate`. Se o Terraform não conseguir
criar esse arquivo, pode emitir o state bruto na própria saída. O candidato
retém a saída de escrita apenas em arquivo privado e efêmero do runner e
publica somente um diagnóstico fixo. A retenção local ainda depende da vida
do runner e não atende ao requisito de recuperação.
[Persistência de state no Terraform][recuperacao-state]

Bloqueie novas escritas e designe o responsável pela recuperação. Confira conta,
raiz, chave, workspace, versão do objeto, serial e linhagem antes de avaliar
qualquer restauração. Valide o estado resultante e os recursos reais, incluindo
a preservação de `base`, e gere um novo plano revisado antes de retomar. Se o
arquivo de recuperação estiver ausente, compare a versão remota e o inventário
real para definir a reconciliação. Exija aprovação específica do operador
responsável antes de uma restauração ou nova execução. Não libere retry automático.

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
   | Infra com ambiente por operação | `repo:Async-And-Furious@<org-id>/fiapx-infra@<repo-id>:environment:<ambiente>` |
   | API/worker, quando autorizado, com ambiente `hml` | `repo:Async-And-Furious@<org-id>/<repo>@<repo-id>:environment:hml` |

   Substitua os marcadores pelos nomes e IDs confirmados no GitHub. Antes
   de aplicar a política, confirme o valor de `sub` efetivamente emitido
   para cada job autorizado e use o valor exato em `StringEquals`, sem
   curingas. Registre apenas as informações necessárias à conferência,
   sem imprimir ou guardar o token. Se o valor divergir do esperado,
   confira a configuração OIDC do repositório antes de prosseguir.
   Com ambiente, o `sub` identifica o ambiente e omite a branch. Nas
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

Se o provedor estiver indisponível por restrição confirmada, mantenha o
candidato inativo. Uma alternativa de autenticação depende de decisão do grupo
e de revisão do critério de OIDC da issue.

Para aceitar o acesso, comprove que um job autorizado da `main` autentica
na conta esperada e que outra branch e um PR de fork ficam sem role.
Confirme a ausência de chaves estáticas guardadas nos três repositórios.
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
[versionamento]: https://docs.aws.amazon.com/AmazonS3/latest/API/API_PutBucketVersioning.html
[plan-lock]: https://developer.hashicorp.com/terraform/cli/commands/plan#lock-false
[recuperacao-state]: https://developer.hashicorp.com/terraform/language/state/backends#state-storage
