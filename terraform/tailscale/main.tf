terraform {
  cloud {
    organization = "St0rmingBr4in"
    workspaces {
      name = "homelab-tailscale"
    }
  }

  required_providers {
    tailscale = {
      source  = "tailscale/tailscale"
      version = "~> 0.30"
    }
  }
}

# No stored secret: Tailscale trusts Vault's token (TAILSCALE_IDENTITY_TOKEN) for this client
# (terraform/vault/tailscale.tf).
provider "tailscale" {
  oauth_client_id = "TuGy2FVjcr81CNTRL-kVp7JCKUN821CNTRL"
}
