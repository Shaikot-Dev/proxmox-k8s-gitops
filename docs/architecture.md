# Architecture

## VM inventory

All 9 VMs run on a single Proxmox host with 48 GB RAM and 8 vCPU. Each VM gets a static IP on the `192.168.0.0/24` network.

| VM | IP | vCPU | RAM | Disk | Role |
|---|---|---|---|---|---|
| mgmt-vm | 192.168.0.8 | 2 | 2 GB | 40 GB | Management + kubectl jump host |
| gitea-vm | 192.168.0.9 | 2 | 2 GB | 80 GB | Self-hosted Git + Actions controller |
| k8s-master | 192.168.0.10 | 2 | 4 GB | 60 GB | K8s control plane |
| k8s-worker-1 | 192.168.0.12 | 2 | 6 GB | 80 GB | K8s worker |
| monitoring-vm | 192.168.0.13 | 2 | 6 GB | 80 GB | Reserved for observability node |
| k8s-worker-2 | 192.168.0.14 | 2 | 6 GB | 80 GB | K8s worker |
| registry-vm | 192.168.0.15 | 2 | 4 GB | 100 GB | Harbor + Trivy |
| cicd-vm | 192.168.0.16 | 2 | 4 GB | 60 GB | act_runner |
| storage-vm | 192.168.0.17 | 1 | 2 GB | 150 GB | MinIO S3-compatible storage |

**MetalLB LoadBalancer pool:** `192.168.0.200 – 192.168.0.220`

## Lab sessions (RAM budgeting)

48 GB total — Proxmox itself reserves ~6 GB, leaving ~42 GB usable. I split workloads into sessions so I never exhaust RAM.

| Session | VMs running | RAM used | Used for |
|---|---|---|---|
| **A — Always on** | mgmt + gitea + storage | ~6 GB | Daily driver, Git work |
| **B — K8s labs** | A + 3× K8s nodes | ~22 GB | kubectl, deployments |
| **C — CI/CD** | B + cicd + registry | ~30 GB | GitOps flows |
| **D — Full stack** | All 9 VMs | ~38 GB | Complete platform |

## Network architecture

```
Internet ── Router ── 192.168.0.0/24
                      │
                      ├── Proxmox host (192.168.0.5)
                      │     │
                      │     ├── mgmt-vm     (.8)  ◀── SSH jump host
                      │     ├── gitea-vm    (.9)  ◀── port 3000
                      │     ├── k8s-master  (.10) ◀── port 6443
                      │     ├── k8s-worker-1(.12)
                      │     ├── monitoring  (.13)
                      │     ├── k8s-worker-2(.14)
                      │     ├── registry    (.15) ◀── port 80 (Harbor)
                      │     ├── cicd        (.16)
                      │     └── storage     (.17) ◀── ports 9000/9001 (MinIO)
                      │
                      └── MetalLB pool .200-.220
                            └── ingress-nginx-controller (.200)
                            └── grafana-loadbalancer (.202)
                            └── prometheus-loadbalancer (.201)
```

## Build dependency graph

Nothing in distributed systems is "just installable" — every component has prerequisites. The build order matters:

```
Step 1: mgmt-vm (CLI tools)
            │
            ▼
Step 2: gitea-vm (Git server)
            │
            ▼
Step 3: storage-vm (MinIO)
            │
            ▼
Step 4: K8s cluster (kubeadm + Flannel)
            │
            ▼
Step 5: K8s add-ons (MetalLB → Ingress → cert-manager → Longhorn → ArgoCD)
            │       └── dependencies in this exact order
            ▼
Step 6: Harbor on registry-vm
            │
            ▼
Step 7: cicd-vm (act_runner → first CI pipeline)
            │
            ▼
Step 8: Monitoring (kube-prometheus-stack → Loki → Grafana data sources)
            │
            ▼
Step 9: Terraform IaC (namespaces, quotas, state in MinIO)
            │
            ▼
Step 10: DevSecOps (Kyverno policies → Velero backups → restore test)
```

## End-to-end data flow

### Developer push → production deploy

```
1. Developer commits code      → push to Gitea
2. Gitea triggers webhook      → cicd-vm act_runner picks up job
3. Runner clones repo          → docker build inside container
4. Image pushed to Harbor      → Trivy auto-scans for CVEs
5. CI updates manifest         → commits new image tag to k8s-manifests repo
6. ArgoCD detects change       → reconciles cluster state
7. Kyverno validates pod spec  → blocks if non-compliant
8. Pod schedules on worker     → image pulled from Harbor
9. Prometheus scrapes metrics  → Grafana dashboards update
10. Promtail ships logs to Loki → searchable in Grafana Explore
```

Total cycle: **~3 minutes from `git push` to running pod**.

### Failure recovery

```
Node fails (worker-1 down)
  ↓
K8s scheduler detects within 40s
  ↓
Reschedules pods on worker-2
  ↓
Prometheus fires alert
  ↓
AlertManager routes to webhook/email
  ↓
On recovery: Longhorn re-replicates volumes
```

## Security boundaries

| Boundary | Enforced by | What it blocks |
|---|---|---|
| Image source | Kyverno + harbor-secret | Pulls from any registry other than 192.168.0.15 |
| User context | Kyverno `runAsNonRoot` | Any pod attempting to run as root |
| Resource limits | Kyverno require-limits | Pods without CPU/memory limits |
| API access | RBAC | Service accounts can only see their namespace |
| Network | NetworkPolicies (planned) | Cross-namespace traffic |
| Secrets | Encrypted at rest in etcd | Plain-text in manifests |

## Backup and DR

**What gets backed up:**
- Cluster state (etcd snapshots via Velero)
- Namespace manifests (in Gitea — already versioned)
- Persistent volumes (Longhorn snapshots → MinIO via Velero)
- MinIO buckets themselves (versioning enabled)

**Restore tested:** Yes — full namespace restore drill on `monitoring` namespace, ~4 min RTO.

**RPO:** 24 hours (daily backup schedule)
**RTO:** ~15 minutes for namespace-level restore
