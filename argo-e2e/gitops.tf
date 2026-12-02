# The handoff to Argo CD for the VKS cluster. Terraform no longer creates
# the cluster itself: an Argo CD Application syncs
# gitops/vks-cluster/cluster.yaml into the Supervisor Namespace, and git
# is the source for the cluster's shape from then on.
#
# Terraform keeps what only it knows: the namespace name and the lab's
# values from terraform.tfvars, which the Application patches in.
#
# Terraform does not wait for the cluster. setup-lab.sh does.

locals {
  # JSON patch on the Cluster in gitops/vks-cluster/cluster.yaml. The
  # variable positions are listed at the top of that file.
  vks_cluster_patch = [
    { op = "replace", path = "/metadata/name", value = var.cluster },
    { op = "replace", path = "/metadata/labels/kubernetes-cluster-selector", value = var.cluster },
    { op = "replace", path = "/spec/topology/classRef/name", value = var.cluster_class },
    { op = "replace", path = "/spec/topology/version", value = var.k8s_version },
    { op = "replace", path = "/spec/topology/workers/machineDeployments/0/name", value = var.cluster },
    { op = "replace", path = "/spec/topology/workers/machineDeployments/0/replicas", value = var.worker_replicas },
    { op = "replace", path = "/spec/topology/workers/machineDeployments/0/variables/overrides/0/value", value = var.vm_class },
    { op = "replace", path = "/spec/topology/variables/0/value", value = var.vm_class },
    { op = "replace", path = "/spec/topology/variables/1/value", value = var.vks_storage_class },
    { op = "replace", path = "/spec/topology/variables/2/value/persistentVolumes/availableStorageClasses/0", value = var.vks_storage_class },
    { op = "replace", path = "/spec/topology/variables/2/value/persistentVolumes/defaultStorageClass", value = var.vks_storage_class },
  ]

  # Applications that wait on something not there yet (the cluster, or
  # its registration with Argo CD) retry rather than fail once.
  retry_sync_policy = {
    automated = { prune = true, selfHeal = true }
    retry     = { limit = 10, backoff = { duration = "1m", factor = 2, maxDuration = "10m" } }
  }
}

resource "kubernetes_manifest" "vks_cluster_application" {
  depends_on = [module.argocd-instance]

  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "vks-cluster"
      namespace = module.supervisor_namespace.namespace
      # Deleting the Application (terraform destroy) deletes the cluster.
      finalizers = ["resources-finalizer.argocd.argoproj.io"]
    }
    spec = {
      project = "default"
      source = {
        repoURL        = var.gitops_repo
        targetRevision = var.gitops_revision
        path           = "argo-e2e/gitops/vks-cluster"
        kustomize = {
          patches = [{
            target = { group = "cluster.x-k8s.io", kind = "Cluster" }
            patch  = yamlencode(local.vks_cluster_patch)
          }]
        }
      }
      # The namespace, as argocd-instance registers it with Argo CD.
      destination = {
        name      = module.supervisor_namespace.namespace
        namespace = module.supervisor_namespace.namespace
      }
      syncPolicy = local.retry_sync_policy
    }
  }
}

# Registers the cluster with Argo CD, through the ArgoCD Attach service
# (argocd-attach.fling.vsphere.vmware.com) that the lab installs. It reads
# the <cluster>-kubeconfig Secret and writes the Argo CD cluster secret
# <cluster>-argo-cluster, named after the cluster. Until the cluster
# exists the service retries on its own resync.
resource "kubernetes_manifest" "vks_cluster_registration" {
  depends_on = [module.argocd-instance]

  manifest = {
    apiVersion = "field.vmware.com/v1"
    kind       = "ArgoCluster"
    metadata = {
      name      = var.cluster
      namespace = module.supervisor_namespace.namespace
    }
    spec = {
      clusterName   = var.cluster
      argoNamespace = module.supervisor_namespace.namespace
      project       = "default"
      # The cluster-bootstrap ApplicationSet selects clusters by this label.
      clusterLabels = { type = "vks" }
    }
  }
}

# Labs built before this change have the cluster in Terraform state as
# module.vks. Forget it without deleting it: the Application above takes
# it over. The old Argo CD cluster secret (module.argo-attach) is deleted
# by the next apply, and the ArgoCluster replaces it.
removed {
  from = module.vks

  lifecycle {
    destroy = false
  }
}
