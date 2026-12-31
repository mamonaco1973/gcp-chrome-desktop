# ==============================================================================
# main.tf - providers, shared values and what 01-network created
# ==============================================================================

terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

locals {
  credentials = jsondecode(file("../credentials.json"))
  region      = "us-central1"
  zone        = "us-central1-a"

  # On everything that takes labels, so billing can be split by lab.
  labels = { lab = "gcp-chrome-desktop" }

  user_secret = "crduser_credentials_crd"
  pin_secret  = "pin_crd"
}

provider "google" {
  project        = local.credentials.project_id
  credentials    = file("../credentials.json")
  default_labels = local.labels
}

data "google_compute_subnetwork" "crd_subnet" {
  name   = "crd-subnet"
  region = local.region
}
