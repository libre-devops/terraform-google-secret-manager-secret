<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Google Secret Manager Secret

Terraform module for Secret Manager secrets with secure defaults: a value never reaches Terraform
state, a secret cannot be destroyed by accident, and a destroyed version can be brought back for 30
days.

[![CI](https://github.com/libre-devops/terraform-google-secret-manager-secret/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-google-secret-manager-secret/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-google-secret-manager-secret?sort=semver&label=release)](https://github.com/libre-devops/terraform-google-secret-manager-secret/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-google-secret-manager-secret)](./LICENSE)

---

## Overview

The key of the `secrets` map is the secret's id. Secret Manager has no vault: a secret stands on
its own in a project, so the id is what groups secrets (`sec-ldo-euw2-dev-app-database`). One
secret with `generate = true` is a complete call, and each secret is built with these defaults:

| Setting | Default | Why |
|---------|---------|-----|
| Where the value goes | a write-only argument (`secret_data_wo`) | The provider's `secret_data` keeps the value in Terraform state, where anyone who can read the state can read it. A write-only value is in the secret and nowhere else: not in the plan, not in the state. |
| `deletion_protection` | `true` | Google deletes a secret and every version at once, with no way back. With this on, Terraform refuses to destroy the secret until you switch it off and apply. The provider leaves it off. |
| `version_destroy_ttl` | `2592000s` (30 days) | Google destroys a version at once. With a delay, a destroyed version is only disabled at first and can be brought back until the time is up. Takes 1 to 1000 days; `0s` switches it off. |

Every default has a switch, and the plan warns when one is turned off. Everything else the provider
has for a secret, its version and a grant on it is an input too: `replicas`, `kms_key_name`,
`expire_time`, `ttl`, `rotation`, `topics`, `version_aliases`, `annotations`, `tags`,
`secret_type`, `iam_members` and the rest, each left out unless you set it. A version has to exist
before `version_aliases` can name it, so add an alias in a later apply than the one that writes the
version.

The Secret Manager API (`secretmanager.googleapis.com`) has to be enabled on the project. The
[organisation bootstrap](https://github.com/libre-devops/terraform-gcp-org-bootstrap) enables APIs
through its `activate_apis` input.

The outputs are maps by secret id: `ids` (what an IAM grant or another resource takes), `names`,
`secret_ids`, `versions`, `version_ids`, `replica_locations` and `labels`, plus `secrets`, a summary
of each secret with no value in it.

### Giving a secret its value

The `secrets` map holds no values. Each secret takes its value from one place:

| Source | How | In state |
|--------|-----|----------|
| `generate = true` | The module makes the value with an ephemeral `random_password`. `length`, `special`, `override_special` and the `min_` counts shape it. | No |
| `secret_values` | Your value, keyed by secret id. The variable is ephemeral, so give it from an ephemeral variable or resource. | No |
| `secret_values_in_state` | Your value, keyed by secret id, for a value that is in state already (one that another resource made). The plan warns. | Yes |
| `write_value = false` | No value from Terraform, for a secret that an application or a rotation job fills. | No |

A binary value is given in base64 with `is_secret_data_base64 = true`, and can be write-only like
any other. A value takes up to 64 KiB.

### Writing a new value

Terraform cannot see a write-only value change, so raise `secret_data_wo_version` to write it again
(a generated secret gets a new value). A value kept in state is followed without it.

A value cannot be edited in place: a new value is a new version. Terraform destroys the version it
wrote before and then writes the new one, so for a moment the old version is disabled and the new
one is not there yet. With the default `version_destroy_ttl` the old version stays, disabled, for
30 days and can be enabled again. `version_deletion_policy = "ABANDON"` leaves the old version as
it is, still enabled, for you to tidy up. Google's advice is to have a workload read a version by
its number, which the `versions` output gives, and not `latest`.

### Where a secret is kept

With nothing set, replication is automatic: Google chooses the regions, which is what Google
recommends for most users. `replicas`, on the module or on one secret, names the regions instead:

```hcl
  replicas = {
    "europe-west2" = {}
    "europe-west1" = { kms_key_name = var.europe_west1_key }
  }
```

Each region is charged for, and a write fails while one of them is down. In an organisation that
restricts resource locations, a secret with automatic replication can only be made where the
global location is allowed, so name the regions. Without a key Google encrypts the value with its
own. A key for automatic replication (`kms_key_name` on the secret) has to be in the Cloud KMS
`global` location; a key for a replica has to be in that replica's region. Where a secret is kept
(automatic, or which regions) cannot be changed afterwards: a change replaces the secret. A key
can be changed, and the new one is used for the versions written after that.

### Access

IAM decides who reads a secret, and a role granted on the project covers every secret in it.
`iam_members` grants a role on one secret alone, which is the least access that works:
`roles/secretmanager.secretAccessor` reads the value, `roles/secretmanager.secretVersionAdder` adds
versions, `roles/secretmanager.secretVersionManager` adds and manages them, and
`roles/secretmanager.viewer` sees the metadata only. The grants are added to whatever else is
granted on the secret. `allUsers` and `allAuthenticatedUsers` are refused.

### Rotation

Secret Manager does not change a value itself. `topics` names up to 10 Pub/Sub topics that are told
when the secret or a version changes, and `rotation` makes Google send a rotation message to them
at `next_rotation_time` and then every `rotation_period`. Something of yours has to listen and
write the new version. The Secret Manager service agent needs `roles/pubsub.publisher` on each
topic. Google moves `next_rotation_time` on after each message, so the time in your configuration
is only where the schedule starts.

### Cost

Google charges for each active version, enabled or disabled, in each location, and for reads. A
destroyed version is free. So a secret in two named regions costs twice a secret in one, a secret
with automatic replication counts as one location, and a version waiting out `version_destroy_ttl`
is still charged for, because it is disabled and not yet destroyed. See
[Secret Manager pricing](https://cloud.google.com/secret-manager/pricing).

### What cannot be undone

- Deleting a secret. Google deletes it and every version at once, and `version_destroy_ttl` does
  not help: it delays the destruction of a version, not of the secret.
- `expire_time` and `ttl`. At that time Google deletes the secret and every version, with no
  warning and whatever `deletion_protection` says, because that guard is Terraform's own.
- Destroying a Cloud KMS key that a secret names. The versions it encrypted cannot be read again.
- Where a secret is kept (automatic replication, or the regions in `replicas`), `secret_type` and
  `tags`. A change to one of them replaces the secret, and Terraform refuses that too while
  `deletion_protection` is on.

### Not in this module

- Regional secrets (`google_secret_manager_regional_secret`), which Google offers for data
  residency. `replicas` names the regions that keep a value; a regional secret is a different
  resource.
- The authoritative IAM resources (`google_secret_manager_secret_iam_binding` and
  `google_secret_manager_secret_iam_policy`), which take away grants made elsewhere.
- The Pub/Sub topics and the Cloud KMS keys a secret names. They have to exist.

## Azure equivalent

| Azure                         | Google Cloud                                     | Notes                                                                                                                                                                                                                                                                                              |
|-------------------------------|--------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Azure Key Vault (secrets)     | Secret Manager                                   | A Key Vault secret lives in a vault, which holds the region, the network rules and the access model. A Secret Manager secret stands on its own in a project, with its own replication and its own grants. A value takes up to 25 KB in Key Vault and 64 KiB in Secret Manager. Both keep versions. |
| Azure Key Vault (soft delete) | Secret Manager (delayed destruction of versions) | Key Vault keeps a deleted secret for 7 to 90 days, always. Secret Manager can keep a destroyed version for 1 to 1000 days, off unless asked for, and a deleted secret is gone at once. An expired Key Vault secret can still be read; an expired Secret Manager secret is deleted.                 |
| Azure RBAC                    | IAM                                              | Key Vault Secrets User is `roles/secretmanager.secretAccessor`. Both can be granted on one secret. Microsoft recommends the vault scope and a vault for each application; Google recommends the lowest level, which is the secret.                                                                 |
| Azure Event Grid              | Pub/Sub                                          | Key Vault tells Event Grid when a secret is about to expire, has expired or has a new version. Secret Manager tells a secret's `topics` when it or a version changes, and when a rotation is due. Neither changes the value itself.                                                                |
| Azure Key Vault (keys)        | Cloud KMS                                        | Key Vault encrypts the secrets in a vault with a key hierarchy of its own. Secret Manager does the same unless `kms_key_name` names a key of yours. This module does not create the key.                                                                                                           |

Libre DevOps Azure module: [terraform-azurerm-keyvault-secret](https://github.com/libre-devops/terraform-azurerm-keyvault-secret).

## Usage

```hcl
module "secrets" {
  source  = "libre-devops/secret-manager-secret/google"
  version = "~> 8.0"

  labels = module.labels.labels

  # Ephemeral, never stored. Keyed by the same id as the entry in secrets.
  secret_values = {
    "sec-ldo-euw2-dev-app-database" = var.database_password
  }

  secrets = {
    "sec-ldo-euw2-dev-app-database" = {
      iam_members = {
        app = {
          role   = "roles/secretmanager.secretAccessor"
          member = "serviceAccount:${var.app_service_account}"
        }
      }
    }

    "sec-ldo-euw2-dev-app-api-key" = { generate = true }
  }
}

variable "database_password" {
  description = "Given for the run and never stored."
  type        = string
  ephemeral   = true
}
```

Kept in the United Kingdom and Belgium only, with a destroyed version kept for a week:

```hcl
  replicas = {
    "europe-west2" = {}
    "europe-west1" = {}
  }

  secrets = {
    "sec-ldo-euw2-dev-app-api-key" = {
      generate            = true
      version_destroy_ttl = "604800s"
    }
  }
```

## Examples

- [`examples/minimal`](./examples/minimal) - one secret whose value the module generates.
- [`examples/complete`](./examples/complete) - five secrets, each given its value in a different
  way, in two named regions, with a service account granted access to one of them.

## Terraform tests

[`tests/defaults.tftest.hcl`](./tests/defaults.tftest.hcl) holds the module's own tests, run by
`just test` and in CI. The google provider is mocked, so they need no credentials: each default,
each switch and the warning it raises, each way to give a value, and each input the module refuses.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `value_kept_out_of_state` | `google_secret_manager_secret_version` | Use `secret_data_wo` and `secret_data_wo_version` instead of `secret_data`, so that the value is not stored in Terraform state. |
| `deletion_protection_on` | `google_secret_manager_secret` | Set `deletion_protection` to true (or `deletion_policy` to `PREVENT`), so that Terraform refuses to destroy the secret. |
| `version_destruction_delayed` | `google_secret_manager_secret` | Set `version_destroy_ttl`, so that a destroyed version can be brought back until the time is up. |
| `no_public_members` | `google_secret_manager_secret_iam_member` | Name the people or service accounts that may use the secret, not `allUsers` or `allAuthenticatedUsers`. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-gcp` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs`. The plan, apply and destroy recipes mirror the
action: they read the state bucket from `GCP_TFSTATE_BUCKET` and sign in with your own
`gcloud auth application-default login`, with no keys. `just e2e` applies an example then always
destroys it, defaulting to `minimal`, so nothing is left running. Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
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

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [google_secret_manager_secret.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/secret_manager_secret) | resource |
| [google_secret_manager_secret_iam_member.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/secret_manager_secret_iam_member) | resource |
| [google_secret_manager_secret_version.this](https://registry.terraform.io/providers/hashicorp/google/latest/docs/resources/secret_manager_secret_version) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_labels"></a> [labels](#input\_labels) | Labels to apply to the secrets. A secret's own labels are added to these. | `map(string)` | `{}` | no |
| <a name="input_project"></a> [project](#input\_project) | Id of the project to create the secrets in. Unset means the provider's project. | `string` | `null` | no |
| <a name="input_replicas"></a> [replicas](#input\_replicas) | Regions that keep the secrets' values, keyed by region (europe-west2), each with an optional<br/>kms\_key\_name for a Cloud KMS key in that region. This is user-managed replication. Empty, the<br/>default, means automatic replication: Google chooses the regions. A secret's own replicas<br/>replace this map. Where a secret is kept cannot be changed afterwards: a change replaces the<br/>secret. | <pre>map(object({<br/>    kms_key_name = optional(string)<br/>  }))</pre> | `{}` | no |
| <a name="input_secret_values"></a> [secret\_values](#input\_secret\_values) | The values that stay out of state, keyed by the same secret id used in secrets. This is the<br/>default way to give a value. The variable is ephemeral: its values are used only during the<br/>run, written through the provider's write-only secret\_data\_wo, and never stored in the plan or<br/>the state. Give it from an ephemeral source (an ephemeral variable or resource). An id goes in<br/>this map or in secret\_values\_in\_state, never in both. | `map(string)` | `{}` | no |
| <a name="input_secret_values_in_state"></a> [secret\_values\_in\_state](#input\_secret\_values\_in\_state) | Values written through the provider's secret\_data argument instead, so they are kept in<br/>Terraform state (marked sensitive), keyed by the same secret id used in secrets. Anyone who can<br/>read the state can read them. In return Terraform follows the value: a change here is planned<br/>and written as a new version with no secret\_data\_wo\_version bump. Use it for a value that is in<br/>state already (a key or connection string taken from another resource), where keeping it out of<br/>this state gains nothing; use secret\_values otherwise. | `map(string)` | `{}` | no |
| <a name="input_secrets"></a> [secrets](#input\_secrets) | Secrets to create, keyed by secret id. Secret Manager has no vault: a secret stands on its own<br/>in a project, so the id is what groups secrets (sec-ldo-euw2-dev-app-db-password), and IAM<br/>grants go on the project or on one secret. An id takes 1 to 255 letters, digits, hyphens and<br/>underscores, and cannot be changed.<br/><br/>Secure defaults: a value is written through a write-only argument and never stored in state;<br/>deletion\_protection = true, so Terraform refuses to destroy the secret, because Google deletes<br/>a secret at once with no way back; and version\_destroy\_ttl = "2592000s" (30 days), so a<br/>destroyed version is only disabled at first and can be brought back for 30 days (Google<br/>destroys it at once when this is unset). The plan warns when one of them is switched off.<br/><br/>VALUE: this map holds no values. Each secret takes its value from one place:<br/>- generate = true: the module makes it with an ephemeral random\_password (never stored).<br/>  length, special, override\_special and the min\_ counts shape it.<br/>- secret\_values: your value, write-only, never stored. This is the default.<br/>- secret\_values\_in\_state: your value, kept in state.<br/>- write\_value = false: no value from Terraform, for a secret that another writer fills.<br/>A write-only value is not tracked, so Terraform cannot see it change: raise<br/>secret\_data\_wo\_version to write it again (a generated secret gets a new value). It starts at 1<br/>and must be left unset for a value kept in state. A value cannot be edited in place: a new<br/>value is a new version, and Terraform destroys the version it wrote before, which with<br/>version\_destroy\_ttl set means disabled now and destroyed later. is\_secret\_data\_base64 = true<br/>says the value is base64 and is to be stored as the bytes it decodes to, which is how a binary<br/>value is given. version\_enabled = false writes the version disabled. version\_deletion\_policy<br/>says what happens to the version when Terraform removes it: DELETE (the default) destroys it,<br/>DISABLE disables it, ABANDON leaves it as it is.<br/><br/>WHERE IT IS KEPT: replicas names the regions that keep this secret's value, keyed by region,<br/>each with an optional kms\_key\_name. Unset, the module's replicas are used; an empty map means<br/>automatic replication for this secret. kms\_key\_name on the secret itself is the Cloud KMS key<br/>for automatic replication, which has to be in the global location. Without a key Google<br/>encrypts the value with its own. Where a secret is kept (automatic, or which regions) cannot be<br/>changed afterwards: a change replaces the secret.<br/><br/>HOW LONG IT LASTS: deletion\_protection and deletion\_policy (DELETE, PREVENT or ABANDON) are<br/>Terraform's own guards and are not sent to Google. version\_destroy\_ttl takes 1 to 1000 days in<br/>seconds ("86400s" to "86400000s"); "0s" switches the delay off. expire\_time (a timestamp) or ttl<br/>(seconds from creation, such as "604800s") makes Google delete the secret and every version at<br/>that time, with no warning and no way back; give one or neither.<br/><br/>ACCESS: IAM decides who reads a secret. iam\_members grants roles on this secret alone, keyed by<br/>any name you choose (the key only has to be known at plan): each takes a role, such as<br/>roles/secretmanager.secretAccessor, a member, such as serviceAccount:name@project.iam.gserviceaccount.com,<br/>and an optional condition with a title, a CEL expression and a description. The grants are<br/>added to whatever else is granted on the secret; nothing is taken away. allUsers and<br/>allAuthenticatedUsers are refused: a secret that everyone can read is not a secret.<br/><br/>ROTATION: Secret Manager does not change a value itself. topics names up to 10 Pub/Sub topics<br/>(projects/my-project/topics/my-topic) that are told when the secret or a version changes, and<br/>rotation makes Google send a rotation message to them at next\_rotation\_time (a timestamp at<br/>least five minutes ahead) and then every rotation\_period (seconds, "3600s" at least). Something<br/>of yours has to listen and write the new version.<br/><br/>labels are added to the module's labels. annotations hold other tools' notes about the secret;<br/>a key takes letters, digits, hyphens, underscores and dots, and no slash.<br/>tags binds Resource Manager tags (tagKeys/123 = tagValues/456). secret\_type says what the value<br/>is (OTHER\_DB\_CREDENTIALS, ACCESS\_KEY, CERTIFICATE or OTHER), and Google then checks the shape<br/>of each version. A change to tags or secret\_type replaces the secret. version\_aliases names<br/>versions (alias = version number); a version has to exist before it can be given an alias, so<br/>add an alias in a later apply than the one that writes the version. timeouts and<br/>version\_timeouts set the create, update and delete timeouts of the secret and of its version;<br/>unset uses the provider's defaults. | <pre>map(object({<br/>    annotations = optional(map(string), {})<br/>    labels      = optional(map(string), {})<br/>    secret_type = optional(string)<br/>    tags        = optional(map(string))<br/><br/>    # Where the value is kept.<br/>    kms_key_name = optional(string)<br/>    replicas = optional(map(object({<br/>      kms_key_name = optional(string)<br/>    })))<br/><br/>    # How long the secret and its versions last.<br/>    deletion_policy     = optional(string)<br/>    deletion_protection = optional(bool, true)<br/>    expire_time         = optional(string)<br/>    ttl                 = optional(string)<br/>    version_destroy_ttl = optional(string, "2592000s")<br/><br/>    version_aliases = optional(map(string), {})<br/><br/>    # Where the value comes from. The value itself is never given here.<br/>    write_value             = optional(bool, true)<br/>    secret_data_wo_version  = optional(number)<br/>    is_secret_data_base64   = optional(bool, false)<br/>    version_enabled         = optional(bool, true)<br/>    version_deletion_policy = optional(string)<br/><br/>    # Used only when generate = true.<br/>    generate         = optional(bool, false)<br/>    length           = optional(number, 32)<br/>    special          = optional(bool, true)<br/>    override_special = optional(string)<br/>    min_lower        = optional(number, 0)<br/>    min_upper        = optional(number, 0)<br/>    min_numeric      = optional(number, 0)<br/>    min_special      = optional(number, 0)<br/><br/>    iam_members = optional(map(object({<br/>      role   = string<br/>      member = string<br/>      condition = optional(object({<br/>        title       = string<br/>        expression  = string<br/>        description = optional(string)<br/>      }))<br/>    })), {})<br/><br/>    rotation = optional(object({<br/>      next_rotation_time = optional(string)<br/>      rotation_period    = optional(string)<br/>    }))<br/>    topics = optional(list(string), [])<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>    version_timeouts = optional(object({<br/>      create = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of secret id to the secret's full id (projects/project/secrets/id). This is what other resources and IAM grants take as the secret. |
| <a name="output_labels"></a> [labels](#output\_labels) | Map of secret id to every label on the secret: the module's, the secret's own, and any the provider adds. |
| <a name="output_names"></a> [names](#output\_names) | Map of secret id to the secret's resource name as Google returns it, which carries the project number (projects/123456789012/secrets/id). |
| <a name="output_replica_locations"></a> [replica\_locations](#output\_replica\_locations) | Map of secret id to the regions that keep its value. An empty list means automatic replication. |
| <a name="output_secret_ids"></a> [secret\_ids](#output\_secret\_ids) | Map of secret id to itself. Read the id from here, not from your own local, to make another resource wait for the secret. |
| <a name="output_secrets"></a> [secrets](#output\_secrets) | Map of secret id to what was built, with no value: id, name, secret\_id, project, replica\_locations, expire\_time, version\_destroy\_ttl, deletion\_protection, the keys of its iam\_members, version (the number Terraform wrote, null when it wrote none), version\_id, secret\_data\_wo\_version (null for a value kept in state) and value\_in\_state. |
| <a name="output_version_ids"></a> [version\_ids](#output\_version\_ids) | Map of secret id to the full id of the version Terraform wrote (projects/project/secrets/id/versions/1), for the secrets Terraform gives a value. |
| <a name="output_versions"></a> [versions](#output\_versions) | Map of secret id to the number of the version Terraform wrote, for the secrets Terraform gives a value. |
<!-- END_TF_DOCS -->
