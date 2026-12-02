module "supervisor_namespace" {
  source = "../modules/namespace"
  zone_name = var.zone_name
  region_name = var.region_name
  vpc_name = var.vpc_name
  name = var.namespace
  storage_limit = var.ns_storage_limit
  class_name = var.ns_class
  storage_class_name = var.storage_class_name
  mem_limit = "20000Mi"
  cpu_limit = "15000M"
}

module "argocd-instance" {
  source = "../modules/argocd-instance"
  name = "argocd-1"
  namespace = module.supervisor_namespace.namespace
  password = var.argo_password
  argocd_version = var.argocd_version
  providers = {
    kubernetes = kubernetes
  }
}

module "bootstrap-ns" {
  source = "../modules/sup-ns-cluster-bootstrap"
  namespace = module.supervisor_namespace.namespace
  path = var.bootstrap_path
  repo = "https://github.com/warroyo/vks-argocd-examples"
  depends_on = [ module.argocd-instance ]
  revision = var.bootstrap_revision
}

# The VKS cluster and its registration with Argo CD are in gitops.tf.

resource "kubernetes_manifest" "music-store" {
  depends_on = [ module.argocd-instance ]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name = "music-store"
      namespace = module.supervisor_namespace.namespace
    }
    spec = {
      project = "default"
      source = {
        repoURL = var.music_store_repo
        path = "./"
        targetRevision = var.music_store_revision
        # directory = {
        #   include = "k8s-*.yaml"
        # }
        kustomize = {
          patches = [
            {
              patch = <<-EOT
                - op: replace
                  path: /spec/hostnames/0
                  value: "music-store.${module.supervisor_namespace.namespace}.${var.dns_domain}"
              EOT
              target = {
                group   = "gateway.networking.k8s.io"
                version = "v1"
                kind    = "HTTPRoute"
                name    = "http"
              }
            }
          ]
        }
      }
      # The cluster as the ArgoCluster in gitops.tf registers it. It does
      # not exist on a first apply, so the sync retries until it does.
      destination = {
        name = var.cluster
        namespace = "music-store"
      }
      syncPolicy = merge(local.retry_sync_policy, {
        syncOptions = ["CreateNamespace=true"]
      })
    }
  }
}