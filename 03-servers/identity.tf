# ==============================================================================
# identity.tf - the hosts' service account
#
# It can read the lab's two secrets and do nothing else. The hosts read
# crduser's password at boot, and the PIN when they are registered.
# ==============================================================================

resource "google_service_account" "crd_host" {
  account_id   = "crd-host"
  display_name = "Chrome Remote Desktop lab hosts"
}

resource "google_secret_manager_secret_iam_member" "read" {
  for_each = toset([local.user_secret, local.pin_secret])

  secret_id = each.value
  role      = "roles/secretmanager.secretAccessor"
  member    = google_service_account.crd_host.member
}
