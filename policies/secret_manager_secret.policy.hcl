# The secure defaults of this module's Secret Manager secrets. In an HCP Terraform or Terraform Enterprise policy
# set they check every secret, secret version and grant on a secret in a plan, whichever module or resource block
# it comes from.
policy {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 8.4.0, < 9.0.0"
    }
  }
}

resource_policy "google_secret_manager_secret_version" "value_kept_out_of_state" {
  enforcement_level = "advisory"

  enforce {
    # A plan never shows secret_data_wo. The provider takes secret_data_wo_version only with it, and never with
    # secret_data, so a version number says that the value is write-only.
    condition     = attrs.secret_data_wo_version != null
    error_message = "Use secret_data_wo and secret_data_wo_version instead of secret_data (secret_values or generate in the Libre DevOps module), so that the value is not stored in Terraform state. Ignore this if the value is in state anyway."
  }
}

resource_policy "google_secret_manager_secret" "deletion_protection_on" {
  enforcement_level = "advisory"

  enforce {
    # Either guard will do. The provider fills in deletion_policy when it is left out, so a new secret with
    # neither guard is judged after the apply; with deletion_protection on, the plan is enough.
    condition     = core::anytrue([attrs.deletion_protection == true, attrs.deletion_policy == "PREVENT"])
    error_message = "Set deletion_protection to true, so that Terraform refuses to destroy the secret: Google deletes a secret and every version at once, with no way back. Ignore this for a test secret you mean to throw away."
  }
}

resource_policy "google_secret_manager_secret" "version_destruction_delayed" {
  enforcement_level = "advisory"

  enforce {
    # Google destroys a version at once when the argument is left out.
    condition     = attrs.version_destroy_ttl != null
    error_message = "Set version_destroy_ttl, such as 2592000s for 30 days, so that a destroyed version is only disabled at first and can be brought back until the time is up. Ignore this for a test secret you mean to throw away."
  }
}

resource_policy "google_secret_manager_secret_iam_member" "no_public_members" {
  enforcement_level = "advisory"

  enforce {
    condition     = !core::contains(["allUsers", "allAuthenticatedUsers"], attrs.member)
    error_message = "Name the people or service accounts that may use the secret. allUsers and allAuthenticatedUsers give it to everyone, and a secret that everyone can read is not a secret."
  }
}
