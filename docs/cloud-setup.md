# Cloud setup

Done once per cloud, by the owner. Each cloud is optional: a cloud whose secrets are missing is
skipped with a notice, never failed. After setting one up, run the **credentials** workflow
(Actions → credentials → Run workflow): it signs in and checks every permission the suite needs
without creating anything.

## GitHub

1. **Settings → Environments → New environment** `cloud-e2e`.
2. **Deployment branches and tags**: *Selected branches*, `main`. Only `main` can then sign in to
   a cloud.
3. Optional: **Required reviewers**, to approve each cloud run.
4. Add the secrets below to the environment (not to the repository).

| Secret | Cloud | Value |
|---|---|---|
| `AWS_ROLE_ARN` | AWS | the `RoleArn` output of `cloud/aws/bootstrap.yaml` |
| `AWS_REGION` | AWS | the region the stack was deployed in, such as `us-east-1` |
| `AZURE_CLIENT_ID` | Azure | printed by `cloud/azure/bootstrap.sh` |
| `AZURE_TENANT_ID` | Azure | printed |
| `AZURE_SUBSCRIPTION_ID` | Azure | printed |
| `AZURE_RESOURCE_GROUP` | Azure | `meridian-e2e` |
| `AZURE_LOCATION` | Azure | optional; the group's location when unset |
| `AZURE_SERVICES_LOCATION` | Azure | optional; the region for Logic Apps and Container Apps (services tier). When unset: the group's region if it offers both, else `eastus` |
| `GCP_WORKLOAD_IDENTITY_PROVIDER` | Google Cloud | printed by `cloud/gcp/bootstrap.sh` |
| `GCP_SERVICE_ACCOUNT` | Google Cloud | printed |
| `GCP_PROJECT_ID` | Google Cloud | the project |
| `GCP_REGION` | Google Cloud | optional; `us-central1` when unset |

None of these is a credential: OIDC federation means GitHub's short-lived token is exchanged for
a cloud token on each run. They are secrets so that account details stay out of logs.

## AWS

Use an account for nothing else (an AWS Organizations member account is best).

```sh
aws cloudformation deploy --stack-name meridian-e2e-bootstrap \
  --template-file cloud/aws/bootstrap.yaml --capabilities CAPABILITY_NAMED_IAM \
  --region us-east-1 --parameter-overrides BudgetEmail=you@example.com
aws cloudformation describe-stacks --stack-name meridian-e2e-bootstrap --query 'Stacks[0].Outputs'
```

Set `CreateOidcProvider=false` if the account already has `token.actions.githubusercontent.com`.

| The stack makes | Limits |
|---|---|
| GitHub's OIDC provider | |
| Role `meridian-e2e` | assumable only by `repo:ZanattaMichael@25074548/meridian-core-intergration-testing@1513319276:environment:cloud-e2e` (the subject GitHub signs for this repository: owner and repository with their ids); one region; `t3.micro`/`t2.micro` only; no Elastic IPs or NAT gateways (internet gateways for the services tier's Fargate task); S3, Lambda, DynamoDB, SQS, SNS, SSM parameters and log groups only `mer-e2e-*`; ECS; IAM roles only `mer-e2e-*` and only with the boundary below; CloudFormation only `aws-cloudformation-*` stacks |
| Policy `meridian-e2e-boundary` | the permissions boundary every role the suite makes must carry: logs, and the suite's own table, parameters, topic and queue |
| Budget `meridian-e2e` | US$5 a month, email at 50%, 80%, 100% forecast |

## Azure

Use a subscription for nothing else if possible. In Azure Cloud Shell, as an Owner:

```sh
git clone https://github.com/ZanattaMichael/meridian-core-intergration-testing
meridian-core-intergration-testing/cloud/azure/bootstrap.sh <subscription-id> eastus you@example.com
meridian-core-intergration-testing/cloud/azure/guardrails.sh <subscription-id> you@example.com
```

| The script makes | Limits |
|---|---|
| Resource group `meridian-e2e` | everything the suite makes goes here |
| App registration `meridian-e2e` with one federated credential | subject `repo:ZanattaMichael@25074548/meridian-core-intergration-testing@1513319276:environment:cloud-e2e`; no client secret |
| Contributor on the group | nothing outside it |
| Providers registered: Network, Storage, Compute, Consumption; for the services tier Web, Logic, OperationalInsights, Insights, AlertsManagement, KeyVault, EventGrid, ServiceBus, App, ManagedIdentity | the identity cannot register them itself. An existing setup: run the script again, or `az provider register --namespace <each> --wait` |

### Spending guardrails

Azure has no hard spending limit on pay-as-you-go subscriptions. `cloud/azure/guardrails.sh` comes
close, on the test group only:

```sh
cloud/azure/guardrails.sh <subscription-id> you@example.com [budget] [guard-location]
cloud/azure/guardrails.sh --what-if <subscription-id> you@example.com   # preview
cloud/azure/guardrails.sh --resume <subscription-id>                   # after the stop fired
```

| Guardrail | What it does |
|---|---|
| Policy `meridian-e2e-allowed-types` | denies any resource type the suite does not create |
| Policy `meridian-e2e-cheap-skus` | denies VMs other than `Standard_B1s`, storage other than `Standard_LRS`, App Service plans other than `Y1`, Service Bus other than Basic |
| Budget `meridian-e2e-guard` | default 5 a month in the billing currency; email at 50% actual and 100% forecast |
| Stop switch | at 100% actual, the Logic App `meridian-e2e-stop-switch` (group `meridian-e2e-guard`) assigns `meridian-e2e-budget-stop`, which denies anything new in `meridian-e2e`, then deploys an empty template to `meridian-e2e` in Complete mode, which deletes every resource in it. The group, its roles and its policies stay |

- The switch's identity has Contributor and Resource Policy Contributor on `meridian-e2e` only, plus
  read on policy definitions. It cannot change anything else.
- Azure reports costs hours late, so spend can pass the budget before the switch fires. Deletes are
  never denied: destroys and `sweep.yml` keep working while stopped.
- The budget fires once a month. To resume in the same month, raise the budget or accept that the
  switch will not fire again until the next month.
- A new resource type or SKU in an Azure document: add it to the lists at the top of
  `cloud/azure/guardrails/main.bicep` and run the script again, or the run is denied with
  `RequestDisallowedByPolicy`.
- Not covered: Container Apps sizes, Log Analytics ingestion (each workspace sets a 0.1 GB daily
  cap), disk sizes, regions.

## Google Cloud

Make a project for nothing else, linked to a billing account. In Cloud Shell, as Owner:

```sh
git clone https://github.com/ZanattaMichael/meridian-core-intergration-testing
meridian-core-intergration-testing/cloud/gcp/bootstrap.sh <project-id> us-central1
```

| The script makes | Limits |
|---|---|
| APIs: Compute, Storage, Cloud Asset, IAM Credentials, STS, Resource Manager; for the services tier Cloud Functions, Cloud Build, Cloud Run, Artifact Registry, Pub/Sub, Secret Manager, BigQuery, Logging, Eventarc | Cloud Asset is what the tag sweep searches |
| Service account `meridian-e2e` | network admin, security admin, instance admin, storage admin, asset viewer; for the services tier Cloud Functions developer, Cloud Run admin, Artifact Registry admin, Pub/Sub admin, Secret Manager admin, BigQuery data owner, logs config writer, and ID tokens for itself |
| Workload Identity pool `github`, provider `meridian-e2e` | condition: this repository **and** environment `cloud-e2e` |

Then **Billing → Budgets & alerts → Create budget**: scope the project, US$5, alerts at 50%, 80%,
100%. Keep `GCP_REGION` in `us-west1`, `us-central1` or `us-east1` for the free `e2-micro`.

## Checking

| Run | Result |
|---|---|
| credentials workflow, all `ok` | ready |
| `skipped: secrets not set: ...` | add the named secrets to `cloud-e2e` |
| `identity` FAIL, or `AADSTS700213` | the federation subject does not match the one GitHub signs, which the error names: re-run the bootstrap, or set the credential's subject to it |
| a permission or API FAIL | rerun the bootstrap, or grant what the detail names |
