#!/usr/bin/env bash
# Checks that the job's cloud sign-in can do what the suite needs, without
# creating anything: who it is, that it reaches the target scope, that each
# API the environments use is on, and that a write would be allowed (dry runs,
# what-if, testIamPermissions). Prints a Markdown table; exits 1 on any FAIL.
#
#   scripts/check-credentials.sh aws|azure|gcp
set -uo pipefail
cloud="${1:?usage: check-credentials.sh aws|azure|gcp}"
failed=0

row() { echo "| $cloud | $1 | $2 | ${3:-} |"; [ "$2" = FAIL ] && failed=1; return 0; }
try() { # name, command...
  local name="$1"; shift
  local out
  if out="$("$@" 2>&1)"; then row "$name" ok; else row "$name" FAIL "$(tail -1 <<<"$out" | tr '|' '/' | cut -c1-160)"; fi
}
# An EC2 dry run answers DryRunOperation when the call would be allowed.
dry() {
  local name="$1"; shift
  local out
  out="$("$@" --dry-run 2>&1)"
  if grep -q DryRunOperation <<<"$out"; then row "$name" ok "dry run allowed"; else row "$name" FAIL "$(tail -1 <<<"$out" | tr '|' '/' | cut -c1-160)"; fi
}

echo "| cloud | check | result | detail |"
echo "|---|---|---|---|"
case "$cloud" in
  aws)
    try "identity (sts get-caller-identity)" aws sts get-caller-identity
    dry "create a VPC" aws ec2 create-vpc --cidr-block 10.99.0.0/16
    ami="$(aws ssm get-parameter --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id --query Parameter.Value --output text 2>/dev/null)"
    if [ -n "$ami" ]; then
      dry "run a t3.micro" aws ec2 run-instances --instance-type t3.micro --image-id "$ami" --count 1
    else
      row "run a t3.micro" FAIL "could not read the Ubuntu AMI's public SSM parameter"
    fi
    try "list S3 buckets" aws s3api list-buckets --max-items 1
    try "CloudFormation (list stacks)" aws cloudformation list-stacks --max-items 1
    try "Cloud Control (lab sweep)" aws cloudcontrol list-resources --type-name AWS::EC2::VPC --max-results 1
    try "tagging API (lab sweep)" aws resourcegroupstaggingapi get-resources --tag-filters Key=meridian-lab-run --max-items 1
    ;;
  azure)
    try "identity (account show)" az account show
    try "resource group $E2E_AZURE_RESOURCE_GROUP" az group show --name "$E2E_AZURE_RESOURCE_GROUP"
    for ns in Microsoft.Network Microsoft.Storage Microsoft.Compute; do
      state="$(az provider show --namespace "$ns" --query registrationState -o tsv 2>&1)"
      if [ "$state" = Registered ]; then row "provider $ns" ok; else row "provider $ns" FAIL "$state (register it once as an owner)"; fi
    done
    tmpl="$(mktemp --suffix .json)"
    # shellcheck disable=SC2016 # a literal JSON key
    echo '{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[]}' >"$tmpl"
    try "deploy to the group (what-if)" az deployment group what-if --resource-group "$E2E_AZURE_RESOURCE_GROUP" --template-file "$tmpl" --no-pretty-print
    try "list tagged resources (sweep)" az resource list --resource-group "$E2E_AZURE_RESOURCE_GROUP" --query "[?tags.\"meridian-lab-run\" != null].id" -o tsv
    ;;
  gcp)
    try "identity (auth list)" gcloud auth list --filter=status:ACTIVE --format='value(account)'
    try "project $E2E_GCP_PROJECT" gcloud projects describe "$E2E_GCP_PROJECT"
    enabled="$(gcloud services list --enabled --project "$E2E_GCP_PROJECT" --format='value(config.name)' 2>&1)"
    for api in compute.googleapis.com storage.googleapis.com cloudasset.googleapis.com; do
      if grep -qx "$api" <<<"$enabled"; then row "API $api" ok; else row "API $api" FAIL "not enabled: gcloud services enable $api"; fi
    done
    want='["compute.networks.create","compute.subnetworks.create","compute.firewalls.create","compute.instances.create","storage.buckets.create","cloudasset.assets.searchAllResources"]'
    got="$(curl -fsS -X POST -H "Authorization: Bearer $(gcloud auth print-access-token)" -H 'Content-Type: application/json' \
      "https://cloudresourcemanager.googleapis.com/v1/projects/$E2E_GCP_PROJECT:testIamPermissions" \
      -d "{\"permissions\": $want}" 2>&1)"
    for p in $(jq -r '.[]' <<<"$want"); do
      if jq -e --arg p "$p" '.permissions // [] | index($p)' <<<"$got" >/dev/null 2>&1; then row "permission $p" ok; else row "permission $p" FAIL "missing"; fi
    done
    ;;
  *) echo "unknown cloud $cloud" >&2; exit 2 ;;
esac
exit "$failed"
