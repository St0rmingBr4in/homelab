# Login page: password, passkey (autofill from 1Password) or Google.
# authentik created this stage itself; it is imported to keep the login options in code.

data "authentik_stage" "default_mfa_validation" {
  name = "default-authentication-mfa-validation"
}

# shortcut: the Google source is not managed here because the provider resends consumer_secret on
# every update and the API never returns it; import it once its secret is in Vault (secret/ci/authentik).
# Set by hand: no enrollment flow and user_matching_mode = email_link, so only existing users sign in.
data "authentik_source" "google" {
  slug = "google"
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
  sources                   = [data.authentik_source.google.uuid]
  # Passkey autofill: signing in with a passkey skips the password and MFA stages.
  webauthn_stage = data.authentik_stage.default_mfa_validation.id
}
