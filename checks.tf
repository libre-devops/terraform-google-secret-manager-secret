# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# The module does nothing without at least one secret.
check "has_secrets" {
  assert {
    condition     = length(var.secrets) > 0
    error_message = "No secrets were supplied, so this module creates nothing."
  }
}

# A value in state can be read by anyone who can read the state, so write-only is the baseline.
check "values_kept_out_of_state" {
  assert {
    condition     = length(local.in_state) == 0
    error_message = "A secret takes its value from secret_values_in_state, so the value is stored in Terraform state. Fine for a value that is in state already."
  }
}

# Google deletes a secret at once and for good, so Terraform refusing to do it is the baseline.
check "deletion_protection_on" {
  assert {
    condition     = alltrue([for s in values(var.secrets) : s.deletion_protection || s.deletion_policy == "PREVENT"])
    error_message = "A secret has deletion_protection = false, so a destroy deletes it and every version at once, with no way back. Fine for a test secret."
  }
}

# A destroyed version is gone for good unless the secret delays it, so a delay is the baseline.
check "version_destruction_delayed" {
  assert {
    condition     = alltrue([for s in values(var.secrets) : s.version_destroy_ttl != "0s"])
    error_message = "A secret has version_destroy_ttl = \"0s\", so a destroyed version is gone at once and cannot be brought back. Fine for a test secret."
  }
}

# A short generated value is weak; this only reminds.
check "generated_secrets_have_length" {
  assert {
    condition     = alltrue([for s in values(var.secrets) : !s.generate || s.length >= 16])
    error_message = "A generated secret has a length under 16. Consider a longer one."
  }
}
