# Admin-only form, usable from a phone, that creates an account and picks its media apps.

resource "authentik_flow" "add_person" {
  name           = "Add a person"
  title          = "Add a person"
  slug           = "add-person"
  designation    = "stage_configuration"
  authentication = "require_superuser"
}

resource "authentik_stage_prompt_field" "add_person_name" {
  name      = "add-person-name"
  field_key = "name"
  label     = "Name"
  type      = "text"
  required  = true
  order     = 0
}

resource "authentik_stage_prompt_field" "add_person_email" {
  name      = "add-person-email"
  field_key = "email"
  label     = "Google account email"
  type      = "email"
  required  = true
  order     = 1
}

resource "authentik_stage_prompt_field" "add_person_app" {
  for_each = local.media_apps

  name      = "add-person-${each.key}"
  field_key = each.key
  label     = each.value.name
  type      = "checkbox"
  required  = false
  order     = 2
}

resource "authentik_policy_expression" "add_person_new_email" {
  name       = "add-person-new-email"
  expression = <<-EOT
    from django.db.models import Q
    from authentik.core.models import User

    email = request.context["prompt_data"]["email"].strip()
    if User.objects.filter(Q(email__iexact=email) | Q(username__iexact=email)).exists():
        ak_message("This person already has an account. Change their groups in the admin interface.")
        return False
    return True
  EOT
}

resource "authentik_stage_prompt" "add_person" {
  name = "add-person-prompt"
  fields = concat(
    [authentik_stage_prompt_field.add_person_name.id, authentik_stage_prompt_field.add_person_email.id],
    [for field in authentik_stage_prompt_field.add_person_app : field.id],
  )
  validation_policies = [authentik_policy_expression.add_person_new_email.id]
}

resource "authentik_flow_stage_binding" "add_person_prompt" {
  target = authentik_flow.add_person.uuid
  stage  = authentik_stage_prompt.add_person.id
  order  = 0
}

# always_create: any other mode would write the form onto the signed-in admin's own account.
resource "authentik_stage_user_write" "add_person" {
  name                     = "add-person-write"
  user_creation_mode       = "always_create"
  user_type                = "internal"
  create_users_as_inactive = false
}

resource "authentik_flow_stage_binding" "add_person_write" {
  target               = authentik_flow.add_person.uuid
  stage                = authentik_stage_user_write.add_person.id
  order                = 10
  evaluate_on_plan     = false
  re_evaluate_policies = true
}

# Google sign-in matches the email exactly, and Google reports it in lowercase.
resource "authentik_policy_expression" "add_person_prepare" {
  name       = "add-person-prepare"
  expression = <<-EOT
    context = request.context["flow_plan"].context
    data = context["prompt_data"]
    data["email"] = data["username"] = data["email"].strip().lower()
    apps = ${jsonencode({ for app, cfg in local.media_apps : app => { group = cfg.group, welcome = cfg.welcome } })}
    chosen = [cfg for app, cfg in apps.items() if data.get(app)]
    context["groups"] = [cfg["group"] for cfg in chosen]
    ak_message(f"Creating account for {data['email']}")
    if chosen:
        queued = ak_send_email(
            data["email"],
            "Ton compte est prêt",
            body="\n".join([
                f"Bonjour {data['name']},\n",
                f"Ton compte est prêt. Connecte-toi toujours avec Google et l'adresse {data['email']} : il n'y a pas de mot de passe à créer.\n",
                *[cfg["welcome"] for cfg in chosen],
                "À bientôt !",
            ]),
        )
        if not queued:
            ak_message("The welcome email could not be sent.")
    return True
  EOT
}

resource "authentik_policy_binding" "add_person_prepare" {
  target = authentik_flow_stage_binding.add_person_write.id
  policy = authentik_policy_expression.add_person_prepare.id
  order  = 0
}

# Library tile. Its /application/launch/add-person/ URL also asks for sign-in first, so it can be bookmarked.
resource "authentik_application" "add_person" {
  name             = "Add a person"
  slug             = "add-person"
  meta_launch_url  = "https://authentik.${local.base_domain}/if/flow/${authentik_flow.add_person.slug}/"
  meta_description = "Create an account and choose its apps"
}

resource "authentik_policy_binding" "add_person_admins" {
  target = authentik_application.add_person.uuid
  group  = data.authentik_group.admins.id
  order  = 0
}
