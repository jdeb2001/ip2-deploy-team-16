output "cluster_name" {
  description = "Name of the GKE cluster"
  value       = google_container_cluster.team16_cluster.name
}

output "cluster_location" {
  description = "Location (zone) of the GKE cluster"
  value       = google_container_cluster.team16_cluster.location
}

output "network_name" {
  description = "Name of the VPC network"
  value       = google_compute_network.team16_network.name
}

output "cluster_endpoint" {
  description = "Public endpoint of the GKE cluster API server"
  value       = google_container_cluster.team16_cluster.endpoint
}
output "node_pool_name" {
  description = "Name of the primary node pool"
  value       = google_container_node_pool.team16_nodes.name
}

output "gke_nodes_service_account_email" {
  description = "Service account email used by GKE nodes"
  value       = google_service_account.gke_nodes.email
}

output "ci_deploy_service_account_email" {
  description = "Service account email used for CI/CD deployments"
  value       = google_service_account.ci_deploy.email
}
