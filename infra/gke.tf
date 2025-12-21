resource "google_container_cluster" "team16_cluster" {
  name                     = "team16-gke"
  location                 = var.region # regional cluster
  remove_default_node_pool = true
  initial_node_count       = 1

  network    = google_compute_network.team16_network.self_link
  subnetwork = null

  ip_allocation_policy {}

  deletion_protection = false
}

resource "google_container_node_pool" "team16_nodes" {
  name     = "team16-node-pool"
  location = var.region
  cluster  = google_container_cluster.team16_cluster.name

  node_count = var.node_count

  node_config {
    machine_type    = var.node_machine_type
    disk_size_gb    = 45
    service_account = google_service_account.gke_nodes.email

    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]
  }

  depends_on = [
    google_container_cluster.team16_cluster,
    google_service_account.gke_nodes,
  ]
}
