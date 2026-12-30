output "ids" {
  description = "Map of secret id to the secret's full id."
  value       = module.secrets.ids
}

output "labels" {
  description = "Map of secret id to every label on the secret."
  value       = module.secrets.labels
}

output "replica_locations" {
  description = "Map of secret id to the regions that keep its value. An empty list means automatic replication."
  value       = module.secrets.replica_locations
}

output "secrets" {
  description = "Map of secret id to what was built, with no value."
  value       = module.secrets.secrets
}

output "versions" {
  description = "Map of secret id to the number of the version Terraform wrote."
  value       = module.secrets.versions
}
