variable "authentik_token" {
  description = "Authentik API token used to authenticate the Terraform provider"
  type        = string
  sensitive   = true
}

variable "google_client_secret" {
  description = "Client secret of the Google OAuth client behind the Google login source"
  type        = string
  sensitive   = true
}
