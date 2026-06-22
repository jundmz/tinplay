#!/usr/bin/env bash
# Health-check poller for the inference service.
#
# Polls /health; after MAX_FAILURES consecutive failures it (optionally)
# restarts the Deployment. Designed to run from a NixOS systemd.timer
# (see nixos/health-poller.nix) or by hand:
#
#   ./automation/health_poll.sh
#
# Env:
#   HEALTH_URL          default http://127.0.0.1:8000/health
#   APP_NAMESPACE       default default
#   APP_DEPLOY          default app
#   MAX_FAILURES        default 3
#   RESTART_ON_FAILURE  default false   (set "true" to actually restart)
set -euo pipefail

URL="${HEALTH_URL:-http://127.0.0.1:8000/health}"
NAMESPACE="${APP_NAMESPACE:-default}"
DEPLOY="${APP_DEPLOY:-app}"
MAX_FAILURES="${MAX_FAILURES:-3}"
RESTART_ON_FAILURE="${RESTART_ON_FAILURE:-false}"
STATE_FILE="/tmp/health-poll.fail"

log() { printf '%s [health-poll] %s\n' "$(date -Is)" "$*"; }

if curl -fsS --max-time 5 "$URL" >/dev/null 2>&1; then
  log "OK $URL"
  rm -f "$STATE_FILE"
  exit 0
fi

fails=$(( $(cat "$STATE_FILE" 2>/dev/null || echo 0) + 1 ))
echo "$fails" > "$STATE_FILE"
log "FAIL ($fails/$MAX_FAILURES) $URL"

if [ "$fails" -ge "$MAX_FAILURES" ] && [ "$RESTART_ON_FAILURE" = "true" ]; then
  log "threshold reached — restarting deploy/$DEPLOY in ns/$NAMESPACE"
  kubectl -n "$NAMESPACE" rollout restart "deploy/$DEPLOY"
  rm -f "$STATE_FILE"
fi

exit 1
