<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Five secrets, each given its value in a different way: your own value that never reaches the
state, a value the module generates, a binary value, a value that is in state already, and a secret
that somebody else fills. Two named regions keep the values, one secret is left to automatic
replication, and a service account is granted access to one secret alone. `deletion_protection` is
switched off, only so that the example can be destroyed again. The environment comes from the
Terraform workspace (`terraform.workspace`), not a variable. Run it with `just e2e complete`, which
applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_google"></a> [google](#requirement\_google) | >= 8.4.0, < 9.0.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | >= 3.7.0, < 4.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_google"></a> [google](#provider\_google) | >= 8.4.0, < 9.0.0 |
| <a name="provider_random"></a> [random](#provider\_random) | >= 3.7.0, < 4.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_labels"></a> [labels](#module\_labels) | libre-devops/labels/google | ~> 8.0 |
| <a name="module_secrets"></a> [secrets](#module\_secrets) | ../../ | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [google_service_account.app](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/service_account) | resource |
| [random_password.webhook](https://registry.terraform.io/providers/hashicorp/random/latest/docs/resources/password) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Google Cloud region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Google Cloud region names. | `map(string)` | <pre>{<br/>  "eun1": "europe-north1",<br/>  "euw1": "europe-west1",<br/>  "euw2": "europe-west2",<br/>  "use1": "us-east1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of secret id to the secret's full id. |
| <a name="output_labels"></a> [labels](#output\_labels) | Map of secret id to every label on the secret. |
| <a name="output_replica_locations"></a> [replica\_locations](#output\_replica\_locations) | Map of secret id to the regions that keep its value. An empty list means automatic replication. |
| <a name="output_secrets"></a> [secrets](#output\_secrets) | Map of secret id to what was built, with no value. |
| <a name="output_versions"></a> [versions](#output\_versions) | Map of secret id to the number of the version Terraform wrote. |
<!-- END_TF_DOCS -->
