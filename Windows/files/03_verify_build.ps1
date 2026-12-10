$ErrorActionPreference = 'Stop'

$dbName  = 'appdb'
$dbUser  = 'appuser'
$initDir = 'C:\ProgramData\MariaDB-init'
$exe     = (Get-ChildItem 'C:\Program Files\MariaDB*\bin\mariadb.exe' | Select-Object -First 1).FullName

$svc = Get-Service -Name MariaDB
$svc | Format-Table Name, Status, StartType -AutoSize | Out-String | Write-Host
if ($svc.Status -ne 'Running') { throw 'MariaDB service is not running' }

& $exe --version

Get-NetTCPConnection -LocalPort 3306 -State Listen |
    Format-Table LocalAddress, LocalPort, State -AutoSize | Out-String | Write-Host

$os = (Get-CimInstance Win32_OperatingSystem).Caption
$q  = @"
CREATE TABLE IF NOT EXISTS build_info (
  id       INT AUTO_INCREMENT PRIMARY KEY,
  os       VARCHAR(100) NOT NULL,
  built_at DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO build_info (os) VALUES ('$os');
SELECT VERSION() AS version, @@port AS port, @@character_set_server AS charset;
SELECT * FROM build_info;
"@

$env:MYSQL_PWD = Get-Content -Path (Join-Path $initDir 'build_app_pass') -Raw
$q | & $exe -h 127.0.0.1 -u $dbUser $dbName -t
$rc = $LASTEXITCODE
Remove-Item Env:\MYSQL_PWD
if ($rc -ne 0) { throw "Verification query failed with exit code $rc" }

