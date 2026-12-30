policytest {
  targets = ["secret_manager_secret.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "google_secret_manager_secret" "module_defaults" {
  attrs = {
    deletion_protection = true
    deletion_policy     = "DELETE"
    version_destroy_ttl = "2592000s"
  }
}

# The other guard: Terraform refuses the destroy because of deletion_policy.
resource "google_secret_manager_secret" "deletion_policy_prevent" {
  attrs = {
    deletion_protection = false
    deletion_policy     = "PREVENT"
    version_destroy_ttl = "2592000s"
  }
}

# The shortest delay Google allows.
resource "google_secret_manager_secret" "version_destroy_ttl_one_day" {
  attrs = {
    deletion_protection = true
    deletion_policy     = "DELETE"
    version_destroy_ttl = "86400s"
  }
}

resource "google_secret_manager_secret" "deletion_protection_off" {
  expect_failure = true
  attrs = {
    deletion_protection = false
    deletion_policy     = "DELETE"
    version_destroy_ttl = "2592000s"
  }
}

# A hand-written secret that sets neither guard, as it stands once the provider has filled it in.
resource "google_secret_manager_secret" "deletion_protection_left_out" {
  expect_failure = true
  attrs = {
    deletion_protection = null
    deletion_policy     = "DELETE"
    version_destroy_ttl = "2592000s"
  }
}

resource "google_secret_manager_secret" "deletion_policy_abandon" {
  expect_failure = true
  attrs = {
    deletion_protection = false
    deletion_policy     = "ABANDON"
    version_destroy_ttl = "2592000s"
  }
}

# What the module builds for version_destroy_ttl = "0s": the argument is left out.
resource "google_secret_manager_secret" "version_destroy_ttl_left_out" {
  expect_failure = true
  attrs = {
    deletion_protection = true
    deletion_policy     = "DELETE"
    version_destroy_ttl = null
  }
}

# What the module builds for a value from secret_values or generate.
resource "google_secret_manager_secret_version" "module_write_only" {
  attrs = {
    secret_data_wo_version = "1"
  }
}

# The same, after the value has been written again.
resource "google_secret_manager_secret_version" "module_write_only_raised" {
  attrs = {
    secret_data_wo_version = "7"
  }
}

# What the module builds for a value from secret_values_in_state, and what a hand-written version
# with secret_data looks like.
resource "google_secret_manager_secret_version" "value_in_state" {
  expect_failure = true
  attrs = {
    secret_data_wo_version = null
  }
}

# What the module builds for a grant.
resource "google_secret_manager_secret_iam_member" "module_service_account" {
  attrs = {
    role   = "roles/secretmanager.secretAccessor"
    member = "serviceAccount:app@my-project.iam.gserviceaccount.com"
  }
}

resource "google_secret_manager_secret_iam_member" "group" {
  attrs = {
    role   = "roles/secretmanager.viewer"
    member = "group:platform@example.com"
  }
}

resource "google_secret_manager_secret_iam_member" "everyone" {
  expect_failure = true
  attrs = {
    role   = "roles/secretmanager.secretAccessor"
    member = "allUsers"
  }
}

resource "google_secret_manager_secret_iam_member" "every_signed_in_user" {
  expect_failure = true
  attrs = {
    role   = "roles/secretmanager.secretAccessor"
    member = "allAuthenticatedUsers"
  }
}
