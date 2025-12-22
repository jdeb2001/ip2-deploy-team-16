terraform {
  backend "gcs" {
    bucket  = "ip3-team16-tfstate"
    prefix  = "deploy-team-16"
  }
}
