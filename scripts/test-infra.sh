#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/repo/base" "$tmp/repo/runtime"
mkdir -p "$tmp/repo/scripts"
cp "$repo_root/scripts/bootstrap-backend.sh" "$repo_root/scripts/destroy-runtime.sh" \
  "$repo_root/scripts/plan-root.sh" "$repo_root/scripts/terraform-workspace-guard.sh" \
  "$tmp/repo/scripts/"

cat > "$tmp/bin/aws" <<'MOCK_AWS'
#!/usr/bin/env bash
set -euo pipefail
printf 'aws %s\n' "$*" >> "$MOCK_LOG"
case "$*" in
  'sts get-caller-identity'*) printf '123456789012\n' ;;
  *'get-bucket-versioning'*) [[ "${MOCK_FAIL_CONTROL:-}" != versioning ]] || exit 9; printf 'Enabled\n' ;;
  *'get-bucket-encryption'*) [[ "${MOCK_FAIL_CONTROL:-}" != encryption ]] || exit 9; printf 'AES256\n' ;;
  *'get-public-access-block'*) [[ "${MOCK_FAIL_CONTROL:-}" != public-access ]] || exit 9; printf 'True\tTrue\tTrue\tTrue\n' ;;
  *'head-bucket'*) [[ "${MOCK_NO_BUCKET:-}" != true ]] || exit 8; exit 0 ;;
  *) printf 'unexpected AWS call: %s\n' "$*" >&2; exit 10 ;;
esac
MOCK_AWS
cat > "$tmp/bin/terraform" <<'MOCK_TERRAFORM'
#!/usr/bin/env bash
set -euo pipefail
printf 'terraform workspace=%s %s\n' "${TF_WORKSPACE:-<unset>}" "$*" >> "$MOCK_LOG"
MOCK_TERRAFORM
chmod +x "$tmp/bin/aws" "$tmp/bin/terraform"

export PATH="$tmp/bin:$PATH" MOCK_LOG="$tmp/calls.log" AWS_REGION=us-east-2
fail() { echo "FAIL: $*" >&2; exit 1; }
reset_log() { : > "$MOCK_LOG"; }

reset_log
if "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY PROD' >/dev/null 2>&1; then fail 'bad confirmation accepted'; fi
[[ ! -s "$MOCK_LOG" ]] || fail 'bad confirmation reached AWS/Terraform'

for selection in env persisted tf-data-dir tf-data-dir-relative env-over-persisted; do
  reset_log
  rm -rf "$tmp/repo/runtime/.terraform" "$tmp/alternate-data" "$tmp/repo/custom-data"
  case "$selection" in
    env) if TF_WORKSPACE=other "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'non-default TF_WORKSPACE accepted'; fi ;;
    persisted)
      mkdir -p "$tmp/repo/runtime/.terraform"; printf 'other\n' > "$tmp/repo/runtime/.terraform/environment"
      if "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'persisted non-default workspace accepted'; fi ;;
    tf-data-dir)
      mkdir -p "$tmp/custom-data"; printf 'other\n' > "$tmp/custom-data/environment"
      if TF_DATA_DIR="$tmp/custom-data" "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'TF_DATA_DIR persisted workspace accepted'; fi ;;
    tf-data-dir-relative)
      if TF_DATA_DIR=custom-data "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'relative TF_DATA_DIR accepted'; fi ;;
    env-over-persisted)
      mkdir -p "$tmp/repo/runtime/.terraform"; printf 'other\n' > "$tmp/repo/runtime/.terraform/environment"
      if TF_WORKSPACE=default "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'environment masked non-default persisted workspace'; fi ;;
  esac
  [[ ! -s "$MOCK_LOG" ]] || fail "$selection workspace selection reached AWS/Terraform"
done

# The documented plan flow shares the down guard for both fixed roots.
for root in base runtime; do
  for selection in env persisted tf-data-dir tf-data-dir-relative env-over-persisted; do
    reset_log
    rm -rf "$tmp/repo/$root/.terraform" "$tmp/alternate-data" "$tmp/repo/custom-data"
    case "$selection" in
      env)
        if TF_WORKSPACE=other "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted non-default TF_WORKSPACE"; fi ;;
      persisted)
        mkdir -p "$tmp/repo/$root/.terraform"; printf 'other\n' > "$tmp/repo/$root/.terraform/environment"
        if "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted persisted non-default workspace"; fi ;;
      tf-data-dir)
        mkdir -p "$tmp/alternate-data"; printf 'other\n' > "$tmp/alternate-data/environment"
        if TF_DATA_DIR="$tmp/alternate-data" "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted TF_DATA_DIR workspace"; fi ;;
      tf-data-dir-relative)
        if TF_DATA_DIR=custom-data "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted relative TF_DATA_DIR"; fi ;;
      env-over-persisted)
        mkdir -p "$tmp/repo/$root/.terraform"; printf 'other\n' > "$tmp/repo/$root/.terraform/environment"
        if TF_WORKSPACE=default "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan let environment mask persisted workspace"; fi ;;
    esac
    [[ ! -s "$MOCK_LOG" ]] || fail "$root plan $selection reached AWS/Terraform before rejecting workspace"
  done

  reset_log
  mkdir -p "$tmp/repo/$root/.terraform"
  printf 'default\n' > "$tmp/repo/$root/.terraform/environment"
  "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null
  grep -q "key          = \"fiapx-infra/$root/terraform.tfstate\"" "$tmp/repo/$root/backend.hcl" || fail "$root plan wrote wrong state key"
  grep -q 'use_lockfile = true' "$tmp/repo/$root/backend.hcl" || fail "$root plan backend omitted native lock"
  grep -q "terraform workspace=default -chdir=$tmp/repo/$root init -input=false -reconfigure -backend-config=backend.hcl" "$MOCK_LOG" || fail "$root plan did not initialize its fixed backend/workspace"
  grep -q "terraform workspace=default -chdir=$tmp/repo/$root plan -input=false" "$MOCK_LOG" || fail "$root plan did not target its selected root"
  if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail "$root plan existing mode mutated the bucket"; fi

  reset_log
  mkdir -p "$tmp/alternate-data"
  printf 'default\n' > "$tmp/alternate-data/environment"
  TF_DATA_DIR="$tmp/alternate-data" "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null
  grep -q "terraform workspace=default -chdir=$tmp/repo/$root plan -input=false" "$MOCK_LOG" || fail "$root plan rejected absolute TF_DATA_DIR with default workspace"

  reset_log
  if MOCK_FAIL_CONTROL=versioning "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted unreadable bucket controls"; fi
  if grep -q '^terraform ' "$MOCK_LOG"; then fail "$root plan ran Terraform after bucket control failure"; fi
  if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail "$root plan mutated bucket controls"; fi
done

reset_log
if "$tmp/repo/scripts/plan-root.sh" unknown >/dev/null 2>&1; then fail 'unknown plan root accepted'; fi
[[ ! -s "$MOCK_LOG" ]] || fail 'unknown plan root reached AWS/Terraform'

reset_log
mkdir -p "$tmp/repo/runtime/.terraform"
printf 'default\n' > "$tmp/repo/runtime/.terraform/environment"
"$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null
grep -q 'key          = "fiapx-infra/runtime/terraform.tfstate"' "$tmp/repo/runtime/backend.hcl" || fail 'wrong runtime state key'
grep -q 'terraform workspace=default -chdir=.*runtime destroy' "$MOCK_LOG" || fail 'destroy did not pin default runtime workspace'
grep -q 'use_lockfile = true' "$tmp/repo/runtime/backend.hcl" || fail 'native lock not configured'
if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail 'existing mode mutated the bucket'; fi
if grep -q 'tc3-tfstate\|fiapx-infra/base/' "$tmp/repo/runtime/backend.hcl"; then fail 'runtime backend overlaps another state'; fi

reset_log
if MOCK_FAIL_CONTROL=versioning "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'missing bucket control accepted'; fi
if grep -q '^terraform ' "$MOCK_LOG"; then fail 'Terraform ran after bucket control failure'; fi
if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail 'control failure caused bucket mutation'; fi

reset_log
if MOCK_NO_BUCKET=true "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'missing state bucket accepted'; fi
if grep -q '^terraform ' "$MOCK_LOG"; then fail 'Terraform ran without a state bucket'; fi
if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail 'existing mode attempted bucket creation'; fi

echo 'Simulated infrastructure checks passed.'
