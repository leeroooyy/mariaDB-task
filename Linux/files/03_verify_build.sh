#!/bin/bash
set -euo pipefail

DB_NAME="appdb"
DB_USER="appuser"
: "${DB_APP_PASSWORD:?DB_APP_PASSWORD is required}"

DB_CLI="$(command -v mariadb || command -v mysql)"
. /etc/os-release

systemctl is-active mariadb
systemctl is-enabled mariadb
"$DB_CLI" --version
ss -ltn | grep -E '[:.]3306\b'

set +x
export MYSQL_PWD="$DB_APP_PASSWORD"
set -x
"$DB_CLI" -h 127.0.0.1 -u "$DB_USER" "$DB_NAME" -t <<SQL
CREATE TABLE IF NOT EXISTS build_info (
  id       INT AUTO_INCREMENT PRIMARY KEY,
  os       VARCHAR(100) NOT NULL,
  built_at DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO build_info (os) VALUES ('${PRETTY_NAME}');
SELECT VERSION() AS version, @@bind_address AS bind_address, @@character_set_server AS charset;
SELECT * FROM build_info;
SQL
unset MYSQL_PWD
