# Login page: password, passkey autofill or Google.
# These objects were made outside Terraform; they are imported to keep the login options in code.

data "authentik_stage" "default_mfa_validation" {
  name = "default-authentication-mfa-validation"
}

import {
  to = authentik_source_oauth.google
  id = "google"
}

# No enrollment flow: a Google account only signs in to an existing user with the same email.
resource "authentik_source_oauth" "google" {
  name                = "Google"
  slug                = "google"
  provider_type       = "google"
  consumer_key        = "157019192759-p5sl1p5v464f872j28uqic02lm4ado7a.apps.googleusercontent.com"
  consumer_secret     = var.google_client_secret
  authentication_flow = data.authentik_flow.default_source_authentication.id
  user_matching_mode  = "email_link"
  pkce                = "S256"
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
