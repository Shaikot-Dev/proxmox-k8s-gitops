# Quick Start

Use this repo as a reference for building your own homelab platform.

## Prerequisites

You need a Proxmox host with at least:
- **48 GB RAM** (32 GB usable minimum)
- **8 vCPU cores**
- **800 GB disk**
- A LAN subnet you control (`192.168.0.0/24` is used here — adjust for your network)

## High-level build sequence

Follow `docs/build-log.md` for the full step-by-step. Quick summary:

```
1. Create 9 Ubuntu 22.04 VMs in Proxmox (see docs/architecture.md for specs)
2. Install CLI tools on mgmt-vm
3. Deploy Gitea + create 4 repos
4. Install MinIO on storage-vm + create 3 buckets
5. Bootstrap K8s with kubeadm on master + workers
6. Install K8s add-ons: MetalLB → Ingress → cert-manager → Longhorn → ArgoCD
7. Install Harbor on registry-vm with Trivy
8. Set up Gitea Actions runner on cicd-vm
9. Install kube-prometheus-stack + Loki for observability
10. Apply Terraform to create namespaces + quotas
11. Apply Kyverno policies for security enforcement
12. Install Velero + test backup/restore
```

## Use the Terraform code

```bash
cd terraform/
# Update backend.tf with your MinIO endpoint and credentials
terraform init
terraform plan
terraform apply
```

## Use the Kyverno policies

```bash
kubectl apply -f k8s/policies/
kubectl get clusterpolicy
```

## Use the CI workflow

Copy `ci/ci.yml` to your application repo at `.gitea/workflows/ci.yml`. Update:
- `REGISTRY` to your Harbor address
- `IMAGE_NAME` to your app's image name
- Add `HARBOR_USERNAME`, `HARBOR_PASSWORD`, `GITEA_USER`, `GITEA_TOKEN` as secrets in Gitea repo settings

## Verify everything works

```bash
chmod +x scripts/verify-cluster.sh
./scripts/verify-cluster.sh
```

## Trigger a backup

```bash
chmod +x scripts/backup.sh
./scripts/backup.sh
```
