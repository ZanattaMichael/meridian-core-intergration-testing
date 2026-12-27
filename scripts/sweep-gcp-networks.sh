#!/usr/bin/env bash
# Deletes the VPC networks, subnets and firewall rules lab runs left in a
# Google Cloud project. They take no labels, so `meridian lab sweep --by-tag`
# cannot find them; the suite names them mer-<run id>-... instead.
#
#   scripts/sweep-gcp-networks.sh PROJECT            # every mer-* network made more than 3 hours ago
#   scripts/sweep-gcp-networks.sh PROJECT RUN_ID     # every network of that lab run
set -euo pipefail

project="${1:?usage: sweep-gcp-networks.sh PROJECT [RUN_ID]}"
run="${2:-}"
if [ -n "$run" ]; then
  filter="name ~ ^mer-${run}(-[0-9]+)?-"
else
  filter="name ~ ^mer- AND creationTimestamp < $(date -u -d '3 hours ago' +%Y-%m-%dT%H:%M:%SZ)"
fi

failed=0
for net in $(gcloud compute networks list --project "$project" --filter "$filter" --format 'value(name)'); do
  for fw in $(gcloud compute firewall-rules list --project "$project" --filter "network ~ /$net\$" --format 'value(name)'); do
    gcloud compute firewall-rules delete "$fw" --project "$project" --quiet || failed=1
  done
  gcloud compute networks subnets list --project "$project" --filter "network ~ /$net\$" --format 'value(name,region.basename())' |
    while read -r sub region; do
      gcloud compute networks subnets delete "$sub" --region "$region" --project "$project" --quiet || exit 1
    done || failed=1
  if gcloud compute networks delete "$net" --project "$project" --quiet; then
    echo "destroyed network $net"
  else
    echo "FAILED    network $net"
    failed=1
  fi
done
exit "$failed"
