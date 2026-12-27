# Contributing

See [docs/adding-tests.md](docs/adding-tests.md) for adding an environment, a target or a probe
case, and [docs/running.md](docs/running.md) for running the suite.

- Pull requests run `validate` only. Cloud jobs run from `main` after merge, on a schedule or by
  hand, because only `main` may sign in to a cloud.
- Every change that alters behaviour updates the doc page that describes it.
