#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/repo/base" "$tmp/repo/runtime"
mkdir -p "$tmp/repo/scripts"
cp "$repo_root/scripts/bootstrap-backend.sh" "$repo_root/scripts/destroy-runtime.sh" \
  "$repo_root/scripts/plan-root.sh" "$repo_root/scripts/terraform-workspace-guard.sh" \
  "$repo_root/scripts/hml-workflow.sh" "$repo_root/scripts/hml-plan-summary.jq" "$tmp/repo/scripts/"

cat > "$tmp/bin/aws" <<'MOCK_AWS'
#!/usr/bin/env bash
set -euo pipefail
printf 'aws %s\n' "$*" >> "$MOCK_LOG"
if [[ "$1" == s3api && "$2" != create-bucket && "$*" != *'--expected-bucket-owner 123456789012'* ]]; then
  exit 11
fi
case "$*" in
  'sts get-caller-identity --query Arn --output text')
    printf '%s\n' "${MOCK_STS_ARN-arn:aws:sts::123456789012:assumed-role/hml-operation/fiapx-hml-42-1}"
    exit "${MOCK_STS_STATUS:-0}" ;;
  *'get-bucket-location'*) printf '%s\n' "${MOCK_BUCKET_REGION:-us-east-2}" ;;
  'sts get-caller-identity --query Account --output text')
    printf '%s\n' "${MOCK_STS_ACCOUNT-123456789012}"
    exit "${MOCK_STS_STATUS:-0}" ;;
  *'get-bucket-versioning'*) [[ "${MOCK_FAIL_CONTROL:-}" != versioning ]] || exit 9; printf 'Enabled\n' ;;
  *'get-bucket-encryption'*) [[ "${MOCK_FAIL_CONTROL:-}" != encryption ]] || exit 9; printf 'AES256\n' ;;
  *'get-public-access-block'*) [[ "${MOCK_FAIL_CONTROL:-}" != public-access ]] || exit 9; printf 'True\tTrue\tTrue\tTrue\n' ;;
  *'head-bucket'*) [[ "${MOCK_NO_BUCKET:-}" != true && "${MOCK_WRONG_OWNER:-}" != true ]] || exit 8; exit 0 ;;
  's3api create-bucket --bucket fiapx-tfstate-123456789012 --region us-east-2 --create-bucket-configuration LocationConstraint=us-east-2'|\
  's3api wait bucket-exists --bucket fiapx-tfstate-123456789012 --expected-bucket-owner 123456789012'|\
  's3api put-bucket-versioning --bucket fiapx-tfstate-123456789012 '*|\
  's3api put-bucket-encryption --bucket fiapx-tfstate-123456789012 '*|\
  's3api put-public-access-block --bucket fiapx-tfstate-123456789012 '*) ;;
  *) printf 'unexpected AWS call: %s\n' "$*" >&2; exit 10 ;;
esac
MOCK_AWS
cat > "$tmp/bin/terraform" <<'MOCK_TERRAFORM'
#!/usr/bin/env bash
set -euo pipefail
printf 'terraform workspace=%s %s\n' "${TF_WORKSPACE:-<unset>}" "$*" >> "$MOCK_LOG"
if [[ "${MOCK_TF_FAIL:-}" == "$2" ]]; then exit 9; fi
if [[ "${MOCK_STATE_FAILURE:-}" == "${1##*/}:$2" ]]; then
  if [[ "${MOCK_NO_RECOVERY_FILE:-}" != true ]]; then
    printf 'fixture-sensitive-state\n' > "${1#-chdir=}/errored.tfstate"
  fi
  printf 'fixture-sensitive-state\n'
  printf 'Error: Failed to persist state to backend. fixture-sensitive-diagnostic\n' >&2
  exit 9
fi
case "$2" in
  plan)
    for arg in "$@"; do
      if [[ "$arg" == -out=* ]]; then : > "${arg#-out=}"; fi
    done ;;
  apply) [[ -f "${@: -1}" ]] ;;
  show)
    [[ -f "${@: -1}" ]] || exit 9
    empty_plan='{"format_version":"1.2"}'
    printf '%s\n' "${MOCK_TF_PLAN_JSON:-$empty_plan}"
    ;;
esac
MOCK_TERRAFORM
chmod +x "$tmp/bin/aws" "$tmp/bin/terraform"

export PATH="$tmp/bin:$PATH" MOCK_LOG="$tmp/calls.log" AWS_REGION=us-east-2
unset TF_WORKSPACE TF_DATA_DIR GITHUB_ACTIONS
unset MOCK_STS_ACCOUNT MOCK_STS_ARN MOCK_STS_STATUS MOCK_NO_BUCKET MOCK_FAIL_CONTROL
unset MOCK_BUCKET_REGION MOCK_WRONG_OWNER MOCK_TF_FAIL MOCK_TF_PLAN_JSON
unset MOCK_STATE_FAILURE MOCK_NO_RECOVERY_FILE
mkdir "$tmp/private"
export TMPDIR="$tmp/private"
export FIAPX_HML_ACCOUNT_ID=123456789012
fail() { echo "FAIL: $*" >&2; exit 1; }
reset_log() { : > "$MOCK_LOG"; }

# Every entry point must stop before any S3 or Terraform call or backend write.
for operation in bootstrap-create bootstrap-existing plan-base plan-runtime down; do
  case "$operation" in
    bootstrap-create) command=("$tmp/repo/scripts/bootstrap-backend.sh" base "$tmp/repo/base/backend.hcl" create) ;;
    bootstrap-existing) command=("$tmp/repo/scripts/bootstrap-backend.sh" runtime "$tmp/repo/runtime/backend.hcl" existing) ;;
    plan-base|plan-runtime) command=("$tmp/repo/scripts/plan-root.sh" "${operation#plan-}") ;;
    down) command=("$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML') ;;
  esac

  for scenario in wrong-account missing-account invalid-account empty-sts invalid-sts failed-sts; do
    reset_log
    expected_log='aws sts get-caller-identity --query Account --output text'
    case "$scenario" in
      wrong-account) settings=(MOCK_STS_ACCOUNT=210987654321) ;;
      missing-account) settings=(-u FIAPX_HML_ACCOUNT_ID); expected_log= ;;
      invalid-account) settings=(FIAPX_HML_ACCOUNT_ID=123); expected_log= ;;
      empty-sts) settings=(MOCK_STS_ACCOUNT=) ;;
      invalid-sts) settings=(MOCK_STS_ACCOUNT=None) ;;
      failed-sts) settings=(MOCK_STS_STATUS=9) ;;
    esac
    if env "${settings[@]}" "${command[@]}" >/dev/null 2>&1; then
      fail "$operation accepted $scenario"
    fi
    [[ $(<"$MOCK_LOG") == "$expected_log" ]] || fail "$operation made unexpected calls for $scenario"
    [[ ! -e "$tmp/repo/base/backend.hcl" && ! -e "$tmp/repo/runtime/backend.hcl" ]] ||
      fail "$operation wrote a backend after $scenario"
  done
done

reset_log
MOCK_NO_BUCKET=true "$tmp/repo/scripts/bootstrap-backend.sh" base "$tmp/bootstrap.hcl" >/dev/null
grep -Fxq 'aws s3api create-bucket --bucket fiapx-tfstate-123456789012 --region us-east-2 --create-bucket-configuration LocationConstraint=us-east-2' \
  "$MOCK_LOG" || fail 'bootstrap did not create the expected bucket'
grep -Eq '^allowed_account_ids[[:blank:]]*= \["123456789012"\]$' "$tmp/bootstrap.hcl" ||
  fail 'bootstrap did not restrict Terraform credentials to the expected account'

reset_log
if "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY PROD' >/dev/null 2>&1; then fail 'bad confirmation accepted'; fi
[[ ! -s "$MOCK_LOG" ]] || fail 'bad confirmation reached AWS/Terraform'

mkdir -p "$tmp/shared-data"
printf 'default\n' > "$tmp/shared-data/environment"
for selection in env persisted tf-data-dir tf-data-dir-relative env-over-persisted; do
  reset_log
  rm -rf "$tmp/repo/runtime/.terraform"
  case "$selection" in
    env) if TF_WORKSPACE=other "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'non-default TF_WORKSPACE accepted'; fi ;;
    persisted)
      mkdir -p "$tmp/repo/runtime/.terraform"; printf 'other\n' > "$tmp/repo/runtime/.terraform/environment"
      if "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'persisted non-default workspace accepted'; fi ;;
    tf-data-dir)
      if TF_DATA_DIR="$tmp/shared-data" "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'absolute TF_DATA_DIR accepted by down'; fi ;;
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
    rm -rf "$tmp/repo/$root/.terraform"
    case "$selection" in
      env)
        if TF_WORKSPACE=other "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted non-default TF_WORKSPACE"; fi ;;
      persisted)
        mkdir -p "$tmp/repo/$root/.terraform"; printf 'other\n' > "$tmp/repo/$root/.terraform/environment"
        if "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted persisted non-default workspace"; fi ;;
      tf-data-dir)
        if TF_DATA_DIR="$tmp/shared-data" "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null 2>&1; then fail "$root plan accepted absolute TF_DATA_DIR"; fi ;;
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
  plan_call="terraform workspace=default -chdir=$tmp/repo/$root plan -input=false -var=hml_account_id=123456789012"
  TF_VAR_hml_account_id=210987654321 "$tmp/repo/scripts/plan-root.sh" "$root" >/dev/null
  grep -q 'bucket       = "fiapx-tfstate-123456789012"' "$tmp/repo/$root/backend.hcl" || fail "$root plan selected the wrong account bucket"
  grep -q "key          = \"fiapx-infra/$root/terraform.tfstate\"" "$tmp/repo/$root/backend.hcl" || fail "$root plan wrote wrong state key"
  grep -q 'use_lockfile = true' "$tmp/repo/$root/backend.hcl" || fail "$root plan backend omitted native lock"
  grep -q "terraform workspace=default -chdir=$tmp/repo/$root init -input=false -reconfigure -backend-config=backend.hcl" "$MOCK_LOG" || fail "$root plan did not initialize its fixed backend/workspace"
  grep -Fxq "$plan_call" "$MOCK_LOG" || fail "$root plan did not use its expected arguments"
  if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail "$root plan existing mode mutated the bucket"; fi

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
cp "$tmp/repo/base/backend.hcl" "$tmp/base-backend-before-down.hcl"
TF_VAR_hml_account_id=210987654321 "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null
cmp -s "$tmp/base-backend-before-down.hcl" "$tmp/repo/base/backend.hcl" ||
  fail 'down changed the base backend'
grep -q 'bucket       = "fiapx-tfstate-123456789012"' "$tmp/repo/runtime/backend.hcl" || fail 'down selected the wrong account bucket'
grep -q 'key          = "fiapx-infra/runtime/terraform.tfstate"' "$tmp/repo/runtime/backend.hcl" || fail 'wrong runtime state key'
expected_terraform_calls=$(printf '%s\n' \
  "terraform workspace=default -chdir=$tmp/repo/runtime init -input=false -reconfigure -backend-config=backend.hcl" \
  "terraform workspace=default -chdir=$tmp/repo/runtime destroy -input=false -auto-approve -var=hml_account_id=123456789012")
[[ $(grep '^terraform ' "$MOCK_LOG") == "$expected_terraform_calls" ]] ||
  fail 'down did not use only runtime/default with the expected account'
grep -q 'use_lockfile = true' "$tmp/repo/runtime/backend.hcl" || fail 'native lock not configured'
if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail 'existing mode mutated the bucket'; fi
expected_backend=$(printf '%s\n' \
  'bucket       = "fiapx-tfstate-123456789012"' \
  'key          = "fiapx-infra/runtime/terraform.tfstate"' \
  'region       = "us-east-2"' \
  'encrypt      = true' \
  'use_lockfile = true' \
  'allowed_account_ids = ["123456789012"]')
[[ $(<"$tmp/repo/runtime/backend.hcl") == "$expected_backend" ]] || fail 'runtime backend is not exactly the fixed state'

reset_log
if MOCK_FAIL_CONTROL=versioning "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'missing bucket control accepted'; fi
if grep -q '^terraform ' "$MOCK_LOG"; then fail 'Terraform ran after bucket control failure'; fi
if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail 'control failure caused bucket mutation'; fi

reset_log
if MOCK_NO_BUCKET=true "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then fail 'missing state bucket accepted'; fi
if grep -q '^terraform ' "$MOCK_LOG"; then fail 'Terraform ran without a state bucket'; fi
if grep -q 'put-bucket-\|create-bucket' "$MOCK_LOG"; then fail 'existing mode attempted bucket creation'; fi

for override in MOCK_WRONG_OWNER=true MOCK_BUCKET_REGION=us-east-1; do
  reset_log
  if env "$override" "$tmp/repo/scripts/plan-root.sh" runtime >/dev/null 2>&1; then
    fail "plan accepted $override"
  fi
  if grep -Eq '^terraform |(put-|create-)bucket' "$MOCK_LOG"; then
    fail "plan reached Terraform or modified the bucket with $override"
  fi
done

reset_log
if TF_CLI_ARGS_init=-migrate-state "$tmp/repo/scripts/destroy-runtime.sh" 'DESTROY HML' >/dev/null 2>&1; then
  fail 'down accepted Terraform CLI overrides'
fi
[[ ! -s "$MOCK_LOG" ]] || fail 'CLI override reached AWS or Terraform'
mkdir "$tmp/linked-root"
ln -s "$tmp/shared-data" "$tmp/linked-root/.terraform"
source "$tmp/repo/scripts/terraform-workspace-guard.sh"
if require_default_workspace "$tmp/linked-root" >/dev/null 2>&1; then
  fail 'a root accepted a shared data symlink'
fi

# Use only fake configuration and credential values. Both tools are shims.
# Check the dispatch gates and environments without registering a workflow.
ruby -rjson -ryaml - "$repo_root/.github/hml/hml.candidate.yml" "$tmp" <<'CHECK_CANDIDATE'
workflow = YAML.load_file(ARGV.fetch(0))
hml = workflow.fetch("jobs").fetch("hml")
mapping = hml.fetch("environment").match(/fromJSON\('([^']+)'\)\[inputs.operation\]/)
abort "OIDC environments must be distinct and selected by operation" unless
  mapping && JSON.parse(mapping[1]) == {
    "BOOTSTRAP" => "hml-bootstrap", "PLAN" => "hml-plan", "UP" => "hml-up", "DOWN" => "hml-down"
  }
abort "Credential job must reject UP and DOWN" unless
  hml.fetch("if").end_with?("(inputs.operation == 'PLAN' || inputs.operation == 'BOOTSTRAP')")
blocked = workflow.fetch("jobs").fetch("writes-blocked")
abort "UP and DOWN must fail without permissions or actions" unless
  workflow.fetch("permissions").empty? && !blocked.key?("permissions") &&
  blocked.fetch("if") == "inputs.operation == 'UP' || inputs.operation == 'DOWN'" &&
  blocked.fetch("steps").size == 1 && blocked.fetch("steps").first.fetch("run").end_with?("exit 1\n")
File.write(File.join(ARGV.fetch(1), "blocked-step.sh"), blocked.fetch("steps").first.fetch("run"))
File.write(File.join(ARGV.fetch(1), "hml-step.sh"), hml.fetch("steps").last.fetch("run"))
CHECK_CANDIDATE
reset_log
if bash "$tmp/blocked-step.sh" >"$tmp/blocked" 2>&1; then fail 'blocked dispatch succeeded'; fi
[[ ! -s "$MOCK_LOG" ]] || fail 'blocked dispatch reached AWS or Terraform'
export GITHUB_REPOSITORY=Async-And-Furious/fiapx-infra GITHUB_EVENT_NAME=workflow_dispatch
export GITHUB_REF=refs/heads/main GITHUB_REF_PROTECTED=true GITHUB_RUN_ID=42 GITHUB_RUN_ATTEMPT=1
export FIAPX_HML_OIDC_ENABLED=true FIAPX_HML_ROLE_ARN=arn:aws:iam::123456789012:role/infra/hml-operation
export ACTIONS_ID_TOKEN_REQUEST_URL=https://example.invalid ACTIONS_ID_TOKEN_REQUEST_TOKEN=fixture
export AWS_SESSION_TOKEN=fixture
workflow=(bash "$tmp/repo/scripts/hml-workflow.sh")

reset_log
"${workflow[@]}" check down 'DESTROY HML'
[[ ! -s "$MOCK_LOG" ]] || fail 'preflight reached AWS or Terraform'
for override in GITHUB_REPOSITORY=example/fork GITHUB_EVENT_NAME=pull_request GITHUB_REF=refs/heads/feature \
  GITHUB_REF_PROTECTED=false FIAPX_HML_OIDC_ENABLED= ACTIONS_ID_TOKEN_REQUEST_URL= ACTIONS_ID_TOKEN_REQUEST_TOKEN= \
  FIAPX_HML_ACCOUNT_ID= FIAPX_HML_ACCOUNT_ID=123 FIAPX_HML_ROLE_ARN= \
  FIAPX_HML_ROLE_ARN=arn:aws:iam::210987654321:role/other AWS_REGION=us-east-1 AWS_SESSION_TOKEN= \
  TF_DATA_DIR=relative "TF_DATA_DIR=$tmp/shared-data"; do
  if env "$override" "${workflow[@]}" run down 'DESTROY HML' >/dev/null 2>&1; then
    fail "workflow accepted $override"
  fi
  [[ ! -s "$MOCK_LOG" ]] || fail "workflow reached AWS or Terraform with $override"
done
if "${workflow[@]}" run down 'DESTROY HML ' >/dev/null 2>&1; then fail 'workflow accepted inexact confirmation'; fi
if "${workflow[@]}" run destroy 'DESTROY HML' >/dev/null 2>&1; then fail 'workflow accepted unknown operation'; fi
[[ ! -s "$MOCK_LOG" ]] || fail 'invalid dispatch reached AWS or Terraform'

for override in MOCK_STS_ARN=arn:aws:sts::123456789012:assumed-role/unapproved/fiapx-hml-42-1 MOCK_STS_STATUS=9; do
  reset_log
  if env "$override" "${workflow[@]}" run up >/dev/null 2>&1; then fail "workflow accepted $override"; fi
  [[ $(<"$MOCK_LOG") == 'aws sts get-caller-identity --query Arn --output text' ]] ||
    fail 'unapproved identity reached S3 or Terraform'
done

reset_log
MOCK_NO_BUCKET=true "${workflow[@]}" run bootstrap >"$tmp/bootstrap-result"
grep -Fq 'aws s3api create-bucket --bucket fiapx-tfstate-123456789012' "$MOCK_LOG" || fail 'workflow did not bootstrap bucket'
grep -Fq 'wait 15 minutes' "$tmp/bootstrap-result" || fail 'first versioning delay not indicated'
if grep -q '^terraform ' "$MOCK_LOG"; then fail 'bootstrap reached Terraform'; fi

reset_log
plan_fixture='{"format_version":"1.2","resource_changes":[
  {"address":"fixture-sensitive-address","change":{"actions":["create"],"after":{"secret":"fixture-sensitive-value"}}},
  {"change":{"actions":["update"]}},{"change":{"actions":["delete"]}},
  {"change":{"actions":["delete","create"]}},{"change":{"actions":["create","delete"]}},
  {"change":{"actions":["read"]}},{"change":{"actions":["no-op"]}},
  {"change":{"actions":["forget"]}},{"change":{"actions":["create","forget"]}}
]}'
(
  cd "$tmp/repo"
  HML_OPERATION=PLAN GITHUB_STEP_SUMMARY="$tmp/plan-summary" MOCK_TF_PLAN_JSON="$plan_fixture" \
    bash -e "$tmp/hml-step.sh" >"$tmp/plan-output" 2>&1
) || fail 'PLAN step failed'
[[ ! -s "$tmp/plan-output" ]] || fail 'PLAN step emitted data outside of the summary'
[[ $(awk '/^terraform / {print $3, $4}' "$MOCK_LOG") == "$(printf '%s\n' \
  "-chdir=$tmp/repo/base init" "-chdir=$tmp/repo/base plan" "-chdir=$tmp/repo/base show" \
  "-chdir=$tmp/repo/runtime init" "-chdir=$tmp/repo/runtime plan" "-chdir=$tmp/repo/runtime show")" ]] ||
  fail 'workflow plan used the wrong roots or operation'
for root in base runtime; do
  grep -Fq -- "-chdir=$tmp/repo/$root plan -input=false -lock=false " "$MOCK_LOG" ||
    fail "$root PLAN did not disable locking"
  grep -Fxq "| $root | 1 | 1 | 1 | 2 | 1 | 1 | 1 | 1 |" "$tmp/plan-summary" ||
    fail "$root plan counts were incorrect"
done
[[ $(wc -l < "$tmp/plan-summary") -eq 4 ]] || fail 'PLAN output included extra lines'
if grep -Eq '(put-|create-|delete-)bucket|put-object|delete-object' "$MOCK_LOG"; then
  fail 'workflow PLAN attempted a bucket or object write'
fi
if grep -Fq 'fixture-sensitive' "$tmp/plan-summary"; then fail 'PLAN exposed raw data'; fi
if MOCK_TF_PLAN_JSON='{"format_version":"1.2","resource_changes":[{"change":{"actions":["fixture-sensitive-action"]}}]}' \
  "${workflow[@]}" run plan >"$tmp/plan-error" 2>&1; then
  fail 'workflow PLAN accepted an unknown action'
fi
[[ $(<"$tmp/plan-error") == 'HML plan base: unable to summarize Terraform plan.' ]] ||
  fail 'invalid PLAN exposed details or did not identify the failing root'

reset_log
MOCK_TF_PLAN_JSON='{"format_version":"1.2","resource_changes":[{"change":{"actions":["create"]}}]}' \
  "${workflow[@]}" run up >/dev/null
[[ $(awk '/^terraform / {print $3, $4}' "$MOCK_LOG") == "$(printf '%s\n' \
  "-chdir=$tmp/repo/base init" "-chdir=$tmp/repo/base plan" "-chdir=$tmp/repo/base show" "-chdir=$tmp/repo/base apply" \
  "-chdir=$tmp/repo/runtime init" "-chdir=$tmp/repo/runtime plan" "-chdir=$tmp/repo/runtime show" "-chdir=$tmp/repo/runtime apply")" ]] ||
  fail 'workflow up skipped plan approval or the base-first order'
for actions in '["delete"]' '["create","delete"]' '["forget"]'; do
  reset_log
  if MOCK_TF_PLAN_JSON='{"format_version":"1.2","resource_changes":[{"change":{"actions":'"$actions"'}}]}' \
    "${workflow[@]}" run up >/dev/null 2>&1; then fail "up accepted $actions"; fi
  if grep -Eq '^terraform .* (apply|destroy) |^terraform .*chdir=.*/runtime' "$MOCK_LOG"; then
    fail 'up proceeded beyond the rejected base plan'
  fi
done
reset_log
if MOCK_TF_FAIL=apply "${workflow[@]}" run up >/dev/null 2>&1; then fail 'up accepted a failed base apply'; fi
grep -q -- "-chdir=$tmp/repo/base apply " "$MOCK_LOG" || fail 'base apply failure was not exercised'
if grep -Eq '^terraform .*chdir=.*/runtime' "$MOCK_LOG"; then fail 'runtime ran after base failed'; fi

reset_log
cp "$tmp/repo/base/backend.hcl" "$tmp/base-backend-before-down.hcl"
"${workflow[@]}" run down 'DESTROY HML' >/dev/null
[[ $(grep '^terraform ' "$MOCK_LOG") == "$expected_terraform_calls" ]] ||
  fail 'workflow down exceeded runtime/default or changed the expected account'
cmp -s "$tmp/base-backend-before-down.hcl" "$tmp/repo/base/backend.hcl" || fail 'workflow down changed base'
if grep -Eq '(put-|create-)bucket' "$MOCK_LOG"; then fail 'workflow down modified the bucket'; fi

reset_log
if MOCK_STATE_FAILURE=runtime:apply "${workflow[@]}" run up >"$tmp/state-failure" 2>&1; then
  fail 'up accepted a persistence failure'
fi
grep -q -- "-chdir=$tmp/repo/base apply " "$MOCK_LOG" || fail 'base did not complete before runtime failure'
[[ -f "$tmp/repo/runtime/errored.tfstate" ]] || fail 'recovery file disappeared'
[[ $(<"$tmp/state-failure") == 'HML up runtime apply: state persistence failed. Local recovery file present. Do not retry.' ]] ||
  fail 'up persistence failure was unclassified or exposed raw data'
reset_log
if "${workflow[@]}" run up >"$tmp/state-failure" 2>&1; then fail 'up accepted a pending recovery'; fi
[[ ! -s "$MOCK_LOG" ]] || fail 'up retried while a recovery file was present'
mv "$tmp/repo/runtime/errored.tfstate" "$tmp/recovery-fixture.tfstate"

reset_log
if MOCK_STATE_FAILURE=runtime:destroy MOCK_NO_RECOVERY_FILE=true \
  "${workflow[@]}" run down 'DESTROY HML' >"$tmp/state-failure" 2>&1; then
  fail 'down accepted a persistence failure'
fi
[[ $(<"$tmp/state-failure") == 'HML down runtime destroy: state persistence failed. Local recovery file missing. Do not retry.' ]] ||
  fail 'down persistence failure was unclassified or leaked the emergency state dump'
[[ $(grep '^terraform ' "$MOCK_LOG") == "$expected_terraform_calls" ]] ||
  fail 'failed down exceeded runtime/default or changed account'
cmp -s "$tmp/base-backend-before-down.hcl" "$tmp/repo/base/backend.hcl" ||
  fail 'failed down changed base'

echo 'Simulated infrastructure and HML workflow checks passed.'
