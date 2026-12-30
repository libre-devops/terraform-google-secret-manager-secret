terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # 8.4.0 is the first google provider with every argument this module sets: secret_type came in
    # with it.
    google = {
      source  = "hashicorp/google"
      version = ">= 8.4.0, < 9.0.0"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.7.0, < 4.0.0"
    }
  }
}
