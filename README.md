# meridian-core-intergration-testing

Live end-to-end tests for [Meridian](https://github.com/ZanattaMichael/meridian-core): a chosen
Meridian version provisions, verifies and destroys real environments on AWS, Azure, Google Cloud
and Kubernetes, and a probe application proves the deployments work. Runs on its own schedule or
when meridian-core asks for a version to be tested.

[![validate](https://github.com/ZanattaMichael/meridian-core-intergration-testing/actions/workflows/validate.yml/badge.svg)](https://github.com/ZanattaMichael/meridian-core-intergration-testing/actions/workflows/validate.yml)
[![end-to-end](https://github.com/ZanattaMichael/meridian-core-intergration-testing/actions/workflows/e2e.yml/badge.svg)](https://github.com/ZanattaMichael/meridian-core-intergration-testing/actions/workflows/e2e.yml)

| | |
|---|---|
| What it tests | [docs/design.md](docs/design.md) |
| Every target, and where it runs live | [docs/coverage.md](docs/coverage.md) |
| Setting up AWS, Azure and Google Cloud | [docs/cloud-setup.md](docs/cloud-setup.md) |
| What it costs and how cost is held down | [docs/costs.md](docs/costs.md) |
| Running it: here, locally, from meridian-core | [docs/running.md](docs/running.md) |
| The probe application and its result schema | [docs/probe.md](docs/probe.md) |
| Adding a test | [docs/adding-tests.md](docs/adding-tests.md) |
| What comes next | [docs/roadmap.md](docs/roadmap.md) |

## Layout

| Path | Holds |
|---|---|
| `environments/<cloud>/` | Meridian documents, one per cloud, target and tier |
| `environments/windows/` | The Windows VM on AWS and the Ansible + DSC documents that configure it |
| `environments/{hosts,containers,kubernetes,local}/` | Documents that run on the runner: CM tools and DSC, Docker, Podman, Packer, Helm, Kubernetes, Pulumi, cloud-init |
| `tests/<group>/` | `Test` files: an offline compile case, and a lifecycle (or plan) case per target |
| `labs/<tier>/` | `Lab` files the workflows run: `free`, `compute`, `windows`, `services`, `clusters` (on demand), `local` |
| `probe/` | The probe application (Rust) and its container image |
| `schemas/` | The probe's result schema, `meridian-probe/v1` |
| `cloud/` | One-time setup for each cloud: OIDC federation, scoped roles, budgets |
| `scripts/` | Sweeps, credential checks, log collection |
| `.github/workflows/` | `validate`, `hosts` (every target on the runner), `end-to-end`, `credentials`, `sweep`, `probe-image`, `docs` |

## Rules

- Every cloud value (account, subscription, project, role, region) is a GitHub secret of the
  `cloud-e2e` environment. Nothing cloud-specific is committed.
- Sign-in is OIDC federation only: no access keys, client secrets or passwords.
- Everything is internal: no load balancers or internet gateways. VMs are reached through the
  cloud's identity-based tunnel (EC2 Instance Connect Endpoint, IAP). The one exception, by the
  owner's choice: the Azure compute VM has a public address that only the running job's own
  address can reach on SSH.
- Free tier first; VMs run in the `compute` tier, weekly or on demand.
- Every resource carries the lab's run and expiry tags and is swept by tag after every run and
  every six hours.
- Cloud jobs never run on `pull_request` (the repository is public).
