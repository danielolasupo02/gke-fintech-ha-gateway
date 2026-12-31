# Phase 03: private registry for the gateway image. The nodes have no internet access, so
# this is where they pull from. Immutable tags mean v1 can never change after a push.

resource "google_artifact_registry_repository" "gateway" {
  project       = var.project_id
  location      = var.region
  repository_id = "gateway"
  description   = "Transaction gateway images"
  format        = "DOCKER"
  labels        = var.labels

  docker_config {
    immutable_tags = true
  }

  depends_on = [google_project_service.required]
}
