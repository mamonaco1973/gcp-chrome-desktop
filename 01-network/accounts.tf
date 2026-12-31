# ==============================================================================
# accounts.tf - the lab's credentials, kept in Secret Manager
#
#   crduser_credentials_crd  crduser's password, the same on both hosts
#   pin_crd                  the Chrome Remote Desktop PIN for both hosts
#
# The password is memorable: <word>-<6 digits>, such as orange-481920. The PIN
# is 6 digits because Chrome Remote Desktop accepts only digits, 6 or more.
# ==============================================================================

locals {
  memorable_words = [
    "bright",
    "simple",
    "orange",
    "window",
    "little",
    "people",
    "friend",
    "yellow",
    "animal",
    "family",
    "circle",
    "moment",
    "summer",
    "button",
    "planet",
    "rocket",
    "silver",
    "forest",
    "stream",
    "butter",
    "castle",
    "wonder",
    "gentle",
    "driver",
    "coffee"
  ]
}

# ==============================================================================
# CRDUSER
# ==============================================================================

resource "random_shuffle" "word" {
  input        = local.memorable_words
  result_count = 1
}

resource "random_integer" "num" {
  min = 100000
  max = 999999
}

resource "google_secret_manager_secret" "user_secret" {
  secret_id = "crduser_credentials_crd"
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "user_secret" {
  secret = google_secret_manager_secret.user_secret.id
  secret_data = jsonencode({
    username = "crduser"
    password = "${random_shuffle.word.result[0]}-${random_integer.num.result}"
  })
}

# ==============================================================================
# CHROME REMOTE DESKTOP PIN
# ==============================================================================

resource "random_integer" "pin" {
  min = 100000
  max = 999999
}

resource "google_secret_manager_secret" "pin_secret" {
  secret_id = "pin_crd"
  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_version" "pin_secret" {
  secret = google_secret_manager_secret.pin_secret.id
  secret_data = jsonencode({
    pin = tostring(random_integer.pin.result)
  })
}
