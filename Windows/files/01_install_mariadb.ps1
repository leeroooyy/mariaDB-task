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

$api  = 'https://downloads.mariadb.org/rest-api/mariadb'
$want = $env:MARIADB_VERSION

if ($want -match '^\d+\.\d+\.\d+$') {
    $version = $want
    $url     = "https://archive.mariadb.org/mariadb-$version/winx64-packages/mariadb-$version-winx64.msi"
    $sha256  = $null
}
else {
    if ($want -eq 'lts') {
        $major = (Invoke-RestMethod -Uri "$api/").major_releases |
            Where-Object { $_.release_status -eq 'Stable' -and $_.release_support_type -eq 'Long Term Support' } |
            Sort-Object { [version]$_.release_id } -Descending |
            Select-Object -First 1 -ExpandProperty release_id
    }
    else {
        $major = $want
    }
    $rel     = (Invoke-RestMethod -Uri "$api/$major/latest/").releases.PSObject.Properties | Select-Object -First 1
    $version = $rel.Name
    $file    = $rel.Value.files |
        Where-Object { $_.os -eq 'Windows' -and $_.cpu -eq 'x86_64' -and $_.file_name -like '*.msi' } |
        Select-Object -First 1
    if (-not $file) { throw "Windows MSI for MariaDB $version not found" }
    $url     = $file.file_download_url -replace '^http://', 'https://'
    $sha256  = $file.checksum.sha256sum
}

$msi    = Join-Path $env:TEMP "mariadb-$version-winx64.msi"
$msiLog = Join-Path $env:TEMP 'mariadb-msi.log'

Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing
if ($sha256) {
    $actual = (Get-FileHash -Path $msi -Algorithm SHA256).Hash
    if ($actual -ne $sha256) { throw "SHA256 mismatch for $msi" }
}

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

