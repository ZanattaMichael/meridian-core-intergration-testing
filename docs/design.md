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
| local | `labs/local/kubernetes.lab.yaml` | kind on the runner | kubernetes, helm | PostgreSQL, two probes, the check Job; the same as one Helm release | every pull request, nightly |
| local | `labs/local/host-<tool>.lab.yaml` | the runner (Ubuntu) | ansible, salt, puppet, openvox, chef | PostgreSQL, the probe as a systemd service, its check | every pull request, nightly |
| local | `labs/local/host-dsc.lab.yaml` | the runner (Windows) | dsc (v2, v3) | an environment variable, registry values | every pull request, nightly |
| windows | `labs/windows/aws.lab.yaml` | AWS | terraform, then ansible, then dsc (v3, SSH) | a Windows Server 2025 `t3.micro` with no public address; Ansible copies PowerShell 7, `dsc` and the modules over EC2 Instance Connect; DSC applies a registry value over a PowerShell session on SSH | Sundays (`latest`), on demand |
| local | `labs/local/containers-<tool>.lab.yaml` | the runner | docker, podman | PostgreSQL and the probe by Compose and Quadlet | every pull request, nightly |
| local | `labs/local/pulumi.lab.yaml` | the runner | pulumi | the random provider, file backend | every pull request, nightly |
| local | `hosts.yml` jobs `packer`, `cloud-init` | the runner, QEMU | packer, cloud-init | an image of the probe proved in the build; the probe on an Ubuntu cloud image's first boot | every pull request, nightly |
| free | `labs/free/aws.lab.yaml` | AWS | terraform, opentofu, cloudformation, pulumi | VPC, private subnet, security group, S3 bucket | nightly (against `nightly`) |
| free | `labs/free/azure.lab.yaml` | Azure | terraform, opentofu, bicep, arm, pulumi | virtual network, subnet, NSG, storage account | nightly |
| free | `labs/free/gcp.lab.yaml` | Google Cloud | terraform, opentofu | VPC network, subnet, firewall rules, bucket | nightly |
| compute | `labs/compute/aws.lab.yaml` | AWS | terraform + ansible, cloudformation | the free set + a `t3.micro` VM; Ansible installs the probe over EC2 Instance Connect Endpoint | Sundays (against `nightly` until a release reads `verify.endpoints`), on demand |
| compute | `labs/compute/azure.lab.yaml` | Azure | terraform + ansible, bicep | the free set + a `Standard_B1s` VM; Ansible installs the probe over a public address open to the job only | Sundays, on demand |
| compute | `labs/compute/gcp.lab.yaml` | Google Cloud | terraform + ansible | the free set + an `e2-micro` VM; Ansible installs the probe over IAP | Sundays, on demand |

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

Every probe deployment also proves it *works*. The probe checks PostgreSQL, its filesystem,
DNS, its configuration and its upstream service, and:

- inside the apply, its own `check` (a Job, a health check, a last resource) fails the apply
  unless every required case passes;
- in verify, Meridian reads the probe's report itself (`verify.endpoints`) and checks every
  case by name, so each case is its own line, JUnit testcase and `lab report` row
  ([probe](probe.md#how-meridian-checks-each-case)).

## Internal only

| Cloud | How |
|---|---|
| AWS | subnets have no `public: true`, so no internet gateway or route; no `address`. The role is denied `AllocateAddress`, `CreateInternetGateway` and `CreateNatGateway` |
| Azure | free tier: no `address`, NSG allows SSH only from the network's own range. Compute (terraform): one `address`, NSG allows SSH from the job's own address (`E2E_RUNNER_CIDR`, a /32) only |
| Google Cloud | no `address`, so no external IP; egress allowed only to the network's own range |
| Kubernetes | every Service is `ClusterIP`; the compile case refuses `LoadBalancer` and `NodePort` |

## Reaching a VM with no public address

Configuration management reaches the compute VMs over SSH through the cloud's own
identity-based tunnel, as the SSH `ProxyCommand` `scripts/ssh-proxy.sh`. The VM has no route to
the internet, so the probe binary is copied from the runner and the VM runs no PostgreSQL.

| Cloud | Route | Cost | Set up by |
|---|---|---|---|
| AWS | EC2 Instance Connect Endpoint, made per run in the subnet (`eice`) | free | `aws ec2-instance-connect open-tunnel`; role allows it (`PrivateRoute`) |
| Google Cloud | IAP TCP forwarding; firewall allows 22 from `35.235.240.0/20` | free | `gcloud compute start-iap-tunnel`; `roles/iap.tunnelResourceAccessor` |
| Azure | a public address, SSH open to the job's own /32 only (owner's choice; Bastion's free SKU has no native client) | the address: about $0.004/hour | the job reads its address from `checkip.amazonaws.com` |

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
| `E2E_PROBE_BINARY` | the binary the job built, copied to VMs and images | `/usr/local/bin/meridian-probe` |
| `E2E_SSH_PRIVATE_KEY` | the private half of the job's key, for Ansible | none |
| `E2E_CLOUD` | the matrix cloud, for `scripts/ssh-proxy.sh` | none |
| `E2E_RUNNER_CIDR` | the Azure job's own public address, as a /32 | `192.0.2.1/32` (a documentation address) |

`.github/actions/cloud-login` signs in and exports them.
