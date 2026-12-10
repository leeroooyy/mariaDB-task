#!/bin/bash
set -euo pipefail

DB_NAME="appdb"
DB_USER="appuser"
BUILD_PASS_FILE="/root/.mariadb_build_pass"

DB_CLI="$(command -v mariadb || command -v mysql)"

if [ -d /etc/mysql/mariadb.conf.d ]; then CONF_DIR=/etc/mysql/mariadb.conf.d; else CONF_DIR=/etc/my.cnf.d; fi
mkdir -p "$CONF_DIR"

cat > "$CONF_DIR/99-custom.cnf" <<'EOF'
[mysqld]
bind-address            = 0.0.0.0
port                    = 3306
character-set-server    = utf8mb4
collation-server        = utf8mb4_unicode_ci
max_connections         = 100
innodb_buffer_pool_size = 128M
skip-name-resolve
EOF

systemctl restart mariadb

"$DB_CLI" -N -e "SELECT CONCAT('DROP USER IF EXISTS ''', User, '''@''', Host, ''';')
                 FROM mysql.user
                 WHERE User='' OR (User='root' AND Host NOT IN ('localhost','127.0.0.1','::1'));" \
  | "$DB_CLI"

set +x
RAW="$(head -c 512 /dev/urandom | tr -dc 'A-Za-z0-9')"
BUILD_PASS="${RAW:0:16}"
( umask 077; echo "$BUILD_PASS" > "$BUILD_PASS_FILE" )
"$DB_CLI" <<SQL
DROP DATABASE IF EXISTS test;
DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
CREATE DATABASE IF NOT EXISTS ${DB_NAME} CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'%' IDENTIFIED BY '${BUILD_PASS}';
ALTER USER '${DB_USER}'@'%' IDENTIFIED BY '${BUILD_PASS}';
GRANT ALL PRIVILEGES ON ${DB_NAME}.* TO '${DB_USER}'@'%';
FLUSH PRIVILEGES;
SQL
set -x

if systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-service=mysql
  firewall-cmd --reload
fi
