terraform {
  required_version = ">= 1.5.0"

  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = ">= 0.110.0, < 1.0.0"
    }
  }
}

# Credentials are read automatically from YC_TOKEN environment variable.
provider "yandex" {
  folder_id = local.folder_id
  zone      = local.zone
}
