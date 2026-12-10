packer {
  required_plugins {
    amazon = {
      version = ">= 1.3.0"
      source  = "github.com/hashicorp/amazon"
    }
    windows-update = {
      version = ">= 0.16.0"
      source  = "github.com/rgl/windows-update"
    }
  }
}

variable "access_key" { type = string }
variable "secret_key" { type = string }

variable "winrm_password" {
  type      = string
  sensitive = true
}
variable "db_root_password" {
  type      = string
  sensitive = true
}
variable "db_app_password" {
  type      = string
  sensitive = true
}

locals {
  mariadb_version = "11.8.10"
  timestamp       = formatdate("YYYYMMDD-hhmm", timestamp())
}

source "amazon-ebs" "mariadb_windows" {
  access_key             = var.access_key
  secret_key             = var.secret_key
  region                 = "eu-north-1"
  skip_region_validation = true

  instance_type = "m7i-flex.large"

  source_ami_filter {
    filters = {
      name                = "Windows_Server-2025-English-Full-Base-*"
      root-device-type    = "ebs"
      virtualization-type = "hvm"
    }
    owners      = ["amazon"]
    most_recent = true
  }

  user_data = templatefile("${path.root}/files/bootstrap_win.pkrtpl", { password = var.winrm_password })

  communicator   = "winrm"
  winrm_username = "Administrator"
  winrm_password = var.winrm_password
  winrm_port     = 5986
  winrm_use_ssl  = true
  winrm_insecure = true
  winrm_timeout  = "30m"

  temporary_security_group_source_public_ip = true
  disable_stop_instance                     = true

  launch_block_device_mappings {
    device_name           = "/dev/sda1"
    volume_size           = 30
    volume_type           = "gp3"
    delete_on_termination = true
  }

  ami_name = "win2025-mariadb-${local.timestamp}"
}

build {
  sources = ["source.amazon-ebs.mariadb_windows"]

  provisioner "powershell" {
    inline = ["Set-TimeZone -Id 'FLE Standard Time'"]
  }

  provisioner "windows-update" {
    search_criteria = "IsInstalled=0"
    filters         = ["exclude:$_.Title -like '*Preview*'", "include:$true"]
    update_limit    = 25
  }
  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  provisioner "powershell" {
    script           = "${path.root}/files/01_install_mariadb.ps1"
    environment_vars = ["MARIADB_VERSION=${local.mariadb_version}"]
  }
  provisioner "powershell" {
    script = "${path.root}/files/02_configure_mariadb.ps1"
  }
  provisioner "powershell" {
    script = "${path.root}/files/03_verify_build.ps1"
  }

  provisioner "file" {
    source      = "${path.root}/files/04_mariadb_firstboot.ps1"
    destination = "C:/ProgramData/MariaDB-init/mariadb-firstboot.ps1"
  }

  provisioner "powershell" {
    inline = [
      "$action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -ExecutionPolicy Bypass -File C:\\ProgramData\\MariaDB-init\\mariadb-firstboot.ps1'",
      "$trigger   = New-ScheduledTaskTrigger -AtStartup",
      "$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest",
      "Register-ScheduledTask -TaskName 'MariaDB-FirstBoot' -Action $action -Trigger $trigger -Principal $principal -Force | Out-Null",
      "Get-ScheduledTask -TaskName 'MariaDB-FirstBoot' | Format-Table TaskName, State -AutoSize",
      "Remove-Item 'C:/ProgramData/mariadb_creds.txt' -Force -ErrorAction SilentlyContinue"
    ]
  }

  provisioner "powershell" {
    inline = [
      "& 'C:/Program Files/Amazon/EC2Launch/ec2launch.exe' reset --block",
      "& 'C:/Program Files/Amazon/EC2Launch/ec2launch.exe' sysprep --shutdown --block"
    ]
  }
}
