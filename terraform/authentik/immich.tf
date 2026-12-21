# Immich signs users in with its own OIDC client; a forward-auth proxy would block the mobile app's API calls.

locals {
  immich_url = "https://immich.tail2e3d9.ts.net"
}

data "authentik_certificate_key_pair" "default" {
  name = "authentik Self-signed Certificate"
}

resource "authentik_provider_oauth2" "immich" {
  name               = "Immich"
  authorization_flow = data.authentik_flow.default_authorization.id
  invalidation_flow  = data.authentik_flow.default_invalidation.id

  client_id = "immich"
  # Immich verifies ID tokens with RS256 by default; Authentik signs with HS256 without a key.
  signing_key = data.authentik_certificate_key_pair.default.id

  allowed_redirect_uris = [
    for url in [
      "${local.immich_url}/auth/login",
      "${local.immich_url}/user-settings",
      "app.immich:///oauth-callback",
      ] : {
      matching_mode     = "strict"
      redirect_uri_type = "authorization"
      url               = url
    }
  ]

  property_mappings = [
    data.authentik_property_mapping_provider_scope.openid.id,
    data.authentik_property_mapping_provider_scope.email.id,
    data.authentik_property_mapping_provider_scope.profile.id,
  ]

  access_token_validity = local.app_token_validity

  lifecycle {
    ignore_changes = [jwt_federation_providers, jwt_federation_sources]
  }
}

resource "authentik_application" "immich" {
  name               = "Immich"
  slug               = "immich"
  protocol_provider  = authentik_provider_oauth2.immich.id
  meta_launch_url    = local.immich_url
  meta_description   = "Photos"
  policy_engine_mode = "any"
  open_in_new_tab    = true
}

resource "authentik_policy_binding" "immich" {
  for_each = {
    0 = data.authentik_group.admins.id
    1 = authentik_group.immich.id
  }

  target = authentik_application.immich.uuid
  group  = each.value
  order  = each.key
}

# Separate from secret/immich so Terraform owns only the keys it generates.
resource "vault_kv_secret_v2" "immich_authentik" {
  mount = "secret"
  name  = "authentik/immich"

  data_json = jsonencode({
    OAUTH_CLIENT_ID     = authentik_provider_oauth2.immich.client_id
    OAUTH_CLIENT_SECRET = authentik_provider_oauth2.immich.client_secret
    OAUTH_ISSUER_URL    = "https://authentik.${local.base_domain}/application/o/${authentik_application.immich.slug}/"
  })
}
