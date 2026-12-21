# Media apps sign users in with their own OIDC client; a forward-auth proxy would block their mobile and TV apps.

locals {
  media_apps = {
    immich = {
      name        = "Immich"
      url         = "https://immich.tail2e3d9.ts.net"
      description = "Photos"
      group       = authentik_group.immich.id
      redirects   = ["/auth/login", "/user-settings"]
      app_scheme  = "app.immich:///oauth-callback"
    }
    jellyfin = {
      name        = "Jellyfin"
      url         = "https://jellyfin.${local.base_domain}"
      description = "Movies and shows"
      group       = authentik_group.jellyfin.id
      redirects   = ["/sso/OID/redirect/authentik"]
      app_scheme  = null
    }
  }
}

data "authentik_certificate_key_pair" "default" {
  name = "authentik Self-signed Certificate"
}

resource "authentik_provider_oauth2" "media" {
  for_each = local.media_apps

  name               = each.value.name
  authorization_flow = data.authentik_flow.default_authorization.id
  invalidation_flow  = data.authentik_flow.default_invalidation.id

  client_id = each.key
  # Newly created providers get no grant types unless they are listed.
  grant_types = ["authorization_code", "refresh_token"]
  # These apps verify ID tokens with RS256; Authentik signs with HS256 without a key.
  signing_key = data.authentik_certificate_key_pair.default.id

  allowed_redirect_uris = [
    for url in concat([for path in each.value.redirects : "${each.value.url}${path}"], compact([each.value.app_scheme])) : {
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

resource "authentik_application" "media" {
  for_each = local.media_apps

  name               = each.value.name
  slug               = each.key
  protocol_provider  = authentik_provider_oauth2.media[each.key].id
  meta_launch_url    = each.value.url
  meta_description   = each.value.description
  policy_engine_mode = "any"
  open_in_new_tab    = true
}

resource "authentik_policy_binding" "media" {
  for_each = merge([
    for app, cfg in local.media_apps : {
      "${app}-admins" = { app = app, group = data.authentik_group.admins.id, order = 0 }
      "${app}-users"  = { app = app, group = cfg.group, order = 1 }
    }
  ]...)

  target = authentik_application.media[each.value.app].uuid
  group  = each.value.group
  order  = each.value.order
}

# Separate from each app's own secret path so Terraform owns only the keys it generates.
resource "vault_kv_secret_v2" "media_authentik" {
  for_each = local.media_apps

  mount = "secret"
  name  = "authentik/${each.key}"

  data_json = jsonencode({
    OAUTH_CLIENT_ID     = authentik_provider_oauth2.media[each.key].client_id
    OAUTH_CLIENT_SECRET = authentik_provider_oauth2.media[each.key].client_secret
    OAUTH_ISSUER_URL    = "https://authentik.${local.base_domain}/application/o/${authentik_application.media[each.key].slug}/"
  })
}

moved {
  from = authentik_provider_oauth2.immich
  to   = authentik_provider_oauth2.media["immich"]
}

moved {
  from = authentik_application.immich
  to   = authentik_application.media["immich"]
}

moved {
  from = authentik_policy_binding.immich["0"]
  to   = authentik_policy_binding.media["immich-admins"]
}

moved {
  from = authentik_policy_binding.immich["1"]
  to   = authentik_policy_binding.media["immich-users"]
}

moved {
  from = vault_kv_secret_v2.immich_authentik
  to   = vault_kv_secret_v2.media_authentik["immich"]
}
