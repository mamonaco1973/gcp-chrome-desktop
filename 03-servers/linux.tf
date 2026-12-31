# ==============================================================================
# linux.tf - the Xubuntu desktop
#
# Ubuntu 26.04 + Xfce from the Packer image. The startup script creates
# crduser; register-crd.sh links the host to a Google account afterwards.
# ==============================================================================

data "google_compute_image" "desktop" {
  family      = "crd-desktop-images"
  project     = local.credentials.project_id
  most_recent = true
}

resource "google_compute_instance" "xubuntu" {
  name         = "crd-xubuntu"
  machine_type = "e2-standard-2" # 2 vCPU, 8 GB
  zone         = local.zone
  tags         = ["crd-host"]

  boot_disk {
    initialize_params {
      image = data.google_compute_image.desktop.self_link
      size  = 32
      type  = "pd-balanced"
    }
  }

  # A public address for outbound traffic; the firewall lets only IAP in.
  network_interface {
    subnetwork = data.google_compute_subnetwork.crd_subnet.id
    access_config {}
  }

  service_account {
    email  = google_service_account.crd_host.email
    scopes = ["cloud-platform"]
  }

  metadata = {
    startup-script = templatefile("scripts/startup.sh", {
      user_secret = local.user_secret
    })
  }

  depends_on = [google_secret_manager_secret_iam_member.read]
}
