#!/usr/bin/env bash
# =============================================================================
# verify-cluster.sh
# Smoke test the full platform. Run after Proxmox host reboot or major
# changes to confirm all components are healthy.
# =============================================================================

set -e

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

ok()    { echo -e "${GREEN}✓${NC} $1"; }
fail()  { echo -e "${RED}✗${NC} $1"; exit 1; }
warn()  { echo -e "${YELLOW}!${NC} $1"; }

echo "=== Platform smoke test ==="
echo

# 1. K8s cluster
echo "[1/6] Kubernetes cluster..."
NODES_READY=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready" || echo 0)
if [ "$NODES_READY" -eq 3 ]; then
  ok "3 nodes Ready"
else
  fail "Expected 3 Ready nodes, got $NODES_READY"
fi

# 2. Core add-ons
echo
echo "[2/6] K8s add-ons..."
for ns in metallb-system ingress-nginx cert-manager longhorn-system argocd; do
  if kubectl get pods -n "$ns" 2>/dev/null | grep -q "Running"; then
    ok "$ns has running pods"
  else
    fail "$ns has no running pods"
  fi
done

# 3. Observability
echo
echo "[3/6] Observability stack..."
for app in prometheus grafana loki; do
  if kubectl get pods -n monitoring -l app.kubernetes.io/name=$app --no-headers 2>/dev/null | grep -q "Running"; then
    ok "$app is running"
  else
    warn "$app not found in monitoring namespace"
  fi
done

# 4. Security
echo
echo "[4/6] Security policies..."
POLICY_COUNT=$(kubectl get clusterpolicy --no-headers 2>/dev/null | wc -l)
if [ "$POLICY_COUNT" -ge 3 ]; then
  ok "$POLICY_COUNT Kyverno policies active"
else
  warn "Expected ≥3 policies, got $POLICY_COUNT"
fi

# 5. Backup system
echo
echo "[5/6] Velero backup system..."
if kubectl get pods -n velero --no-headers 2>/dev/null | grep -q "Running"; then
  ok "Velero is running"
  BACKUP_COUNT=$(velero backup get 2>/dev/null | tail -n +2 | wc -l)
  ok "$BACKUP_COUNT backups in history"
else
  fail "Velero not running"
fi

# 6. External services
echo
echo "[6/6] External services..."

# Gitea
if curl -fsS -m 3 http://192.168.0.9:3000 > /dev/null 2>&1; then
  ok "Gitea reachable (192.168.0.9:3000)"
else
  warn "Gitea not reachable"
fi

# MinIO
if curl -fsS -m 3 http://192.168.0.17:9000/minio/health/live > /dev/null 2>&1; then
  ok "MinIO reachable (192.168.0.17:9000)"
else
  warn "MinIO not reachable"
fi

# Harbor
if curl -fsS -m 3 http://192.168.0.15 > /dev/null 2>&1; then
  ok "Harbor reachable (192.168.0.15)"
else
  warn "Harbor not reachable"
fi

echo
echo "=== Smoke test complete ==="
