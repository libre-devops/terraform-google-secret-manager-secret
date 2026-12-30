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
