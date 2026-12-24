# Runs in the cluster, to test the admin UIs that only Tailscale can reach.
resource "datadog_synthetics_private_location" "homelab" {
  name        = "homelab"
  description = "k3s cluster"
  tags        = ["env:prod", "managed-by:terraform"]
}

output "private_location_config" {
  description = "Worker config, stored by hand in Vault at secret/datadog-private-location"
  value       = datadog_synthetics_private_location.homelab.config
  sensitive   = true
}
