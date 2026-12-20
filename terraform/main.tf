terraform {
  required_version = ">= 1.8"
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "~> 0.250"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

# Аутентификация — IAM-токен из переменной окружения YC_TOKEN.
provider "yandex" {
  folder_id = local.folder_id
  zone      = local.zone
}

locals {
  folder_id     = "b1grupsikljofid0co05"
  zone          = "ru-central1-d"
  prefix        = "vvot12"
  domain        = "files.vvot12.itiscl.ru"
  pub-key       = "~/.ssh/id_ed25519.pub"
  dns_zone_name = local.prefix == "vvot12" ? "ru-itiscl-vvot12" : local.prefix
  subnet_cidr   = "192.168.10.0/24"
}

# ---------- Источники данных ----------

data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2404-lts"
}

data "yandex_dns_zone" "zone" {
  name = local.dns_zone_name
}

# ---------- Виртуальная сеть, подсеть и группа безопасности ----------

resource "yandex_vpc_network" "nextcloud" {
  name        = "${local.prefix}-nextcloud-network"
  description = "Виртуальная сеть для Nextcloud"
}

resource "yandex_vpc_subnet" "nextcloud" {
  name           = "${local.prefix}-nextcloud-subnet"
  description    = "Подсеть для виртуальной машины Nextcloud"
  zone           = local.zone
  network_id     = yandex_vpc_network.nextcloud.id
  v4_cidr_blocks = [local.subnet_cidr]
}

resource "yandex_vpc_security_group" "nextcloud" {
  name        = "${local.prefix}-nextcloud-sg"
  description = "Группа безопасности для виртуальной машины Nextcloud (SSH и HTTP)"
  network_id  = yandex_vpc_network.nextcloud.id

  ingress {
    description    = "Входящий трафик SSH (порт 22)"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description    = "Входящий трафик HTTP (порт 80)"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description    = "Разрешить весь исходящий IPv4-трафик"
    protocol       = "ANY"
    from_port      = 0
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---------- Виртуальная машина ----------

resource "yandex_compute_instance" "nextcloud" {
  name        = "${local.prefix}-nextcloud-vm"
  hostname    = "${local.prefix}-nextcloud-vm"
  description = "Виртуальная машина для развёртывания Nextcloud"
  platform_id = "standard-v3"
  zone        = local.zone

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
      name     = "${local.prefix}-nextcloud-boot-disk"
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
    ssh-keys = "ubuntu:${trimspace(file(pathexpand(local.pub-key)))}"
  }

  lifecycle {
    ignore_changes = [boot_disk[0].initialize_params[0].image_id]
  }
}

# ---------- Ресурсная DNS-запись ----------

resource "yandex_dns_recordset" "nextcloud" {
  zone_id = data.yandex_dns_zone.zone.id
  name    = "${local.domain}."
  type    = "A"
  ttl     = 600
  data    = [yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address]
}

# ---------- Автогенерация инвентаря Ansible ----------

resource "local_file" "ansible_inventory" {
  filename = "${path.module}/../ansible/inventory.ini"
  content = templatefile("${path.module}/inventory.ini.tftpl", {
    vm_ip  = yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address
    domain = local.domain
  })
  file_permission = "0644"
}
