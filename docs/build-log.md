# Build Log

The complete sequence I followed to build this platform. Total elapsed: ~8 hours over 2 days, including troubleshooting.

## Step 1 — mgmt-vm (30 min)

Daily driver VM. Tools installed:

```
kubectl, terraform, helm, docker, k9s, argocd CLI, git, python3
```

Verify:
```bash
kubectl version --client && terraform version && helm version
```

## Step 2 — gitea-vm (45 min)

Gitea + PostgreSQL backend. Enabled Gitea Actions in `app.ini`:

```ini
[actions]
ENABLED = true
```

Created 4 repos via API in one loop:
```bash
for REPO in infra-terraform k8s-manifests app-code helm-charts; do
  curl -X POST $GITEA_URL/api/v1/user/repos -u $USER:$PASS \
    -d "{\"name\":\"$REPO\",\"auto_init\":true,\"default_branch\":\"main\"}"
done
```

Added SSH key from mgmt-vm to Gitea profile. Verified with `ssh -T git@192.168.0.9`.

## Step 3 — storage-vm — MinIO (20 min)

Single binary, systemd-managed. Created 3 buckets:
- `terraform-state` — TF remote state
- `velero-backups` — cluster backups
- `loki-logs` — log archives

Verify:
```bash
mc alias set homelab http://192.168.0.17:9000 minioadmin <pass>
mc ls homelab
```

## Step 4 — K8s cluster — kubeadm (60 min)

3 nodes. On all nodes:
- Disabled swap
- Loaded `overlay` + `br_netfilter` modules
- Installed containerd with `SystemdCgroup = true`
- Installed kubelet, kubeadm, kubectl v1.29

On master:
```bash
sudo kubeadm init \
  --pod-network-cidr=10.244.0.0/16 \
  --apiserver-advertise-address=192.168.0.10
```

Then installed Flannel CNI. Workers joined via `kubeadm join`.

Verify:
```bash
kubectl get nodes
# All 3 should show Ready
```

## Step 5 — K8s add-ons (45 min)

Installed in this exact order — each depends on the previous:

1. **MetalLB** with IP pool `192.168.0.200-220`
2. **Ingress-Nginx** via Helm (auto-assigns LB IP from pool)
3. **cert-manager** for TLS
4. **Longhorn** for persistent storage (default StorageClass)
5. **ArgoCD** for GitOps

Connected ArgoCD to Gitea:
```bash
argocd repo add http://192.168.0.9:3000/gitea/k8s-manifests \
  --username gitea --password <pass>
```

## Step 6 — Harbor on registry-vm (40 min)

Installed via official `install.sh --with-trivy`. Configured:
- HTTP only (no TLS in homelab)
- `harbor_admin_password: Harbor12345!`
- Trivy CVE scanner enabled

Configured K8s nodes to allow insecure registry by editing `/etc/containerd/config.toml`.

Pushed test image:
```bash
docker tag nginx:alpine 192.168.0.15/library/nginx:test
docker push 192.168.0.15/library/nginx:test
```

## Step 7 — cicd-vm + first CI pipeline (60 min — most troubleshooting)

This step took the most debugging. Issues encountered:

**Issue 1: Token reuse**
First registration tried with literal `PASTE_TOKEN_HERE`. Tokens are one-time use — got a fresh one from Gitea admin panel.

**Issue 2: Runner in host mode missing Node.js**
`actions/checkout@v3` requires Node. Two options:
- Install Node on host (host mode)
- Run jobs in Docker containers

Chose Docker container mode with `catthehacker/ubuntu:act-latest`.

**Issue 3: `mkdirat var/run: file exists`**
Known bug in act_runner v0.6.1 when mounting Docker socket. Workaround: use `docker_host: "unix:///var/run/docker.sock"` instead of bind mount.

**Issue 4: Insecure registry on cicd-vm**
Docker on cicd-vm defaulted to HTTPS. Fixed in `/etc/docker/daemon.json`:
```json
{ "insecure-registries": ["192.168.0.15"] }
```

**Final CI workflow:**
```yaml
name: CI
on: [push]
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v3
      - run: docker build -t 192.168.0.15/library/my-app:${{ gitea.sha }} .
      - run: docker login 192.168.0.15 -u admin -p Harbor12345!
      - run: docker push 192.168.0.15/library/my-app:${{ gitea.sha }}
```

End-to-end: git push → CI build → Trivy scan → Harbor push in ~90 seconds.

## Step 8 — Observability stack (60 min)

Installed `kube-prometheus-stack` via Helm with:
- Grafana exposed via MetalLB LoadBalancer
- Prometheus retention 7 days, 10 GB Longhorn PVC

**Issue: Loki v2 incompatible with Grafana 13**
First install used deprecated `loki-stack` chart with Loki v2.x. Grafana 13 sent LogQL queries it couldn't parse:
```
parse error at line 1, col 1: syntax error: unexpected IDENTIFIER
```

Reinstalled with modern `grafana/loki` chart (Loki 3.6.7) in SingleBinary mode. Worked immediately.

Added Loki as Grafana data source at `http://loki.monitoring.svc.cluster.local:3100`.

## Step 9 — Terraform IaC with MinIO backend (45 min)

Wrote Terraform to manage:
- 3 namespaces (`dev`, `staging`, `prod`)
- ResourceQuotas per namespace
- Kubernetes provider, S3 backend pointing at MinIO

**Issue: AWS provider syntax changed**
Newer Terraform versions require `endpoints { s3 = ... }` block instead of `endpoint =`. Also need `skip_requesting_account_id = true` for MinIO.

Final config in [terraform/backend.tf](../terraform/backend.tf).

```bash
terraform init  # ← state initialized in MinIO
terraform apply
# Apply complete! Resources: 5 added.
```

State verified in MinIO:
```bash
mc ls homelab/terraform-state/homelab/
# k8s.tfstate
```

## Step 10 — DevSecOps (60 min)

### Kyverno

Installed via Helm. Applied 3 cluster policies:
- `disallow-root-user` — pods must `runAsNonRoot: true`
- `require-harbor-registry` — images must come from `192.168.0.15/*`
- `require-resource-limits` — all containers must define CPU and memory limits

Verified enforcement:
```bash
kubectl run test-bad --image=nginx:alpine -n dev
# Blocked by all 3 policies — exactly as designed
```

### Velero

Installed with `velero install` pointing at MinIO `velero-backups` bucket. First backup:

```bash
velero backup create homelab-initial \
  --include-namespaces=monitoring,argocd
# Completed: 0 errors, 0 warnings
```

Verified in MinIO:
```bash
mc ls homelab/velero-backups/backups/
# homelab-initial/
```

## Time breakdown

| Step | Estimated | Actual |
|---|---|---|
| 1. mgmt-vm | 30 min | 30 min |
| 2. gitea-vm | 45 min | 45 min |
| 3. MinIO | 20 min | 20 min |
| 4. K8s cluster | 60 min | 70 min |
| 5. K8s add-ons | 45 min | 60 min |
| 6. Harbor | 40 min | 60 min |
| 7. CI/CD | 60 min | **180 min** |
| 8. Monitoring | 60 min | 90 min |
| 9. Terraform | 45 min | 60 min |
| 10. DevSecOps | 60 min | 60 min |
| **Total** | **7.5 hr** | **~12 hr** |

The CI step alone consumed 3 hours due to act_runner bugs. **Lesson: budget 2× for steps involving third-party Docker integrations.**
