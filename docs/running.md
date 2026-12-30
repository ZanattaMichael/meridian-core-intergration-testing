# Running

## The workflows

| Workflow | When | Does | Secrets |
|---|---|---|---|
| `validate` | every pull request and push | format, lint and compile every environment against `nightly` (and `latest` again once a release reads `verify.endpoints`); the probe's tests against PostgreSQL; the local kind lab; actionlint, shellcheck, docs build and links | none |
| `end-to-end` | nightly (free + local, `nightly`), Sundays (all tiers, services included, `nightly`), manual, `repository_dispatch`, `workflow_call` | the labs for the chosen clouds and tiers, then a sweep of the run | `cloud-e2e` |
| `credentials` | manual, Mondays | signs in to each cloud and checks permissions; creates nothing | `cloud-e2e` |
| `sweep` | every 6 hours, manual | removes everything past its expiry in each cloud | `cloud-e2e` |
| `probe-image` | push to `main` touching `probe/` or `schemas/` | publishes `ghcr.io/zanattamichael/meridian-probe` | `GITHUB_TOKEN` |
| `docs` | push to `main` touching `docs/` | publishes these pages to GitHub Pages | `GITHUB_TOKEN` |

### By hand

Actions → **end-to-end** → Run workflow:

| Input | Values |
|---|---|
| `meridian` | `latest`, `nightly`, a version (`0.2.0`), or `ref:<branch, tag or sha>` to build meridian-core from source |
| `clouds` | any of `local,aws,azure,gcp` |
| `tier` | `free`, `compute`, `windows` (DSC on a Windows VM, AWS), `services` (functions, workflows and the probe as containers), `all`, or `clusters` (a managed Kubernetes cluster and a deployment to it on AWS and Google Cloud; billed by the hour, so never part of `all`) |

Results: the job summary holds each lab's report; the `e2e-<cloud>` artifact holds JUnit, the
`lab run` JSON and `results.json`; `e2e-local` also holds every pod's log.

## From meridian-core

A cloud job must run in this repository, because the clouds trust only this repository's
`cloud-e2e` environment. meridian-core asks for a run with `repository_dispatch`:

```yaml
# in a meridian-core workflow, after a release or nightly is published
- name: Ask for the end-to-end suite
  env:
    GH_TOKEN: ${{ secrets.E2E_DISPATCH_TOKEN }}
  run: |
    gh api repos/ZanattaMichael/meridian-core-intergration-testing/dispatches \
      -f event_type=meridian-e2e \
      -F 'client_payload[meridian]=${{ github.ref_name }}' \
      -F 'client_payload[clouds]=local,aws,azure,gcp' \
      -F 'client_payload[tier]=free'
```

`E2E_DISPATCH_TOKEN` is a fine-grained token with **Contents: read and write** on this repository
only (the dispatches API needs it). `workflow_call` works for the `local` job from any
repository; cloud jobs called that way are refused by the clouds, as intended.

## Locally

Needs Meridian, the target's tool (`terraform`, `tofu`, `aws`, `az`, `gcloud`), and a sign-in.

```sh
curl -fsSL https://github.com/ZanattaMichael/meridian-core/releases/latest/download/install.sh | sh

# offline, no cloud
meridian fmt --check environments
meridian test tests/*/*.test.yaml --case compile

# a cloud: export the E2E_* values the documents read, then run its lab
export E2E_AWS_REGION=us-east-1
meridian lab run labs/free/aws.lab.yaml
meridian lab report --lab aws-free
scripts/sweep.sh aws          # what is past its expiry

# the probe on kind
docker build -f probe/Dockerfile -t meridian-probe:e2e .
kind create cluster --name meridian-e2e && kind load docker-image meridian-probe:e2e --name meridian-e2e
E2E_PROBE_IMAGE=meridian-probe:e2e E2E_DB_PASSWORD="$(openssl rand -hex 24)" \
  meridian lab run labs/local/kubernetes.lab.yaml
```

A local run tags its resources like a CI run, so `sweep.yml` removes what it leaves once expired.
