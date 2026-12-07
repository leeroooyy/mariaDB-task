$ErrorActionPreference = 'Stop'

$dbName = 'appdb'
$dbUser = 'appuser'
$dbPass = $env:DB_APP_PASSWORD
$exe    = (Get-ChildItem 'C:\Program Files\MariaDB*\bin\mariadb.exe' | Select-Object -First 1).FullName

$sql = @"
DELETE FROM mysql.global_priv WHERE User='';
DROP DATABASE IF EXISTS test;
FLUSH PRIVILEGES;
CREATE DATABASE IF NOT EXISTS $dbName CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$dbUser'@'%' IDENTIFIED BY '$dbPass';
ALTER USER '$dbUser'@'%' IDENTIFIED BY '$dbPass';
GRANT ALL PRIVILEGES ON $dbName.* TO '$dbUser'@'%';
FLUSH PRIVILEGES;
"@

$env:MYSQL_PWD = $env:DB_ROOT_PASSWORD
$sql | & $exe -u root
$rc = $LASTEXITCODE
Remove-Item Env:\MYSQL_PWD
if ($rc -ne 0) { throw "SQL setup failed with exit code $rc" }

