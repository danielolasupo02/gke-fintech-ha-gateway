# Dedicated VPC. Nodes get private addresses only and reach Google APIs, including
# Artifact Registry, through Private Google Access. There is no Cloud NAT, so nothing in
# this cluster can reach the public internet.

resource "google_compute_network" "gateway" {
  name                    = "fintech-gateway-vpc"
  project                 = var.project_id
  auto_create_subnetworks = false

  depends_on = [google_project_service.required]
}

resource "google_compute_subnetwork" "gateway" {
  name                     = "fintech-gateway-${var.region}"
  project                  = var.project_id
  region                   = var.region
  network                  = google_compute_network.gateway.id
  ip_cidr_range            = var.nodes_cidr
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods"
    ip_cidr_range = var.pods_cidr
  }

  secondary_ip_range {
    range_name    = "services"
    ip_cidr_range = var.services_cidr
  }
}
