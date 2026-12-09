packer {
  required_plugins {
    amazon = {
      version = ">= 1.3.0"
      source  = "github.com/hashicorp/amazon"
    }
  }
}

variable "access_key"      { type = string }
variable "secret_key"      { type = string }
variable "db_app_password" { type = string }

locals {
  run_script = "sed -i 's/\\r$//' {{ .Path }} && {{ .Vars }} sudo -E /bin/bash -x '{{ .Path }}'"
  timestamp  = formatdate("YYYYMMDD-hhmm", timestamp())
}

source "amazon-ebs" "mariadb_ubuntu" {
  access_key             = var.access_key
  secret_key             = var.secret_key
  region                 = "eu-north-1"
  skip_region_validation = true

  instance_type = "t3.micro"
  ssh_username  = "ubuntu"

  source_ami_filter {
    filters = {
      name                = "ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"
      architecture        = "x86_64"
      root-device-type    = "ebs"
      virtualization-type = "hvm"
    }
    owners      = ["099720109477"]
    most_recent = true
  }

  temporary_security_group_source_public_ip = true

  ami_name = "ubuntu-mariadb-${local.timestamp}"
}

build {
  sources = ["source.amazon-ebs.mariadb_ubuntu"]

  provisioner "shell" {
    inline = ["sudo cloud-init status --wait || true"]
  }

  provisioner "shell" {
    script          = "${path.root}/files/01_install_mariadb.sh"
    execute_command = local.run_script
  }
  provisioner "shell" {
    script           = "${path.root}/files/02_configure_mariadb.sh"
    execute_command  = local.run_script
    environment_vars = ["DB_APP_PASSWORD=${var.db_app_password}"]
  }
  provisioner "shell" {
    script           = "${path.root}/files/03_verify_build.sh"
    execute_command  = local.run_script
    environment_vars = ["DB_APP_PASSWORD=${var.db_app_password}"]
  }

  provisioner "shell" {
    inline = [
      "sudo rm -rf /var/cache/apt/archives/*.deb /var/lib/apt/lists/* /var/cache/dnf /var/cache/yum /var/cache/zypp",
      "sudo cloud-init clean --logs",
      "sudo rm -f /etc/ssh/ssh_host_*",
      "sudo truncate -s 0 /etc/machine-id",
      "sudo find /var/log -type f -exec truncate -s 0 {} \\;",
      "rm -f ~/.ssh/authorized_keys",
      "export HISTSIZE=0 && sync"
    ]
  }
}
