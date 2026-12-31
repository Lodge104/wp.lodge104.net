# Scheduled blue/green refresh, so pods pick up a newer image behind a floating
# tag. The chart's Ingress must route through a weighted forward action named
# <release_name>-bg over the services <release_name> and <release_name>-green
# (see _common/wordpress/ingress.yaml.tpl). See files/image-refresh.sh.
locals {
  refresh_count = var.image_refresh_schedule == null ? 0 : 1
  refresh_name  = "${var.release_name}-image-refresh"
  green_name    = "${var.release_name}-green"
}

resource "kubernetes_service_v1" "green" {
  count = local.refresh_count

  metadata {
    name      = local.green_name
    namespace = var.namespace
  }

  spec {
    selector = {
      "app.kubernetes.io/instance" = var.release_name
      "app.kubernetes.io/name"     = local.green_name
    }

    port {
      name        = "http"
      port        = 80
      target_port = "http"
    }
  }

  depends_on = [kubernetes_namespace_v1.this]
}

# Pods count as ready only once the ALB reports them healthy.
resource "kubernetes_labels" "readiness_gate" {
  count = local.refresh_count

  api_version = "v1"
  kind        = "Namespace"

  metadata {
    name = var.namespace
  }

  labels = {
    "elbv2.k8s.aws/pod-readiness-gate-inject" = "enabled"
  }

  depends_on = [kubernetes_namespace_v1.this]
}

resource "kubernetes_service_account_v1" "refresh" {
  count = local.refresh_count

  metadata {
    name      = local.refresh_name
    namespace = var.namespace
  }

  depends_on = [kubernetes_namespace_v1.this]
}

resource "kubernetes_role_v1" "refresh" {
  count = local.refresh_count

  metadata {
    name      = local.refresh_name
    namespace = var.namespace
  }

  rule {
    api_groups = ["apps"]
    resources  = ["deployments"]
    verbs      = ["get", "list", "watch", "create"]
  }

  rule {
    api_groups     = ["apps"]
    resources      = ["deployments"]
    resource_names = [var.release_name]
    verbs          = ["patch"]
  }

  rule {
    api_groups     = ["apps"]
    resources      = ["deployments"]
    resource_names = [local.green_name]
    verbs          = ["delete"]
  }

  rule {
    api_groups = [""]
    resources  = ["pods"]
    verbs      = ["get", "list"]
  }

  rule {
    api_groups     = ["networking.k8s.io"]
    resources      = ["ingresses"]
    resource_names = [var.release_name]
    verbs          = ["get", "patch"]
  }

  rule {
    api_groups     = ["autoscaling"]
    resources      = ["horizontalpodautoscalers"]
    resource_names = [var.release_name]
    verbs          = ["get", "patch"]
  }

  depends_on = [kubernetes_namespace_v1.this]
}

resource "kubernetes_role_binding_v1" "refresh" {
  count = local.refresh_count

  metadata {
    name      = local.refresh_name
    namespace = var.namespace
  }

  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.refresh[0].metadata[0].name
  }

  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.refresh[0].metadata[0].name
    namespace = var.namespace
  }
}

resource "kubernetes_config_map_v1" "refresh" {
  count = local.refresh_count

  metadata {
    name      = local.refresh_name
    namespace = var.namespace
  }

  data = {
    "image-refresh.sh" = file("${path.module}/files/image-refresh.sh")
  }

  depends_on = [kubernetes_namespace_v1.this]
}

resource "kubernetes_cron_job_v1" "refresh" {
  count = local.refresh_count

  metadata {
    name      = local.refresh_name
    namespace = var.namespace
  }

  spec {
    schedule                      = var.image_refresh_schedule
    timezone                      = "America/New_York"
    concurrency_policy            = "Forbid"
    successful_jobs_history_limit = 1
    failed_jobs_history_limit     = 3

    job_template {
      metadata {}

      spec {
        backoff_limit           = 0
        active_deadline_seconds = 3600

        template {
          metadata {}

          spec {
            service_account_name = kubernetes_service_account_v1.refresh[0].metadata[0].name
            restart_policy       = "Never"

            container {
              name    = "image-refresh"
              image   = var.image_refresh_tools_image
              command = ["bash", "/scripts/image-refresh.sh"]

              env {
                name  = "NAMESPACE"
                value = var.namespace
              }
              env {
                name  = "APP"
                value = var.release_name
              }
              env {
                name  = "HOME"
                value = "/tmp"
              }

              security_context {
                run_as_non_root            = true
                run_as_user                = 65532
                allow_privilege_escalation = false
              }

              resources {
                requests = {
                  cpu    = "10m"
                  memory = "64Mi"
                }
                limits = {
                  memory = "256Mi"
                }
              }

              volume_mount {
                name       = "scripts"
                mount_path = "/scripts"
              }
            }

            volume {
              name = "scripts"
              config_map {
                name = kubernetes_config_map_v1.refresh[0].metadata[0].name
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.this, kubernetes_role_binding_v1.refresh, kubernetes_labels.readiness_gate]
}
