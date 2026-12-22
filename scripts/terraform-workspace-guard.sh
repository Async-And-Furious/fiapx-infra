#!/usr/bin/env bash
# Keep each fixed root on its own backend and default workspace.
require_default_workspace() {
  local root=${1:?Terraform root is required}
  local persisted_workspace_file="$root/.terraform/environment"
  local persisted_workspace cli_args

  if [[ -n "${TF_WORKSPACE:-}" && "$TF_WORKSPACE" != "default" ]]; then
    echo "Refusing Terraform operation: TF_WORKSPACE must be default." >&2
    return 2
  fi

  # Backend metadata must stay in the default data directory of each root.
  if [[ -n "${TF_DATA_DIR:-}" ]]; then
    echo "Refusing Terraform operation: unset TF_DATA_DIR to use the root's .terraform directory." >&2
    return 2
  fi
  for cli_args in ${!TF_CLI_ARGS@}; do
    if [[ -n "${!cli_args}" ]]; then
      echo "Refusing Terraform operation: unset TF_CLI_ARGS overrides." >&2
      return 2
    fi
  done
  if [[ -L "$root" || -L "$root/.terraform" || -L "$root/backend.hcl" ]]; then
    echo "Refusing Terraform operation: root and backend paths must not be symlinks." >&2
    return 2
  fi

  if [[ -f "$persisted_workspace_file" ]]; then
    persisted_workspace=$(<"$persisted_workspace_file")
    if [[ "$persisted_workspace" != "default" ]]; then
      echo "Refusing Terraform operation: the persisted workspace must be default." >&2
      return 2
    fi
  fi
}

init_hml_root() {
  local root=$1
  require_default_workspace "$root" || return
  export TF_WORKSPACE=default
  "$root/../scripts/bootstrap-backend.sh" "${root##*/}" "$root/backend.hcl" existing || return
  terraform -chdir="$root" init -input=false -reconfigure -backend-config=backend.hcl
}
