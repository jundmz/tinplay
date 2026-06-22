provider "kind" {}

resource "kind_cluster" "infra" {
  name            = var.cluster_name
  node_image      = var.node_image
  kubeconfig_path = pathexpand(var.kubeconfig_path)
  wait_for_ready  = true

  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"
    }

    node {
      role = "worker"
    }

    # The "inference" worker. Node labels are applied right after creation with
    # `make label-inference` (kubectl), since node-label support in the provider
    # varies by version — this keeps behaviour identical to the kind CLI path.
    node {
      role = "worker"
    }
  }
}
