#!/usr/bin/env bash
# Deletes what lab runs left in the suite's Azure resource group.
#
#   scripts/sweep-azure.sh RESOURCE_GROUP            # every resource whose meridian-lab-expires has passed
#   scripts/sweep-azure.sh RESOURCE_GROUP RUN_ID     # every resource of that lab run, due or not
#
# `meridian lab sweep --by-tag --provider azure` needs a client secret, and this
# suite signs in by federation only, so Azure is swept with the az CLI the job
# is already signed in to. Exits 1 if anything is still there afterwards.
set -euo pipefail

rg="${1:?usage: sweep-azure.sh RESOURCE_GROUP [RUN_ID]}"
run="${2:-}"
now="$(date +%s)"

list() {
  az resource list --resource-group "$rg" \
    --query "[?tags.\"meridian-lab-run\" != null].{id:id, type:type, run:tags.\"meridian-lab-run\", expires:tags.\"meridian-lab-expires\"}" \
    -o json
}

# Lower numbers go first: machines and apps, then what they sit on, the network
# and the log workspace last.
rank() {
  case "$1" in
    Microsoft.Compute/virtualMachines | Microsoft.Web/sites | Microsoft.App/containerApps) echo 1 ;;
    Microsoft.Network/networkInterfaces | Microsoft.Compute/disks) echo 2 ;;
    Microsoft.Network/publicIPAddresses | Microsoft.Network/networkSecurityGroups) echo 4 ;;
    Microsoft.Web/serverFarms | Microsoft.App/managedEnvironments | Microsoft.Insights/components) echo 4 ;;
    Microsoft.Network/virtualNetworks | Microsoft.OperationalInsights/workspaces) echo 5 ;;
    *) echo 3 ;;
  esac
}

due() {
  # $1 run tag, $2 expires tag
  if [ -n "$run" ]; then
    [ "$1" = "$run" ] || [[ "$1" == "$run"-* ]]
  else
    [ -n "$2" ] && [ "$2" -le "$now" ] 2>/dev/null
  fi
}

# A failed listing (an expired sign-in) must fail the sweep, never read as
# an empty group.
listed="$(list)" || { echo "could not list $rg" >&2; exit 1; }
mapfile -t rows < <(jq -r '.[] | [.type, .id, .run, (.expires // "")] | @tsv' <<<"$listed")
todo=()
for row in "${rows[@]}"; do
  IFS=$'\t' read -r type id rtag etag <<<"$row"
  if due "$rtag" "$etag"; then
    todo+=("$(rank "$type")"$'\t'"$id")
  else
    echo "not due   $id"
  fi
done

failed=0
if [ "${#todo[@]}" -gt 0 ]; then
  while IFS=$'\t' read -r _ id; do
    if az resource delete --ids "$id" --only-show-errors >/dev/null 2>&1 ||
       { sleep 20; az resource delete --ids "$id" --only-show-errors >/dev/null 2>&1; }; then
      echo "destroyed $id"
    else
      echo "FAILED    $id"
      failed=1
    fi
  done < <(printf '%s\n' "${todo[@]}" | sort -n)
fi
echo "${#todo[@]} due, $((${#rows[@]} - ${#todo[@]})) not due"
exit "$failed"
