# Agent log

## 2026-12-19 · FIAP X #9, registro de imagens

- Adicionado o módulo ECR em `base` para API e worker, com scan no push, tags
  imutáveis e proposta de retenção das 10 imagens mais recentes por repositório.
- Ponytail e Ponytail Review aplicados. Passaram `fmt -check -recursive`,
  `validate` nas duas raízes, plano com provider simulado e a suíte simulada
  de infraestrutura em rede isolada.
- O ECR pertence ao state persistente. O aceite após um `down` real continua
  pendente. Antes do cluster, falta confirmar na conta HML o saldo de pelo
  menos 4 vCPUs de Spot padrão em `us-east-2`. A decisão sobre falta de
  capacidade Spot continua no [épico #7](https://github.com/Async-And-Furious/fiapx-video-api/issues/7).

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

## 2026-12-19 · FIAP X #10, bucket persistente

- Configurado o S3 de vídeos e ZIPs em `base` com ownership do bucket,
  bloqueio público completo e criptografia padrão SSE-S3. A proposta de
  expiração de `videos/` em 1 dia segue pendente no épico #7.
- Ponytail e Ponytail Review aplicados. Validados em rede isolada o
  `fmt`, o `validate` das duas raízes, a suíte de infraestrutura e o
  plano simulado do bucket, incluindo a ausência de regras de expiração.
- O 403 anônimo e a preservação dos objetos após `down` dependem de
  homologação autorizada. O RDS aguarda a VPC da #9 e a decisão de dados.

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

## 2026-12-18 — FIAP X #8, verificação de acesso em HML

- Cópia isolada da `main` remota em `c5dfc9f47e8199c58eac6270721117f9d98bd206`,
  com a fundação da PR #2 e SQS/SES da PR #1. O checkout anterior em `7055ab6`
  preservou as cópias locais do README e deste log, conferidas por checksum.
- A AWS CLI, um perfil local e credenciais AWS autorizadas não estavam
  disponíveis. O console pediu login e o navegador não encontrou login salvo
  para a AWS. A identidade e a conta não foram confirmadas pelo STS, e o estado
  do provedor e o eventual bloqueio à criação no IAM ficaram indeterminados.
- O README aponta para a consulta somente leitura, que exige a conta esperada
  antes de consultar o provedor, e o guia registra a configuração manual de
  OIDC, a alternativa IAM condicionada ao bloqueio e o acesso EKS `/32` durante
  a execução. Nenhuma mudança na AWS ou nos workflows foi realizada.
- Terraform `1.11.4`: `fmt -check`, `init -backend=false` e `validate` passaram em
  `base` e `runtime`. Os testes simulados confirmaram as chaves distintas, lock
  nativo, workspace `default` e `down` restrito a `runtime`. Bash e YAML passaram
  na checagem de sintaxe. A receita de OIDC passou em nove cenários com AWS CLI
  simulada, incluindo conta errada, falha de STS, leitura negada e audiência.
- No código de backend, o bucket usa o prefixo `fiapx-tfstate-`. A busca textual
  ampla da issue encontra uma referência legada usada em um teste de exclusão.
  O GitHub indica `main` protegida no `fiapx-video-worker` e desprotegida em
  `fiapx-infra` e `fiapx-video-api`. Bucket real, `plan` remoto, `up`, `down`,
  autenticação do runner e isolamento dos states na AWS permanecem pendentes.
- Ponytail aplicado: `ponytail` e `ponytail-review`, com revisão do diff, testes
  locais, `git diff --check` e varredura de segredos no patch.

## 2026-12-18 — FIAP X #8, guarda de conta HML (r2)

- Base `c5dfc9f47e8199c58eac6270721117f9d98bd206`. O bootstrap aceitava
  qualquer conta de 12 dígitos retornada pelo STS. Agora exige a conta
  esperada em `FIAPX_HML_ACCOUNT_ID` antes de acessar S3. Os scripts de plano
  e desligamento já usam esse bootstrap. O backend também recebe
  `allowed_account_ids` para validar as credenciais que o Terraform resolver.
- Com AWS e Terraform simulados, o teste falhou sobre o patch anterior e
  passou com a guarda. São 30 combinações de rejeição em cinco entradas,
  sem chamada a S3, Terraform ou gravação de backend. Os caminhos válidos
  verificam o bucket da conta esperada, chaves distintas e lock nativo,
  com o desligamento restrito a `runtime`. Reprodução local:
  `bash scripts/test-infra.sh`.
- A consulta de OIDC passou em nove cenários simulados. Sintaxe Bash e YAML,
  `terraform fmt -check -recursive` e `init -backend=false` seguido de
  `validate` passaram para a versão 1.11.4, em `base` e `runtime`. Testes e
  validação Terraform usaram ambiente sem credenciais e rede isolada.
- Ponytail e Ponytail Review aplicados aos chamadores, ao diff e aos testes.
  O guia descreve a configuração administrativa de OIDC, a restrição à
  `main`, a alternativa IAM de menor privilégio e a recuperação verificável
  do endpoint EKS também após cancelamento. A revisão independente desta
  versão e os aceites em HML e GitHub permanecem pendentes.

## FIAP X #8, identificador OIDC no guia (r3)

- Sobre o r2, o guia agora usa o formato padrão imutável do `sub` com os
  IDs da organização e do repositório. O ambiente `hml` continua restrito
  à branch `main`. O guia pede confirmação do valor emitido para cada job
  autorizado antes de aplicar a política.
- A comparação local usou os metadados dos três repositórios no GitHub e
  exemplos de claims. Passaram seis combinações válidas e 30 rejeições
  esperadas, incluindo o formato antigo, outra audiência e contexto fora
  da `main`. Passaram também a suíte simulada e a checagem Bash e YAML.
- Emissão de token, autenticação em AWS e regra real do ambiente `hml`
  seguem pendentes de validação autorizada.

## FIAP X #8, ajustes de revisão da PR #4

- O guia inclui a variável obrigatória da New Relic no plano de `base`.
- O CI verifica a sintaxe de cada script Bash e para no primeiro erro.
- Ponytail Review conferiu o guia com as variáveis de Terraform, a suíte
  simulada e a rejeição de um erro de sintaxe no segundo script.

## 2026-12-20 — FIAP X #8, trava da conta no provider de base

- Base da PR #4: `ecf7c7878e3cbdf8007c07ee5269d03199dac138`.
- O provider AWS de `base` exige que a conta da sessão corresponda a
  `hml_account_id`. O script de plano passa o mesmo ID esperado usado pelo
  bootstrap, a partir de `FIAPX_HML_ACCOUNT_ID`.
- Em uma cópia de `base` com state local, o provider AWS 5.100.0 consultou
  serviços simulados. Antes da correção, a conta divergente passou pelo STS
  e chegou ao SSM. Com a trava, parou no STS; a conta esperada concluiu o
  plano. ID ausente, vazio, curto, alfabético ou nulo falhou sem chamadas.
- Passaram `terraform fmt -check -recursive`, `terraform validate` nas duas
  raízes, sintaxe Bash e a suíte de infraestrutura. O teste de regressão
  verifica o argumento de conta de `base` no fluxo de plano.
- Ponytail e Ponytail Review aplicados. Revisões independentes e homologação
  na AWS continuam pendentes.

## 2026-12-21 — FIAP X #8, critério do grep e backend fixo no teste

- Base: PR #7 em `824c9e6d042389fd0016ba2f0337609d3238425e`.
- A asserção negativa de `scripts/test-infra.sh` carregava o nome do bucket de
  state da Fase 4 e fazia o `grep` do critério de aceite da #8 encontrar uma
  ocorrência. Ela foi trocada por uma comparação exata do `backend.hcl` de
  `runtime` com o conteúdo fixo esperado.
- A nova checagem também reprova região diferente e configuração extra no
  backend, que a suíte anterior aceitava. O `grep` do critério não encontra mais
  nada na árvore de trabalho.
- Ponytail e Ponytail Review aplicados. Passaram a suíte simulada, a sintaxe
  Bash e `terraform fmt`, sem chamada à AWS.

## 2026-12-22 · FIAP X #8, proposta local dos workflows de HML

- Base: `main` em `0d21c19c3e5065593932e4f3587b0b2509c856a3` com o patch do
  critério 4 reaplicado à parte.
- A proposta cobre bootstrap, plano, subida e desligamento. Consta fora dos
  workflows executáveis, condicionada à validação de OIDC e de HML.
- Conta, role, bucket e raízes fixas são conferidos. A trava da conta de
  `runtime` e a recusa de diretório de dados compartilhado reaproveitam a
  correção revisada. O código de ECR e S3 de `base` permanece intacto.
- Ponytail e Ponytail Review aplicados. Conferi o fluxo, os chamadores,
  as duas raízes, a sintaxe dos workflows e as regressões em simulação.

## 2026-12-22 · FIAP X #8, correções dos workflows candidatos

- Base do delta: `main` em `0d21c19c3e5065593932e4f3587b0b2509c856a3` com
  grep r1 e workflows r1. O candidato segue fora dos workflows executáveis.
- A proposta associa cada operação a um ambiente e subject OIDC distintos.
  `PLAN` remoto usa leitura sem lock e publica só as contagens por raiz e ação.
  `UP` e `DOWN` falham antes de obter credenciais até aprovar e testar a
  recuperação restrita do estado. `DOWN` exige revisão independente no GitHub.
- Falhas de persistência publicam um diagnóstico fixo, sem conteúdo do state.
  O roteiro registra a espera mínima recomendada de 15 minutos e a checagem
  dos controles antes da primeira escrita no bucket após habilitar versionamento.
- Passaram Bash, YAML, actionlint, `fmt`, `validate`, busca do critério 4,
  simuladores do fluxo e prova do provider em loopback. A árvore
  `base/` coincide com a `main`, incluindo ECR e S3. Permissões, regras
  externas, plano em PR e preservação de recursos reais seguem pendentes.

## 2026-12-22 · FIAP X #8, plano sintético em PR

- Base do delta: PR #11 em `7ee4b803ab54d626106307d6b97dc5c4daff4335`.
- O check existente roda um plano por raiz com provider AWS simulado,
  state vazio em memória e uma rede isolada. O candidato de HML continua
  inativo com os bloqueios de `UP` e `DOWN`.
- Ponytail e Ponytail Review aplicados. O passo do CI foi reproduzido
  localmente com Terraform 1.11.4. A execução remota deste delta segue
  pendente.

## 2026-12-22 · FIAP X #8, imagem do runner do plano em PR

- Base da correção: PR #11 em `7ee4b803ab54d626106307d6b97dc5c4daff4335`
  com o delta do plano sintético r1.
- O check usa `ubuntu-24.04`. `sudo -n` abre o namespace de rede.
  `setpriv` remove os privilégios antes dos planos de `base` e `runtime`.
  Os nomes e as condições dos checks foram preservados.
