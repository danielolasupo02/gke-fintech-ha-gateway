# Phase 02: access to the gateway's secret.
# create-secret.sh creates the secret and its value with gcloud. Terraform only grants access,
# so the value never reaches the state file.

data "google_project" "this" {
  project_id = var.project_id
}

locals {
  # One Kubernetes service account, in one namespace. No Google service account and no key.
  gateway_principal = join("/", [
    "principal://iam.googleapis.com/projects/${data.google_project.this.number}",
    "locations/global/workloadIdentityPools/${var.project_id}.svc.id.goog",
    "subject/ns/${var.gateway_namespace}/sa/${var.gateway_service_account}",
  ])
}

resource "google_secret_manager_secret_iam_member" "gateway" {
  project   = var.project_id
  secret_id = var.gateway_secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = local.gateway_principal
}
