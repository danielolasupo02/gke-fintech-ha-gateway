# Identity for the nodes, replacing the Compute Engine default service account.
# Pods never use this identity: Workload Identity gives each of them its own.

resource "google_service_account" "nodes" {
  project      = var.project_id
  account_id   = "gke-gateway-nodes"
  display_name = "GKE Autopilot nodes (fintech gateway)"

  depends_on = [google_project_service.required]
}

resource "google_project_iam_member" "nodes" {
  for_each = toset([
    "roles/container.defaultNodeServiceAccount", # logs, metrics, autoscaling signals
    "roles/artifactregistry.reader",             # pull the gateway image (Phase 03)
  ])

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.nodes.email}"
}
