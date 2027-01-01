# Import existing domain:
#   terraform import digitalocean_domain.st0rmingbr4in_com st0rmingbr4in.com
resource "digitalocean_domain" "st0rmingbr4in_com" {
  name = "st0rmingbr4in.com"
  lifecycle {
    prevent_destroy = true
  }
}

# inlet A record → reserved IP (stable across droplet reprovisioning)
resource "digitalocean_record" "inlet" {
  domain = digitalocean_domain.st0rmingbr4in_com.id
  type   = "A"
  name   = "inlet"
  value  = digitalocean_reserved_ip.inlet.ip_address
  ttl    = 300
}

# Wildcard CNAME → inlet, for every name without its own record
resource "digitalocean_record" "wildcard" {
  domain = digitalocean_domain.st0rmingbr4in_com.id
  type   = "CNAME"
  name   = "*"
  value  = "${digitalocean_record.inlet.fqdn}."
  ttl    = 300
}

# Admin UIs, only served over Tailscale. The address is the traefik-tailnet Service's:
#   kubectl get svc traefik-tailnet -n kube-system
resource "digitalocean_record" "tailnet" {
  for_each = toset(["argocd", "bazarr", "cleanuparr", "home", "nas", "nas-ui", "prowlarr", "qbittorrent", "radarr", "sonarr", "vault", "woodpecker"])

  domain = digitalocean_domain.st0rmingbr4in_com.id
  type   = "A"
  name   = each.key
  value  = "100.71.159.81"
  ttl    = 300
}

# Immich over Tailscale; Pi-hole answers with the LAN address at home. The address is the traefik-immich-guests Service's.
resource "digitalocean_record" "immich" {
  domain = digitalocean_domain.st0rmingbr4in_com.id
  type   = "A"
  name   = "immich"
  value  = "100.103.66.47"
  ttl    = 300
}

import {
  to = digitalocean_record.powerhouse_hard
  id = "st0rmingbr4in.com,1771296744"
}

resource "digitalocean_record" "powerhouse_hard" {
  domain = digitalocean_domain.st0rmingbr4in_com.id
  type   = "A"
  name   = "powerhouse.hard"
  value  = "192.168.69.73"
  ttl    = 3600
}
