SHELL := bash
.DEFAULT_GOAL := help

# ---- variables (override via env or `make VAR=value`); defaults match flake.nix ----
PROJECT_NAME     ?= mini-ai-inference-platform
APP_MODULE       ?= app.main:app
APP_PORT         ?= 8000
IMAGE_NAME       ?= mini-ai-inference
IMAGE_TAG        ?= dev
IMAGE            := $(IMAGE_NAME):$(IMAGE_TAG)
REGISTRY         ?= ghcr.io

CLUSTER_NAME     ?= infra
KIND_NODE_IMAGE  ?= kindest/node:v1.31.0
KIND_CONFIG      ?= kind/kind-config.yaml
APP_NAMESPACE    ?= default
KUBECONFIG       ?= $(PWD)/.kube/config
export KUBECONFIG

MONITORING_NS    ?= monitoring
HELM_RELEASE_MON ?= kps
GRAFANA_PORT     ?= 3000
PROM_PORT        ?= 9090
ALERT_PORT       ?= 9093
DOCS_PORT        ?= 8080

##@ Meta
help: ## Show this help
	@awk 'BEGIN{FS=":.*## "} \
	  /^##@/{printf "\n\033[1m%s\033[0m\n", substr($$0,5); next} \
	  /^[a-zA-Z0-9_.-]+:.*## /{printf "  \033[36m%-20s\033[0m %s\n",$$1,$$2}' $(MAKEFILE_LIST)

all-up: ## Bring the whole stack up: cluster -> monitoring -> image -> deploy -> alerts/dashboard
	$(MAKE) cluster
	$(MAKE) label-inference
	$(MAKE) monitoring
	$(MAKE) image-build
	$(MAKE) image-load
	$(MAKE) deploy
	$(MAKE) alerts
	$(MAKE) dashboard
	@echo ""
	@echo "Stack is up. Next: 'make app-port' then curl localhost:$(APP_PORT)/health"

down: ## Tear everything down (app, monitoring, cluster)
	-$(MAKE) undeploy
	-$(MAKE) monitoring-down
	$(MAKE) cluster-down

##@ Area 1 - Dev (app + image)
.venv: pyproject.toml
	uv venv
	uv pip install -e '.[dev]'

dev-install: .venv ## Create the venv and install deps (incl. dev extras)

dev-run: .venv ## Run the API locally with autoreload
	.venv/bin/uvicorn $(APP_MODULE) --reload --port $(APP_PORT)

dev-test: .venv ## Run the test suite
	.venv/bin/pytest -q

dev-lint: .venv ## Lint Python (ruff) and the Dockerfile (hadolint)
	.venv/bin/ruff check .
	-hadolint Dockerfile

image-build: ## Build the container image with Docker
	docker build -t $(IMAGE) .

image-run: ## Run the image locally on $(APP_PORT)
	docker run --rm -p $(APP_PORT):8000 $(IMAGE)

image-nix: ## Build the image reproducibly with Nix and load it into Docker
	nix build .#dockerImage
	docker load < result

##@ Area 2 - Deploy (IaC + Helm)
cluster: ## Provision the kind cluster with OpenTofu (headline IaC path)
	cd infra && tofu init -input=false && tofu apply -auto-approve \
	  -var 'cluster_name=$(CLUSTER_NAME)' \
	  -var 'node_image=$(KIND_NODE_IMAGE)' \
	  -var 'kubeconfig_path=$(KUBECONFIG)'

cluster-cli: ## Provision the kind cluster with the kind CLI (fallback path)
	kind create cluster --name $(CLUSTER_NAME) --image $(KIND_NODE_IMAGE) --config $(KIND_CONFIG)

label-inference: ## Label the 2nd worker role=inference (idempotent)
	kubectl label node $(CLUSTER_NAME)-worker2 role=inference --overwrite

cluster-down: ## Delete the kind cluster
	kind delete cluster --name $(CLUSTER_NAME)

cluster-tf-down: ## Destroy the cluster via OpenTofu
	cd infra && tofu destroy -auto-approve -var 'kubeconfig_path=$(KUBECONFIG)'

nodes: ## Show cluster nodes
	kubectl get nodes -o wide --show-labels

image-load: ## Load the local image into the kind cluster
	kind load docker-image $(IMAGE) --name $(CLUSTER_NAME)

deploy: ## Install/upgrade the app via Helm (uses the kind-loaded image)
	helm upgrade --install app ./chart -n $(APP_NAMESPACE) \
	  --set image.repository=$(IMAGE_NAME) \
	  --set image.tag=$(IMAGE_TAG) \
	  --wait

deploy-status: ## Show app pods
	kubectl get pods -o wide -n $(APP_NAMESPACE)

app-port: ## Port-forward the app Service to localhost:$(APP_PORT)
	kubectl -n $(APP_NAMESPACE) port-forward svc/app $(APP_PORT):80

undeploy: ## Uninstall the app Helm release
	helm uninstall app -n $(APP_NAMESPACE)

##@ Area 3 - Observability (metrics + alerts)
monitoring: ## Install kube-prometheus-stack
	helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
	helm repo update
	helm upgrade --install $(HELM_RELEASE_MON) prometheus-community/kube-prometheus-stack \
	  -n $(MONITORING_NS) --create-namespace \
	  -f observability/values-kube-prometheus-stack.yaml \
	  --wait --timeout 300s

monitoring-down: ## Uninstall the monitoring stack
	helm uninstall $(HELM_RELEASE_MON) -n $(MONITORING_NS)

alerts: ## Apply the PrometheusRule alert rules
	kubectl apply -n $(MONITORING_NS) -f observability/alert-rules.yaml

dashboard: ## Import the Grafana dashboard (configmap + sidecar label)
	kubectl -n $(MONITORING_NS) create configmap app-dashboard \
	  --from-file=observability/grafana-dashboard.json \
	  --dry-run=client -o yaml | kubectl apply -f -
	kubectl -n $(MONITORING_NS) label configmap app-dashboard grafana_dashboard=1 --overwrite

grafana: ## Port-forward Grafana (admin / prom-operator) to localhost:$(GRAFANA_PORT)
	kubectl -n $(MONITORING_NS) port-forward svc/$(HELM_RELEASE_MON)-grafana $(GRAFANA_PORT):80

prometheus: ## Port-forward Prometheus to localhost:$(PROM_PORT)
	kubectl -n $(MONITORING_NS) port-forward svc/$(HELM_RELEASE_MON)-kube-prometheus-stack-prometheus $(PROM_PORT):9090

alertmanager: ## Port-forward Alertmanager to localhost:$(ALERT_PORT)
	kubectl -n $(MONITORING_NS) port-forward svc/$(HELM_RELEASE_MON)-kube-prometheus-stack-alertmanager $(ALERT_PORT):9093

fire-alert: ## Trigger AppDown by scaling the app to 0
	kubectl -n $(APP_NAMESPACE) scale deploy/app --replicas=0

heal: ## Scale the app back up
	kubectl -n $(APP_NAMESPACE) scale deploy/app --replicas=2

errors: ## Hammer /debug/error to trigger HighErrorRate (needs `make app-port` running)
	@for i in $$(seq 1 200); do curl -s -o /dev/null localhost:$(APP_PORT)/debug/error; done; echo "sent 200 errors"

##@ Area 4 - CI/CD & Automation
ci-list: ## List CI jobs locally (act)
	act -l

ci-test: ## Run the CI test job locally (act)
	act -j test

ci-build: ## Run the CI build job locally (act)
	act -j build-push

shellcheck: ## Lint the shell scripts
	shellcheck automation/*.sh scripts/*.sh

health-poll: ## Run the health poller once (no restart)
	RESTART_ON_FAILURE=false ./automation/health_poll.sh

predict: ## Send a sample request to /predict (needs the app reachable)
	./scripts/predict.sh "i love this"

##@ Area 5 - Docs & Evidence
docs-preview: ## Render the README in the terminal (glow)
	glow README.md

demo: ## Record demo.gif with vhs (run after all-up + app-port)
	vhs demo.tape

##@ Housekeeping
clean: ## Remove local build/test artifacts
	rm -rf .venv .pytest_cache .ruff_cache result
	find . -type d -name __pycache__ -prune -exec rm -rf {} +

.PHONY: help all-up down dev-install dev-run dev-test dev-lint image-build image-run image-nix \
	cluster cluster-cli label-inference cluster-down cluster-tf-down nodes image-load deploy \
	deploy-status app-port undeploy monitoring monitoring-down alerts dashboard grafana prometheus \
	alertmanager fire-alert heal errors ci-list ci-test ci-build shellcheck health-poll predict \
	docs-preview demo clean
