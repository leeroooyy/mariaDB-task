#!/bin/bash
set -euo pipefail

if   command -v apt-get >/dev/null; then PM=apt
elif command -v dnf     >/dev/null; then PM=dnf
elif command -v yum     >/dev/null; then PM=yum
elif command -v zypper  >/dev/null; then PM=zypper
else
    exit 1
fi

case "$PM" in
  apt)
    export DEBIAN_FRONTEND=noninteractive
    APT="apt-get -y -o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
    $APT update
    $APT full-upgrade
    $APT install mariadb-server mariadb-client
    ;;
  dnf)
    dnf -y upgrade --refresh
    dnf -y install mariadb-server mariadb
    ;;
  yum)
    yum -y update
    yum -y install mariadb-server mariadb
    ;;
  zypper)
	for i in $(seq 1 60); do
	   zypper --non-interactive lr >/dev/null 2>&1 && break
           sleep 15
	done
    zypper --non-interactive --gpg-auto-import-keys refresh
    zypper --non-interactive update
    zypper --non-interactive install mariadb mariadb-client
    ;;
esac

systemctl enable mariadb
systemctl restart mariadb
