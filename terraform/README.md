# Terraform — Kubernetes namespaces and quotas

Manages Kubernetes namespaces and resource quotas declaratively. State stored in MinIO.

## Files

| File | Purpose |
|---|---|
| `main.tf` | Namespace and ResourceQuota resources |
| `backend.tf` | MinIO S3 backend config |
| `versions.tf` | Provider version pinning |

## Usage

```bash
# Initialize (downloads providers, configures backend)
terraform init

# Preview changes
terraform plan

# Apply changes
terraform apply

# Show current state
terraform show
```

## What this creates

- 3 namespaces: `dev`, `staging`, `prod`
- ResourceQuota per namespace (CPU, memory, pod count limits)
- All resources labelled `managed-by=terraform` for traceability

## State location

State lives in MinIO at:
```
s3://terraform-state/homelab/k8s.tfstate
```

Accessible via:
```bash
mc ls homelab/terraform-state/homelab/
```

## Notes

- Credentials in `backend.tf` are for the homelab only. In production, use:
  - `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` env vars
  - HashiCorp Vault dynamic credentials
  - AWS IAM Roles for Service Accounts (IRSA) if running in EKS
- The S3 backend requires several `skip_*` flags for MinIO compatibility. See [HashiCorp docs](https://developer.hashicorp.com/terraform/language/settings/backends/s3#endpoints) for details.
