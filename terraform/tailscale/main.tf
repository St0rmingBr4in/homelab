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

# Credentials come from TAILSCALE_* variables: a Vault-signed token in CI, the operator's OAuth
# client locally (Makefile).
provider "tailscale" {}
