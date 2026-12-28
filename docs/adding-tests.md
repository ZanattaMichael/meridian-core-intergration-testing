# Adding tests

## A target or cloud

1. Add `environments/<cloud>/<target>-<tier>.yaml` with `metadata.labels` `cloud`, `target`,
   `tier`. Name every resource with `${{ meridian.run.id }}`. Read cloud values with
   `env('E2E_...', '<offline fallback>')`; add any new variable to
   `.github/actions/cloud-login` and [the table](design.md#values-from-secrets).
2. Add it to `tests/<cloud>/<tier>.test.yaml`: under the compile case's `expect`, and as a
   lifecycle case with `select: target=<target>`, `verify: {drift: none}` and `assert`s on its
   outputs.
3. If it deploys the probe, add `verify.endpoints` to the lifecycle case, so Meridian reads
   every case ([probe](probe.md#how-meridian-checks-each-case)).
4. Nothing public: no `address`, no `public: true`, no `LoadBalancer`.
5. If the cloud's sweep cannot delete a new resource type, extend `scripts/sweep*.sh`.
6. `meridian fmt environments && meridian lint environments && meridian test tests/*/*.test.yaml --case compile`.
7. Update [design](design.md) and [costs](costs.md).

## A probe case

1. Add the case to `CASES` and a function in `probe/src/cases.rs`, with tests.
2. If the result shape changes, add `meridian-probe/v2`; v1 stays as it is.
3. Update [probe](probe.md).

## Docs

Every pull request that changes behaviour updates the page that describes it. `validate` builds
these pages with `mkdocs --strict` and checks every link.
