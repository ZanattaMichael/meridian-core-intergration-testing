# Roadmap

| Phase | What | Waits on |
|---|---|---|
| 1 (this) | Every target live: CM tools, DSC, containers, Helm, Packer, cloud-init and Pulumi on the runners; the IaC targets on the free tiers; VMs weekly with Ansible (AWS and Google Cloud over a private route, Azure over a public address open to the job only); DSC v3 on a Windows VM on AWS over SSH ([coverage](coverage.md)) | the owner's cloud setup ([cloud setup](cloud-setup.md)) |
| 2 | The other CM tools on cloud VMs | packages copied over the tunnel, or a Packer-built image |
| 3 | Managed databases on free offers (RDS `db.t4g.micro` 12 months, Azure SQL Database free offer) used by the probe | Meridian types or native types for them, and sweep deletes for them |
| 3 | Managed Kubernetes (GKE zonal cluster: control plane free for one; AKS free tier control plane) with Helm | budget for nodes |
| 3 | Fault catalogue on real targets: break a cell and expect `meridian diagnose` to name it | meridian-core issue 237's real-target faults |
| 3 | Public addresses, behind a firewall rule for the runner's address | owner decision |

## meridian-core gaps found

| Gap | Effect here | Worked around by |
|---|---|---|
| `lab sweep --by-tag --provider azure` takes only a client secret | the suite signs in by federation only | `scripts/sweep-azure.sh` with the job's `az` sign-in |
| `meridian lint` refuses `tags` on common types that `compile` accepts | explicit tags fail lint | relying on the lab's own tags |
| Google Cloud networks, subnets and firewalls take no labels | the tag sweep cannot find them | `scripts/sweep-gcp-networks.sh` by name |
| A lifecycle case refuses a target that cannot destroy (packer, cloud-init) | they are not lab cells | `meridian test` plan cases plus `meridian apply` in the `packer` and `cloud-init` jobs |
| A Kubernetes Secret with `stringData` always plans as an update ([#407](https://github.com/ZanattaMichael/meridian-core/issues/407)) | the kubernetes cell's drift check fails | `known-failures.json`, for that one resource |
| Salt destroy applies `<sls>.destroy`, which Salt reads as a directory ([#411](https://github.com/ZanattaMichael/meridian-core/issues/411)) | the salt cell's destroy fails | `known-failures.json` with `destroyMayFail` (the runner is thrown away) |
| DSC v2 destroy of a `PSDscResources/Registry` resource fails ([#412](https://github.com/ZanattaMichael/meridian-core/issues/412)) | the dsc v2 cell's destroy fails | as above |
| Terraform and OpenTofu refused `data.http` (a data source named as its provider) | the services tier cannot call its endpoints | fixed in [meridian-core#423](https://github.com/ZanattaMichael/meridian-core/pull/423); until a release has it, the services documents compile only on `nightly` or a `ref:` build (as `verify.endpoints` does) |
| `meridian lint` refused CloudFormation `Custom::<Name>` types that `compile` accepts | lint fails on a `Custom::` resource | `AWS::CloudFormation::CustomResource`, which both accept; fixed in the same pull request |
| `verify.endpoints` is in no release yet ([meridian-core #424](https://github.com/ZanattaMichael/meridian-core/pull/424)) | `latest` cannot read the tests | `validate`, `hosts` and the Sunday run use `nightly`; back to `latest` with 0.3.0 |
