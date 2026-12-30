# setup_env.sh enables these first (Terraform needs serviceusage on before it can manage
# anything). Declaring them here means a disabled API shows up as drift.

locals {
  required_apis = toset([
    "serviceusage.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "compute.googleapis.com",
    "container.googleapis.com",
    "secretmanager.googleapis.com",    # Phase 02
    "artifactregistry.googleapis.com", # Phase 03
    "cloudbuild.googleapis.com",       # Phase 03
    "logging.googleapis.com",
    "monitoring.googleapis.com",
  ])
}

resource "google_project_service" "required" {
  for_each = local.required_apis

  project = var.project_id
  service = each.value

  # A destroy must never switch off APIs that something else in the project may use.
  disable_on_destroy = false
}
