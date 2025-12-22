variable "project_id" {
  description = "GCP project ID to deploy into"
  type        = string
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "europe-west1"
}

variable "zone" {
  description = "GCP zone for the GKE cluster"
  type        = string
  default     = "europe-west1-b"
}

variable "node_count" {
  description = "Number of nodes in the node pool"
  type        = number
  default     = 2
}

variable "node_machine_type" {
  description = "Machine type for GKE nodes"
  type        = string
  default     = "e2-medium-2"
}

# wordt ingevuld door GitLab secret 
# het zou blijkbaar cleaner zijn om deze weg te laten en gewoon een export te doen binnen de CI job zelf, maar 
# dat laat ik voorlopig voor wat het is voor nu
variable "credentials_file" {
  description = "Path to the terraform-sa JSON key"
  type        = string
  # default     = "/home/jules/Desktop/ip3-deploy-team-16-863c426ebb9a.json"
}


variable "gitlab_deploy_username_gameplatform" {
  description = "GitLab deploy token username"
  type        = string
  sensitive   = true
}

variable "gitlab_deploy_password_gameplatform" {
  description = "GitLab deploy token password"
  type        = string
  sensitive   = true
}

variable "gitlab_deploy_username_tictactoe" {
  description = "GitLab deploy token username for Tic Tac Toe"
  type        = string
  sensitive   = true
}


variable "gitlab_deploy_password_tictactoe" {
  description = "GitLab deploy password for Tic Tac Toe"
  type        = string
  sensitive   = true
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token with DNS edit rights for the zone"
  type = string
  sensitive = true
}

variable "cloudflare_zone_id" {
  description = "Cloudflare Zone ID for your root domain"
  type = string
}

