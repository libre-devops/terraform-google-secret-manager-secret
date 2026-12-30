# Tests for the module. google is mocked (no credentials, no cloud); the random provider runs for
# real to open the ephemeral generator. command = apply is used where a value is written, so that
# the ephemeral resource and the write-only argument are exercised:
#   terraform init -backend=false && terraform test

mock_provider "google" {}

# What the module builds from the required inputs: one supplied and one generated secret.
run "supplied_and_generated" {
  command = apply

  variables {
    labels = { environment = "tst" }
    secrets = {
      "sec-ldo-euw2-tst-supplied"  = {}
      "sec-ldo-euw2-tst-generated" = { generate = true }
    }
    secret_values = { "sec-ldo-euw2-tst-supplied" = "s3cr3t-value" }
  }

  assert {
    condition     = length(google_secret_manager_secret.this) == 2 && length(google_secret_manager_secret_version.this) == 2
    error_message = "Each secret should get a secret and a version."
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-supplied"].secret_id == "sec-ldo-euw2-tst-supplied"
    error_message = "The secret's id should be the map key."
  }

  assert {
    condition     = alltrue([for s in google_secret_manager_secret.this : s.deletion_protection == true])
    error_message = "deletion_protection should default to true."
  }

  assert {
    condition     = alltrue([for s in google_secret_manager_secret.this : s.version_destroy_ttl == "2592000s"])
    error_message = "version_destroy_ttl should default to 30 days."
  }

  assert {
    condition     = alltrue([for s in google_secret_manager_secret.this : length(s.replication[0].auto) == 1 && length(s.replication[0].user_managed) == 0])
    error_message = "Replication should default to automatic."
  }

  assert {
    condition     = alltrue([for s in google_secret_manager_secret.this : length(s.replication[0].auto[0].customer_managed_encryption) == 0])
    error_message = "No key should be named unless one is given."
  }

  assert {
    condition     = alltrue([for s in google_secret_manager_secret.this : s.labels == tomap({ environment = "tst" })])
    error_message = "A secret should carry the module's labels."
  }

  assert {
    condition     = alltrue([for v in google_secret_manager_secret_version.this : v.secret_data_wo_version == "1" && v.secret_data == null])
    error_message = "A value should go through the write-only argument, at version 1, and never through secret_data."
  }

  assert {
    condition     = alltrue([for v in google_secret_manager_secret_version.this : v.enabled == true && v.is_secret_data_base64 == false])
    error_message = "A version should be enabled and plain text."
  }

  assert {
    condition = alltrue([
      for s in google_secret_manager_secret.this : s.ttl == null && s.secret_type == null && s.tags == null && length(s.rotation) == 0 && length(s.topics) == 0
    ])
    error_message = "An argument or block nobody asked for should not be written."
  }

  assert {
    condition     = length(google_secret_manager_secret_iam_member.this) == 0
    error_message = "No access should be granted unless it is asked for."
  }

  assert {
    condition     = output.secret_ids == { "sec-ldo-euw2-tst-supplied" = "sec-ldo-euw2-tst-supplied", "sec-ldo-euw2-tst-generated" = "sec-ldo-euw2-tst-generated" }
    error_message = "secret_ids should map each secret id to itself."
  }

  assert {
    condition     = sort(keys(output.version_ids)) == tolist(["sec-ldo-euw2-tst-generated", "sec-ldo-euw2-tst-supplied"]) && sort(keys(output.versions)) == sort(keys(output.version_ids))
    error_message = "version_ids and versions should have an entry for each secret Terraform gives a value."
  }

  assert {
    condition     = output.secrets["sec-ldo-euw2-tst-generated"].value_in_state == false && output.secrets["sec-ldo-euw2-tst-generated"].secret_data_wo_version == "1" && output.secrets["sec-ldo-euw2-tst-generated"].deletion_protection == true
    error_message = "The secrets output should say that the value is not in state and which write-only version was written."
  }

  assert {
    condition     = jsonencode(output.replica_locations) == jsonencode({ "sec-ldo-euw2-tst-generated" = [], "sec-ldo-euw2-tst-supplied" = [] })
    error_message = "replica_locations should be empty for automatic replication."
  }
}

run "project_is_passed_on" {
  command = plan

  variables {
    project = "my-project"
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true } }
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].project == "my-project" && google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].project == "my-project"
    error_message = "The project should be passed to the secret and to its version."
  }
}

run "a_secrets_labels_are_added_to_the_modules" {
  command = plan

  variables {
    labels = { environment = "tst", owner = "platform" }
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, labels = { owner = "payments", data = "credentials" } }
    }
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].labels == tomap({ environment = "tst", owner = "payments", data = "credentials" })
    error_message = "A secret's own labels should be added to the module's, and win where both set one."
  }
}

run "module_replicas_make_replication_user_managed" {
  command = plan

  variables {
    replicas = { "europe-west2" = {}, "europe-west1" = {} }
    secrets = {
      "sec-ldo-euw2-tst-module" = { generate = true }
      "sec-ldo-euw2-tst-own"    = { generate = true, replicas = { "europe-north1" = {} } }
      "sec-ldo-euw2-tst-auto"   = { generate = true, replicas = {} }
    }
  }

  assert {
    condition     = length(google_secret_manager_secret.this["sec-ldo-euw2-tst-module"].replication[0].auto) == 0 && google_secret_manager_secret.this["sec-ldo-euw2-tst-module"].replication[0].user_managed[0].replicas[*].location == tolist(["europe-west1", "europe-west2"])
    error_message = "A secret with no replicas of its own should be kept in the module's regions."
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-own"].replication[0].user_managed[0].replicas[*].location == tolist(["europe-north1"])
    error_message = "A secret's own replicas should replace the module's."
  }

  assert {
    condition     = length(google_secret_manager_secret.this["sec-ldo-euw2-tst-auto"].replication[0].auto) == 1 && length(google_secret_manager_secret.this["sec-ldo-euw2-tst-auto"].replication[0].user_managed) == 0
    error_message = "An empty replicas map on a secret should mean automatic replication for it."
  }

  assert {
    condition     = jsonencode(output.replica_locations) == jsonencode({ "sec-ldo-euw2-tst-auto" = [], "sec-ldo-euw2-tst-module" = ["europe-west1", "europe-west2"], "sec-ldo-euw2-tst-own" = ["europe-north1"] })
    error_message = "replica_locations should list each secret's regions."
  }
}

run "keys_are_named_for_automatic_and_for_each_replica" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-auto" = {
        generate     = true
        kms_key_name = "projects/my-project/locations/global/keyRings/kr-ldo-tst/cryptoKeys/secrets"
      }
      "sec-ldo-euw2-tst-regional" = {
        generate = true
        replicas = {
          "europe-west2" = { kms_key_name = "projects/my-project/locations/europe-west2/keyRings/kr-ldo-tst/cryptoKeys/secrets" }
          "europe-west1" = {}
        }
      }
    }
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-auto"].replication[0].auto[0].customer_managed_encryption[0].kms_key_name == "projects/my-project/locations/global/keyRings/kr-ldo-tst/cryptoKeys/secrets"
    error_message = "kms_key_name on a secret should be the key for automatic replication."
  }

  assert {
    condition     = length(google_secret_manager_secret.this["sec-ldo-euw2-tst-regional"].replication[0].user_managed[0].replicas[0].customer_managed_encryption) == 0 && google_secret_manager_secret.this["sec-ldo-euw2-tst-regional"].replication[0].user_managed[0].replicas[1].customer_managed_encryption[0].kms_key_name == "projects/my-project/locations/europe-west2/keyRings/kr-ldo-tst/cryptoKeys/secrets"
    error_message = "Each replica should take its own key, and none where none is given."
  }
}

run "refuses_a_key_for_automatic_replication_on_a_secret_with_replicas" {
  command = plan

  variables {
    replicas = { "europe-west2" = {} }
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, kms_key_name = "projects/my-project/locations/global/keyRings/kr-ldo-tst/cryptoKeys/secrets" }
    }
  }

  expect_failures = [var.secrets]
}

run "a_value_kept_in_state_warns" {
  command = apply

  variables {
    secrets                = { "sec-ldo-euw2-tst-001" = {} }
    secret_values_in_state = { "sec-ldo-euw2-tst-001" = "already-in-state" }
  }

  expect_failures = [check.values_kept_out_of_state]

  assert {
    condition     = nonsensitive(google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].secret_data) == "already-in-state" && google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].secret_data_wo_version == null
    error_message = "A value kept in state should go through secret_data, with no write-only version."
  }

  assert {
    condition     = output.secrets["sec-ldo-euw2-tst-001"].value_in_state == true && output.secrets["sec-ldo-euw2-tst-001"].secret_data_wo_version == null
    error_message = "The secrets output should say that the value is in state."
  }
}

run "a_secret_can_be_left_for_another_writer" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { write_value = false } }
  }

  assert {
    condition     = length(google_secret_manager_secret.this) == 1 && length(google_secret_manager_secret_version.this) == 0
    error_message = "write_value = false should create the secret and no version."
  }

  assert {
    condition     = output.secrets["sec-ldo-euw2-tst-001"].version == null && output.secrets["sec-ldo-euw2-tst-001"].version_id == null && length(output.versions) == 0
    error_message = "A secret Terraform gives no value should have no version in the outputs."
  }
}

run "the_write_only_version_can_be_raised" {
  command = apply

  variables {
    secrets       = { "sec-ldo-euw2-tst-001" = { secret_data_wo_version = 4 } }
    secret_values = { "sec-ldo-euw2-tst-001" = "a-new-value" }
  }

  assert {
    condition     = google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].secret_data_wo_version == "4"
    error_message = "secret_data_wo_version should be passed on, so that raising it writes the value again."
  }
}

run "a_version_takes_its_own_settings" {
  command = apply

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = {
        is_secret_data_base64   = true
        version_enabled         = false
        version_deletion_policy = "DISABLE"
        version_timeouts        = { create = "10m", delete = "15m" }
      }
    }
    secret_values = { "sec-ldo-euw2-tst-001" = "aGVsbG8=" }
  }

  assert {
    condition = (
      google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].is_secret_data_base64 == true &&
      google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].enabled == false &&
      google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].deletion_policy == "DISABLE"
    )
    error_message = "is_secret_data_base64, version_enabled and version_deletion_policy should be passed to the version."
  }

  assert {
    condition     = google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].timeouts.create == "10m" && google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].timeouts.delete == "15m" && google_secret_manager_secret_version.this["sec-ldo-euw2-tst-001"].timeouts.update == null
    error_message = "version_timeouts should be passed to the version."
  }
}

run "deletion_protection_off_warns" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, deletion_protection = false } }
  }

  expect_failures = [check.deletion_protection_on]

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].deletion_protection == false
    error_message = "deletion_protection = false should be passed on."
  }
}

run "deletion_policy_prevent_is_protection_too" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, deletion_protection = false, deletion_policy = "PREVENT" } }
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].deletion_policy == "PREVENT"
    error_message = "deletion_policy should be passed on, and PREVENT should count as protection."
  }
}

run "refuses_an_unknown_deletion_policy" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, deletion_policy = "DISABLE" } }
  }

  expect_failures = [var.secrets]
}

run "refuses_an_unknown_version_deletion_policy" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_deletion_policy = "PREVENT" } }
  }

  expect_failures = [var.secrets]
}

run "the_destruction_delay_can_be_changed" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_destroy_ttl = "86400s" } }
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].version_destroy_ttl == "86400s"
    error_message = "version_destroy_ttl should be passed on."
  }
}

run "the_destruction_delay_off_warns" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_destroy_ttl = "0s" } }
  }

  expect_failures = [check.version_destruction_delayed]

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].version_destroy_ttl == null
    error_message = "\"0s\" should leave version_destroy_ttl unset, which is how Google is told there is no delay."
  }
}

run "refuses_a_destruction_delay_under_a_day" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_destroy_ttl = "3600s" } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_destruction_delay_over_1000_days" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_destroy_ttl = "86400001s" } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_destruction_delay_that_is_not_seconds" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_destroy_ttl = "30d" } }
  }

  expect_failures = [var.secrets]
}

run "a_secret_can_expire" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-ttl"  = { generate = true, ttl = "604800s" }
      "sec-ldo-euw2-tst-time" = { generate = true, expire_time = "2099-01-01T00:00:00Z" }
    }
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-ttl"].ttl == "604800s"
    error_message = "ttl should be passed on."
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-time"].expire_time == "2099-01-01T00:00:00Z" && google_secret_manager_secret.this["sec-ldo-euw2-tst-time"].ttl == null
    error_message = "expire_time should be passed on."
  }
}

run "refuses_both_ways_to_expire" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, ttl = "604800s", expire_time = "2099-01-01T00:00:00Z" } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_ttl_that_is_not_seconds" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, ttl = "7d" } }
  }

  expect_failures = [var.secrets]
}

run "refuses_an_expire_time_that_is_not_a_timestamp" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, expire_time = "next year" } }
  }

  expect_failures = [var.secrets]
}

run "topics_and_rotation_are_written" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = {
        generate = true
        topics   = ["projects/my-project/topics/ps-ldo-euw2-tst-secrets"]
        rotation = { next_rotation_time = "2099-01-01T00:00:00Z", rotation_period = "2592000s" }
      }
    }
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].topics[*].name == tolist(["projects/my-project/topics/ps-ldo-euw2-tst-secrets"])
    error_message = "Each topic should be written as a topics block."
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].rotation[0].next_rotation_time == "2099-01-01T00:00:00Z" && google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].rotation[0].rotation_period == "2592000s"
    error_message = "rotation should be written with its time and its period."
  }
}

run "refuses_rotation_without_a_topic" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, rotation = { next_rotation_time = "2099-01-01T00:00:00Z" } } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_rotation_period_without_a_time" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, topics = ["projects/my-project/topics/ps-ldo-euw2-tst-secrets"], rotation = { rotation_period = "2592000s" } }
    }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_rotation_period_under_an_hour" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, topics = ["projects/my-project/topics/ps-ldo-euw2-tst-secrets"], rotation = { next_rotation_time = "2099-01-01T00:00:00Z", rotation_period = "600s" } }
    }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_topic_that_is_not_a_full_name" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, topics = ["ps-ldo-euw2-tst-secrets"] } }
  }

  expect_failures = [var.secrets]
}

run "refuses_more_than_ten_topics" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, topics = [for n in range(11) : "projects/my-project/topics/topic-${n}"] }
    }
  }

  expect_failures = [var.secrets]
}

run "the_rest_is_passed_on" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = {
        generate        = true
        annotations     = { "used-by" = "payments-api" }
        secret_type     = "ACCESS_KEY"
        tags            = { "tagKeys/123456789012" = "tagValues/210987654321" }
        version_aliases = { current = "1" }
        timeouts        = { create = "5m", update = "6m", delete = "7m" }
      }
    }
  }

  assert {
    condition = (
      google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].annotations == tomap({ "used-by" = "payments-api" }) &&
      google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].secret_type == "ACCESS_KEY" &&
      google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].tags == tomap({ "tagKeys/123456789012" = "tagValues/210987654321" }) &&
      google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].version_aliases == tomap({ current = "1" })
    )
    error_message = "annotations, secret_type, tags and version_aliases should be passed on."
  }

  assert {
    condition     = google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].timeouts.create == "5m" && google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].timeouts.update == "6m" && google_secret_manager_secret.this["sec-ldo-euw2-tst-001"].timeouts.delete == "7m"
    error_message = "timeouts should be passed to the secret."
  }
}

run "refuses_an_annotation_key_with_a_slash" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, annotations = { "example.com/used-by" = "payments-api" } } }
  }

  expect_failures = [var.secrets]
}

run "refuses_an_unknown_secret_type" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, secret_type = "PASSWORD" } }
  }

  expect_failures = [var.secrets]
}

run "refuses_latest_as_an_alias" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_aliases = { Latest = "1" } } }
  }

  expect_failures = [var.secrets]
}

run "refuses_an_alias_that_starts_with_a_digit" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, version_aliases = { "1st" = "1" } } }
  }

  expect_failures = [var.secrets]
}

run "access_is_granted_on_the_secret" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = {
        generate = true
        iam_members = {
          app = { role = "roles/secretmanager.secretAccessor", member = "serviceAccount:app@my-project.iam.gserviceaccount.com" }
          contractor = {
            role   = "projects/my-project/roles/secretReader"
            member = "user:contractor@example.com"
            condition = {
              title       = "until-2099"
              expression  = "request.time < timestamp(\"2099-01-01T00:00:00Z\")"
              description = "Ends with the contract."
            }
          }
        }
      }
      "sec-ldo-euw2-tst-002" = { generate = true }
    }
  }

  assert {
    condition     = sort(keys(google_secret_manager_secret_iam_member.this)) == tolist(["sec-ldo-euw2-tst-001/app", "sec-ldo-euw2-tst-001/contractor"])
    error_message = "Each grant should be keyed by its secret and its own key."
  }

  assert {
    condition     = google_secret_manager_secret_iam_member.this["sec-ldo-euw2-tst-001/app"].role == "roles/secretmanager.secretAccessor" && google_secret_manager_secret_iam_member.this["sec-ldo-euw2-tst-001/app"].member == "serviceAccount:app@my-project.iam.gserviceaccount.com" && length(google_secret_manager_secret_iam_member.this["sec-ldo-euw2-tst-001/app"].condition) == 0
    error_message = "A grant should carry its role and member, and no condition unless one is given."
  }

  assert {
    condition = (
      google_secret_manager_secret_iam_member.this["sec-ldo-euw2-tst-001/contractor"].condition[0].title == "until-2099" &&
      google_secret_manager_secret_iam_member.this["sec-ldo-euw2-tst-001/contractor"].condition[0].expression == "request.time < timestamp(\"2099-01-01T00:00:00Z\")" &&
      google_secret_manager_secret_iam_member.this["sec-ldo-euw2-tst-001/contractor"].condition[0].description == "Ends with the contract."
    )
    error_message = "A condition should be written with its title, expression and description."
  }

  assert {
    condition     = output.secrets["sec-ldo-euw2-tst-001"].iam_members == tolist(["app", "contractor"]) && length(output.secrets["sec-ldo-euw2-tst-002"].iam_members) == 0
    error_message = "The secrets output should list the keys of each secret's grants."
  }
}

run "refuses_everyone_as_a_member" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, iam_members = { everyone = { role = "roles/secretmanager.secretAccessor", member = "allUsers" } } }
    }
  }

  expect_failures = [var.secrets]
}

run "refuses_every_signed_in_user_as_a_member" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, iam_members = { everyone = { role = "roles/secretmanager.secretAccessor", member = "allAuthenticatedUsers" } } }
    }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_role_that_is_not_a_role_name" {
  command = plan

  variables {
    secrets = {
      "sec-ldo-euw2-tst-001" = { generate = true, iam_members = { app = { role = "secretmanager.secretAccessor", member = "serviceAccount:app@my-project.iam.gserviceaccount.com" } } }
    }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_secret_id_with_a_slash" {
  command = plan

  variables {
    secrets = { "ldo/tst/app" = { generate = true } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_secret_id_over_255_characters" {
  command = plan

  variables {
    secrets = { (join("", [for n in range(256) : "a"])) = { generate = true } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_value_for_a_secret_that_is_not_there" {
  command = plan

  variables {
    secrets       = { "sec-ldo-euw2-tst-001" = { generate = true } }
    secret_values = { "sec-ldo-euw2-tst-002" = "orphan" }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_secret_with_no_value" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = {} }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_value_from_two_places" {
  command = plan

  variables {
    secrets                = { "sec-ldo-euw2-tst-001" = {} }
    secret_values          = { "sec-ldo-euw2-tst-001" = "one" }
    secret_values_in_state = { "sec-ldo-euw2-tst-001" = "two" }
  }

  # The value is in state whatever else is wrong, so the warning comes too.
  expect_failures = [var.secrets, check.values_kept_out_of_state]
}

run "refuses_a_generated_secret_that_is_also_given_a_value" {
  command = plan

  variables {
    secrets       = { "sec-ldo-euw2-tst-001" = { generate = true } }
    secret_values = { "sec-ldo-euw2-tst-001" = "one" }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_value_for_a_secret_left_to_another_writer" {
  command = plan

  variables {
    secrets       = { "sec-ldo-euw2-tst-001" = { write_value = false } }
    secret_values = { "sec-ldo-euw2-tst-001" = "one" }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_write_only_version_for_a_value_kept_in_state" {
  command = plan

  variables {
    secrets                = { "sec-ldo-euw2-tst-001" = { secret_data_wo_version = 2 } }
    secret_values_in_state = { "sec-ldo-euw2-tst-001" = "already-in-state" }
  }

  # The value is in state whatever else is wrong, so the warning comes too.
  expect_failures = [var.secrets, check.values_kept_out_of_state]
}

run "refuses_a_write_only_version_below_one" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, secret_data_wo_version = 0 } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_generated_value_marked_as_base64" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, is_secret_data_base64 = true } }
  }

  expect_failures = [var.secrets]
}

run "refuses_a_generated_secret_with_no_length" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, length = 0 } }
  }

  expect_failures = [var.secrets]
}

run "refuses_minimums_that_add_up_to_more_than_the_length" {
  command = plan

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, length = 16, min_lower = 8, min_upper = 8, min_numeric = 1 } }
  }

  expect_failures = [var.secrets]
}

run "a_short_generated_secret_warns" {
  command = apply

  variables {
    secrets = { "sec-ldo-euw2-tst-001" = { generate = true, length = 8, special = false, min_numeric = 2 } }
  }

  expect_failures = [check.generated_secrets_have_length]
}

run "no_secrets_warns" {
  command = plan

  variables {
    secrets = {}
  }

  expect_failures = [check.has_secrets]
}
