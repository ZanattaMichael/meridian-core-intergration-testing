#!/usr/bin/env bash
# Removes what lab runs left in one cloud, by tag and by name.
#
#   scripts/sweep.sh CLOUD          # everything whose expiry has passed
#   scripts/sweep.sh CLOUD RUN_ID   # everything of that lab run, due or not
#
# Needs the job's sign-in (.github/actions/cloud-login) and the E2E_* values it exports.
set -euo pipefail
cloud="${1:?usage: sweep.sh aws|azure|gcp [RUN_ID]}"
run="${2:-}"
here="$(cd "$(dirname "$0")" && pwd)"
by_run=()
[ -z "$run" ] || by_run=(--run "$run" --older-than 0s)

status=0
case "$cloud" in
  aws)
    meridian lab sweep --by-tag --provider aws --region "$E2E_AWS_REGION" "${by_run[@]}" || status=1 ;;
  azure)
    "$here/sweep-azure.sh" "$E2E_AZURE_RESOURCE_GROUP" "$run" || status=1 ;;
  gcp)
    meridian lab sweep --by-tag --provider gcp --project "$E2E_GCP_PROJECT" "${by_run[@]}" || status=1
    "$here/sweep-gcp-networks.sh" "$E2E_GCP_PROJECT" "$run" || status=1 ;;
  *) echo "sweep.sh: unknown cloud $cloud" >&2; exit 2 ;;
esac
# Environments whose state directory is still here (a destroy that did not finish).
if [ -d "${MERIDIAN_STATE_DIR:-.meridian}" ]; then
  meridian lab sweep || status=1
fi
exit "$status"
