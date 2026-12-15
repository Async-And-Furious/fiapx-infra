#!/usr/bin/env bash
# Shared workspace selection guard for every manual Terraform operation.
# Source this file, then call require_default_workspace <absolute-root>.
require_default_workspace() {
  local root=${1:?Terraform root is required}
  local data_dir=${TF_DATA_DIR:-.terraform}
  local persisted_workspace_file persisted_workspace

  if [[ -n "${TF_WORKSPACE:-}" && "$TF_WORKSPACE" != "default" ]]; then
    echo "Refusing Terraform operation: TF_WORKSPACE must be default." >&2
    return 2
  fi

  if [[ -n "${TF_DATA_DIR:-}" && "$data_dir" != /* ]]; then
    echo "Refusing Terraform operation: TF_DATA_DIR must be absolute when set." >&2
    return 2
  fi

  if [[ "$data_dir" == /* ]]; then
    persisted_workspace_file="$data_dir/environment"
  else
    persisted_workspace_file="$root/$data_dir/environment"
  fi
  if [[ -f "$persisted_workspace_file" ]]; then
    persisted_workspace=$(<"$persisted_workspace_file")
    if [[ "$persisted_workspace" != "default" ]]; then
      echo "Refusing Terraform operation: the persisted workspace must be default." >&2
      return 2
    fi
  fi
}
