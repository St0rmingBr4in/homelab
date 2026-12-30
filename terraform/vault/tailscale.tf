# CI signs in to Tailscale with a short-lived Vault token instead of a stored OAuth secret. Tailscale's
# side is a federated identity made in its admin console, limited to the policy file.
locals {
  tailscale_ci_audience = "tailscale-ci"
}

resource "vault_identity_oidc_key" "tailscale" {
  name               = "tailscale"
  algorithm          = "RS256"
  allowed_client_ids = [local.tailscale_ci_audience]
}

resource "vault_identity_oidc_role" "tailscale_ci" {
  name      = "tailscale-ci"
  key       = vault_identity_oidc_key.tailscale.name
  client_id = local.tailscale_ci_audience
  # Longer than the CI step's 20-minute limit: plan and apply share one token.
  ttl = 1800
}
