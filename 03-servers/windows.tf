# ==============================================================================
# windows.tf - the Windows Server 2025 desktop
#
# A standalone (workgroup) host. The startup script creates crduser and
# installs the CRD host and Chrome; register-crd.sh links the host to a Google
# account afterwards.
# ==============================================================================

data "google_compute_image" "windows" {
  family  = "windows-2025"
  project = "windows-cloud"
}

resource "google_compute_instance" "windows" {
  name = "crd-windows"

  # 2 vCPU, 8 GB. Server 2025 with a desktop session and Chrome is sluggish
  # on 4 GB.
  machine_type = "e2-standard-2"
  zone         = local.zone
  tags         = ["crd-host"]

  boot_disk {
    initialize_params {
      image = data.google_compute_image.windows.self_link
      size  = 50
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
    # Google's SSH server for Windows. register-crd.sh runs the registration
    # through it, over an IAP tunnel.
    enable-windows-ssh            = "TRUE"
    sysprep-specialize-script-cmd = "googet -noconfirm=true install google-compute-engine-ssh"

    windows-startup-script-ps1 = templatefile("scripts/startup.ps1", {
      user_secret = local.user_secret
    })
  }

  depends_on = [google_secret_manager_secret_iam_member.read]
}
