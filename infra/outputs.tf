output "cluster_name" {
  value = kind_cluster.infra.name
}

output "kubeconfig_path" {
  value = kind_cluster.infra.kubeconfig_path
}

output "endpoint" {
  value = kind_cluster.infra.endpoint
}
