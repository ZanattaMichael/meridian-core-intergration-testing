# Coverage

Every Meridian target (all 18 plugins) and where it runs against the real tool. **Local** runs
on GitHub's runners on every pull request and nightly, and costs nothing. **Cloud** runs once the
owner has set up the accounts ([cloud setup](cloud-setup.md)); until then those jobs skip with a
notice.

Where a target deploys the probe, Meridian also reads its report in verify and checks every
case by name (**+ cases** below; [probe](probe.md#how-meridian-checks-each-case)). Docker,
Kubernetes and the Ansible host also require the command-injection cases.

| Target | Live where | What it deploys | How it is proved | Status |
|---|---|---|---|---|
| ansible | local (Ubuntu runner, over SSH); cloud: the AWS and Google Cloud VMs over the private route, the Azure VM over its public address (job's /32 only) | PostgreSQL, the probe as a systemd service | the probe's `check` inside the apply; **+ cases** | local: ready; cloud: waits on accounts |
| arm | cloud: Azure free tier | network, subnet, NSG, storage account | outputs, a second plan with no change, destroy, sweep | waits on accounts |
| bicep | cloud: Azure free and compute | the free set, + a `Standard_B1s` VM | as arm | waits on accounts |
| chef | local (Cinc Client 18) | PostgreSQL, the probe | the probe's `check` inside the apply; **+ cases** | ready |
| cloud-init | local: an Ubuntu 24.04 cloud image booted in QEMU | PostgreSQL, the probe, on first boot | `cloud-init schema` on plan; the boot reports no error and the probe's `check` passed | ready; not a lab cell (a lifecycle case refuses a target that cannot destroy) |
| cloudformation | cloud: AWS free and compute | VPC, subnet, security group, S3; + a `t3.micro` VM | outputs, no drift, destroy, sweep | waits on accounts |
| docker | local (Compose) | PostgreSQL, the probe | the probe's `check` as the healthcheck; the apply waits for healthy; **+ cases** | ready (passed locally) |
| dsc | local (Windows runner): DSC v2 through DscPipelineRunner, DSC v3; cloud: DSC v3 on a Windows Server 2025 VM on AWS, over a PowerShell session on SSH | an environment variable, registry values | provision, no drift, destroy | local: v3 passes, v2 destroy of a registry value fails, a known failure ([#412](https://github.com/ZanattaMichael/meridian-core/issues/412)); cloud: waits on accounts |
| helm | local (kind) | PostgreSQL, the probe, as one release | the probe's `check` as the readiness probe; the release waits; **+ cases** | ready |
| kubernetes | local (kind) | PostgreSQL, two probes, the check Job | the Job inside the apply (dependsOn waves); **+ cases** | ready; drift on the Secret is a known failure ([#407](https://github.com/ZanattaMichael/meridian-core/issues/407)) |
| opentofu | cloud: all three free tiers | the free set | outputs, no drift, destroy, sweep | waits on accounts |
| openvox | local (gem) | PostgreSQL, the probe | the probe's `check` inside the apply; **+ cases** | ready |
| packer | local (Docker builder) | an Alpine image of the probe | the probe serves and passes `check` inside the build; the image runs | ready; not a lab cell (cannot destroy) |
| podman | local (Quadlet, system scope) | PostgreSQL, the probe | a oneshot check unit; its start fails the apply unless `check` passes; **+ cases** | ready |
| pulumi | local (random provider, file backend); cloud: AWS and Azure free tier | random values; the free set | outputs, no drift, destroy | local: ready; cloud: waits on accounts |
| puppet | local (gem) | PostgreSQL, the probe | the probe's `check` inside the apply; **+ cases** | ready |
| salt | local (salt-call, masterless) | PostgreSQL, the probe | the probe's `check` inside the apply; **+ cases** | provision and drift pass; destroy fails, a known failure ([#411](https://github.com/ZanattaMichael/meridian-core/issues/411)) |
| terraform | cloud: all three free and compute tiers | the free set; + a VM each | outputs, no drift, destroy, sweep; Ansible on the VM | waits on accounts |

## Services tier

Cloud services beyond networks and VMs, each one called and its answer checked against what
Meridian worked out from the same data (`tests/<cloud>/services.test.yaml`, `tier: services`).
Every endpoint is private, or open to the job's own address only.

| Cloud | Document | Deploys | Called, and checked |
|---|---|---|---|
| Azure | `terraform-functions` | Function App (Windows consumption) with a JavaScript function, Key Vault and a user-assigned identity, Log Analytics + Application Insights + a diagnostic setting, Logic App, Event Grid topic feeding a storage queue, Service Bus namespace and queue | the function's sum, product, extremes, upper case and SHA-256 equal Meridian's; it read the Key Vault secret through its identity (hash equal); the Logic App's own expression functions (`add`, `mul`, `concat`, `toUpper`, `length`); Event Grid took a CloudEvent |
| Azure | `terraform-containers` | Container Apps environment (logs to Log Analytics); the probe with PostgreSQL beside it, internal; a second probe that calls it, open to the job only | the report: every case passes, including the database round trip and the call between apps |
| Azure | `bicep-services` | Log Analytics, Application Insights, Service Bus, Event Grid, storage queue, identity | properties Azure fills in; Bicep's `toUpper`, `base64`, `length` and `uniqueString` equal Meridian's `upper`, `base64Encode`, `length` |
| AWS | `terraform-functions` | Lambda (Python, arm64) with its role, DynamoDB, SQS fed by SNS, an SSM parameter, a log group | invoked through the Lambda API: sum, product, extremes, upper case and SHA-256 equal Meridian's; it read back the parameter Meridian wrote, round-tripped DynamoDB and published to SNS |
| AWS | `cloudformation-functions` | Lambda written inline, a custom resource CloudFormation calls it through, DynamoDB, SQS, SSM | the custom resource's attributes (`Fn::GetAtt`) equal Meridian's sum and the hand-worked product, extremes and hash |
| AWS | `terraform-containers` | ECS Fargate: the probe with PostgreSQL beside it | the probe's `check` as its health check; the apply waits for a healthy task |
| Google Cloud | `terraform-functions` | Cloud Function (2nd gen, Python), Secret Manager, Pub/Sub topic and subscription, BigQuery dataset and table, log-based metric | called with an ID token: the same answers, the secret's hash, a Pub/Sub publish |
| Google Cloud | `terraform-containers` | Cloud Run: the probe with PostgreSQL as a sidecar, images through Artifact Registry remote repositories | the report, with an ID token: every case passes |
| local | `local/expressions` | Terraform's `terraform_data` only, on the runner | 45 values from Meridian's functions (numbers, text, lists, maps, networks, versions, paths, encodings, conditions) read back from Terraform's state against literals |

Status: Azure waits on the owner registering the services' resource providers; AWS and Google
Cloud wait on accounts. Every document compiles and passes `terraform validate` or `cfn-lint`.

## Clusters tier

A managed Kubernetes cluster and a deployment to it in one `meridian apply`
(`tests/<cloud>/clusters.test.yaml`, `tier: clusters`, meridian-core issue 438). The
`kubernetes` document names the cluster in `spec.endpoint` (`from: infrastructure`); Meridian
reads its address and certificate authority from the cluster's apply and writes a kubeconfig
with no token, whose user mints one as the job's own cloud identity. Nothing is copied.

| Cloud | Document | Deploys | Checked |
|---|---|---|---|
| AWS | `terraform-cluster` | EKS (public API, one `t3.small` node, two public subnets), then a namespace and a ConfigMap through `aws eks get-token` | the ConfigMap read back from the cluster; a second plan with no change on both; destroy |
| Google Cloud | `terraform-cluster` | zonal GKE (one `e2-small` node), then the same through `gke-gcloud-auth-plugin` | as AWS |

Azure has no clusters cell: the test group's policy allows no `managedClusters`, and
`kubelogin` in a job needs the federated token in a file (`AZURE_FEDERATED_TOKEN_FILE`).

Status: on demand only (`tier: clusters`, never in `all`): clusters are billed by the hour.
Before a first run, the AWS role needs EKS, the cluster and node IAM roles, and `t3.small`;
the Google service account needs Kubernetes Engine admin and the Kubernetes Engine API. Both
documents compile; neither has run live.

## Not yet tested live

| What | Why | Next |
|---|---|---|
| Salt, Puppet, OpenVox, Chef on cloud VMs | the VMs have no internet to install the agents | packages copied over the tunnel, or an image with them (Packer) |
| Remote DSC over WinRM, and DSC v2 remotely | DscPipelineRunner's SSH target takes DSC v3 only; WinRM is not reachable through EC2 Instance Connect (ports 22 and 3389 only) | a WinRM route, if wanted |
| Managed databases, managed Kubernetes | see the [roadmap](roadmap.md) | |
