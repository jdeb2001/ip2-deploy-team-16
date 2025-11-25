terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# Optional: if you want a dedicated network instead of default
resource "google_compute_network" "team16_network" {
  name                    = "team16-network"
  auto_create_subnetworks = true
}

resource "google_container_cluster" "team16_cluster" {
  name                     = "team16-gke"
  location                 = var.zone
  remove_default_node_pool = true
  initial_node_count       = 1

  network    = google_compute_network.team16_network.self_link
  subnetwork = null

  ip_allocation_policy {}

  deletion_protection = false
}

resource "google_container_node_pool" "team16_nodes" {
  name       = "team1-node-pool"
  location   = var.zone
  cluster    = google_container_cluster.team1_cluster.name

  node_count = var.node_count

  node_config {
    machine_type = var.node_machine_type
    disk_size_gb = 80

    oauth_scopes = [
      "https://www.googleapis.com/auth/cloud-platform",
    ]

    # labels, metadata, etc. can go here
  }

  depends_on = [google_container_cluster.team16_cluster]
}
