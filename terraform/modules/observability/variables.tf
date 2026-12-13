variable "namespace" {
  description = "Namespace for the monitoring stack."
  type        = string
  default     = "monitoring"
}

variable "grafana_admin_password" {
  description = "Grafana admin password."
  type        = string
  sensitive   = true
}

variable "monitoring_config_dir" {
  description = "Directory containing Helm values and dashboards (k8s/monitoring)."
  type        = string
}

variable "kube_prometheus_stack_version" {
  type    = string
  default = "61.9.0"
}

variable "loki_stack_version" {
  type    = string
  default = "2.10.2"
}
