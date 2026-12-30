locals {
  region = lookup(var.regions, var.loc, "europe-west2")

  # Secret Manager has no vault, so the id is what groups the secrets.
  prefix = "sec-${var.short}-${var.loc}-${terraform.workspace}-smc"

  database_name = "${local.prefix}-app-database"
  api_key_name  = "${local.prefix}-app-api-key"
  signing_name  = "${local.prefix}-app-signing-key"
  webhook_name  = "${local.prefix}-app-webhook"
  token_name    = "${local.prefix}-app-token"
}

# Labels first: one set for everything the stack makes, from the Libre DevOps labels module. It makes
# the values safe for Google Cloud (lower case, no slash or at sign) and adds where the run came from.
module "labels" {
  source  = "libre-devops/labels/google"
  version = "~> 8.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_labels = {
    application = "terraform-google-secret-manager-secret"
    managed_by  = "terraform"
  }
}

# The application that reads the secrets. It has no key: a workload runs as it, or signs in as it
# through workload identity federation.
resource "google_service_account" "app" {
  account_id   = "sa-${var.short}-${var.loc}-${terraform.workspace}-smc-app"
  display_name = "Reads its secrets in the Secret Manager example"
}

# Opened during the run and never written to state. In a real stack a value like this comes from an
# ephemeral variable, or from an ephemeral resource of the system that issues it.
ephemeral "random_password" "database" {
  length  = 40
  special = false
}

ephemeral "random_password" "signing" {
  length = 64
}

# A value that is in state already, because a managed resource made it.
resource "random_password" "webhook" {
  length  = 32
  special = false
}

# Complete call: five secrets, each given its value in a different way. deletion_protection is
# switched off on all of them, only so that this example can be applied and destroyed in one run;
# the plan says so. Leave it out, and Terraform refuses to destroy a secret.
module "secrets" {
  source = "../../"

  labels = module.labels.labels

  # The values are kept in two named regions, and nowhere else. Each region is charged for.
  replicas = {
    (local.region) = {}
    "europe-west1" = {}
  }

  # Ephemeral, never stored. Keyed by the same id as the entry in secrets.
  secret_values = {
    (local.database_name) = jsonencode({
      username = "app"
      password = ephemeral.random_password.database.result
    })
    (local.signing_name) = base64encode(ephemeral.random_password.signing.result)
  }

  # Stored in state, and only because random_password.webhook has put it there already.
  secret_values_in_state = {
    (local.webhook_name) = random_password.webhook.result
  }

  secrets = {
    # Your own value, write-only. Raise secret_data_wo_version to write a new one. The application
    # may read this secret and no other.
    (local.database_name) = {
      labels      = { data = "credentials" }
      annotations = { "used-by" = "payments-api" }
      secret_type = "OTHER_DB_CREDENTIALS"

      secret_data_wo_version = 1

      iam_members = {
        app = {
          role   = "roles/secretmanager.secretAccessor"
          member = google_service_account.app.member
        }
      }

      deletion_protection = false
    }

    # Made by the module, never stored, and kept wherever Google chooses: an empty replicas map on
    # a secret means automatic replication for it. A destroyed version can be brought back for a
    # week, not for the 30 days of the default. The key is for a 90 day pilot: Google deletes the
    # secret, and every version, 90 days after it is made.
    (local.api_key_name) = {
      generate = true
      length   = 48
      special  = false

      replicas            = {}
      version_destroy_ttl = "604800s"
      ttl                 = "7776000s"

      deletion_protection = false
    }

    # Bytes, not text: the value is given in base64 and stored as what it decodes to.
    (local.signing_name) = {
      is_secret_data_base64 = true

      deletion_protection = false
    }

    # Kept in state, so the plan warns. Terraform follows this value: when random_password.webhook
    # changes, a new version is written.
    (local.webhook_name) = {
      deletion_protection = false
    }

    # No value from Terraform: the application fetches a token and writes each one as a new
    # version itself, which it may do until the end of 2030.
    (local.token_name) = {
      write_value = false

      iam_members = {
        writer = {
          role   = "roles/secretmanager.secretVersionAdder"
          member = google_service_account.app.member
          condition = {
            title       = "until-the-end-of-2030"
            expression  = "request.time < timestamp(\"2031-01-01T00:00:00Z\")"
            description = "The application is retired then."
          }
        }
      }

      deletion_protection = false
    }
  }
}
