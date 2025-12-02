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
  default     = "e2-standard-2"
}
variable "credentials_file" {
  description = "Path to the terraform-sa JSON key"
  type        = string
  default     = "C:/Users/assia/.config/gcloud/ip3-deploy-team-16-65a036788411.json"
}