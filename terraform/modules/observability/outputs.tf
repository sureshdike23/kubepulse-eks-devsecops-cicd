output "namespace" {
  value = kubernetes_namespace.monitoring.metadata[0].name
}

# Release name "kps" + chart suffix => service "kps-grafana".
output "grafana_service_name" {
  value = "kps-grafana"
}
