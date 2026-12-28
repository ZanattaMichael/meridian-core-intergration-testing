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

## Not yet tested live

| What | Why | Next |
|---|---|---|
| Salt, Puppet, OpenVox, Chef on cloud VMs | the VMs have no internet to install the agents | packages copied over the tunnel, or an image with them (Packer) |
| Remote DSC over WinRM, and DSC v2 remotely | DscPipelineRunner's SSH target takes DSC v3 only; WinRM is not reachable through EC2 Instance Connect (ports 22 and 3389 only) | a WinRM route, if wanted |
| Managed databases, managed Kubernetes | see the [roadmap](roadmap.md) | |
