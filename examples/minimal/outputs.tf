output "ids" {
  description = "Map of secret id to the secret's full id."
  value       = module.secrets.ids
}

output "replica_locations" {
  description = "Map of secret id to the regions that keep its value. An empty list means automatic replication."
  value       = module.secrets.replica_locations
}

output "versions" {
  description = "Map of secret id to the number of the version Terraform wrote."
  value       = module.secrets.versions
}
