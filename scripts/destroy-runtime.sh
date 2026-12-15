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
require_default_workspace "$runtime_root"

# Pin both Terraform invocations to the only accepted workspace. An unset
# environment selection would otherwise allow a future CLI config to vary it.
export TF_WORKSPACE=default
"$repo_root/scripts/bootstrap-backend.sh" runtime "$repo_root/runtime/backend.hcl" existing
terraform -chdir="$runtime_root" init -input=false -reconfigure -backend-config=backend.hcl
terraform -chdir="$runtime_root" destroy -input=false -auto-approve
