output "project_id" {
  value = var.project_id
}

output "cluster_name" {
  value = google_container_cluster.primary.name
}

output "cluster_location" {
  value = google_container_cluster.primary.location
}

output "workload_pool" {
  description = "Used to grant a Kubernetes service account access to a secret"
  value       = google_container_cluster.primary.workload_identity_config[0].workload_pool
}

output "node_service_account" {
  value = google_service_account.nodes.email
}

output "gateway_principal" {
  description = "The only identity granted access on the secret"
  value       = local.gateway_principal
}

output "image_repository" {
  value = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.gateway.repository_id}"
}

output "gateway_ip" {
  value = google_compute_global_address.gateway.address
}
