# Applied locally only, with `aws login` credentials: CI would need a permanent AWS admin key.
terraform {
  cloud {
    organization = "St0rmingBr4in"
    workspaces {
      name = "homelab-aws-backup"
    }
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region              = "eu-west-3"
  allowed_account_ids = ["255514201426"]
}

# No token argument: the Makefile passes the operator's own Vault login as VAULT_TOKEN.
provider "vault" {
  address = "https://vault.st0rmingbr4in.com"
}

locals {
  # Must match the issuer set in terraform/vault.
  vault_issuer = "https://vault-oidc.st0rmingbr4in.com/v1/identity/oidc"
}
