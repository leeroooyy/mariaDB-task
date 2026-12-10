$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$initDir = 'C:\ProgramData\MariaDB-init'
New-Item -Path $initDir -ItemType Directory -Force | Out-Null
icacls $initDir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' | Out-Null

$chars    = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'.ToCharArray()
$rng      = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$bytes    = New-Object byte[] 16
$rng.GetBytes($bytes)
$rootPass = -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
Set-Content -Path (Join-Path $initDir 'build_root_pass') -Value $rootPass -NoNewline

$version = $env:MARIADB_VERSION
$url     = "https://archive.mariadb.org/mariadb-$version/winx64-packages/mariadb-$version-winx64.msi"
$msi     = Join-Path $env:TEMP "mariadb-$version-winx64.msi"
$msiLog  = Join-Path $env:TEMP 'mariadb-msi.log'

Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing

$msiArgs = @(
    '/i', "`"$msi`"", '/qn', '/norestart', '/l*', "`"$msiLog`"",
    'SERVICENAME=MariaDB', 'PORT=3306', 'UTF8=1', 'ALLOWREMOTEROOTACCESS=0',
     "PASSWORD=`"$rootPass`""
)
$p = Start-Process -FilePath msiexec.exe -ArgumentList $msiArgs -Wait -PassThru
if ($p.ExitCode -notin 0, 3010) {
    if (Test-Path $msiLog) { Get-Content $msiLog -Tail 40 }
    throw "MariaDB MSI failed with exit code $($p.ExitCode)"
}
Remove-Item $msi, $msiLog -Force -ErrorAction SilentlyContinue

$bin = (Get-ChildItem 'C:\Program Files\MariaDB*\bin\mariadb.exe' | Select-Object -First 1).DirectoryName
if (-not $bin) { throw 'mariadb.exe not found after installation' }

$machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
if ($machinePath -notlike "*$bin*") {
    [Environment]::SetEnvironmentVariable('Path', "$machinePath;$bin", 'Machine')
}

Set-Service   -Name MariaDB -StartupType Automatic
Start-Service -Name MariaDB

if (-not (Get-NetFirewallRule -DisplayName 'MariaDB 3306' -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName 'MariaDB 3306' -Direction Inbound -Protocol TCP -LocalPort 3306 -Action Allow | Out-Null
}

