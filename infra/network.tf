resource "google_compute_network" "team16_network" {
  name                    = "team16-network"
  auto_create_subnetworks = true
}
