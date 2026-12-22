#!/usr/bin/env bash
# Destroy only the runtime state after an exact typed confirmation.
# Usage: scripts/destroy-runtime.sh 'DESTROY HML'
set -euo pipefail

if [[ "$#" -ne 1 || "$1" != "DESTROY HML" ]]; then
  echo "Destruction requires the exact confirmation: DESTROY HML" >&2
  exit 2
fi

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
runtime_root="$repo_root/runtime"
source "$repo_root/scripts/terraform-workspace-guard.sh"
init_hml_root "$runtime_root"
terraform -chdir="$runtime_root" destroy -input=false -auto-approve "-var=hml_account_id=$FIAPX_HML_ACCOUNT_ID"
