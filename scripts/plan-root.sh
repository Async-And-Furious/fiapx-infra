#!/usr/bin/env bash
# Initialize and plan one fixed HML Terraform root without applying it.
# Usage: scripts/plan-root.sh <base|runtime>
set -euo pipefail

if [[ "$#" -ne 1 ]]; then
  echo "Usage: scripts/plan-root.sh <base|runtime>" >&2
  exit 2
fi
case "$1" in
  base|runtime) root_name=$1 ;;
  *) echo "Terraform root must be base or runtime." >&2; exit 2 ;;
esac

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
root="$repo_root/$root_name"
source "$repo_root/scripts/terraform-workspace-guard.sh"
init_hml_root "$root"
terraform -chdir="$root" plan -input=false "-var=hml_account_id=$FIAPX_HML_ACCOUNT_ID"
