# Design

## The cells

A **cell** is one lifecycle case of a `Test` file, run by `meridian lab run`:

```
provision (meridian apply) → verify (expect, assert, a second plan that changes nothing) → destroy → sweep
```

Destroy always runs. A failed cell is run once more; one that then passes is reported `flaky`.
The run then sweeps its own state, and the workflow sweeps the cloud by tag.

| Tier | Lab | Cloud | Targets | Resources | Schedule |
|---|---|---|---|---|---|
| local | `labs/local/kubernetes.lab.yaml` | kind on the runner | kubernetes | PostgreSQL, two probes, the check Job | every pull request, nightly |
| free | `labs/free/aws.lab.yaml` | AWS | terraform, opentofu, cloudformation | VPC, private subnet, security group, S3 bucket | nightly (against `nightly`) |
| free | `labs/free/azure.lab.yaml` | Azure | terraform, opentofu, bicep, arm | virtual network, subnet, NSG, storage account | nightly |
| free | `labs/free/gcp.lab.yaml` | Google Cloud | terraform, opentofu | VPC network, subnet, firewall rules, bucket | nightly |
| compute | `labs/compute/aws.lab.yaml` | AWS | terraform, cloudformation | the free set + a `t3.micro` VM | Sundays (against `latest`), on demand |
| compute | `labs/compute/azure.lab.yaml` | Azure | terraform, bicep | the free set + a `Standard_B1s` VM | Sundays, on demand |
| compute | `labs/compute/gcp.lab.yaml` | Google Cloud | terraform | the free set + an `e2-micro` VM | Sundays, on demand |

The cloud documents use only Meridian's
[common infrastructure types](https://github.com/ZanattaMichael/meridian-core/blob/main/docs/reference/dsl/common-infrastructure-types.md)
(`network`, `subnet`, `firewall`, `objectStore`, `vm`), so the same environment is proved on
every IaC target that compiles it.

## What a cell proves

| Phase | Proves |
|---|---|
| provision | the document compiles for the target, the plugin drives the real tool, the cloud accepts it |
| verify | each output is set (`network_id`, `store_id`; `vm_id`, a `private_address` in the subnet) and a second plan reports no drift |
| destroy | the target's destroy removes everything it made |
| sweep | nothing tagged with the run is left in the cloud |

The local tier also proves the deployment *works*: the probe application checks PostgreSQL,
its filesystem, DNS, its configuration and its upstream service, and the check Job fails the
apply unless every required case passes ([probe](probe.md)).

## Internal only

| Cloud | How |
|---|---|
| AWS | subnets have no `public: true`, so no internet gateway or route; no `address`. The role is denied `AllocateAddress`, `CreateInternetGateway` and `CreateNatGateway` |
| Azure | no `address`; NSG allows SSH only from the network's own range |
| Google Cloud | no `address`, so no external IP; egress allowed only to the network's own range |
| Kubernetes | every Service is `ClusterIP`; the compile case refuses `LoadBalancer` and `NodePort` |

## Names and tags

Every name carries the cell's run id (`meridian.run.id`, such as `l3f9a2c1d-2`): `mer-<run>-net`,
`mer-e2e-<run>` buckets, `mer<run>` Azure storage accounts. Meridian's lab adds
`meridian-lab-run`, `meridian-lab-cell` and `meridian-lab-expires` to every resource whose cloud
takes tags.

| Left behind by | Removed by |
|---|---|
| a destroy that failed | the lab run's own sweep of its state directory |
| a killed job (state lost) | `scripts/sweep.sh CLOUD RUN` after the run, by tag |
| anything else | `sweep.yml` every 6 hours: everything past `meridian-lab-expires` |
| Google Cloud networks, subnets, firewalls (take no labels) | `scripts/sweep-gcp-networks.sh`, by the `mer-<run>-` name |
| Azure (Meridian's tag sweep needs a client secret) | `scripts/sweep-azure.sh`, by tag, with the job's federated `az` sign-in |

## Values from secrets

Documents read cloud values with `env()` and an offline fallback, so they compile on a pull
request with no secret:

| Variable | Set from | Fallback (compile only) |
|---|---|---|
| `E2E_AWS_REGION` | `AWS_REGION` | `us-east-1` |
| `E2E_AZURE_RESOURCE_GROUP` | `AZURE_RESOURCE_GROUP` | `meridian-e2e` |
| `E2E_AZURE_LOCATION` | `AZURE_LOCATION`, else the group's location | `eastus` |
| `E2E_GCP_PROJECT` | `GCP_PROJECT_ID` | `meridian-e2e` |
| `E2E_GCP_REGION` | `GCP_REGION` | `us-central1` |
| `E2E_SSH_PUBLIC_KEY` | a key made per job, thrown away after | a placeholder key |
| `E2E_DB_PASSWORD` | `openssl rand` per job, masked; read by Meridian's `env` secret provider | none |
| `E2E_PROBE_IMAGE` | the image the job built | `ghcr.io/zanattamichael/meridian-probe:latest` |

`.github/actions/cloud-login` signs in and exports them.
