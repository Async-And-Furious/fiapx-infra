# fiapx-infra

Infraestrutura de homologação da Fase 5, limitada à região `us-east-2`. O
Terraform fica separado em `base` (persistente) e `runtime` (temporário).

## Planejamento local

Configure uma sessão AWS para a conta FIAP X e forneça `TF_VAR_ses_sender_email`
fora do repositório antes de planejar `base`. Consulte
[`docs/hml-backend.md`](docs/hml-backend.md) para o bootstrap e as permissões do
backend.

Planeje na ordem abaixo; o segundo state pode depender dos outputs do primeiro:

```bash
scripts/plan-root.sh base
scripts/plan-root.sh runtime
```

Esses comandos apenas inicializam e planejam; não aplicam mudanças.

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
