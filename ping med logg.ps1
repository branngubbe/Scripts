# ===== KONFIG =====
$Targets     = @("10.10.30.1", "77.106.163.106")  # Adresser som skal pinges
$LogFolder   = "C:\Logs\Ping"           # Loggmappe
$RetentionDays = 7                      # Antall dager å beholde logger

# ===== OPPSETT =====
# Opprett mappe hvis den ikke finnes
if (-not (Test-Path $LogFolder)) {
    New-Item -Path $LogFolder -ItemType Directory | Out-Null
}

Write-Host "Logger til: $LogFolder"

# ===== SLETT GAMLE LOGGER =====
Get-ChildItem -Path $LogFolder -Filter "*.log" |
Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetentionDays) } |
Remove-Item -Force

# ===== PING LOOP =====
while ($true) {
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    # Oppdater logfilnavn basert på gjeldende time
    $LogFile = Join-Path $LogFolder ("ping_{0}.log" -f (Get-Date -Format "yyyy-MM-dd_HH"))

    foreach ($Target in $Targets) {
        $result = ping $Target -n 1 | Select-String "Reply|Request timed out"

        if ($result) {
            $line = "$timestamp - [$Target] $result"
        } else {
            $line = "$timestamp - [$Target] UNKNOWN RESULT"
        }

        $line | Out-File -FilePath $LogFile -Append -Encoding UTF8
    }

    Start-Sleep -Seconds 10
}