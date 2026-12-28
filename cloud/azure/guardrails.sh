#!/usr/bin/env bash
# Spending guardrails for the suite's Azure resource group (docs/cloud-setup.md#spending-guardrails).
# Run it once yourself, after cloud/azure/bootstrap.sh, in Azure Cloud Shell or a
# shell signed in as a subscription Owner. Safe to run again.
#
#   cloud/azure/guardrails.sh SUBSCRIPTION_ID EMAIL [BUDGET] [GUARD_LOCATION]
#   cloud/azure/guardrails.sh --what-if SUBSCRIPTION_ID EMAIL [BUDGET] [GUARD_LOCATION]
#   cloud/azure/guardrails.sh --resume SUBSCRIPTION_ID     # lift the stop after the budget fired
#
# BUDGET is a monthly amount in the billing currency (default 5). GUARD_LOCATION
# is where the stop switch lives (default eastus; it needs Logic Apps).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
rg="meridian-e2e"

mode="deploy"
case "${1:-}" in
  --what-if) mode="what-if"; shift ;;
  --resume) mode="resume"; shift ;;
esac

sub="${1:?usage: guardrails.sh [--what-if|--resume] SUBSCRIPTION_ID EMAIL [BUDGET] [GUARD_LOCATION]}"
az account set --subscription "$sub"

if [ "$mode" = "resume" ]; then
  az policy assignment delete --name meridian-e2e-budget-stop --resource-group "$rg"
  echo "Lifted. New resources are allowed in $rg again (policy changes take up to 30 minutes)."
  echo "The budget fires once a month: in the month it fired it will not stop runs again."
  exit 0
fi

email="${2:?usage: guardrails.sh [--what-if] SUBSCRIPTION_ID EMAIL [BUDGET] [GUARD_LOCATION]}"
budget="${3:-5}"
location="${4:-eastus}"

az group show --name "$rg" -o none ||
  { echo "Resource group $rg not found: run cloud/azure/bootstrap.sh first." >&2; exit 1; }
for ns in Microsoft.Logic Microsoft.Insights Microsoft.Consumption Microsoft.PolicyInsights; do
  az provider register --namespace "$ns" --wait
done

# A budget's start date cannot move, so a second run keeps the first one's.
budget_url="/subscriptions/$sub/resourceGroups/$rg/providers/Microsoft.Consumption/budgets/meridian-e2e-guard?api-version=2021-10-01"
start="$(az rest --method get --url "$budget_url" --query properties.timePeriod.startDate -o tsv 2>/dev/null || true)"
start="${start:-$(date -u +%Y-%m-01)}"
start="${start%%T*}"

args=(--location "$location" --name meridian-e2e-guardrails
      --template-file "$here/guardrails/main.bicep"
      --parameters groupName="$rg" guardLocation="$location" budgetAmount="$budget"
                   budgetEmail="$email" budgetStartDate="$start")

if [ "$mode" = "what-if" ]; then
  az deployment sub what-if "${args[@]}"
  exit 0
fi
az deployment sub create "${args[@]}" -o none

# bootstrap.sh used to make a budget without alerts; this one replaces it.
az consumption budget delete --budget-name meridian-e2e --resource-group "$rg" -o none 2>/dev/null || true

cat <<OUT

Guardrails on $rg:
  Policy        only the suite's resource types; VMs Standard_B1s; storage Standard_LRS;
                App Service plans Y1; Service Bus Basic
  Budget        $budget a month from $start; email $email at 50% actual and 100% forecast
  Stop switch   at 100% actual: deny anything new in $rg, then delete everything in it
                (Logic App meridian-e2e-stop-switch in meridian-e2e-guard)
  Resume        cloud/azure/guardrails.sh --resume $sub
OUT
