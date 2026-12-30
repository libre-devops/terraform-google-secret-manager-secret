<!--
  Header for the minimal example README. Edit this file, then run `just docs`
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

# Minimal example

The smallest valid call to this module: one secret whose value the module generates and never
stores. `deletion_protection` is switched off, only so that the example can be destroyed again. The
environment comes from the Terraform workspace (`terraform.workspace`), not a variable. Run it with
`just e2e minimal`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_google"></a> [google](#requirement\_google) | >= 8.4.0, < 9.0.0 |
| <a name="requirement_random"></a> [random](#requirement\_random) | >= 3.7.0, < 4.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_secrets"></a> [secrets](#module\_secrets) | ../../ | n/a |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Google Cloud region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Google Cloud region names. | `map(string)` | <pre>{<br/>  "eun1": "europe-north1",<br/>  "euw1": "europe-west1",<br/>  "euw2": "europe-west2",<br/>  "use1": "us-east1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of secret id to the secret's full id. |
| <a name="output_replica_locations"></a> [replica\_locations](#output\_replica\_locations) | Map of secret id to the regions that keep its value. An empty list means automatic replication. |
| <a name="output_versions"></a> [versions](#output\_versions) | Map of secret id to the number of the version Terraform wrote. |
<!-- END_TF_DOCS -->
