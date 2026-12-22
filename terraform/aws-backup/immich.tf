resource "aws_s3_bucket" "backup" {
  bucket = "st0rmingbr4in-homelab-backup"

  lifecycle {
    prevent_destroy = true
  }
}

# The role below has no delete right: a stolen token can overwrite files, but the originals stay
# recoverable for 180 days.
resource "aws_s3_bucket_versioning" "backup" {
  bucket = aws_s3_bucket.backup.id

  versioning_configuration {
    status = "Enabled"
  }
}

# 180 days is Deep Archive's minimum billing, so deleting sooner saves nothing.
resource "aws_s3_bucket_lifecycle_configuration" "backup" {
  bucket     = aws_s3_bucket.backup.id
  depends_on = [aws_s3_bucket_versioning.backup]

  rule {
    id     = "old-database-dumps"
    status = "Enabled"

    filter {
      prefix = "immich/backups/"
    }

    expiration {
      days = 180
    }
  }

  rule {
    id     = "replaced-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 180
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# No AWS key exists: Vault signs a one-hour token for the backup's service account, and AWS trades it
# for one-hour credentials.
resource "aws_iam_openid_connect_provider" "vault" {
  url            = local.vault_issuer
  client_id_list = [vault_identity_oidc_role.immich_backup.client_id]
}

resource "aws_iam_role" "immich_backup" {
  name = "homelab-immich-backup"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = aws_iam_openid_connect_provider.vault.arn }
      Condition = {
        StringEquals = {
          "${trimprefix(local.vault_issuer, "https://")}:aud" = vault_identity_oidc_role.immich_backup.client_id
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "immich_backup" {
  name = "write-immich-backup"
  role = aws_iam_role.immich_backup.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.backup.arn
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject"]
        Resource = "${aws_s3_bucket.backup.arn}/immich/*"
      },
    ]
  })
}

resource "vault_identity_oidc_key" "aws" {
  name               = "aws"
  algorithm          = "RS256"
  allowed_client_ids = ["*"]
}

resource "vault_identity_oidc_role" "immich_backup" {
  name = "aws-immich-backup"
  key  = vault_identity_oidc_key.aws.name
  ttl  = 3600
}

resource "vault_policy" "immich_backup" {
  name = "aws-immich-backup"

  policy = <<-EOT
    path "identity/oidc/token/${vault_identity_oidc_role.immich_backup.name}" {
      capabilities = ["read"]
    }
  EOT
}

resource "vault_kubernetes_auth_backend_role" "immich_backup" {
  role_name                        = "aws-immich-backup"
  bound_service_account_names      = ["immich-backup"]
  bound_service_account_namespaces = ["prod-immich"]
  token_policies                   = [vault_policy.immich_backup.name]
  token_ttl                        = 3600
}

# Losing this makes the backup unreadable: keep a copy in 1Password, outside the homelab.
resource "random_password" "rclone_crypt" {
  length  = 48
  special = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "vault_kv_secret_v2" "immich_backup" {
  mount = "secret"
  name  = "backup/immich-aws"

  data_json = jsonencode({
    CRYPT_PASSPHRASE = random_password.rclone_crypt.result
  })
}
