# Login: Google for everyone; password and passkey for admins only, on a separate page (see the brand below).
# These objects were made outside Terraform; they are imported to keep the login options in code.

data "authentik_stage" "default_mfa_validation" {
  name = "default-authentication-mfa-validation"
}

import {
  to = authentik_source_oauth.google
  id = "google"
}

# A Google account only signs in to an existing user with the same email; unknown accounts are refused.
resource "authentik_source_oauth" "google" {
  name                = "Google"
  slug                = "google"
  provider_type       = "google"
  consumer_key        = "157019192759-p5sl1p5v464f872j28uqic02lm4ado7a.apps.googleusercontent.com"
  consumer_secret     = var.google_client_secret
  authentication_flow = data.authentik_flow.default_source_authentication.id
  enrollment_flow     = authentik_flow.google_unknown_account.uuid
  user_matching_mode  = "email_link"
  pkce                = "S256"
}

# Without an enrollment flow, Authentik answers unknown accounts with a raw "Bad Request" page.
resource "authentik_flow" "google_unknown_account" {
  name        = "Unknown Google account"
  title       = "Accès refusé"
  slug        = "google-unknown-account"
  designation = "enrollment"
  background  = authentik_brand.default.branding_default_flow_background
}

resource "authentik_stage_deny" "google_unknown_account" {
  name         = "google-unknown-account"
  deny_message = "Ce compte Google n'a pas accès à ce service. Essaie avec un autre compte Google ou demande un accès à l'administrateur."
}

resource "authentik_flow_stage_binding" "google_unknown_account" {
  target = authentik_flow.google_unknown_account.uuid
  stage  = authentik_stage_deny.google_unknown_account.id
  order  = 0
}

import {
  to = authentik_stage_identification.default
  id = "109bf99a-a8bb-4310-b416-4dcedee67430"
}

resource "authentik_stage_identification" "default" {
  name                      = "default-authentication-identification"
  user_fields               = ["email", "username"]
  case_insensitive_matching = true
  show_matched_user         = true
  pretend_user_exists       = true
  sources                   = [authentik_source_oauth.google.uuid]
  # Passkey autofill: signing in with a passkey skips the password and MFA stages.
  webauthn_stage = data.authentik_stage.default_mfa_validation.id
}

# After Google, admins also confirm with their passkey; other users sign in with Google alone.
resource "authentik_flow_stage_binding" "source_mfa" {
  target               = data.authentik_flow.default_source_authentication.id
  stage                = data.authentik_stage.default_mfa_validation.id
  order                = -10
  evaluate_on_plan     = false
  re_evaluate_policies = true
}

resource "authentik_policy_binding" "source_mfa_admins" {
  target = authentik_flow_stage_binding.source_mfa.id
  group  = data.authentik_group.admins.id
  order  = 0
}

# Everyone but admins signs in with Google only. This runs after the password so it reveals nothing
# about which accounts exist, and it also stops passkeys and app passwords.
resource "authentik_stage_deny" "google_only" {
  name         = "google-only"
  deny_message = "Sign in with Google instead."
}

resource "authentik_flow_stage_binding" "google_only" {
  target               = data.authentik_flow.default_authentication.id
  stage                = authentik_stage_deny.google_only.id
  order                = 90
  evaluate_on_plan     = false
  re_evaluate_policies = true
}

resource "authentik_policy_binding" "google_only_non_admins" {
  target = authentik_flow_stage_binding.google_only.id
  group  = data.authentik_group.admins.id
  negate = true
  order  = 0
}

# The default sign-in: with one source and no field to fill in, Authentik goes straight to Google.
resource "authentik_flow" "google_login" {
  name           = "Sign in with Google"
  title          = "Sign in with Google"
  slug           = "google-login"
  designation    = "authentication"
  authentication = "none"
}

resource "authentik_stage_identification" "google_login" {
  name    = "google-login-identification"
  sources = [authentik_source_oauth.google.uuid]
}

resource "authentik_flow_stage_binding" "google_login" {
  target = authentik_flow.google_login.uuid
  stage  = authentik_stage_identification.google_login.id
  order  = 0
}

import {
  to = authentik_brand.default
  id = "61fad8be-980b-47a4-a7b1-ca881a136233"
}

# Emergency admin login: see the Authentik README.
resource "authentik_brand" "default" {
  domain              = "authentik-default"
  default             = true
  flow_authentication = authentik_flow.google_login.uuid

  # Branding and the other flows are edited in the admin interface.
  lifecycle {
    ignore_changes = [
      branding_custom_css,
      branding_default_flow_background,
      branding_favicon,
      branding_logo,
      branding_title,
      flow_invalidation,
      flow_user_settings,
    ]
  }
}
