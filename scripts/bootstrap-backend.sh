#!/usr/bin/env bash
# Create or secure the Phase 5 state bucket and write one fixed Terraform key.
# Usage: scripts/bootstrap-backend.sh <base|runtime> [output-file] [create|existing]
# FIAPX_HML_ACCOUNT_ID must be exported with the expected 12-digit account ID.
set -euo pipefail

state=${1:?usage: bootstrap-backend.sh <base|runtime> [output-file]}
output=${2:-"${state}/backend.hcl"}
bucket_mode=${3:-create}

case "$state" in
  base|runtime) ;;
  *) echo "State must be base or runtime." >&2; exit 2 ;;
esac
case "$bucket_mode" in
  create|existing) ;;
  *) echo "Bucket mode must be create or existing." >&2; exit 2 ;;
esac

region=${AWS_REGION:-us-east-2}
if [[ "$region" != "us-east-2" ]]; then
  echo "This HML bootstrap is restricted to us-east-2." >&2
  exit 2
fi
export AWS_REGION="$region"

expected_account_id=${FIAPX_HML_ACCOUNT_ID:-}
if [[ ! "$expected_account_id" =~ ^[0-9]{12}$ ]]; then
  echo "FIAPX_HML_ACCOUNT_ID must be set to the expected 12-digit HML account ID." >&2
  exit 2
fi
if ! account_id=$(aws sts get-caller-identity --query Account --output text); then
  echo "Unable to verify the AWS account with STS; refusing backend access." >&2
  exit 1
fi
if [[ "$account_id" != "$expected_account_id" ]]; then
  echo "STS did not return the expected HML account; refusing backend access." >&2
  exit 1
fi
if [[ -n "${GITHUB_ACTIONS:-}" ]]; then
  echo "::add-mask::$account_id"
fi

bucket="fiapx-tfstate-${expected_account_id}"
bucket_args=(--bucket "$bucket" --expected-bucket-owner "$expected_account_id")
if ! aws s3api head-bucket "${bucket_args[@]}" >/dev/null 2>&1; then
  if [[ "$bucket_mode" == "existing" ]]; then
    echo "State bucket is required for this operation; refusing to create it." >&2
    exit 1
  fi
  aws s3api create-bucket \
    --bucket "$bucket" \
    --region "$region" \
    --create-bucket-configuration "LocationConstraint=$region"
  aws s3api wait bucket-exists "${bucket_args[@]}"
fi

if ! bucket_region=$(aws s3api get-bucket-location "${bucket_args[@]}" --query LocationConstraint --output text) ||
  [[ "$bucket_region" != "$region" ]]; then
  echo "State bucket must be owned by HML in us-east-2." >&2
  exit 1
fi

if [[ "$bucket_mode" == "create" ]]; then
  aws s3api put-bucket-versioning "${bucket_args[@]}" \
    --versioning-configuration Status=Enabled
  aws s3api put-bucket-encryption "${bucket_args[@]}" \
    --server-side-encryption-configuration \
    '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  aws s3api put-public-access-block "${bucket_args[@]}" \
    --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
fi

versioning=$(aws s3api get-bucket-versioning "${bucket_args[@]}" --query Status --output text)
encryption=$(aws s3api get-bucket-encryption "${bucket_args[@]}" \
  --query 'ServerSideEncryptionConfiguration.Rules[0].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output text)
public_access=$(aws s3api get-public-access-block "${bucket_args[@]}" \
  --query '[PublicAccessBlockConfiguration.BlockPublicAcls,PublicAccessBlockConfiguration.IgnorePublicAcls,PublicAccessBlockConfiguration.BlockPublicPolicy,PublicAccessBlockConfiguration.RestrictPublicBuckets]' \
  --output text)
if [[ "$versioning" != "Enabled" || "$encryption" != "AES256" ||
  "$public_access" != $'True\tTrue\tTrue\tTrue' ]]; then
  echo "State bucket controls are missing or not readable; refusing to continue." >&2
  exit 1
fi

mkdir -p "$(dirname "$output")"
cat > "$output" <<EOF
bucket       = "$bucket"
key          = "fiapx-infra/$state/terraform.tfstate"
region       = "$region"
encrypt      = true
use_lockfile = true
allowed_account_ids = ["$expected_account_id"]
EOF

echo "Backend config written for fiapx-infra/$state/terraform.tfstate."
