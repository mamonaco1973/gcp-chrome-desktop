# ==============================================================================
# main.tf - providers and the values every other file here shares
#
# Terraform signs in with the service account key in ../credentials.json,
# which .gitignore keeps out of the repository.
# ==============================================================================

terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

locals {
  credentials = jsondecode(file("../credentials.json"))
  region      = "us-central1"

  # On everything that takes labels, so billing can be split by lab.
  labels = { lab = "gcp-chrome-desktop" }
}

provider "google" {
  project        = local.credentials.project_id
  credentials    = file("../credentials.json")
  default_labels = local.labels
}
