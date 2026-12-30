output "ids" {
  description = "Map of secret id to the secret's full id (projects/project/secrets/id). This is what other resources and IAM grants take as the secret."
  value       = { for id, s in google_secret_manager_secret.this : id => s.id }
}

output "labels" {
  description = "Map of secret id to every label on the secret: the module's, the secret's own, and any the provider adds."
  value       = { for id, s in google_secret_manager_secret.this : id => s.effective_labels }
}

output "names" {
  description = "Map of secret id to the secret's resource name as Google returns it, which carries the project number (projects/123456789012/secrets/id)."
  value       = { for id, s in google_secret_manager_secret.this : id => s.name }
}

output "replica_locations" {
  description = "Map of secret id to the regions that keep its value. An empty list means automatic replication."
  value       = { for id in keys(google_secret_manager_secret.this) : id => keys(local.replicas[id]) }
}

output "secret_ids" {
  description = "Map of secret id to itself. Read the id from here, not from your own local, to make another resource wait for the secret."
  value       = { for id, s in google_secret_manager_secret.this : id => s.secret_id }
}

output "secrets" {
  description = "Map of secret id to what was built, with no value: id, name, secret_id, project, replica_locations, expire_time, version_destroy_ttl, deletion_protection, the keys of its iam_members, version (the number Terraform wrote, null when it wrote none), version_id, secret_data_wo_version (null for a value kept in state) and value_in_state."
  value = {
    for id, s in google_secret_manager_secret.this : id => {
      id                     = s.id
      name                   = s.name
      secret_id              = s.secret_id
      project                = s.project
      replica_locations      = keys(local.replicas[id])
      expire_time            = s.expire_time
      version_destroy_ttl    = s.version_destroy_ttl
      deletion_protection    = s.deletion_protection
      iam_members            = keys(var.secrets[id].iam_members)
      version                = try(google_secret_manager_secret_version.this[id].version, null)
      version_id             = try(google_secret_manager_secret_version.this[id].id, null)
      secret_data_wo_version = try(google_secret_manager_secret_version.this[id].secret_data_wo_version, null)
      value_in_state         = contains(local.in_state, id)
    }
  }
}

output "version_ids" {
  description = "Map of secret id to the full id of the version Terraform wrote (projects/project/secrets/id/versions/1), for the secrets Terraform gives a value."
  value       = { for id, v in google_secret_manager_secret_version.this : id => v.id }
}

output "versions" {
  description = "Map of secret id to the number of the version Terraform wrote, for the secrets Terraform gives a value."
  value       = { for id, v in google_secret_manager_secret_version.this : id => v.version }
}
