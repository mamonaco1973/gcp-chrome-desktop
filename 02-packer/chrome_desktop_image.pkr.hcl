# ==============================================================================
# chrome_desktop_image.pkr.hcl - Xubuntu image on Ubuntu 26.04
#
# Starts from Canonical's Ubuntu 26.04 image and adds only what a Chrome
# Remote Desktop demo needs: Xfce, XRDP, Chrome and the CRD host. Packer
# reaches the build VM through an IAP tunnel, so no port opens to the internet.
# ==============================================================================

packer {
  required_plugins {
    googlecompute = {
      source  = "github.com/hashicorp/googlecompute"
      version = "~> 1.1"
    }
  }
}

locals {
  timestamp = formatdate("YYYYMMDDhhmmss", timestamp())
}

variable "project_id" {
  description = "Google Cloud project that will own the image"
  type        = string
}

variable "zone" {
  description = "Zone of the temporary build VM"
  type        = string
  default     = "us-central1-a"
}

# ==============================================================================
# BUILD VM
# ==============================================================================

source "googlecompute" "chrome_desktop" {
  project_id          = var.project_id
  zone                = var.zone
  source_image_family = "ubuntu-2604-lts-amd64"
  instance_name       = "crd-packer"
  machine_type        = "e2-standard-4"
  disk_size           = 32
  disk_type           = "pd-balanced"

  # Terraform's VPC and its IAP-only firewall rule.
  network      = "crd-vpc"
  subnetwork   = "crd-subnet"
  tags         = ["crd-host"]
  use_iap      = true
  ssh_username = "ubuntu"

  # The build calls no Google API, so the VM gets no service account.
  disable_default_service_account = true

  image_name   = "crd-desktop-${local.timestamp}"
  image_family = "crd-desktop-images"
  image_labels = { lab = "gcp-chrome-desktop" }
  labels       = { lab = "gcp-chrome-desktop" }

  # Registering an image can take longer than Packer's default 5 minutes.
  state_timeout = "30m"
}

# ==============================================================================
# PROVISIONING
# ==============================================================================

build {
  sources = ["source.googlecompute.chrome_desktop"]

  # In order: base packages, Xfce, XRDP, Chrome, the CRD host (registered
  # later, by register-crd.sh), then desktop icons and defaults.
  provisioner "shell" {
    scripts = [
      "./packages.sh",
      "./xubuntu.sh",
      "./xrdp.sh",
      "./chrome.sh",
      "./crd.sh",
      "./desktop.sh",
    ]
    execute_command = "sudo -E bash '{{.Path}}'"
  }
}
