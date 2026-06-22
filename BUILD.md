# BUILD checklist

Work top to bottom. Each area has phases (do them in order) and a definition of done.
Boxes render as checkboxes on GitHub.

---

## Phase 0 — Prerequisites (once)

- [ ] NixOS host (or Nix with flakes: `experimental-features = nix-command flakes`)
- [ ] Import `nixos/configuration-snippet.nix` into `configuration.nix`, then
      `sudo nixos-rebuild switch`
  - [ ] Docker enabled
  - [ ] `nix-ld` enabled (OpenTofu provider binaries need it)
  - [ ] inotify sysctls raised
  - [ ] your user is in the `docker` group (re-login afterwards)
- [ ] `direnv allow` (or `nix develop`) resolves the flake — **first run needs network**
      to fetch nixpkgs and create `flake.lock`
- [ ] Replace placeholders: `OWNER` in `chart/values.yaml` + CI, and `YOURNAME` in
      `nixos/health-poller.nix`

---

## Area 1 — Dev (app + image)

- [ ] **Service code** — `/health`, `/predict`, `/metrics` respond
- [ ] **Tests pass** — `make dev-test`
- [ ] **Lint clean** — `make dev-lint` (ruff + hadolint)
- [ ] **Image builds** — `make image-build`
- [ ] **Image runs** — `make image-run`, then `curl localhost:8000/health`
- [ ] *(bonus)* **Nix image** — `make image-nix` loads `mini-ai-inference:nix`

**Done when:** the container serves predictions locally and tests + lint are green.

---

## Area 2 — Deploy (IaC + Helm)

- [ ] **Cluster up** — `make cluster` (OpenTofu) or `make cluster-cli`
- [ ] **Nodes ready** — `make nodes` shows 1 control-plane + 2 workers
- [ ] **Inference label** — `make label-inference` (the OpenTofu path needs this;
      the CLI path sets it from `kind-config.yaml`)
- [ ] **Image available in-cluster** — `make image-load`
- [ ] **Chart lints/templates** — `helm lint ./chart` / `helm template app ./chart`
- [ ] **App deployed** — `make deploy`
- [ ] **Replicas spread** — `make deploy-status` shows pods on different workers
- [ ] **Reachable** — `make app-port`, then `curl localhost:8000/health`

**Done when:** two replicas run across workers and serve traffic through the Service.

---

## Area 3 — Observability & Reliability

- [ ] **Stack installed** — `make monitoring`
- [ ] **Target scraped** — in Prometheus (`make prometheus`), the app target is `up`
- [ ] **Dashboard imported** — `make dashboard`; panels render in Grafana
      (`make grafana`, login `admin` / `prom-operator`)
- [ ] **Alerts loaded** — `make alerts`; rules visible in Prometheus → Alerts
- [ ] **Alert fires & resolves** — `make fire-alert` → AppDown fires → `make heal`
      → resolves
- [ ] *(optional)* error-rate alert — run `make errors` while `make app-port` is up

**Done when:** metrics flow to a dashboard and at least one alert fires then clears.

> Install monitoring **before** the app (or deploy with
> `--set metrics.serviceMonitor.enabled=false`), so the `ServiceMonitor` CRD exists.
> `make all-up` already orders this correctly.

---

## Area 4 — CI/CD & Automation

- [ ] **Workflow present** — `.github/workflows/ci.yml`
- [ ] **Local dry-run** — `make ci-list`, `make ci-test` (act)
- [ ] **test job** — lint + pytest green on push/PR
- [ ] **build-push job** — image pushed to GHCR on `main`
  - [ ] make the GHCR package public (or wire pull credentials) if you'll pull it
- [ ] **deploy-validate job** — chart installs on ephemeral kind + smoke test passes
- [ ] **Health poller** — `make shellcheck` clean; `make health-poll` runs
- [ ] **systemd timer** — import `nixos/health-poller.nix`, rebuild,
      `systemctl status health-poller.timer`

**Done when:** green pipeline on push and the poller runs on a timer.

---

## Area 5 — Documentation, Runbooks & Evidence

- [ ] **README** accurate (this repo's `README.md`)
- [ ] **Runbook** reviewed (incident section in `CHEATSHEET.md`)
- [ ] **Evidence** — record `make demo` (with `make app-port` running) → `demo.gif`
- [ ] **Screenshots** — Grafana dashboard, a fired alert, green CI run
- [ ] **Pre-push checklist** below complete

**Done when:** someone else could clone, read, and reproduce the project.

---

## Stretch checklist

- [ ] GitOps hub/spoke — spoke registered by Docker-network IP (not `127.0.0.1`)
- [ ] Loki added to the observability stack; logs queryable in Grafana
- [ ] libvirt VM track — enable the commented libvirt stubs in
      `nixos/configuration-snippet.nix`

---

## Pre-push checklist

- [ ] No secrets/state committed (`.kube/`, `*.tfstate`, `.env` are git-ignored)
- [ ] `OWNER` / `YOURNAME` placeholders replaced
- [ ] `make dev-test` and `make dev-lint` green
- [ ] `helm lint ./chart` clean
- [ ] `make shellcheck` clean
- [ ] `make all-up` then `make down` round-trips cleanly on a fresh cluster
- [ ] README/CHEATSHEET reflect any changes

---

## Suggested time-box (1 day)

| Area | Focus | ~Time |
|---|---|---|
| 0 | Workstation foundation | 30m |
| 1 | Service + image | 90m |
| 2 | Cluster + Helm | 90m |
| 3 | Observability | 90m |
| 4 | CI/CD + automation | 90m |
| 5 | Docs + evidence | 60m |
