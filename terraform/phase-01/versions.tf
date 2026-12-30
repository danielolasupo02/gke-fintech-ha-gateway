terraform {
  required_version = ">= 1.5"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 8.0"
    }
  }

  # Local state for now. Phase 07 moves it to a GCS backend along with the module refactor.
}

provider "google" {
  project = var.project_id
  region  = var.region
}
