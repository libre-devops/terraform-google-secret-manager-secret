# The standard CI-context forward: the terraform-gcp action exports TF_VAR_deployed_branch /
# TF_VAR_deployed_repo, which populate these root variables, and main.tf forwards them to the labels
# module so the deployed_branch / deployed_repo labels are set in CI. Empty (and omitted) when run locally.
variable "deployed_branch" {
  description = "Git branch the deployment came from. Auto-filled in CI from TF_VAR_deployed_branch."
  type        = string
  default     = ""
}

variable "deployed_repo" {
  description = "Repository URL the deployment came from. Auto-filled in CI from TF_VAR_deployed_repo."
  type        = string
  default     = ""
}

variable "loc" {
  description = "Outfix: short Google Cloud region code used in resource names (for example euw2)."
  type        = string
  default     = "euw2"
}

variable "regions" {
  description = "Map of short region codes to Google Cloud region names."
  type        = map(string)
  default = {
    euw1 = "europe-west1"
    euw2 = "europe-west2"
    eun1 = "europe-north1"
    use1 = "us-east1"
  }
}

variable "short" {
  description = "Infix: short product code used in resource names."
  type        = string
  default     = "ldo"
}
