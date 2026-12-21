# Agent log

## 2026-12-13 — FIAP X #8, primeiro incremento local

- Base: `main` em `e4cba0350a3a37c779ecdb605d203aa181900cd4`, no worktree
  isolado `worktrees/issue-8-fiapx-infra`.
- Adicionadas as raízes Terraform HML para os states separados `base` e
  `runtime`, o bootstrap do backend S3 com chaves fixas e o script de destruição
  com confirmação explícita, limitado a `runtime`.
- Adicionada documentação do backend, CI de formatação/validação e workflow
  Trivy sem bloqueio. Credenciais de plan/apply e política de endpoint EKS ficam
  pendentes das decisões abertas em `fiapx-video-api#7`.
- Compatibilidade: `base/versions.tf`, `providers.tf`, `locals.tf`,
  `.terraform.lock.hcl` e `.gitignore` são idênticos aos da PR #1. `variables.tf`
  mantém o contrato SES e acrescenta validações para restringir a região e o
  ambiente a HML. O README da raiz ficou intacto para a PR #1 adicionar sua
  seção sem conflito.
- Checagens: Terraform 1.11.4 `fmt -check -recursive`, `init -backend=false` e
  `validate` passaram nos dois roots. `bash -n`, parsing YAML e testes com AWS
  simulada passaram para as chaves distintas, o bootstrap seguro e o `destroy`
  somente de `runtime`. Planos locais em cópias temporárias rejeitaram overrides
  de ambiente e região. Não houve chamada real à AWS nem criação de bucket/IAM,
  apply ou destroy.
- Variantes Ponytail: `ponytail` (implementação) e `ponytail-review` (revisão
  final sem achados bloqueantes), com as checagens acima.

## 2026-12-13 — FIAP X #8, correções dos pareceres

- Base: `e4cba0350a3a37c779ecdb605d203aa181900cd4`; correção apenas no checkout
  existente, sem trocar branch ou editar GitHub.
- `destroy-runtime.sh` agora valida confirmação e workspaces (`TF_WORKSPACE`,
  `.terraform/environment` e `$TF_DATA_DIR/environment`) antes de chamar AWS,
  rejeita qualquer seleção não-default e fixa `default` nas chamadas Terraform.
- `bootstrap-backend.sh existing` agora apenas lê existência e controles do
  bucket; controles ausentes ou não conformes interrompem antes do Terraform.
  `create` continua sendo o modo administrativo que cria/altera controles.
- Trivy segue report-only; SARIF gerado é preservado como artefato por sete dias,
  também em fork. Falhas no upload de Code Scanning deixam a etapa falha visível.
- Adicionado `scripts/test-infra.sh` ao CI, cobrindo confirmação, seleções de
  workspace, `TF_DATA_DIR`, chave/lock runtime, ausência de mutações no modo
  `existing` e falha de controles. CI também faz `bash -n` e parse dos YAML.
- Documentadas permissões de leitura, escopo e limites de verificação do bucket.
  Registrada a sobreposição de `base/variables.tf` com a PR #1, preservando SES.
- Validações executadas: Bash `-n`, parser Ruby/Psych nos dois workflows, testes
  simulados (confirmação errada sem chamadas, `TF_WORKSPACE`, seleção persistida
  padrão/alternativa, `TF_DATA_DIR` absoluto/relativo e sobreposição de seleção,
  chave/lock runtime, bucket/controles ausentes, e nenhuma mutação em `existing`),
  Terraform 1.11.4 `fmt -check -recursive`, `init -backend=false -input=false`
  e `validate` nos dois roots. Tudo passou; providers vieram dos lockfiles.
- Revisão final conferiu o fluxo completo e os arquivos de documentação, scripts
  e workflows. Sem achados pendentes neste escopo. Não foram executados AWS,
  `apply`/`destroy` reais, Trivy/GitHub Actions, nem escritas no GitHub; permissões
  e isolamento efetivo da policy AWS continuam fora da verificação local.
- Variantes Ponytail: `ponytail` (implementação/correções) e `ponytail-review`
  (revisão final sem achados no escopo); checagens listadas acima.

## 2026-12-13 — FIAP X #8, guarda do fluxo manual de plan

- Base: `e4cba0350a3a37c779ecdb605d203aa181900cd4`, worktree isolado da #8.
- Extraída para `scripts/terraform-workspace-guard.sh` a guarda compartilhada
  de workspace que já protegia o `destroy-runtime.sh`. O comando
  `scripts/plan-root.sh <base|runtime>` valida ambiente e seleção persistida
  da raiz, recusa `TF_DATA_DIR` relativo antes de AWS/Terraform, fixa
  `TF_WORKSPACE=default`, consulta o backend em modo `existing`, e inicializa
  e planeja usando a chave fixa da raiz pedida. O down mantém confirmação,
  alvo `runtime` e sequência operacional.
- `docs/hml-backend.md` agora documenta apenas o fluxo testado de plan; o CI
  faz sintaxe Bash nos scripts novos e o teste simulado cobre ambos os roots,
  recusas antes de qualquer chamada, state key/lock, init e plan.
- Preservados `bootstrap-backend.sh` em `existing` (sem mutação) e o contrato
  de SES via `TF_VAR_*`.
- Verificações: Bash `-n`, parsing Ruby/Psych dos dois workflows e
  `scripts/test-infra.sh` passaram. As simulações cobrem ambos os roots,
  seleções inválidas sem chamadas AWS/Terraform, state key/lock correto,
  workspace default fixado, `TF_DATA_DIR` absoluto padrão e controles de
  bucket recusados sem mutação. A inspeção Ponytail Review não encontrou
  achados adicionais no escopo.
- Terraform local não está instalado neste ambiente; `fmt -check` e validação
  dos roots Terraform não foram executados nesta rodada. Nenhuma chamada AWS ou
  GitHub, apply/destroy real ou escrita externa foi realizada.
- Variantes Ponytail: `ponytail` aplicada e `ponytail-review` concluída sem
  achados no escopo.

## 2026-12-13 — FIAP X #8, entrada do README

- Atualizado o README da raiz com o escopo HML, a ordem `base` → `runtime`, os
  comandos locais de plan/down e um link para o guia detalhado do backend.
- Registrado que autenticação AWS do CI e acesso do CI ao EKS seguem pendentes;
  o guia não inventa uma etapa de OIDC enquanto o grupo não escolhe OIDC ou a
  alternativa por usuário IAM.
- A PR #1 ainda está aberta e também altera o README. Na integração, combinar as
  duas seções sem substituir as instruções da PR.
- Checagem: leitura estática Ponytail Review do README junto aos scripts de plan
  e down e ao guia do backend. Sem testes automatizados ou Terraform, por ser
  documentação e não haver pedido de validação nesta etapa. Nenhuma chamada à
  AWS nem escrita no GitHub.
- Variantes Ponytail: `ponytail` (implementação documental) e
  `ponytail-review` (revisão estática); comandos automatizados não executados.

## 2026-12-13 — FIAP X #8, correções documentais após revisão

- README: destaquei que o down destrói recursos do state `runtime/default`,
  requer autorização prévia e não pede confirmação interativa além da frase
  `DESTROY HML`; `base` está fora do alvo configurado, sujeito à homologação.
- Guia do backend: acrescentei o comando de primeiro bootstrap em modo `create`,
  seus efeitos inclusive sobre bucket existente e as permissões AWS necessárias.
- README: deixei explícito que workflows AWS remotos de `plan`, `up` e `down`
  ainda não foram implementados; bootstrap OIDC e acesso do CI ao EKS continuam
  pendentes da decisão do grupo. O plano documentado é local.
- Verificação: leitura estática dos textos contra `bootstrap-backend.sh`,
  `plan-root.sh` e `destroy-runtime.sh`; Ponytail Review local. Não executei
  testes, Terraform, comandos AWS nem workflows remotos nesta correção
  documental.

## 2026-12-13 — FIAP X #8, permissões do operador local

- O guia agora distingue as consultas do bootstrap em modo `existing` das
  permissões do backend Terraform para o operador local: `ListBucket`, leitura e
  gravação nas duas chaves de state, e leitura/gravação/exclusão nos locks
  `.tflock`. O `down` usa apenas state e lock `runtime`.
- A seção de CI remete aos mesmos direitos de state/lock, limitados às raízes
  aprovadas. A documentação não declara permissões efetivas nem cria policy.
- Verificação: conferência estática com os requisitos do backend S3 do Terraform
  e os nomes das chaves configuradas no bootstrap. Sem testes, Terraform ou
  acesso AWS.
- Variantes Ponytail: `ponytail` (ajuste documental) e `ponytail-review`
  (checagem estática); validações automatizadas não executadas.

## 2026-12-14 — FIAP X #8, gate Trivy CRITICAL

- Conforme aprovação explícita do limiar `CRITICAL`, o workflow Trivy reprova
  achados críticos e mantém severidades inferiores fora do bloqueio e do SARIF.
  `limit-severities-for-sarif` preserva o mesmo filtro no relatório; a retenção
  de sete dias e a condição separada de upload ao Code Scanning foram mantidas.
- Atualizados README e guia do backend para refletir o gate, a aprovação local e
  as pendências de proteção da `main`, execução real em forks e registro no Epic
  #7. Nenhuma autenticação ou credencial AWS foi adicionada.
- Validação local com Trivy `0.70.0`, regras Rego temporárias e Terraform
  sintético: CRITICAL retornou código 1 e produziu SARIF com um resultado; HIGH
  com filtro CRITICAL retornou 0 e produziu SARIF sem resultados. O parser Ruby
  aceitou os dois workflows; checagens estáticas confirmaram retenção de sete
  dias, execução do upload do artefato após falha quando SARIF existe, guarda do
  Code Scanning para forks e ausência de credenciais AWS.
- Execução remota/GitHub Actions, bloqueio efetivo de merge, artefato em forks
  reais e AWS/EKS permanecem sem validação. Variante Ponytail: `ponytail`
  (gate mínimo, documentação e validação focada).

## 2026-12-21 — FIAP X #12, Cognito no base

- Worktree `issue-12-cognito-base`, branch `feat/12-cognito-base`, a partir
  de `origin/main` em `4b3d1a5f68832dac72d8c9d74834b58a38e5e685`.
- A ADR-0006 coloca o User Pool no state persistente. Conforme a ADR-0005 e
  a decisão do PM/TL, o autocadastro via `SignUp` fica disponível junto com a
  criação administrativa para a #33 e a #34. A política pede pelo menos
  8 caracteres, com maiúscula, minúscula, número e símbolo.
- O app client público permite `USER_PASSWORD_AUTH`. As saídas do Cognito
  retornam os dois IDs. O pool confirma e-mails no autocadastro e antes de
  trocar o endereço de uma conta.
- Checagens com Terraform 1.11.4 e AWS provider 5.100.0. Formatação recursiva,
  validação de `base` e `runtime` com backend desativado, plano focado com
  provider simulado e teste de infraestrutura com simuladores.
- Variantes `ponytail` e `ponytail-review` aplicadas ao incremento, ao teste
  e à relação entre o state `base` e o `down` do `runtime`.
- Login com emissão de JWT e persistência após `down` e `up` aguardam
  homologação autorizada. API Gateway e VPC Link dependem da #9. Pod Identity
  depende dos recursos e ARNs da #9, #10 e #11.

## 2026-12-21 — FIAP X #12, teste de Cognito no CI

- O CI inicializava e validava a raiz `base` sem executar as asserções
  do Cognito. A etapa seguinte agora roda
  `terraform -chdir=base test -filter=tests/cognito.tftest.hcl`.
- Validação local em cópia isolada com Terraform 1.11.4 e provider AWS
  5.100.0 do cache, sem backend ou credenciais. Passaram YAML, formatação,
  init/validate de `base` e `runtime`, teste simulado do Cognito (1/1)
  e `scripts/test-infra.sh`. Em uma cópia descartável, alterar a senha
  mínima para 9 fez o teste falhar na asserção esperada.
- Ponytail e Ponytail Review aplicadas. Homologação e decisão sobre
  privacidade do autocadastro com e-mails reais seguem pendentes.
