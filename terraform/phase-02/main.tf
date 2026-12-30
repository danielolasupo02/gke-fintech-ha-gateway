# GKE Autopilot cluster for the transaction gateway (Phase 01), plus the Secret Manager
# add-on (Phase 02).
# Autopilot clusters are always regional, so the control plane and nodes span zones.

resource "google_container_cluster" "primary" {
  name     = var.cluster_name
  project  = var.project_id
  location = var.region

  enable_autopilot    = true
  deletion_protection = var.deletion_protection

  network    = google_compute_network.gateway.id
  subnetwork = google_compute_subnetwork.gateway.id

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods"
    services_secondary_range_name = "services"
  }

  release_channel {
    channel = var.release_channel
  }

  # Always on in Autopilot. Declared so the requirement is visible in code.
  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  # Nodes have no external IP. The control plane endpoint stays public so kubectl works
  # from Cloud Shell; every request still needs a Google identity with IAM or RBAC access.
  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = false
  }

  # Autopilot creates its own nodes, and this is where it reads their identity from.
  cluster_autoscaling {
    auto_provisioning_defaults {
      service_account = google_service_account.nodes.email
    }
  }

  # Phase 02: Google-managed CSI driver that mounts Secret Manager secrets as files.
  # Rotation is opt-in. With it on, a new secret version reaches running Pods.
  secret_manager_config {
    enabled = true
    rotation_config {
      enabled           = true
      rotation_interval = "120s"
    }
  }

  resource_labels = var.labels

  depends_on = [google_project_iam_member.nodes]
}
