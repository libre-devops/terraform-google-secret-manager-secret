variable "labels" {
  description = "Labels to apply to the secrets. A secret's own labels are added to these."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "project" {
  description = "Id of the project to create the secrets in. Unset means the provider's project."
  type        = string
  default     = null
}

variable "replicas" {
  description = <<-EOT
    Regions that keep the secrets' values, keyed by region (europe-west2), each with an optional
    kms_key_name for a Cloud KMS key in that region. This is user-managed replication. Empty, the
    default, means automatic replication: Google chooses the regions. A secret's own replicas
    replace this map. Where a secret is kept cannot be changed afterwards: a change replaces the
    secret.
  EOT
  type = map(object({
    kms_key_name = optional(string)
  }))
  default  = {}
  nullable = false
}

variable "secret_values" {
  description = <<-EOT
    The values that stay out of state, keyed by the same secret id used in secrets. This is the
    default way to give a value. The variable is ephemeral: its values are used only during the
    run, written through the provider's write-only secret_data_wo, and never stored in the plan or
    the state. Give it from an ephemeral source (an ephemeral variable or resource). An id goes in
    this map or in secret_values_in_state, never in both.
  EOT
  type        = map(string)
  default     = {}
  ephemeral   = true
}

variable "secret_values_in_state" {
  description = <<-EOT
    Values written through the provider's secret_data argument instead, so they are kept in
    Terraform state (marked sensitive), keyed by the same secret id used in secrets. Anyone who can
    read the state can read them. In return Terraform follows the value: a change here is planned
    and written as a new version with no secret_data_wo_version bump. Use it for a value that is in
    state already (a key or connection string taken from another resource), where keeping it out of
    this state gains nothing; use secret_values otherwise.
  EOT
  type        = map(string)
  default     = {}
  nullable    = false
  sensitive   = true
}

variable "secrets" {
  description = <<-EOT
    Secrets to create, keyed by secret id. Secret Manager has no vault: a secret stands on its own
    in a project, so the id is what groups secrets (sec-ldo-euw2-dev-app-db-password), and IAM
    grants go on the project or on one secret. An id takes 1 to 255 letters, digits, hyphens and
    underscores, and cannot be changed.

    Secure defaults: a value is written through a write-only argument and never stored in state;
    deletion_protection = true, so Terraform refuses to destroy the secret, because Google deletes
    a secret at once with no way back; and version_destroy_ttl = "2592000s" (30 days), so a
    destroyed version is only disabled at first and can be brought back for 30 days (Google
    destroys it at once when this is unset). The plan warns when one of them is switched off.

    VALUE: this map holds no values. Each secret takes its value from one place:
    - generate = true: the module makes it with an ephemeral random_password (never stored).
      length, special, override_special and the min_ counts shape it.
    - secret_values: your value, write-only, never stored. This is the default.
    - secret_values_in_state: your value, kept in state.
    - write_value = false: no value from Terraform, for a secret that another writer fills.
    A write-only value is not tracked, so Terraform cannot see it change: raise
    secret_data_wo_version to write it again (a generated secret gets a new value). It starts at 1
    and must be left unset for a value kept in state. A value cannot be edited in place: a new
    value is a new version, and Terraform destroys the version it wrote before, which with
    version_destroy_ttl set means disabled now and destroyed later. is_secret_data_base64 = true
    says the value is base64 and is to be stored as the bytes it decodes to, which is how a binary
    value is given. version_enabled = false writes the version disabled. version_deletion_policy
    says what happens to the version when Terraform removes it: DELETE (the default) destroys it,
    DISABLE disables it, ABANDON leaves it as it is.

    WHERE IT IS KEPT: replicas names the regions that keep this secret's value, keyed by region,
    each with an optional kms_key_name. Unset, the module's replicas are used; an empty map means
    automatic replication for this secret. kms_key_name on the secret itself is the Cloud KMS key
    for automatic replication, which has to be in the global location. Without a key Google
    encrypts the value with its own. Where a secret is kept (automatic, or which regions) cannot be
    changed afterwards: a change replaces the secret.

    HOW LONG IT LASTS: deletion_protection and deletion_policy (DELETE, PREVENT or ABANDON) are
    Terraform's own guards and are not sent to Google. version_destroy_ttl takes 1 to 1000 days in
    seconds ("86400s" to "86400000s"); "0s" switches the delay off. expire_time (a timestamp) or ttl
    (seconds from creation, such as "604800s") makes Google delete the secret and every version at
    that time, with no warning and no way back; give one or neither.

    ACCESS: IAM decides who reads a secret. iam_members grants roles on this secret alone, keyed by
    any name you choose (the key only has to be known at plan): each takes a role, such as
    roles/secretmanager.secretAccessor, a member, such as serviceAccount:name@project.iam.gserviceaccount.com,
    and an optional condition with a title, a CEL expression and a description. The grants are
    added to whatever else is granted on the secret; nothing is taken away. allUsers and
    allAuthenticatedUsers are refused: a secret that everyone can read is not a secret.

    ROTATION: Secret Manager does not change a value itself. topics names up to 10 Pub/Sub topics
    (projects/my-project/topics/my-topic) that are told when the secret or a version changes, and
    rotation makes Google send a rotation message to them at next_rotation_time (a timestamp at
    least five minutes ahead) and then every rotation_period (seconds, "3600s" at least). Something
    of yours has to listen and write the new version.

    labels are added to the module's labels. annotations hold other tools' notes about the secret;
    a key takes letters, digits, hyphens, underscores and dots, and no slash.
    tags binds Resource Manager tags (tagKeys/123 = tagValues/456). secret_type says what the value
    is (OTHER_DB_CREDENTIALS, ACCESS_KEY, CERTIFICATE or OTHER), and Google then checks the shape
    of each version. A change to tags or secret_type replaces the secret. version_aliases names
    versions (alias = version number); a version has to exist before it can be given an alias, so
    add an alias in a later apply than the one that writes the version. timeouts and
    version_timeouts set the create, update and delete timeouts of the secret and of its version;
    unset uses the provider's defaults.
  EOT
  type = map(object({
    annotations = optional(map(string), {})
    labels      = optional(map(string), {})
    secret_type = optional(string)
    tags        = optional(map(string))

    # Where the value is kept.
    kms_key_name = optional(string)
    replicas = optional(map(object({
      kms_key_name = optional(string)
    })))

    # How long the secret and its versions last.
    deletion_policy     = optional(string)
    deletion_protection = optional(bool, true)
    expire_time         = optional(string)
    ttl                 = optional(string)
    version_destroy_ttl = optional(string, "2592000s")

    version_aliases = optional(map(string), {})

    # Where the value comes from. The value itself is never given here.
    write_value             = optional(bool, true)
    secret_data_wo_version  = optional(number)
    is_secret_data_base64   = optional(bool, false)
    version_enabled         = optional(bool, true)
    version_deletion_policy = optional(string)

    # Used only when generate = true.
    generate         = optional(bool, false)
    length           = optional(number, 32)
    special          = optional(bool, true)
    override_special = optional(string)
    min_lower        = optional(number, 0)
    min_upper        = optional(number, 0)
    min_numeric      = optional(number, 0)
    min_special      = optional(number, 0)

    iam_members = optional(map(object({
      role   = string
      member = string
      condition = optional(object({
        title       = string
        expression  = string
        description = optional(string)
      }))
    })), {})

    rotation = optional(object({
      next_rotation_time = optional(string)
      rotation_period    = optional(string)
    }))
    topics = optional(list(string), [])

    timeouts = optional(object({
      create = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
    version_timeouts = optional(object({
      create = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for id in keys(var.secrets) : length(id) <= 255 && can(regex("^[a-zA-Z0-9_-]+$", id))])
    error_message = "Each secret id must be 1 to 255 letters, digits, hyphens and underscores."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.secrets) : [for key in keys(s.annotations) : can(regex("^[a-zA-Z0-9]([a-zA-Z0-9_.-]{0,61}[a-zA-Z0-9])?$", key))]]))
    error_message = "An annotation key takes 1 to 63 letters, digits, hyphens, underscores and dots, and starts and ends with a letter or a digit. It takes no slash."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.secret_type == null ? true : contains(["OTHER_DB_CREDENTIALS", "ACCESS_KEY", "CERTIFICATE", "OTHER"], s.secret_type)])
    error_message = "secret_type must be OTHER_DB_CREDENTIALS, ACCESS_KEY, CERTIFICATE or OTHER."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.deletion_policy == null ? true : contains(["DELETE", "PREVENT", "ABANDON"], s.deletion_policy)])
    error_message = "deletion_policy must be DELETE, PREVENT or ABANDON."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.version_deletion_policy == null ? true : contains(["DELETE", "DISABLE", "ABANDON"], s.version_deletion_policy)])
    error_message = "version_deletion_policy must be DELETE, DISABLE or ABANDON."
  }

  validation {
    condition = alltrue([
      for s in values(var.secrets) : s.version_destroy_ttl == "0s" || (
        can(regex("^[0-9]+s$", s.version_destroy_ttl)) && try(tonumber(trimsuffix(s.version_destroy_ttl, "s")) >= 86400 && tonumber(trimsuffix(s.version_destroy_ttl, "s")) <= 86400000, false)
      )
    ])
    error_message = "version_destroy_ttl must be a whole number of seconds between 1 day (\"86400s\") and 1000 days (\"86400000s\"), or \"0s\" to destroy a version at once."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : !(s.expire_time != null && s.ttl != null)])
    error_message = "Set expire_time or ttl on a secret, not both."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.ttl == null ? true : can(regex("^[0-9]+(\\.[0-9]{1,9})?s$", s.ttl))])
    error_message = "ttl is a number of seconds followed by s, such as \"604800s\"."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.expire_time == null ? true : can(timeadd(s.expire_time, "0s"))])
    error_message = "expire_time must be a timestamp such as 2030-01-01T00:00:00Z."
  }

  validation {
    condition = alltrue(flatten([
      for s in values(var.secrets) : [
        for alias in keys(s.version_aliases) : can(regex("^[a-zA-Z][a-zA-Z0-9_-]{0,62}$", alias)) && !contains(["latest", "new"], lower(alias))
      ]
    ]))
    error_message = "A version alias starts with a letter, takes up to 63 letters, digits, hyphens and underscores, and cannot be latest or new."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : length(s.version_aliases) <= 50])
    error_message = "A secret takes up to 50 version aliases."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.kms_key_name == null ? true : length(s.replicas == null ? var.replicas : s.replicas) == 0])
    error_message = "kms_key_name on a secret is the key for automatic replication. A secret with replicas takes one key for each region, in replicas."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.secret_data_wo_version == null ? true : (s.secret_data_wo_version >= 1 && floor(s.secret_data_wo_version) == s.secret_data_wo_version)])
    error_message = "secret_data_wo_version must be a whole number of at least 1: start at 1 and raise it to write the value again."
  }

  # The checks across secrets and the two value variables live here only: Terraform orders
  # validations after the variables they read, so checks on both sides would form a cycle.
  validation {
    condition = alltrue([
      for id in concat(keys(var.secret_values), nonsensitive(keys(var.secret_values_in_state))) : contains(keys(var.secrets), id)
    ])
    error_message = "Every id in secret_values and secret_values_in_state must be a secret in secrets."
  }

  validation {
    condition = alltrue([
      for id, s in var.secrets : !s.write_value ? true : length([
        for given in [s.generate, contains(keys(var.secret_values), id), contains(nonsensitive(keys(var.secret_values_in_state)), id)] : given if given
      ]) == 1
    ])
    error_message = "Each secret takes its value from one place: generate = true, secret_values or secret_values_in_state. Set write_value = false on a secret that Terraform gives no value."
  }

  validation {
    condition = alltrue([
      for id, s in var.secrets : s.write_value ? true : !anytrue([
        s.generate, contains(keys(var.secret_values), id), contains(nonsensitive(keys(var.secret_values_in_state)), id), s.secret_data_wo_version != null
      ])
    ])
    error_message = "A secret with write_value = false gets no value from Terraform: leave out generate and secret_data_wo_version, and give its id no value."
  }

  validation {
    condition = alltrue([
      for id, s in var.secrets : s.secret_data_wo_version == null ? true : !contains(nonsensitive(keys(var.secret_values_in_state)), id)
    ])
    error_message = "secret_data_wo_version is for write-only values: leave it unset for a secret whose value is kept in state, where Terraform sees a change itself."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : !s.generate || s.length >= 1])
    error_message = "A generated secret needs a length of at least 1."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : !s.generate || (s.min_lower + s.min_upper + s.min_numeric + s.min_special) <= s.length])
    error_message = "For a generated secret, min_lower + min_upper + min_numeric + min_special must not be more than length."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : !(s.generate && s.is_secret_data_base64)])
    error_message = "A generated value is not base64: leave is_secret_data_base64 out when generate = true."
  }

  validation {
    condition = alltrue(flatten([
      for s in values(var.secrets) : [for m in values(s.iam_members) : !contains(["allUsers", "allAuthenticatedUsers"], m.member)]
    ]))
    error_message = "allUsers and allAuthenticatedUsers are refused as members: a secret that everyone can read is not a secret."
  }

  validation {
    condition = alltrue(flatten([
      for s in values(var.secrets) : [for m in values(s.iam_members) : can(regex("^(roles|projects/[^/]+/roles|organizations/[^/]+/roles)/[^/]+$", m.role))]
    ]))
    error_message = "A role is roles/name, projects/project/roles/name or organizations/id/roles/name, such as roles/secretmanager.secretAccessor."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : length(s.topics) <= 10 && alltrue([for topic in s.topics : can(regex("^projects/[^/]+/topics/[^/]+$", topic))])])
    error_message = "topics takes up to 10 Pub/Sub topics, each written projects/my-project/topics/my-topic."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.rotation == null ? true : length(s.topics) > 0])
    error_message = "rotation sends its message to the secret's topics, so a secret with rotation needs at least one topic."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : s.rotation == null ? true : s.rotation.next_rotation_time != null])
    error_message = "rotation needs next_rotation_time, with or without a rotation_period."
  }

  validation {
    condition     = alltrue([for s in values(var.secrets) : try(s.rotation.next_rotation_time, null) == null ? true : can(timeadd(s.rotation.next_rotation_time, "0s"))])
    error_message = "rotation.next_rotation_time must be a timestamp such as 2030-01-01T00:00:00Z."
  }

  validation {
    condition = alltrue([
      for s in values(var.secrets) : try(s.rotation.rotation_period, null) == null ? true : (
        can(regex("^[0-9]+s$", s.rotation.rotation_period)) && try(tonumber(trimsuffix(s.rotation.rotation_period, "s")) >= 3600 && tonumber(trimsuffix(s.rotation.rotation_period, "s")) <= 3153600000, false)
      )
    ])
    error_message = "rotation.rotation_period must be a whole number of seconds between 1 hour (\"3600s\") and 100 years (\"3153600000s\")."
  }
}
