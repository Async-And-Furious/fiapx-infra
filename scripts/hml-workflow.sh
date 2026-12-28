#!/usr/bin/env bash
# Run only from the approved HML workflow. The check phase runs before OIDC.
set -euo pipefail

phase=${1:-}
operation=${2:-}
confirmation=${3:-}
case "$phase" in check|run) ;; *) exit 2 ;; esac
case "$operation" in
  bootstrap|plan|up) ;;
  down)
    if [[ "$confirmation" != 'DESTROY HML' ]]; then
      echo "Destruction requires the exact confirmation: DESTROY HML" >&2
      exit 2
    fi ;;
  *) echo "Invalid HML operation." >&2; exit 2 ;;
esac

if [[ ${GITHUB_REPOSITORY:-} != Async-And-Furious/fiapx-infra ||
  ${GITHUB_EVENT_NAME:-} != workflow_dispatch ||
  ${GITHUB_REF:-} != refs/heads/main || ${GITHUB_REF_PROTECTED:-} != true ||
  ${FIAPX_HML_OIDC_ENABLED:-} != true ||
  -z ${ACTIONS_ID_TOKEN_REQUEST_URL:-} || -z ${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-} ||
  ${AWS_REGION:-} != us-east-2 ]]; then
  echo "HML requires OIDC approval and a manual run from protected main." >&2
  exit 2
fi

account=${FIAPX_HML_ACCOUNT_ID:-}
role=${FIAPX_HML_ROLE_ARN:-}
if [[ ! "$account" =~ ^[0-9]{12}$ ||
  ! "$role" =~ ^arn:aws:iam::"$account":role/[A-Za-z0-9_+=,.@/-]+$ ]]; then
  echo "Configure the approved HML account and a role ARN in that account." >&2
  exit 2
fi

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo_root/scripts/terraform-workspace-guard.sh"
if [[ "$operation" != down ]]; then require_default_workspace "$repo_root/base"; fi
if [[ "$operation" != bootstrap ]]; then require_default_workspace "$repo_root/runtime"; fi
case "$operation" in
  up|down)
    for root in "$repo_root/base" "$repo_root/runtime"; do
      if [[ -e "$root/errored.tfstate" || -L "$root/errored.tfstate" ]]; then
        echo "HML $operation ${root##*/}: pending state recovery. Do not retry." >&2
        exit 1
      fi
    done ;;
esac
if [[ "$phase" == check ]]; then exit 0; fi

umask 077
expected_session="arn:aws:sts::$account:assumed-role/${role##*/}/fiapx-hml-${GITHUB_RUN_ID:?}-${GITHUB_RUN_ATTEMPT:?}"
if [[ -z ${AWS_SESSION_TOKEN:-} ]] ||
  ! session=$(aws sts get-caller-identity --query Arn --output text 2>/dev/null) ||
  [[ "$session" != "$expected_session" ]]; then
  echo "The active AWS session does not match the approved HML role and run." >&2
  exit 1
fi

# A failed write can dump raw state to stdout if Terraform cannot save a file.
run_state_change() {
  local root=$1 step=$2 diagnostics
  shift 2
  diagnostics=$(mktemp) || return
  if "$@" >"$diagnostics" 2>&1; then
    rm -f -- "$diagnostics"
    return
  fi
  if [[ -f "$root/errored.tfstate" ]]; then
    echo "HML $operation ${root##*/} $step: state persistence failed. Local recovery file present. Do not retry." >&2
  elif grep -Fq 'Failed to persist state to backend' "$diagnostics"; then
    echo "HML $operation ${root##*/} $step: state persistence failed. Local recovery file missing. Do not retry." >&2
  else
    echo "HML $operation ${root##*/} $step failed. Verify remote state before retrying." >&2
  fi
  return 1
}

case "$operation" in
  bootstrap)
    if ! "$repo_root/scripts/bootstrap-backend.sh" base "$repo_root/base/backend.hcl" create >/dev/null 2>&1; then
      echo 'HML bootstrap base: bucket setup or verification failed.' >&2
      exit 1
    fi
    echo 'Before the first object write, wait 15 minutes from first enabling S3 versioning and recheck bucket controls.'
    ;;
  plan)
    plans=$(mktemp -d)
    trap 'rm -rf "$plans"' EXIT
    for root in "$repo_root/base" "$repo_root/runtime"; do
      plan="$plans/${root##*/}.tfplan"
      if ! init_hml_root "$root" >/dev/null 2>&1; then
        echo "HML plan ${root##*/}: backend initialization failed." >&2
        exit 1
      fi
      if ! terraform -chdir="$root" plan -input=false -lock=false "-var=hml_account_id=$account" "-out=$plan" >/dev/null 2>&1; then
        echo "HML plan ${root##*/}: Terraform plan failed." >&2
        exit 1
      fi
      if ! terraform -chdir="$root" show -json "$plan" 2>/dev/null |
        jq -er --arg root "${root##*/}" -f "$repo_root/scripts/hml-plan-summary.jq" >>"$plans/summary" 2>/dev/null; then
        echo "HML plan ${root##*/}: unable to summarize Terraform plan." >&2
        exit 1
      fi
    done
    printf '%s\n' '| Raiz | Criar | Atualizar | Excluir | Substituir | Ler | Sem mudança | Esquecer | Criar e esquecer |' \
      '|---|---:|---:|---:|---:|---:|---:|---:|---:|'
    cat "$plans/summary"
    ;;
  up)
    plans=$(mktemp -d)
    trap 'rm -rf "$plans"' EXIT
    for root in "$repo_root/base" "$repo_root/runtime"; do
      if ! init_hml_root "$root" >/dev/null 2>&1; then
        echo "HML up ${root##*/}: backend initialization failed." >&2
        exit 1
      fi
      plan="$plans/${root##*/}.tfplan"
      if ! terraform -chdir="$root" plan -input=false "-var=hml_account_id=$account" "-out=$plan" >/dev/null 2>&1; then
        echo "HML up ${root##*/}: Terraform plan failed." >&2
        exit 1
      fi
      if ! terraform -chdir="$root" show -json "$plan" 2>/dev/null |
        jq -e '(.format_version | startswith("1.")) and
          (.resource_changes // [] | type == "array" and
            all(.[]; .change.actions | type == "array" and length > 0 and
              all(.[]; . == "no-op" or . == "read" or . == "create" or . == "update")))' >/dev/null 2>&1; then
        echo "HML up ${root##*/}: destructive or unsupported plan refused." >&2
        exit 1
      fi
      run_state_change "$root" apply terraform -chdir="$root" apply -input=false "$plan"
    done
    ;;
  down)
    run_state_change "$repo_root/runtime" destroy "$repo_root/scripts/destroy-runtime.sh" "$confirmation"
    ;;
esac
