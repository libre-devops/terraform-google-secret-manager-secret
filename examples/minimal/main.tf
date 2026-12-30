locals {
  region = lookup(var.regions, var.loc, "europe-west2")
}

# Minimal call: one secret whose value the module generates. The value is written through a
# write-only argument, so it is in the secret and nowhere else: not in the plan, not in the state.
# The environment comes from the Terraform workspace (terraform.workspace), not a variable.
module "secrets" {
  source = "../../"

  secrets = {
    "sec-${var.short}-${var.loc}-${terraform.workspace}-sms-generated" = {
      generate = true

      # Only so that this example can be applied and destroyed in one run. Leave it out, and
      # Terraform refuses to destroy the secret.
      deletion_protection = false
    }
  }
}
