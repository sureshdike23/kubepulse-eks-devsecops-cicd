resource "kubernetes_namespace" "monitoring" {
  metadata {
    name = var.namespace
  }
}

# Loki first so Grafana's Loki datasource resolves when it starts.
resource "helm_release" "loki_stack" {
  name       = "loki"
  namespace  = kubernetes_namespace.monitoring.metadata[0].name
  repository = "https://grafana.github.io/helm-charts"
  chart      = "loki-stack"
  version    = var.loki_stack_version

  values  = [file("${var.monitoring_config_dir}/loki-values.yaml")]
  timeout = 600
}

resource "helm_release" "kube_prometheus_stack" {
  name       = "kps"
  namespace  = kubernetes_namespace.monitoring.metadata[0].name
  repository = "https://prometheus-community.github.io/helm-charts"
  chart      = "kube-prometheus-stack"
  version    = var.kube_prometheus_stack_version

  values  = [file("${var.monitoring_config_dir}/prometheus-values.yaml")]
  timeout = 900

  set_sensitive {
    name  = "grafana.adminPassword"
    value = var.grafana_admin_password
  }

  depends_on = [helm_release.loki_stack]
}

# KubePulse dashboard, picked up by the Grafana sidecar via the label.
resource "kubernetes_config_map" "kubepulse_dashboard" {
  metadata {
    name      = "kubepulse-overview-dashboard"
    namespace = kubernetes_namespace.monitoring.metadata[0].name
    labels = {
      grafana_dashboard = "1"
    }
  }

  data = {
    "kubepulse-overview.json" = file("${var.monitoring_config_dir}/dashboards/kubepulse-overview.json")
  }

  depends_on = [helm_release.kube_prometheus_stack]
}
