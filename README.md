# proxmox-k8s-gitops

> A production-pattern Kubernetes platform on Proxmox — Kubernetes, GitOps, observability, and DevSecOps from the ground up.

[![Kubernetes](https://img.shields.io/badge/Kubernetes-1.29-326CE5?logo=kubernetes&logoColor=white)](https://kubernetes.io)
[![Terraform](https://img.shields.io/badge/Terraform-1.5+-7B42BC?logo=terraform&logoColor=white)](https://terraform.io)
[![ArgoCD](https://img.shields.io/badge/ArgoCD-GitOps-EF7B4D?logo=argo&logoColor=white)](https://argoproj.github.io/cd)
[![Prometheus](https://img.shields.io/badge/Prometheus-Monitoring-E6522C?logo=prometheus&logoColor=white)](https://prometheus.io)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A solo-built Kubernetes platform running on 9 VMs on a Proxmox host, implementing the same architecture patterns used at modern fintech and platform engineering teams. Built to deepen real platform skills — not just tutorial-level understanding.

---

## Why this project exists

Production infrastructure can't be learned from tutorials alone. This homelab forced every decision a real platform team makes: bootstrap ordering, IAM boundaries, state backends, admission policies, RAM budgeting under constraint, DR testing.

Every component was chosen because it represents a real production pattern — not because it was easy.

---

## Architecture overview

```
┌──────────────────────────────────────────────────────────────────────┐
│                     PROXMOX HOST  (48 GB RAM)                        │
├──────────────────────────────────────────────────────────────────────┤
│                                                                      │
│   ALWAYS-ON SERVICES                                                 │
│   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                  │
│   │  mgmt-vm    │  │  gitea-vm   │  │ storage-vm  │                  │
│   │  .8         │  │  .9         │  │  .17        │                  │
│   │  kubectl    │  │  Git+CI     │  │  MinIO S3   │                  │
│   └─────────────┘  └─────────────┘  └─────────────┘                  │
│                                                                      │
│   KUBERNETES CLUSTER                                                 │
│   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                  │
│   │ k8s-master  │──│ k8s-worker1 │──│ k8s-worker2 │                  │
│   │  .10        │  │  .12        │  │  .14        │                  │
│   │  control    │  │  workloads  │  │  workloads  │                  │
│   └─────────────┘  └─────────────┘  └─────────────┘                  │
│                                                                      │
│   DEVOPS SERVICES                                                    │
│   ┌─────────────┐  ┌─────────────┐  ┌─────────────┐                  │
│   │ registry-vm │  │  cicd-vm    │  │monitoring-vm│                  │
│   │  .15        │  │  .16        │  │  .13        │                  │
│   │  Harbor+    │  │  Actions    │  │  Prom+Graf+ │                  │
│   │  Trivy      │  │  runner     │  │  Loki       │                  │
│   └─────────────┘  └─────────────┘  └─────────────┘                  │
└──────────────────────────────────────────────────────────────────────┘
```

See [docs/architecture.md](docs/architecture.md) for full diagrams and data flow.

---

## Tech stack

| Layer | Tool | Purpose |
|---|---|---|
| **Hypervisor** | Proxmox VE | 9 VMs across 48 GB RAM |
| **Source control** | Gitea | Self-hosted Git |
| **CI** | Gitea Actions + act_runner | Build, scan, push |
| **Container registry** | Harbor + Trivy | Private registry with CVE scanning |
| **Orchestration** | Kubernetes (kubeadm) | 1 control plane + 2 workers |
| **Networking** | Flannel · MetalLB · Ingress-Nginx | CNI, LB, ingress |
| **Storage** | Longhorn · MinIO | Block + S3-compatible |
| **GitOps** | ArgoCD | Auto-sync from Gitea |
| **IaC** | Terraform | Namespaces, RBAC, quotas |
| **TLS** | cert-manager | Automated certificate management |
| **Observability** | Prometheus · Grafana · Loki · AlertManager | Metrics, logs, alerts |
| **Security** | Kyverno | Admission policies |
| **DR** | Velero | Cluster backups to S3 |

---

## End-to-end data flow

```
Developer
   │ git push
   ▼
┌──────────┐  trigger  ┌──────────┐  build  ┌──────────┐
│  Gitea   │──────────▶│ Actions  │────────▶│  Docker  │
└──────────┘           │ runner   │         │  image   │
     ▲                 └──────────┘         └────┬─────┘
     │                                           │ trivy scan
     │ argocd watches                            │ + push
     │                                           ▼
     │                                      ┌──────────┐
     │                                      │  Harbor  │
     │                                      └────┬─────┘
     │                                           │
     │       ┌──────────┐                        │
     └───────│  ArgoCD  │◀───── manifests        │
             └────┬─────┘       updated          │
                  │                              │
                  │  deploy to cluster           │
                  ▼                              │
            ┌──────────────────────────┐         │
            │   K8s cluster            │◀────────┘
            │   - Kyverno enforces     │   pull image
            │   - Prometheus scrapes   │
            │   - Loki collects logs   │
            │   - Velero backs up      │
            └──────────────────────────┘
```

---

## Repository structure

```
proxmox-k8s-gitops/
├── README.md                      # this file
├── LICENSE                        # MIT
├── docs/
│   ├── architecture.md            # detailed architecture and diagrams
│   ├── build-log.md               # 10-step build sequence with timings
│   ├── runbooks.md                # day-2 operations
│   ├── lessons-learned.md         # what I'd do differently
│   └── diagrams/                  # ascii and SVG diagrams
├── terraform/
│   ├── main.tf                    # namespaces and quotas
│   ├── backend.tf                 # MinIO S3 state backend
│   ├── versions.tf                # provider pinning
│   └── README.md
├── k8s/
│   ├── policies/                  # Kyverno cluster policies
│   │   ├── 01-disallow-root.yaml
│   │   ├── 02-harbor-only.yaml
│   │   └── 03-require-limits.yaml
│   └── argocd/                    # ArgoCD application definitions
│       └── root-app.yaml
├── ci/
│   ├── ci.yml                     # Gitea Actions workflow
│   └── act_runner-config.yaml     # runner configuration
└── scripts/
    ├── verify-cluster.sh          # smoke tests
    └── backup.sh                  # trigger Velero backup
```

---

## What I learned

**Bootstrap ordering matters more than the tools.** Every component depends on something else: ArgoCD needs Gitea, Harbor needs Docker, Velero needs MinIO. Real platform teams document this in runbooks — I do too.

**Admission policies are cheaper than fixing things later.** Kyverno blocks misconfigurations before they reach the cluster. A `runAsRoot` pod literally can't be created.

**State backends are non-optional.** Terraform state in MinIO, Velero backups in MinIO, Loki logs in MinIO. Local state is fragile — one rebuild loses everything.

**RAM budgeting forces good design.** 48 GB across 9 VMs means I can't run the full stack at once. I split into sessions (A = always-on, B = K8s labs, D = full stack). Same capacity planning real teams do at scale.

**Version compatibility is a real cost.** Spent an hour debugging "Loki health check failed" — Grafana 13 ↔ deprecated Loki chart mismatch. Always pin chart versions.

More in [docs/lessons-learned.md](docs/lessons-learned.md).

---

## Skills demonstrated

- **Kubernetes** — kubeadm bootstrap, CNI (Flannel), CSI (Longhorn), MetalLB, Ingress, RBAC, ResourceQuotas, admission webhooks
- **GitOps** — ArgoCD with Gitea, declarative deployment, drift detection
- **IaC** — Terraform with S3-compatible remote state, providers, modules
- **CI/CD** — Self-hosted runners, multi-stage Docker builds, CVE scanning gates
- **Observability** — Prometheus, Grafana, PromQL, Loki, LogQL, AlertManager
- **Security** — Kyverno admission policies, registry whitelisting, non-root enforcement
- **DR** — Velero scheduled backups, restore testing, S3 storage
- **Linux** — systemd, networking, storage, SSH at scale

---

## Roadmap

- [ ] Atlantis for Terraform PR-based workflows
- [ ] Cilium CNI with NetworkPolicies and Hubble
- [ ] OpenTelemetry collector with tail sampling
- [ ] HashiCorp Vault for secret management
- [ ] Backup restore drills (chaos testing)
- [ ] Multi-cluster federation experiments

---

## License

MIT — see [LICENSE](LICENSE)

---

## Author

**Anisur Rahman Shaikot**
MSc student at Saga University · Cloud Architect transitioning into Platform Engineering
Based in Saga, Japan

[LinkedIn](https://www.linkedin.com/in/5haikot/) · [Email](mailto:shaikot676@gmail.com)
