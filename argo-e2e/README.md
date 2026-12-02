# End to End example 

This example creates an environment from scratch that uses ArgoCD to deploy an app. This will create the following:

* Supervisor Namespace
* ArgoCD instance
* Bootstrap Application Set for the namespace
* An ArgoCD Application (`vks-cluster`) that creates the VKS cluster from git
* Register the namespace to ArgoCD
* Register the cluster to ArgoCD (an `ArgoCluster`, through the ArgoCD Attach service)
* Deploy an ecommerce app

### How the cluster is created

Terraform does not create the VKS cluster. `gitops.tf` creates an ArgoCD
Application that syncs `gitops/vks-cluster/cluster.yaml` from
`gitops_repo` at `gitops_revision` into the Supervisor Namespace, and
patches in `cluster`, `cluster_class`, `k8s_version`, `vm_class`,
`vks_storage_class` and `worker_replicas`. To change the cluster's shape,
change `cluster.yaml` and push it; ArgoCD applies it. `terraform apply`
returns without waiting for the cluster.

The cluster is registered with ArgoCD by an `ArgoCluster` resource, which
the [ArgoCD Attach service](https://github.com/warroyo/argocd-attach-service)
turns into an ArgoCD cluster secret named after the cluster, labelled
`type=vks`, once the cluster's kubeconfig Secret exists. The
`music-store` Application and the `cluster-bootstrap` ApplicationSet
retry until then.

`terraform destroy` deletes the `vks-cluster` Application, and its
finalizer has ArgoCD delete the cluster.

Labs created before this change have the cluster in state as `module.vks`.
A `removed` block drops it from state without deleting it, and the
Application takes over the existing cluster.



### Pre-requisites 

* The [ArgoCD supervisor service](https://techdocs.broadcom.com/us/en/vmware-cis/vcf/vsphere-supervisor-services-and-standalone-components/latest/using-supervisor-services/using-argo-cd-service.html) deployed
* The [ArgoCD Attach supervisor service](https://github.com/warroyo/argocd-attach-service) deployed (3.0.7 or later on VCF 9.1)
* Terraform 1.7 or later (for the `removed` block)


## Usage

1. create a terraform.tfvars file with the below contents 

```
vcfa_refresh_token = "your-token"
vcfa_url = "https://your-vcf-url.com"
vcfa_org = "your-org"
zone_name = "zone name"
region_name = "region name"
vpc_name = "vpc name"
namespace = "namespace name"
cluster = "cluster name
argo_password = "somepasswd" # optional if you want to set a new default password
```



3. run terraform, we need to do two applies due to the way the k8s provider works. we need the namespace to exist first to be able to initiate the provider. 

```bash
terraform init
terraform apply -target=module.supervisor_namespace # only need to do this the first time
terraform plan
terraform apply
```


## Istio usage

you can optionally enable istio to be used along with exnternal DNS. To do that ensure you have a large cluster type at a minimum. the following vars need to be set as well.

```
bootstrap_revision = "main"
music_store_revision = "istio-support"
```