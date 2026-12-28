# Meridian end-to-end suite

A chosen Meridian release, nightly or source build deploys real environments with each of its
targets, checks them, destroys them and sweeps what is left.

```mermaid
flowchart LR
  core[meridian-core<br/>release / nightly / PR] -- repository_dispatch --> e2e
  sched[schedule / manual] --> e2e
  subgraph e2e [end-to-end workflow]
    plan --> local[local: kind]
    plan --> aws & azure & gcp
  end
  aws & azure & gcp -- OIDC --> clouds[(AWS / Azure / Google Cloud<br/>free tier, private networks)]
  local --> probe[probe app + PostgreSQL<br/>interrogated by Meridian]
  e2e --> report[JUnit + lab report<br/>job summary]
  sweep[sweep every 6 h] --> clouds
```

| Page | |
|---|---|
| [Design](design.md) | Tiers, what each cell proves, the matrix |
| [Cloud setup](cloud-setup.md) | One-time setup per cloud and the secrets |
| [Costs](costs.md) | Free tier limits, what costs, guards |
| [Running](running.md) | Workflows, locally, from meridian-core |
| [Probe](probe.md) | The test application, its endpoints and schema |
| [Adding tests](adding-tests.md) | A new environment, target or probe case |
| [Roadmap](roadmap.md) | Next phases and the meridian-core gaps they wait on |
