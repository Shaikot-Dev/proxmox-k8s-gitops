# =============================================================================
# Kubernetes namespaces and resource quotas
# Managed by Terraform with state in MinIO (S3-compatible)
# =============================================================================

# Three environments, all labelled for traceability
resource "kubernetes_namespace" "envs" {
  for_each = toset(["dev", "staging", "prod"])

  metadata {
    name = each.key
    labels = {
      managed-by  = "terraform"
      environment = each.key
    }
  }
}

# -----------------------------------------------------------------------------
# Resource quotas — prevent any single namespace from exhausting the cluster
# -----------------------------------------------------------------------------

# Dev: most generous (devs experiment a lot)
resource "kubernetes_resource_quota" "dev" {
  metadata {
    name      = "compute-quota"
    namespace = kubernetes_namespace.envs["dev"].metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"    = "2"
      "requests.memory" = "4Gi"
      "limits.cpu"      = "4"
      "limits.memory"   = "8Gi"
      "pods"            = "20"
    }
  }
}

# Staging: tighter than dev to catch resource hogs before prod
resource "kubernetes_resource_quota" "staging" {
  metadata {
    name      = "compute-quota"
    namespace = kubernetes_namespace.envs["staging"].metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"    = "2"
      "requests.memory" = "4Gi"
      "pods"            = "15"
    }
  }
}

# Prod: same as staging — anything bigger needs an explicit decision
resource "kubernetes_resource_quota" "prod" {
  metadata {
    name      = "compute-quota"
    namespace = kubernetes_namespace.envs["prod"].metadata[0].name
  }
  spec {
    hard = {
      "requests.cpu"    = "2"
      "requests.memory" = "4Gi"
      "pods"            = "15"
    }
  }
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "namespaces_created" {
  value       = [for ns in kubernetes_namespace.envs : ns.metadata[0].name]
  description = "Namespaces managed by this Terraform state"
}
