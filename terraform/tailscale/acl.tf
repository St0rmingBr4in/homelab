resource "tailscale_acl" "acl" {
  acl = jsonencode({
    tagOwners = {
      "tag:servers" = ["autogroup:admin"]
      # Required by the Tailscale Kubernetes operator: the OAuth client used by
      # the operator (secret/tailscale-oauth) needs this tag in scope so it can
      # mint authkeys for the proxy pods it spawns (ts-traefik, egress, etc.).
      "tag:k8s-operator" = ["autogroup:admin"]
      # The traefik proxy still carries this tag; new proxies get tag:k8s-operator.
      "tag:k8s" = ["autogroup:admin"]
    }

    # Auto-approve exit node advertisements from tagged servers so that
    # re-provisioning inlet does not require manual admin-console approval.
    autoApprovers = {
      exitNode = ["tag:servers"]
    }

    acls = [
      # Sources are listed because "*" would also let in everyone a machine is shared with.
      {
        action = "accept"
        src    = ["autogroup:admin", "tag:servers", "tag:k8s-operator", "tag:k8s"]
        dst    = ["*:*"]
      },
      # Guests, on their own Tailscale account, only see the machines shared with them. Share only immich:
      # this tag also covers traefik-tailnet, which serves the admin UIs.
      {
        action = "accept"
        src    = ["autogroup:shared"]
        dst    = ["tag:k8s-operator:443"]
      }
    ]

    # Tailscale refuses the policy if an outsider could reach a server.
    tests = [
      {
        src  = "guest@example.com"
        deny = ["tag:servers:22"]
      }
    ]

    ssh = [
      # Allow SSH from any node to tagged servers (for Tailscale SSH)
      {
        action = "accept"
        src    = ["autogroup:admin"]
        dst    = ["tag:servers"]
        users  = ["autogroup:nonroot", "root"]
      }
    ]
  })
}
