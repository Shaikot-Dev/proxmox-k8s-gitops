# =============================================================================
# Remote state backend — MinIO (S3-compatible)
# =============================================================================
# State is stored in MinIO running on storage-vm (192.168.0.17).
# This mirrors how production teams use AWS S3 — but on local hardware.
#
# Note: access_key and secret_key are committed here for the homelab.
# In a real environment, use environment variables or a vault.
# =============================================================================

terraform {
  required_version = ">= 1.5"

  backend "s3" {
    bucket = "terraform-state"
    key    = "homelab/k8s.tfstate"
    region = "us-east-1"

    endpoints = {
      s3 = "http://192.168.0.17:9000"
    }

    access_key = "minioadmin"
    secret_key = "MinioLab123!"

    # These flags are required for non-AWS S3-compatible backends
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
    use_path_style              = true
  }
}
