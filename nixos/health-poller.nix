# Runs automation/health_poll.sh every 60s as a systemd timer (Area 4 automation).
# Import into configuration.nix and set `repo` + env to match your checkout.
{ pkgs, ... }:
let
  repo = "/home/YOURNAME/mini-ai-inference-platform";
in
{
  systemd.services.health-poller = {
    description = "Inference service health-check poller";
    path = [ pkgs.bash pkgs.curl pkgs.kubectl pkgs.coreutils ];
    environment = {
      HEALTH_URL = "http://127.0.0.1:8000/health";
      APP_NAMESPACE = "default";
      APP_DEPLOY = "app";
      RESTART_ON_FAILURE = "false";
      KUBECONFIG = "${repo}/.kube/config";
    };
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.bash}/bin/bash ${repo}/automation/health_poll.sh";
    };
  };

  systemd.timers.health-poller = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "30s";
      OnUnitActiveSec = "60s";
    };
  };
}
