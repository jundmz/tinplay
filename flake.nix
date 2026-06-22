{
  description = "Mini AI Inference Platform — per-area dev shells (dev, deploy, observe, cicd, docs) + a composed `all`";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};

        ##########################################################################
        # Shared bits                                                            #
        ##########################################################################

        # Tools every shell gets.
        common = with pkgs; [ git gnumake jq curl coreutils ];

        # Runs at the top of every shell. $PWD/$KUBECONFIG are shell-expanded;
        # ${name}/${tools} are Nix interpolations of the helper args below.
        commonHook = ''
          export PROJECT_ROOT="$PWD"
          export KUBECONFIG="$PWD/.kube/config"
          mkdir -p "$PWD/.kube"
        '';

        banner = name: tools: ''
          echo ""
          echo "  ${name}"
          echo "  tools : ${tools}"
          echo "  KUBECONFIG=$KUBECONFIG"
          echo ""
        '';

        ##########################################################################
        # Per-area ENV (kept as named attrsets so the combined shell can merge   #
        # them — `inputsFrom` propagates packages but NOT env vars / hooks).     #
        ##########################################################################

        devEnv = {
          APP_MODULE = "app.main:app";
          APP_PORT   = "8000";
          IMAGE_NAME = "mini-ai-inference";
          IMAGE_TAG  = "dev";
        };

        deployEnv = {
          CLUSTER_NAME    = "infra";
          KIND_NODE_IMAGE = "kindest/node:v1.31.0";
          KIND_CONFIG     = "kind/kind-config.yaml";
          APP_NAMESPACE   = "default";
        };

        observeEnv = {
          MONITORING_NS    = "monitoring";
          HELM_RELEASE_MON = "kps";
          GRAFANA_PORT     = "3000";
          PROM_PORT        = "9090";
          ALERT_PORT       = "9093";
        };

        cicdEnv = {
          REGISTRY   = "ghcr.io";
          IMAGE_NAME = "mini-ai-inference"; # repeated on purpose; combined shell de-dupes (last wins)
        };

        docsEnv = {
          DOCS_PORT = "8080";
        };

        ##########################################################################
        # Per-area package sets                                                  #
        ##########################################################################

        devPkgs     = with pkgs; [ python313 uv ruff docker-client hadolint ];
        deployPkgs  = with pkgs; [ kubectl kind kubernetes-helm opentofu kubectx k9s yq-go docker-client ];
        observePkgs = with pkgs; [ kubectl kubernetes-helm k9s yq-go ];
        cicdPkgs    = with pkgs; [ act gh kubectl kind kubernetes-helm docker-client shellcheck ];
        docsPkgs    = with pkgs; [ vhs glow ];

        ##########################################################################
        # Shell builder                                                          #
        ##########################################################################

        mkAreaShell = { name, env, packages, tools }:
          pkgs.mkShell ({
            packages = common ++ packages;
            shellHook = commonHook + (banner name tools);
          } // env);

        dev = mkAreaShell {
          name = "dev shell · Area 1 (app + image)";
          env = devEnv;
          packages = devPkgs;
          tools = "python uv ruff docker hadolint";
        };

        deploy = mkAreaShell {
          name = "deploy shell · Area 2 (IaC + Helm)";
          env = deployEnv;
          packages = deployPkgs;
          tools = "kubectl kind helm opentofu kubectx k9s";
        };

        observe = mkAreaShell {
          name = "observe shell · Area 3 (metrics + alerts)";
          env = observeEnv;
          packages = observePkgs;
          tools = "kubectl helm k9s yq";
        };

        cicd = mkAreaShell {
          name = "cicd shell · Area 4 (pipeline + cron)";
          env = cicdEnv;
          packages = cicdPkgs;
          tools = "act gh kubectl kind helm shellcheck";
        };

        docs = mkAreaShell {
          name = "docs shell · Area 5 (runbook + evidence)";
          env = docsEnv;
          packages = docsPkgs;
          tools = "vhs glow";
        };

        # The composed shell: every area's tools, every area's env.
        all = pkgs.mkShell ({
          inputsFrom = [ dev deploy observe cicd docs ];
          shellHook = commonHook + (banner "all shell · every area composed" "dev + deploy + observe + cicd + docs");
        } // (devEnv // deployEnv // observeEnv // cicdEnv // docsEnv));

        ##########################################################################
        # Bonus: reproducible image via dockerTools (compare size vs Dockerfile) #
        # nix build .#dockerImage && docker load < result                        #
        ##########################################################################

        pythonEnv = pkgs.python313.withPackages (ps: with ps; [
          fastapi
          uvicorn
          scikit-learn
          prometheus-client
        ]);

        dockerImage = pkgs.dockerTools.buildLayeredImage {
          name = "mini-ai-inference";
          tag = "nix";
          contents = [ pythonEnv pkgs.bashInteractive ];
          config = {
            Cmd = [ "${pythonEnv}/bin/uvicorn" "app.main:app" "--host" "0.0.0.0" "--port" "8000" ];
            WorkingDir = "/app";
            Env = [ "PYTHONPATH=/app" ];
            ExposedPorts = { "8000/tcp" = { }; };
          };
          extraCommands = ''
            mkdir -p app
            cp -r ${./app} app/app
          '';
        };
      in {
        devShells = {
          inherit dev deploy observe cicd docs all;
          default = all;
        };

        packages.dockerImage = dockerImage;

        formatter = pkgs.nixpkgs-fmt;
      });
}
