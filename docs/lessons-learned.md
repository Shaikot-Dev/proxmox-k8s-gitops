# Lessons Learned

What I'd do differently next time, what surprised me, and what I'm proud of.

## What I underestimated

### Bootstrap ordering is half the work

Every component depends on something else. Harbor needs Docker. Velero needs MinIO. ArgoCD needs both Kubernetes AND Gitea. Get the order wrong and you waste hours debugging "why can't this connect."

In production, this is what runbooks are for. I started writing them after the third time I had to reinstall something.

### Version compatibility costs real time

Spent 90 minutes debugging "Loki health check failed" before realizing the deprecated `loki-stack` Helm chart was incompatible with Grafana 13. The fix was a one-line chart swap, but finding it required reading 4 GitHub issues.

**Lesson:** Always check the deprecation status of any Helm chart before installing. Look at the GitHub repo's README for explicit "use X instead" notices.

### Docker socket bind mounts are fragile

The `act_runner` setup ate 3 hours due to a known v0.6.1 bug where mounting `/var/run/docker.sock` conflicts with the runner's internal `/var/run/act/` directory. I tried 4 different configurations before switching to host-mode with Node installed locally.

**Lesson:** Don't fight Docker-in-Docker complexity for a homelab. Host mode on a dedicated VM is simpler and just as effective.

## What worked surprisingly well

### MinIO as a universal S3 backend

One MinIO instance serves:
- Terraform remote state
- Velero cluster backups
- Loki log archives
- (Future: container image storage)

That's 4 services with one storage layer. Production teams pay a lot for managed S3 — running it locally costs nothing and teaches you S3 internals.

### Kyverno for policy-as-code

I expected policy enforcement to be annoying. Instead, it's been one of the most satisfying parts of the build. Watching `kubectl run test-bad --image=nginx:alpine` get blocked by 3 policies at the admission webhook level is the cleanest implementation of "shift security left" I've experienced.

### MetalLB makes K8s feel like real cloud

LoadBalancer services that get real IPs make the homelab feel like an EKS cluster. Pre-MetalLB, every service required port-forwarding to access. Post-MetalLB, services are accessible at stable IPs across the LAN.

## What I'd do differently

### Skip Longhorn for homelab scale

Longhorn is excellent but overkill for 3 nodes. It runs ~15 pods just for storage management. For my actual use cases, `local-path-provisioner` would have been simpler and used less RAM.

**Next time:** Start with local-path, only add Longhorn if I need multi-replica volumes.

### Use Talos or k0s instead of kubeadm

kubeadm works but requires babysitting (swap config, kernel modules, manual upgrades). [Talos](https://www.talos.dev/) is immutable and managed via API — would have saved 2 hours of node prep.

**Next time:** Try Talos first.

### Document as I build, not after

I wrote most of these docs after the build was done. By then, I'd forgotten exactly which workaround fixed which bug. If I'd taken 5 minutes per step to write what I just did, the docs would be better and faster to produce.

**Next time:** Open `docs/build-log.md` before starting each step.

## What surprised me

### Resource quotas matter even at homelab scale

Without ResourceQuotas, a single deploy with a bad memory limit could OOM a worker and bring down everything else on that node. With ResourceQuotas, the worst that happens is the deployment fails.

Production-grade safety at homelab cost: 5 lines of Terraform.

### Self-hosted Git is faster than GitHub

`git push` to Gitea over local LAN completes in ~50 ms. To GitHub it's 300-500 ms over the WAN. Over 100+ commits during the build, this adds up. Plus, no rate limits or "you've exceeded the API quota" issues.

### Velero "just works" with MinIO

I expected Velero with non-AWS S3 to be painful. It wasn't. Three flags and it works:
```
--use-volume-snapshots=false
--backup-location-config s3ForcePathStyle=true,s3Url=http://192.168.0.17:9000
```

That said — restore testing is not optional. I confirmed restore works on day 1.

## If I were starting over

**Same:** Proxmox, kubeadm, Gitea, Harbor, MinIO, Prometheus stack, Kyverno, Velero

**Different:** Talos instead of Ubuntu+kubeadm, local-path instead of Longhorn, K3s for the control plane to save RAM, OPA Gatekeeper as an alternative to evaluate Kyverno against

**Add earlier:** Document-as-you-go discipline, snapshot every VM before each major step, write smoke tests upfront

## Things that taught me the most

In order of educational value:

1. **Bootstrapping the K8s cluster from scratch with kubeadm** — forces understanding of every component (kubelet, kube-proxy, CNI, etcd, certificates)
2. **Setting up the Gitea Actions runner with Docker** — exposed how CI runners actually work under the hood
3. **Configuring Terraform with non-AWS S3 backend** — taught me what AWS provider assumptions about endpoints, auth, and signing
4. **Writing Kyverno policies** — first time I felt the "policy as code" mindset click

Things that were easy and taught me little: Helm installs, basic kubectl operations, Grafana dashboard imports. These are valuable to *know*, but they're skill-floor items, not skill-ceiling items.

## What this taught me about platform engineering

The job isn't "install tools." Tools are commodities. The job is:

- **Bootstrap order** — knowing what depends on what
- **State management** — where state lives, how to back it up, how to restore
- **Failure modes** — what breaks, how to detect it, how to recover
- **Policy** — what to allow, what to block, who decides
- **Documentation** — runbooks that work at 2am

Tutorials teach the first 10% (install). This homelab taught the other 90%.
