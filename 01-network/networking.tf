# ==============================================================================
# networking.tf - VPC, subnet and the lab's only firewall rule
#
# Chrome Remote Desktop needs outbound HTTPS and nothing else: each host dials
# out to Google's relay. The hosts have public addresses for that outbound
# traffic, but no rule lets the internet in, and a VPC blocks what no rule
# allows.
# ==============================================================================

resource "google_compute_network" "crd_vpc" {
  name                    = "crd-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "crd_subnet" {
  name          = "crd-subnet"
  ip_cidr_range = "10.0.0.0/24"
  region        = local.region
  network       = google_compute_network.crd_vpc.id
}

# Google's IAP range only. IAP checks a Google sign-in and its permissions
# before it opens a tunnel, so these ports are closed to the internet.
#   22   - Packer's build, register-crd.sh, and a shell on either host
#   3389 - optional: XRDP or RDP through a tunnel (see the README)
resource "google_compute_firewall" "allow_iap" {
  name    = "crd-allow-iap"
  network = google_compute_network.crd_vpc.id

  allow {
    protocol = "tcp"
    ports    = ["22", "3389"]
  }

  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["crd-host"]
}
