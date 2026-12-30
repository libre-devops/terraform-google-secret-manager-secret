# Secret Manager secrets keyed by secret id, with secure defaults: a value is written through a
# write-only argument and never reaches Terraform state, Terraform refuses to destroy a secret
# (Google deletes one at once, with no way back), and a destroyed version is kept for 30 days.
#
# A secret takes its value from one place: generate (an ephemeral random_password), secret_values
# (ephemeral), secret_values_in_state (kept in state), or nowhere here (write_value = false), for a
# secret that another writer fills.

locals {
  # Only the values are secret, so the ids are unmarked: left sensitive, they would mark every
  # output that reads them.
  in_state = toset(nonsensitive(keys(var.secret_values_in_state)))

  # The secrets whose value goes through the write-only argument: generated, or from secret_values.
  write_only = { for id, s in var.secrets : id => s.write_value && !contains(local.in_state, id) }

  # A secret's own replicas replace the module's. No replicas means automatic replication.
  replicas = { for id, s in var.secrets : id => s.replicas == null ? var.replicas : s.replicas }

  # One entry for each grant. A secret id has no slash in it, so the key cannot clash.
  iam_members = merge([
    for id, s in var.secrets : { for key, member in s.iam_members : "${id}/${key}" => merge(member, { secret = id }) }
  ]...)
}

# Opened during the run and never written to state, so a generated value exists only in the secret.
ephemeral "random_password" "this" {
  for_each = { for id, s in var.secrets : id => s if s.generate }

  length           = each.value.length
  special          = each.value.special
  override_special = each.value.override_special
  min_lower        = each.value.min_lower
  min_upper        = each.value.min_upper
  min_numeric      = each.value.min_numeric
  min_special      = each.value.min_special
}

resource "google_secret_manager_secret" "this" {
  for_each = var.secrets

  secret_id = each.key
  project   = var.project
  labels    = merge(var.labels, each.value.labels)

  annotations = each.value.annotations
  secret_type = each.value.secret_type
  tags        = each.value.tags

  deletion_policy     = each.value.deletion_policy
  deletion_protection = each.value.deletion_protection

  # "0s" is the module's way to switch the delay off: Google takes no value to mean no delay.
  version_destroy_ttl = each.value.version_destroy_ttl == "0s" ? null : each.value.version_destroy_ttl
  expire_time         = each.value.expire_time
  ttl                 = each.value.ttl

  version_aliases = each.value.version_aliases

  replication {
    dynamic "auto" {
      for_each = length(local.replicas[each.key]) == 0 ? [each.value.kms_key_name] : []

      content {
        dynamic "customer_managed_encryption" {
          for_each = auto.value == null ? [] : [auto.value]

          content {
            kms_key_name = customer_managed_encryption.value
          }
        }
      }
    }

    dynamic "user_managed" {
      for_each = length(local.replicas[each.key]) == 0 ? [] : [local.replicas[each.key]]

      content {
        dynamic "replicas" {
          for_each = user_managed.value

          content {
            location = replicas.key

            dynamic "customer_managed_encryption" {
              for_each = replicas.value.kms_key_name == null ? [] : [replicas.value.kms_key_name]

              content {
                kms_key_name = customer_managed_encryption.value
              }
            }
          }
        }
      }
    }
  }

  dynamic "rotation" {
    for_each = each.value.rotation == null ? [] : [each.value.rotation]

    content {
      next_rotation_time = rotation.value.next_rotation_time
      rotation_period    = rotation.value.rotation_period
    }
  }

  dynamic "topics" {
    for_each = each.value.topics

    content {
      name = topics.value
    }
  }

  timeouts {
    create = each.value.timeouts.create
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }
}

# The provider takes secret_data_wo or secret_data, and secret_data_wo_version only with the first.
# A conditional evaluates only the branch it takes, so an id missing from the other map is never
# read. A value cannot be edited in place: a change to it, or to secret_data_wo_version, replaces
# the version.
resource "google_secret_manager_secret_version" "this" {
  for_each = { for id, s in var.secrets : id => s if s.write_value }

  secret  = google_secret_manager_secret.this[each.key].id
  project = var.project

  secret_data_wo         = local.write_only[each.key] ? (each.value.generate ? ephemeral.random_password.this[each.key].result : lookup(var.secret_values, each.key, null)) : null
  secret_data_wo_version = local.write_only[each.key] ? coalesce(each.value.secret_data_wo_version, 1) : null
  secret_data            = contains(local.in_state, each.key) ? var.secret_values_in_state[each.key] : null

  is_secret_data_base64 = each.value.is_secret_data_base64
  enabled               = each.value.version_enabled
  deletion_policy       = each.value.version_deletion_policy

  timeouts {
    create = each.value.version_timeouts.create
    update = each.value.version_timeouts.update
    delete = each.value.version_timeouts.delete
  }
}

# Added to whatever else is granted on the secret: nothing is taken away.
resource "google_secret_manager_secret_iam_member" "this" {
  for_each = local.iam_members

  secret_id = google_secret_manager_secret.this[each.value.secret].id
  project   = var.project

  role   = each.value.role
  member = each.value.member

  dynamic "condition" {
    for_each = each.value.condition == null ? [] : [each.value.condition]

    content {
      title       = condition.value.title
      expression  = condition.value.expression
      description = condition.value.description
    }
  }
}
