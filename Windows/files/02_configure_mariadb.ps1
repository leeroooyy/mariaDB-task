$ErrorActionPreference = 'Stop'

$dbName  = 'appdb'
$dbUser  = 'appuser'
$initDir = 'C:\ProgramData\MariaDB-init'
$exe     = (Get-ChildItem 'C:\Program Files\MariaDB*\bin\mariadb.exe' | Select-Object -First 1).FullName

$chars   = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'.ToCharArray()
$rng     = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$bytes   = New-Object byte[] 16
$rng.GetBytes($bytes)
$appPass = -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
Set-Content -Path (Join-Path $initDir 'build_app_pass') -Value $appPass -NoNewline

$sql = @"
DELETE FROM mysql.global_priv WHERE User='';
DROP DATABASE IF EXISTS test;
FLUSH PRIVILEGES;
CREATE DATABASE IF NOT EXISTS $dbName CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$dbUser'@'%' IDENTIFIED BY '$appPass';
ALTER USER '$dbUser'@'%' IDENTIFIED BY '$appPass';
GRANT ALL PRIVILEGES ON $dbName.* TO '$dbUser'@'%';
FLUSH PRIVILEGES;
"@

$env:MYSQL_PWD = Get-Content -Path (Join-Path $initDir 'build_root_pass') -Raw
$sql | & $exe -u root
$rc = $LASTEXITCODE
Remove-Item Env:\MYSQL_PWD
if ($rc -ne 0) { throw "SQL setup failed with exit code $rc" }

