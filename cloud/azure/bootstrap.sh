#!/usr/bin/env bash
# One-time setup of Azure for the end-to-end suite. Run it once yourself, in
# Azure Cloud Shell or a shell already signed in as a subscription Owner
# (docs/cloud-setup.md#azure). It stores nothing and makes no password:
#
#   cloud/azure/bootstrap.sh SUBSCRIPTION_ID [LOCATION] [BUDGET_EMAIL]
#
# It makes: the resource group meridian-e2e, an app registration whose only
# credential is a federation with this repository's cloud-e2e environment,
# Contributor on that one group, the resource providers the suite uses, and a
# monthly budget on the group. It prints the values to store as secrets.
set -euo pipefail
sub="${1:?usage: bootstrap.sh SUBSCRIPTION_ID [LOCATION] [BUDGET_EMAIL]}"
location="${2:-eastus}"
email="${3:-}"
environment="cloud-e2e"
# GitHub signs this repository's tokens with the owner's and repository's
# numeric ids in the subject (repo:OWNER@ID/NAME@ID:...). Azure matches the
# subject exactly, so the federation names that form.
subject="${E2E_OIDC_SUBJECT:-repo:ZanattaMichael@25074548/meridian-core-intergration-testing@1513319276:environment:$environment}"
rg="meridian-e2e"
budget_usd=5

az account set --subscription "$sub"
tenant="$(az account show --query tenantId -o tsv)"

# Network, Storage, Compute: the free and compute tiers. The rest: the
# services tier (Functions, Logic Apps, Log Analytics, Application Insights,
# Key Vault, Event Grid, Service Bus, Container Apps, managed identities).
for ns in Microsoft.Network Microsoft.Storage Microsoft.Compute Microsoft.Consumption \
          Microsoft.Web Microsoft.Logic Microsoft.OperationalInsights Microsoft.Insights \
          Microsoft.AlertsManagement Microsoft.KeyVault Microsoft.EventGrid Microsoft.ServiceBus \
          Microsoft.App Microsoft.ManagedIdentity; do
  az provider register --namespace "$ns" --wait
done

az group create --name "$rg" --location "$location" --tags purpose=meridian-e2e -o none
rg_id="$(az group show --name "$rg" --query id -o tsv)"

app_id="$(az ad app list --display-name meridian-e2e --query '[0].appId' -o tsv)"
if [ -z "$app_id" ]; then
  app_id="$(az ad app create --display-name meridian-e2e --query appId -o tsv)"
fi
az ad sp show --id "$app_id" -o none 2>/dev/null || az ad sp create --id "$app_id" -o none

credential="{
  \"name\": \"github-cloud-e2e\",
  \"issuer\": \"https://token.actions.githubusercontent.com\",
  \"subject\": \"$subject\",
  \"audiences\": [\"api://AzureADTokenExchange\"]
}"
existing="$(az ad app federated-credential list --id "$app_id" --query "[?name=='github-cloud-e2e'].name" -o tsv)"
if [ -z "$existing" ]; then
  az ad app federated-credential create --id "$app_id" --parameters "$credential" -o none
else
  az ad app federated-credential update --id "$app_id" --federated-credential-id github-cloud-e2e --parameters "$credential" -o none
fi

az role assignment create --assignee "$app_id" --role Contributor --scope "$rg_id" -o none 2>/dev/null || true

if [ -n "$email" ]; then
  start="$(date -u +%Y-%m-01)"
  az consumption budget create --budget-name meridian-e2e --amount "$budget_usd" \
    --category cost --time-grain monthly --start-date "$start" --end-date 2030-12-31 \
    --resource-group "$rg" -o none 2>/dev/null ||
    echo "Budget not created: add one in the portal (Cost Management > Budgets) on $rg, alerting $email"
  echo "Add $email to the budget's alert rules in the portal (the CLI cannot set them)."
fi

cat <<OUT

Store these as secrets of the GitHub environment $environment:
  AZURE_CLIENT_ID        $app_id
  AZURE_TENANT_ID        $tenant
  AZURE_SUBSCRIPTION_ID  $sub
  AZURE_RESOURCE_GROUP   $rg
  AZURE_LOCATION         $location
OUT
