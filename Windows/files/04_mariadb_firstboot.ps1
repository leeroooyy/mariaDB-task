$ErrorActionPreference = 'Stop'

$initDir   = 'C:\ProgramData\MariaDB-init'
$creds     = 'C:\ProgramData\mariadb_creds.txt'
$buildRoot = Join-Path $initDir 'build_root_pass'
$taskName  = 'MariaDB-FirstBoot'

Start-Transcript -Path (Join-Path $initDir 'firstboot.log') -Append | Out-Null
try {
    if (Test-Path $creds) {
        Write-Output 'Credentials already exist, nothing to do'
        return
    }

    $chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!@#$%^&*'.ToCharArray()
    $rng   = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    function New-RandomPassword {
        $len   = Get-Random -Minimum 12 -Maximum 18
        $bytes = New-Object byte[] $len
        $rng.GetBytes($bytes)
        -join ($bytes | ForEach-Object { $chars[$_ % $chars.Length] })
    }

    for ($i = 0; $i -lt 60; $i++) {
        $svc = Get-Service -Name MariaDB -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') { break }
        if ($svc) { Start-Service -Name MariaDB -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 5
    }

    $exe      = (Get-ChildItem 'C:\Program Files\MariaDB*\bin\mariadb.exe' | Select-Object -First 1).FullName
    $rootPass = New-RandomPassword
    $appPass  = New-RandomPassword

    $env:MYSQL_PWD = (Get-Content -Path $buildRoot -Raw).Trim()
    $rootHosts = & $exe -u root -N -e "SELECT Host FROM mysql.user WHERE User='root'"
    if ($LASTEXITCODE -ne 0) { throw 'Cannot connect to MariaDB as root with build password' }

    $sql = @()
    foreach ($h in ($rootHosts | Where-Object { $_ })) {
        $sql += "ALTER USER 'root'@'$h' IDENTIFIED BY '$rootPass';"
    }
    $sql += "ALTER USER 'appuser'@'%' IDENTIFIED BY '$appPass';"
    $sql += 'FLUSH PRIVILEGES;'

    ($sql -join "`n") | & $exe -u root
    $rc = $LASTEXITCODE
    Remove-Item Env:\MYSQL_PWD
    if ($rc -ne 0) { throw "ALTER USER failed with exit code $rc" }

    $ip = (Get-NetIPAddress -AddressFamily IPv4 |
           Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
           Select-Object -First 1).IPAddress

    @(
        "HOST=$ip"
        'PORT=3306'
        'DATABASE=appdb'
        'ROOT_USER=root'
        "ROOT_PASSWORD=$rootPass"
        'APP_USER=appuser'
        "APP_PASSWORD=$appPass"
    ) | Set-Content -Path $creds -Encoding ASCII
    icacls $creds /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F' | Out-Null

    Remove-Item -Path $buildRoot, (Join-Path $initDir 'build_app_pass') -Force -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue

}
finally {
    Stop-Transcript | Out-Null
}
