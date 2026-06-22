variable "cluster_name" {
  type        = string
  description = "kind cluster name."
  default     = "infra"
}

variable "node_image" {
  type        = string
  description = "kindest/node image (pins the Kubernetes version)."
  default     = "kindest/node:v1.31.0"
}

variable "kubeconfig_path" {
  type        = string
  description = "Where to write the cluster kubeconfig."
  default     = "~/.kube/config"
}
