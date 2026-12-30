# Media apps sign users in with their own OIDC client; a forward-auth proxy would block their mobile and TV apps.

locals {
  immich_url   = "https://immich.${local.base_domain}"
  jellyfin_url = "https://jellyfin.${local.base_domain}"

  media_apps = {
    immich = {
      name        = "Immich"
      url         = local.immich_url
      description = "Photos"
      group       = authentik_group.immich.id
      # The mobile app, and the Tailscale address (tailscale-ingress.yaml) for devices still set up with it.
      redirect_uris = concat(["app.immich:///oauth-callback"], flatten([
        for host in [local.immich_url, "https://immich.tail2e3d9.ts.net"] : ["${host}/auth/login", "${host}/user-settings"]
      ]))
      welcome = <<-EOT
        IMMICH : voir et sauvegarder tes photos
        Adresse : ${local.immich_url}
        1. Immich passe par Tailscale, une application gratuite. Installe-la : https://tailscale.com/download
        2. Connecte-toi à Tailscale avec ton compte Google.
        3. Ouvre l'invitation Tailscale que tu vas recevoir séparément et accepte-la.
        4. Laisse Tailscale activé et ouvre l'adresse d'Immich : la connexion avec Google se lance toute seule.
        Sur téléphone, installe l'application Immich, saisis la même adresse, puis touche « Se connecter avec Google ».
      EOT
    }
    jellyfin = {
      name          = "Jellyfin"
      url           = local.jellyfin_url
      description   = "Movies and shows"
      group         = authentik_group.jellyfin.id
      redirect_uris = ["${local.jellyfin_url}/sso/OID/redirect/authentik"]
      welcome       = <<-EOT
        JELLYFIN : regarder des films et des séries
        Adresse : ${local.jellyfin_url}
        Clique sur « Se connecter avec Google ».

        JELLYSEERR : demander de nouveaux films et séries
        Adresse : https://jellyseerr.${local.base_domain}
        1. Connecte-toi d'abord à Jellyfin.
        2. Ouvre Jellyseerr et clique sur « Quick Connect » : un code s'affiche.
        3. Saisis ce code dans Jellyfin, sur cette page : ${local.jellyfin_url}/web/#/quickconnect
        4. De retour dans Jellyseerr, cherche un film ou une série et fais ta demande. Elle sera validée avant le téléchargement.
      EOT
    }
  }
}

data "authentik_certificate_key_pair" "default" {
  name = "authentik Self-signed Certificate"
}

resource "authentik_provider_oauth2" "media" {
  for_each = local.media_apps

  name                = each.value.name
  authentication_flow = authentik_flow.google_login.uuid
  authorization_flow  = data.authentik_flow.default_authorization.id
  invalidation_flow   = data.authentik_flow.default_invalidation.id

  client_id = each.key
  # Newly created providers get no grant types unless they are listed.
  grant_types = ["authorization_code", "refresh_token"]
  # These apps verify ID tokens with RS256; Authentik signs with HS256 without a key.
  signing_key = data.authentik_certificate_key_pair.default.id

  allowed_redirect_uris = [
    for url in each.value.redirect_uris : {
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
