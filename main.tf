terraform {
  required_providers {
    vkcs = {
      source  = "vk-cs/vkcs"
      version = ">= 0.7.0"
    }
  }
}

provider "vkcs" {
  username   = var.vkcs_username
  password   = var.vkcs_password
  project_id = var.vkcs_project_id
  region     = "RegionOne"
}

variable "vkcs_username" { type = string }
variable "vkcs_password" {
  type      = string
  sensitive = true
}
variable "vkcs_project_id" { type = string }

# Поиск образа Ubuntu 22.04
data "vkcs_images_image" "ubuntu" {
  visibility = "public"
  default    = true
  properties = {
    mcs_os_distro  = "ubuntu"
    mcs_os_version = "22.04"
  }
}

# Конфигурация ВМ (flavor)
data "vkcs_compute_flavor" "basic" {
  vcpus = 2
  ram   = 4096
}

data "vkcs_networking_network" "ext_net" {
  name = "ext-net"
}

resource "vkcs_networking_network" "vm_net" {
  name = "kafka-net"
}

resource "vkcs_networking_subnet" "vm_subnet" {
  name       = "kafka-subnet"
  network_id = vkcs_networking_network.vm_net.id
  cidr       = "192.168.10.0/24"
}

resource "vkcs_networking_router" "vm_router" {
  name                = "kafka-router"
  external_network_id = data.vkcs_networking_network.ext_net.id
}

resource "vkcs_networking_router_interface" "vm_router_iface" {
  router_id = vkcs_networking_router.vm_router.id
  subnet_id = vkcs_networking_subnet.vm_subnet.id
}

# Группа безопасности (открываем SSH, Zookeeper 2181 и Kafka 9092)
resource "vkcs_networking_secgroup" "kafka_secgroup" {
  name        = "kafka-secgroup"
  description = "Security group for Ubuntu Kafka VM"
}

resource "vkcs_networking_secgroup_rule" "ssh" {
  direction         = "ingress"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = vkcs_networking_secgroup.kafka_secgroup.id
}

resource "vkcs_networking_secgroup_rule" "kafka_ports" {
  direction         = "ingress"
  protocol          = "tcp"
  port_range_min    = 2181
  port_range_max    = 9092
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = vkcs_networking_secgroup.kafka_secgroup.id
}

# Виртуальная машина Ubuntu 22.04, 20GB ceph-ssd, зона MS1
resource "vkcs_compute_instance" "ubuntu_vm" {
  name              = "Ubuntu-ivanov"
  flavor_id         = data.vkcs_compute_flavor.basic.id
  availability_zone = "MS1"
  security_group_ids = [
    vkcs_networking_secgroup.kafka_secgroup.id
  ]

  block_device {
    uuid                  = data.vkcs_images_image.ubuntu.id
    source_type           = "image"
    destination_type      = "volume"
    volume_type           = "ceph-ssd"
    volume_size           = 20
    boot_index            = 0
    delete_on_termination = true
  }

  network {
    uuid = vkcs_networking_network.vm_net.id
  }

  depends_on = [vkcs_networking_router_interface.vm_router_iface]
}
