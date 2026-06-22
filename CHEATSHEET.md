# CHEATSHEET

Every command, grouped by area, plus the incident runbook and the gotchas worth
knowing. Most tasks have a `make` target; the raw command is shown too so you know
what it does.

---

## Conventions & environment variables

These are set by the Nix shells and used as `make` defaults. Override any of them
with `make VAR=value` or by exporting them.

| Variable | Default | Used for |
|---|---|---|
| `APP_MODULE` | `app.main:app` | uvicorn entrypoint |
| `APP_PORT` | `8000` | local / port-forward port |
| `IMAGE_NAME` | `mini-ai-inference` | image repo (local + GHCR) |
| `IMAGE_TAG` | `dev` | local image tag |
| `REGISTRY` | `ghcr.io` | container registry |
| `CLUSTER_NAME` | `infra` | kind cluster name |
| `KIND_NODE_IMAGE` | `kindest/node:v1.31.0` | pins the k8s version |
| `KIND_CONFIG` | `kind/kind-config.yaml` | cluster topology |
| `APP_NAMESPACE` | `default` | where the app runs |
| `KUBECONFIG` | `$PWD/.kube/config` | project-local kubeconfig |
| `MONITORING_NS` | `monitoring` | observability namespace |
| `HELM_RELEASE_MON` | `kps` | kube-prometheus-stack release name |
| `GRAFANA_PORT` / `PROM_PORT` / `ALERT_PORT` | `3000` / `9090` / `9093` | UI port-forwards |

> `KUBECONFIG` points at `./.kube/config` inside the repo, so the cluster never
> touches your global `~/.kube/config`. It's git-ignored.

---

## Nix shells

```bash
nix develop .#dev        # Area 1: python, uv, ruff, docker, hadolint
nix develop .#deploy     # Area 2: kubectl, kind, helm, opentofu, kubectx, k9s
nix develop .#observe    # Area 3: kubectl, helm, k9s, yq
nix develop .#cicd       # Area 4: act, gh, kubectl, kind, helm, shellcheck
nix develop .#docs       # Area 5: vhs, glow
nix develop              # default = all (everything, composed)

direnv allow             # auto-loads the `all` shell on cd
nix fmt                  # format the flake (nixpkgs-fmt)
nix flake check          # evaluate the flake
```

---

## Make quick reference

```bash
make help        # list all targets, grouped by area
make all-up      # cluster -> monitoring -> image -> deploy -> alerts/dashboard
make down        # tear it all back down
```

---

## Area 1 — Dev (app + image)

```bash
make dev-install                 # uv venv + uv pip install -e '.[dev]'
make dev-run                     # uvicorn app.main:app --reload --port 8000
make dev-test                    # pytest -q
make dev-lint                    # ruff check . ; hadolint Dockerfile

make image-build                 # docker build -t mini-ai-inference:dev .
make image-run                   # docker run --rm -p 8000:8000 mini-ai-inference:dev
make image-nix                   # nix build .#dockerImage && docker load < result
```

Hit the API directly:

```bash
curl localhost:8000/health
curl -X POST localhost:8000/predict \
  -H 'content-type: application/json' \
  -d '{"text":"i absolutely love this"}'
./scripts/predict.sh "this is the worst, awful"
curl localhost:8000/metrics | head
open http://localhost:8000/docs   # interactive API docs
```

---

## Area 2 — Deploy (IaC + Helm)

```bash
# provision the cluster (pick one)
make cluster                     # OpenTofu (tofu init && tofu apply)
make cluster-cli                 # kind create cluster --name infra --config ...

make label-inference             # kubectl label node infra-worker2 role=inference
make nodes                       # kubectl get nodes -o wide --show-labels

make image-load                  # kind load docker-image mini-ai-inference:dev --name infra
make deploy                      # helm upgrade --install app ./chart --wait
make deploy-status               # kubectl get pods -o wide
make app-port                    # kubectl port-forward svc/app 8000:80
make undeploy                    # helm uninstall app

# teardown
make cluster-down                # kind delete cluster --name infra
make cluster-tf-down             # tofu destroy
```

Helm extras:

```bash
helm lint ./chart
helm template app ./chart                              # render manifests
helm template app ./chart --set nodeSelector.enabled=true   # pin to inference node
helm upgrade --install app ./chart --set replicaCount=3 --wait
```

---

## Area 3 — Observability (metrics + alerts)

```bash
make monitoring                  # install kube-prometheus-stack (release: kps)
make alerts                      # apply PrometheusRule (HighErrorRate, AppDown)
make dashboard                   # import Grafana dashboard via labeled ConfigMap

make grafana                     # port-forward Grafana   -> localhost:3000
make prometheus                  # port-forward Prometheus-> localhost:9090
make alertmanager                # port-forward AM        -> localhost:9093

make fire-alert                  # scale app to 0 -> AppDown fires
make heal                        # scale app back to 2
make errors                      # 200x /debug/error -> HighErrorRate (needs app-port)

make monitoring-down             # uninstall the stack
```

- **Grafana login:** `admin` / `prom-operator` (set in
  `observability/values-kube-prometheus-stack.yaml`).
- **Dashboard panels:** request rate, p95 latency, error rate.
- **Useful PromQL:**
  ```promql
  sum(rate(http_requests_total[5m]))
  histogram_quantile(0.95, sum(rate(http_request_duration_seconds_bucket[5m])) by (le))
  sum(rate(http_requests_total{status=~"5.."}[5m])) / clamp_min(sum(rate(http_requests_total[5m])),1)
  sum(model_predictions_total) by (label)
  ```

---

## Area 4 — CI/CD & Automation

```bash
make ci-list                     # act -l (list workflow jobs)
make ci-test                     # act -j test (run tests locally)
make ci-build                    # act -j build-push

make shellcheck                  # lint automation/*.sh scripts/*.sh
make health-poll                 # run the poller once (no restart)

# GitHub side
gh run list
gh run watch
gh workflow run ci.yml           # manual trigger (if enabled)
```

NixOS health-poller timer (after importing `nixos/health-poller.nix`):

```bash
sudo nixos-rebuild switch
systemctl status health-poller.timer
journalctl -u health-poller.service -f
```

---

## Area 5 — Docs & Evidence

```bash
make docs-preview                # glow README.md
make demo                        # vhs demo.tape -> demo.gif (run after all-up + app-port)
```

---

## Incident response runbook

**Trigger:** `HighErrorRate` or `AppDown` fires (Alertmanager / Grafana).

1. **Confirm scope**
   ```bash
   kubectl get pods -o wide -n default          # which pods? which nodes?
   kubectl get events -n default --sort-by=.lastTimestamp | tail -20
   ```
   In Grafana, check the request-rate / error-rate / p95 panels for the onset time.

2. **Triage**
   ```bash
   kubectl logs -n default deploy/app --tail=100
   kubectl describe pod -n default -l app.kubernetes.io/name=mini-ai-inference
   ```
   - `CrashLoopBackOff` / `OOMKilled` → bad image or too-low limits.
   - `ImagePullBackOff` → image not loaded (`make image-load`) or GHCR private.
   - 5xx with pods healthy → application bug; check recent deploy.

3. **Mitigate**
   ```bash
   helm history app -n default
   helm rollback app -n default                 # roll back to last good release
   kubectl rollout restart deploy/app -n default
   # node-level trouble:
   kubectl cordon <node> && kubectl drain <node> --ignore-daemonsets
   ```

4. **Verify**
   ```bash
   kubectl rollout status deploy/app -n default
   curl localhost:8000/health                   # with `make app-port` running
   ```
   Watch the alert clear in Alertmanager.

5. **Follow up** — note root cause, adjust resources/limits or alert thresholds,
   add a regression test if it was an app bug.

---

## Gotchas & useful notes

- **`flake.lock` isn't committed here** — the first `nix develop` resolves inputs
  and creates it; that one run needs network. Commit the lock afterwards.
- **`nix-ld` is required on NixOS** — OpenTofu/Terraform download dynamically-linked
  provider binaries that won't run on NixOS without it.
- **Run `make monitoring` before `make deploy`** — the app's `ServiceMonitor` needs
  the prometheus-operator CRDs. Otherwise deploy with
  `--set metrics.serviceMonitor.enabled=false`. `make all-up` orders this for you.
- **ServiceMonitor discovery** — the stack is installed with
  `serviceMonitorSelectorNilUsesHelmValues: false`, so Prometheus scrapes our
  ServiceMonitor regardless of release labels. Without that, you'd need a
  `release: kps` label on it.
- **`pullPolicy: IfNotPresent`** — so kind-loaded local images are used instead of
  being pulled from a registry. Re-run `make image-load` after each rebuild.
- **GHCR package visibility** — images pushed by CI default to **private**. To pull
  them, make the package public in GitHub, or configure pull credentials.
- **`AppDown` assumes namespace `default`** — the rule uses
  `absent(process_start_time_seconds{namespace="default"})`. Change the namespace
  filter if you deploy elsewhere.
- **Divide-by-zero** — error-rate queries wrap the denominator in `clamp_min(…, 1)`
  so they read 0% (not `NaN`) with no traffic.
- **Node labels via kubectl** — the OpenTofu path applies `role=inference` with
  `make label-inference` (provider node-label support varies by version); the kind
  CLI path sets it declaratively from `kind-config.yaml`.
- **GitOps stretch / kind networking** — when registering a spoke cluster, use its
  **Docker-network IP**, not `127.0.0.1`. From the hub's containers, loopback points
  at the hub, not the spoke. Find it with:
  ```bash
  docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' <spoke-control-plane>
  ```

---

## Teardown

```bash
make down            # app + monitoring + cluster
make clean           # local artifacts (.venv, caches, result)
# or piecemeal:
make undeploy
make monitoring-down
make cluster-down    # (or: make cluster-tf-down)
```
