# Members are added with the form in add-person.tf or in the admin UI, so no address lands in this public repo.

data "authentik_group" "admins" {
  name          = "authentik Admins"
  include_users = false
}

resource "authentik_group" "jellyfin" {
  name = "Jellyfin users"
}

resource "authentik_group" "immich" {
  name = "Immich users"
}

# An application with no binding is open to every signed-in user.
resource "authentik_policy_binding" "admin_apps" {
  for_each = local.apps

  target = authentik_application.apps[each.key].uuid
  group  = data.authentik_group.admins.id
  order  = 0
}
