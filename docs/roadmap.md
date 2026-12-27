# Roadmap

| Phase | What | Waits on |
|---|---|---|
| 1 (this) | Free tier on AWS, Azure, Google Cloud through every IaC target that compiles the common types; VMs weekly; probe + PostgreSQL on kind; sweeps; docs | the owner's cloud setup ([cloud setup](cloud-setup.md)) |
| 2 | The probe on the cloud VMs: cloud-init installs it, runs `check` against itself and a database, and prints the report to the serial console, which the job reads (`get-console-output`, boot diagnostics, `get-serial-port-output`). Internal only | a `userData` param on the common `vm` type, or native types beside it |
| 2 | Docker and Podman targets: the probe and PostgreSQL by Compose and Quadlet on the runner | |
| 2 | Configuration management (Ansible, Salt, Puppet/OpenVox, Chef) on the VMs over SSH | a private path in: AWS SSM, Azure Bastion developer SKU, Google IAP TCP forwarding (free), or public addresses later |
| 3 | Managed databases on free offers (RDS `db.t4g.micro` 12 months, Azure SQL Database free offer) used by the probe | Meridian types or native types for them, and sweep deletes for them |
| 3 | Managed Kubernetes (GKE zonal cluster: control plane free for one; AKS free tier control plane) with Helm | budget for nodes |
| 3 | Pulumi on AWS and Azure (local file backend) | |
| 3 | Fault catalogue on real targets: break a cell and expect `meridian diagnose` to name it | meridian-core issue 237's real-target faults |
| 3 | Public addresses, behind a firewall rule for the runner's address | owner decision |

## meridian-core gaps found

| Gap | Effect here | Worked around by |
|---|---|---|
| `lab sweep --by-tag --provider azure` takes only a client secret | the suite signs in by federation only | `scripts/sweep-azure.sh` with the job's `az` sign-in |
| `meridian lint` refuses `tags` on common types that `compile` accepts | explicit tags fail lint | relying on the lab's own tags |
| Google Cloud networks, subnets and firewalls take no labels | the tag sweep cannot find them | `scripts/sweep-gcp-networks.sh` by name |
| Probes (meridian-core issue 223) | Meridian cannot call an HTTP endpoint in `verify` | the check Job inside the apply; the probe's schema is ready for 223 to read |
