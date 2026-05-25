#!/usr/bin/env bash
# =============================================================================
# backup.sh
# Trigger an on-demand Velero backup of all application namespaces.
# Scheduled backups are configured via `velero schedule create` separately.
# =============================================================================

set -e

TIMESTAMP=$(date +%Y%m%d-%H%M%S)
BACKUP_NAME="manual-${TIMESTAMP}"
NAMESPACES="dev,staging,prod,monitoring,argocd"

echo "Creating backup: $BACKUP_NAME"
echo "Namespaces: $NAMESPACES"
echo

velero backup create "$BACKUP_NAME" \
  --include-namespaces="$NAMESPACES" \
  --wait

echo
echo "Backup completed. View details:"
echo "  velero backup describe $BACKUP_NAME"
echo
echo "Verify in MinIO:"
echo "  mc ls homelab/velero-backups/backups/$BACKUP_NAME/"
