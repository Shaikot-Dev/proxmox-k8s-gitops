# Runbooks

Day-2 operational procedures for the homelab. Same shape as production runbooks at scale.

## Power management

### Starting the platform after Proxmox reboot

```bash
# 1. Always-on services (mgmt, gitea, storage)
qm start 108  # mgmt-vm
qm start 109  # gitea-vm
qm start 117  # storage-vm

# Wait 30 seconds, then K8s cluster
qm start 110  # k8s-master
qm start 112  # k8s-worker-1
qm start 114  # k8s-worker-2

# Verify cluster is up
ssh labadmin@192.168.0.8 "kubectl get nodes"
```

### Graceful shutdown

```bash
# 1. Cordon and drain workers
kubectl drain k8s-worker-1 --ignore-daemonsets --delete-emptydir-data
kubectl drain k8s-worker-2 --ignore-daemonsets --delete-emptydir-data

# 2. Shutdown VMs in reverse order
qm shutdown 114  # k8s-worker-2
qm shutdown 112  # k8s-worker-1
qm shutdown 110  # k8s-master
qm shutdown 117  # storage-vm
qm shutdown 109  # gitea-vm
qm shutdown 108  # mgmt-vm
```

## Backups

### Manual backup

```bash
velero backup create manual-$(date +%Y%m%d-%H%M) \
  --include-namespaces=dev,staging,prod,monitoring,argocd
```

### Scheduled backups (cron-like)

```bash
velero schedule create daily-backup \
  --schedule="0 2 * * *" \
  --ttl 168h \
  --include-namespaces=dev,staging,prod
```

### Restore from backup

```bash
# List available backups
velero backup get

# Restore a specific backup
velero restore create --from-backup homelab-initial

# Watch restore progress
velero restore get
```

## Cluster recovery

### Lost kubeconfig on mgmt-vm

```bash
# Re-copy from k8s-master
ssh labadmin@192.168.0.10 "sudo cat /etc/kubernetes/admin.conf" > ~/.kube/config
chmod 600 ~/.kube/config
kubectl get nodes  # verify
```

### Worker node NotReady

```bash
# SSH to the worker
ssh labadmin@192.168.0.12

# Check kubelet
sudo systemctl status kubelet
sudo journalctl -u kubelet -n 50 --no-pager

# Common fix: restart kubelet + containerd
sudo systemctl restart containerd
sudo systemctl restart kubelet
```

### ArgoCD app stuck in Progressing

```bash
# Force refresh
argocd app sync <app-name>

# Hard refresh if state is corrupted
argocd app sync <app-name> --force --replace

# Check events
kubectl describe application <app-name> -n argocd
```

### Velero backup stuck in InProgress

```bash
# Check the velero pod
kubectl logs -n velero deployment/velero --tail 50

# Common cause: MinIO unreachable
kubectl exec -n velero deployment/velero -- \
  wget -qO- http://192.168.0.17:9000/minio/health/live
```

## Storage troubleshooting

### Longhorn volume in error state

```bash
# Check volume status
kubectl get volumes.longhorn.io -n longhorn-system

# Access Longhorn UI
kubectl port-forward -n longhorn-system svc/longhorn-frontend 8080:80
# Open http://localhost:8080
```

### MinIO bucket out of space

```bash
ssh labadmin@192.168.0.17 "df -h /mnt/minio-data"

# If full, expand the VM disk in Proxmox, then:
sudo resize2fs /dev/sda1
```

## Monitoring and alerts

### Add a new dashboard to Grafana

1. Browse to `http://192.168.0.202`
2. Dashboards → Import
3. Use community dashboard ID from grafana.com/dashboards (e.g. 7249 for K8s cluster)

### Query Loki logs from CLI

```bash
# Get pod name
GRAFANA_POD=$(kubectl get pods -n monitoring -l app.kubernetes.io/name=grafana -o name | head -1)

# Query Loki directly
kubectl exec -n monitoring $GRAFANA_POD -c grafana -- \
  wget -qO- "http://loki:3100/loki/api/v1/query_range?query={namespace=\"dev\"}"
```

### Check Prometheus targets

```bash
kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090
# Open http://localhost:9090/targets
```

## Common chaos engineering drills

These are exercises I run periodically to verify recovery procedures:

### Drill 1: Kill a worker
```bash
qm stop 112  # force-stop worker-1
# Expected: pods reschedule on worker-2 within 5 min
# Verify: kubectl get pods -A -o wide | grep worker-1
```

### Drill 2: Network partition
```bash
# On worker-1: block all egress except SSH
sudo iptables -A OUTPUT -p tcp --dport 6443 -j DROP
# Watch K8s detect NotReady within 40s
sudo iptables -F  # restore
```

### Drill 3: Lose a namespace, restore from Velero
```bash
kubectl delete ns staging
velero restore create --from-backup homelab-initial \
  --include-namespaces staging
# RTO target: < 5 min
```

## Useful one-liners

```bash
# Show all pods not in Running state
kubectl get pods -A --field-selector status.phase!=Running

# Top 10 CPU-consuming pods
kubectl top pods -A --sort-by=cpu | head -11

# Top 10 memory-consuming pods
kubectl top pods -A --sort-by=memory | head -11

# All events in last hour
kubectl get events -A --sort-by='.lastTimestamp' | tail -50

# Show all Kyverno policy violations
kubectl get policyreport -A

# List images currently pulled (per node)
for node in $(kubectl get nodes -o name); do
  echo "=== $node ==="
  kubectl describe $node | grep -A100 "Container Runtime Version" | grep "Container"
done
```
