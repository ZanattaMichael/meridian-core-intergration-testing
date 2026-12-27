## What changes

## Checks

- [ ] `meridian fmt --check environments`, `meridian lint environments` and `meridian test tests/*/*.test.yaml --case compile` pass
- [ ] Nothing public: no `address`, `public: true`, `LoadBalancer` or `NodePort`
- [ ] No cloud value committed: every one is read with `env()` from a `cloud-e2e` secret
- [ ] Docs updated for what changed (`docs/`), and the cost table if it adds a resource
