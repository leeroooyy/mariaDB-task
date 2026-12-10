#!bin/bash
set -euo pipefail

CREDS="/root/mariadb_creds"
if [ -f "$CREDS" ]; then
  exit 0
fi

gen_pass() {
  local len raw
  len=$(shuf -i 12-17 -n 1)
  raw="$(head -c 512 /dev/urandom | tr -dc 'A-Za-z0-9!@#$%^&*')"
  echo "${raw:0:$len}"
}

ROOT_PASS="$(gen_pass)"
APP_PASS="$(gen_pass)"

systemctl start mariadb
DB_CLI="$(command -v mariadb || command -v mysql)"

"$DB_CLI" <<SQL
ALTER USER 'root'@'localhost' IDENTIFIED VIA unix_socket OR mysql_native_password USING PASSWORD('${ROOT_PASS}');
ALTER USER 'appuser'@'%' IDENTIFIED BY '${APP_PASS}';
FLUSH PRIVILEGES;
SQL

umask 077
cat > "$CREDS" <<EOF
HOST=$(hostname -I | awk '{print $1}')
PORT=3306
DATABASE=appdb
ROOT_USER=root
ROOT_PASSWORD=${ROOT_PASS}
APP_USER=appuser
APP_PASSWORD=${APP_PASS}
EOF
chmod 600 "$CREDS"
