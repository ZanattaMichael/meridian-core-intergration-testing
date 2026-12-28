# The probe application

`meridian-probe` is a small service (Rust, a 2 MB static binary in a `scratch` image) that checks
itself and what it depends on. Each check is a **case**, served at its own endpoint and answered in
a fixed schema, so a pipeline (or a Meridian Job) can prove a deployment works, not only that it
was created.

## Endpoints

| Path | Answers | Status |
|---|---|---|
| `GET /healthz` | `ok` | `200` while the process runs |
| `GET /readyz` | the `database` case | `200` on pass or skip, `503` otherwise |
| `GET /v1/cases` | each case's id, description and path | `200` |
| `GET /v1/cases/{id}` | one case result | `200` pass/skip, `503` fail/error, `404` no such case |
| `GET /v1/report` | every case, as a report | `200` when it passes, `503` otherwise |
| `GET /v1/schema` | the JSON Schema | `200` |

## Cases

Every setting is an environment variable. A case whose setting is missing reports `skip`; the
`check` command's `--require` turns a skip of a case the deployment needs into a failure.

| Case | Setting | Passes when |
|---|---|---|
| `process` | | always: pid, uptime, OS, platform, instance |
| `config` | `PROBE_EXPECT_ENV_<NAME>=<value>` | each variable `<NAME>` holds `<value>`. Values are never reported |
| `filesystem` | `PROBE_DATA_DIR` | a file is written, read back and removed there |
| `dns` | `PROBE_DNS_NAMES=a,b` | each name resolves |
| `database` | `PROBE_DATABASE_URL` (PostgreSQL, `host=... user=... password=...` or a URL) | a table is created if missing, and a row written, read back and deleted. Reports the server version, never the URL |
| `dependencies` | `PROBE_DEPENDENCIES=name=http://host:port/path,...` | each answers `2xx`. Point it at another probe's `/v1/report` to chain services |

| Other setting | Default |
|---|---|
| `PROBE_LISTEN` | `0.0.0.0:8080` |
| `PROBE_SERVICE_NAME` | `meridian-probe` |
| `PROBE_PLATFORM` | `unknown` (`kubernetes`, `docker`, `vm`) |
| `PROBE_INSTANCE` | `HOSTNAME`, else `/etc/hostname` |

## The schema: `meridian-probe/v1`

[`schemas/probe-report.schema.json`](https://github.com/ZanattaMichael/meridian-core-intergration-testing/blob/main/schemas/probe-report.schema.json)
(JSON Schema 2020-12). `validate` checks a live report and case against it on every pull request.

```json
{
  "schema": "meridian-probe/v1",
  "service": {"name": "probe-api", "version": "0.1.0", "instance": "probe-api-7d9c-x2", "platform": "kubernetes", "startedAt": "2026-12-27T04:21:23Z"},
  "checkedAt": "2026-12-27T04:22:10Z",
  "status": "pass",
  "summary": {"total": 6, "pass": 5, "fail": 0, "skip": 1, "error": 0},
  "cases": [
    {"schema": "meridian-probe/v1", "id": "database", "description": "PostgreSQL at PROBE_DATABASE_URL takes a write and gives it back",
     "status": "pass", "durationMs": 32, "message": "a row was written, read back and removed",
     "details": {"serverVersion": "17.12", "connectMs": 27}}
  ]
}
```

| `status` | Means |
|---|---|
| `pass` | checked, as expected |
| `fail` | checked, wrong |
| `skip` | not configured for this deployment |
| `error` | could not check |

A report is `pass` when no case is `fail` or `error`. A change to the shape is a new schema
version (`meridian-probe/v2`), never an edit of v1.

## Interrogating it

```console
$ meridian-probe check --url http://probe-api:8080 --require database,dns --wait 180 --junit probe.xml --out report.json
probe-api 0.1.0 on probe-api-7d9c-x2 (kubernetes): 5 of 6 cases passed, 1 skipped
  pass   process       running
  pass   config        1 variables as expected
  pass   filesystem    written, read back and removed
  pass   dns           1 of 1 names resolved
  pass   database      a row was written, read back and removed
  skip   dependencies  PROBE_DEPENDENCIES is not set
ok
```

It exits `0` only when the report passes and every `--require`d case passed; `--wait` keeps asking
until then. `--junit` writes one testcase per case.

`meridian-probe report --url URL [--wait SECONDS]` prints the report JSON whatever its cases say,
and exits `0` when a report came back: for a reader that judges it itself.

## How Meridian checks each case

Each lifecycle case that deploys the probe reads its report in verify
([`verify.endpoints`](https://github.com/ZanattaMichael/meridian-core/blob/main/docs/reference/testing.md#endpoints))
and checks every case by name. A failed `database` case fails verify as
`endpoint probe-api: case database failed: ...`, and is its own JUnit testcase
(`<case>: verify: probe-api/database`) and `lab report` row. Assertions read the report, such as
`endpoints['probe-api'].service.platform == 'kubernetes'`.

Nothing is public, so Meridian asks from where the probe can be reached:

| Deployment | Endpoint | Required cases |
|---|---|---|
| hosts (ansible, chef, salt, puppet, openvox) | `url: http://127.0.0.1:8080/v1/report` on the runner | process, config, filesystem, dns, database |
| docker | `url:` the `api_url` output (`127.0.0.1` port published by Compose) | process, config, filesystem, dns, database |
| podman | `sudo podman exec probe-api /meridian-probe report` | process, config, filesystem, dns, database |
| kubernetes | `kubectl exec deploy/probe-api` and `deploy/probe-web`, `-- /meridian-probe report` | api: process, config, filesystem, dns, database; web: process, dependencies |
| helm | `kubectl exec deploy/probe-api -- /meridian-probe report` | process, config, filesystem, dns, database |
| cloud VMs (terraform + ansible) | `scripts/vm-report.sh HOST USER`: SSH with the run's key, through `ssh-proxy.sh` on AWS and Google Cloud | process, config, filesystem, dns |

The Docker, Kubernetes and Ansible host cases also read an `injection` endpoint:
`scripts/injection-report.sh` given `data.hostile`, a value in which `;`, `&&`, `$(...)`, backticks
and `|` would each run `touch /tmp/meridian-pwned` if a shell read it. Its cases `one-argument`,
`payload-intact` and `no-command-ran` are required beside every probe case, so the lab fails if
Meridian ever passes a placed value through a shell. `payload-intact` is the one that cannot be
raced: a shell would split or expand the value before the script starts.

Packer and cloud-init are not lifecycle cases (they cannot destroy), so only their in-build and
first-boot `check` proves them.

The check inside the apply stays: it orders the deployment (the web probe after the api) and
fails fast.

## On Kubernetes

`environments/kubernetes/probe.yaml` deploys PostgreSQL, `probe-api` (2 replicas, uses the
database), `probe-web` (depends on `probe-api`) and the `probe-check` Job, all `ClusterIP`.
`dependsOn` makes Meridian apply in waves and wait for each, so the apply fails when the Job
fails. The database password comes from Meridian's `env` secret provider (`E2E_DB_PASSWORD`,
made per run) into a `v1/Secret`, and nowhere else.

## Building

```sh
cd probe && cargo test                     # PROBE_TEST_DATABASE_URL=... adds the real-database test
docker build -f probe/Dockerfile -t meridian-probe:dev .   # from the repository root
```
