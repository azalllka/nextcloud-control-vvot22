locals {
  # Existing Yandex Cloud folder and public DNS zone from the previous lab.
  folder_id     = "b1gpe7bdr7lts5g4ktpv"
  zone          = "ru-central1-d"
  prefix        = "vvot22-nextcloud"
  domain        = "files.vvot22.itiscl.ru"
  pub_key       = pathexpand("~/.ssh/id_ed25519.pub") # pub-key (public SSH key)
  dns_zone_name = "vvot22-zone"

  # Confirm this range does not overlap any existing subnets in the folder.
  subnet_cidr = "10.77.22.0/24"
}

# Exactly one Terraform root module/state for VPC, subnet, VM, SG, and DNS record.
resource "yandex_vpc_network" "nextcloud" {
  name      = "${local.prefix}-network"
  folder_id = local.folder_id
}

resource "yandex_vpc_subnet" "nextcloud" {
  name           = "${local.prefix}-subnet"
  folder_id      = local.folder_id
  zone           = local.zone
  network_id     = yandex_vpc_network.nextcloud.id
  v4_cidr_blocks = [local.subnet_cidr]
}

resource "yandex_vpc_security_group" "nextcloud" {
  name       = "${local.prefix}-sg"
  folder_id  = local.folder_id
  network_id = yandex_vpc_network.nextcloud.id

  ingress {
    description    = "SSH from the Internet"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "HTTP from the Internet"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "All outbound IPv4 traffic"
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2404-lts"
}

resource "yandex_compute_instance" "nextcloud" {
  name        = "${local.prefix}-vm"
  folder_id   = local.folder_id
  zone        = local.zone
  platform_id = "standard-v3"

  resources {
    cores         = 4
    memory        = 8
    core_fraction = 100
  }

  scheduling_policy {
    preemptible = true
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-ssd"
      size     = 20
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.nextcloud.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.nextcloud.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${trimspace(file(local.pub_key))}"
  }

  allow_stopping_for_update = true
}

# Reuse existing public DNS zone. Do NOT create or modify the zone itself.
data "yandex_dns_zone" "existing" {
  name      = local.dns_zone_name
  folder_id = local.folder_id
}

resource "yandex_dns_recordset" "nextcloud" {
  zone_id = data.yandex_dns_zone.existing.id
  name    = "${local.domain}."
  type    = "A"
  ttl     = 600
  data    = [yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address]
}
