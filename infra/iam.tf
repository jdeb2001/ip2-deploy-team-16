# Service account voor de GKE nodes van Team 16
resource "google_service_account" "gke_nodes" {
  account_id   = "team16-gke-nodes"
  display_name = "GKE node service account (Team 16)"
}

# Service account voor CI/CD deploy (GitLab CI of andere pipeline)
resource "google_service_account" "ci_deploy" {
  account_id   = "ci-deploy-sa"
  display_name = "CI/CD deploy service account"
}

# Rollen die we aan de service accounts geven
locals {
  # Rollen voor de GKE node service account
  gke_node_roles = [
    # logs naar Cloud Logging sturen
    "roles/logging.logWriter",

    # metrics naar Cloud Monitoring sturen
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",

    # container images uit Artifact Registry kunnen pullen
    "roles/artifactregistry.reader",

    # toegang tot Secret Manager (pods die via deze SA werken kunnen secrets lezen)
    "roles/secretmanager.secretAccessor",
  ]

  # Rollen voor de CI/CD deploy service account
  ci_roles = [
    # deployments en updates naar GKE-cluster
    "roles/container.developer",

    # secrets uit Secret Manager kunnen lezen (voor bv. DB-wachtwoorden, tokens)
    "roles/secretmanager.secretAccessor",

    # images / artifacts kunnen lezen uit Storage / Artifact Registry
    "roles/storage.objectViewer",
  ]
}

# Koppelen van alle rollen aan de GKE node service account
resource "google_project_iam_member" "gke_nodes" {
  for_each = toset(local.gke_node_roles)

  project = var.project_id
  role    = each.key
  member  = "serviceAccount:${google_service_account.gke_nodes.email}"
}

# Koppelen van alle rollen aan de CI/CD deploy service account
resource "google_project_iam_member" "ci_deploy_roles" {
  for_each = toset(local.ci_roles)

  project = var.project_id
  role    = each.key
  member  = "serviceAccount:${google_service_account.ci_deploy.email}"
}
