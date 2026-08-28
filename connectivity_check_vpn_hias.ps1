#Requires -Version 5.1
<#
.SYNOPSIS
    Sjekker forutsetningene for at IPsec VPN med SAML-autentisering mot HIAS skal fungere.

.DESCRIPTION
    Scriptet forklarer først hva som skal testes, ber om godkjenning fra brukeren,
    viser hvilken kommando som brukes for hver enkelt test, og gir til slutt en
    samlet oppsummering med anbefalte tiltak.

    Følgende kontrolleres lokalt på klienten:
      - FortiClient er installert (viser produktnavn og versjon)
      - FortiClient-tjenester kjører

    Følgende endepunkter testes:
      - https://auth.hias.no:20443/     (SAML-innlogging / IdP-portal)
      - https://tilgang.hias.no:12809/  (tilgangsportal)

    For hvert endepunkt kjøres:
      1. DNS-oppslag
      2. TCP-tilkobling mot porten
      3. HTTPS-kall (statuskode)
      4. Kontroll av TLS-sertifikatets gyldighet

.PARAMETER SkipConfirmation
    Hopper over godkjenningssteget. Nyttig ved automatisk kjøring.

.PARAMETER TimeoutSeconds
    Tidsavbrudd for HTTPS-kall. Standard er 15 sekunder.

.EXAMPLE
    .\connectivity_check_vpn_hias.ps1

.EXAMPLE
    .\connectivity_check_vpn_hias.ps1 -SkipConfirmation -TimeoutSeconds 5
#>
[CmdletBinding()]
param(
    [switch]$SkipConfirmation,

    [ValidateRange(1, 120)]
    [int]$TimeoutSeconds = 15
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'


$Endpoints = @(
    [pscustomobject]@{
        Name                = 'SAML-innlogging (IdP)'
        Uri                 = 'https://auth.hias.no:20443/'
        Hostname            = 'auth.hias.no'
        Port                = 20443
        Description         = 'Brukes av FortiClient til å vise påloggingsvinduet for SAML.'
        ExpectEmptyResponse = $false
    }
    [pscustomobject]@{
        Name                = 'Tilgangsportal'
        Uri                 = 'https://tilgang.hias.no:12809/'
        Hostname            = 'tilgang.hias.no'
        Port                = 12809
        Description         = 'Brukes for tilgangsstyring i forbindelse med VPN-pålogging.'
        # Tjenesten svarer normalt med tom respons på rot-URL; det regnes derfor som OK.
        ExpectEmptyResponse = $true
    }
)

function Write-Section {
    param([string]$Title)

    Write-Host ''
    Write-Host ('─' * 72) -ForegroundColor DarkGray
    Write-Host "  $Title" -ForegroundColor Cyan
    Write-Host ('─' * 72) -ForegroundColor DarkGray
}

function Write-TestCommand {
    param([string]$Command)

    Write-Host '    Slik testes det manuelt:' -ForegroundColor DarkGray
    Write-Host "      PS> $Command" -ForegroundColor DarkGray
}

function New-TestResult {
    param(
        [string]$Endpoint,
        [string]$Test,
        [ValidateSet('OK', 'Feil', 'Advarsel')]
        [string]$Status,
        [string]$Details,
        [string]$Remedy = ''
    )

    [pscustomobject]@{
        Endepunkt = $Endpoint
        Test      = $Test
        Status    = $Status
        Detaljer  = $Details
        Tiltak    = $Remedy
    }
}

function Write-TestOutcome {
    param([pscustomobject]$Result)

    $color = switch ($Result.Status) {
        'OK' { 'Green' }
        'Advarsel' { 'Yellow' }
        default { 'Red' }
    }
    $symbol = switch ($Result.Status) {
        'OK' { '[OK]  ' }
        'Advarsel' { '[ADV] ' }
        default { '[FEIL]' }
    }

    Write-Host "    $symbol $($Result.Test): $($Result.Detaljer)" -ForegroundColor $color
}

function Test-EndpointDns {
    param([pscustomobject]$Endpoint)

    Write-TestCommand "Resolve-DnsName -Name $($Endpoint.Hostname) -Type A"
    try {
        $records = Resolve-DnsName -Name $Endpoint.Hostname -Type A -ErrorAction Stop |
            Where-Object { $_.PSObject.Properties.Name -contains 'IPAddress' }

        if (-not $records) {
            return New-TestResult -Endpoint $Endpoint.Name -Test 'DNS-oppslag' -Status 'Feil' `
                -Details "Ingen A-record funnet for $($Endpoint.Hostname)." `
                -Remedy 'Kontroller DNS-server, eventuelt at klienten bruker riktig nettverk.'
        }

        $addresses = ($records.IPAddress | Sort-Object -Unique) -join ', '
        return New-TestResult -Endpoint $Endpoint.Name -Test 'DNS-oppslag' -Status 'OK' `
            -Details "$($Endpoint.Hostname) → $addresses"
    }
    catch {
        return New-TestResult -Endpoint $Endpoint.Name -Test 'DNS-oppslag' -Status 'Feil' `
            -Details $_.Exception.Message `
            -Remedy 'Navnet lar seg ikke slå opp. Sjekk DNS-oppsett eller internettforbindelse.'
    }
}

function Test-EndpointTcp {
    param([pscustomobject]$Endpoint)

    Write-TestCommand "Test-NetConnection -ComputerName $($Endpoint.Hostname) -Port $($Endpoint.Port)"
    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $async = $client.BeginConnect($Endpoint.Hostname, $Endpoint.Port, $null, $null)
        if (-not $async.AsyncWaitHandle.WaitOne([timespan]::FromSeconds($TimeoutSeconds))) {
            return New-TestResult -Endpoint $Endpoint.Name -Test 'TCP-tilkobling' -Status 'Feil' `
                -Details "Tidsavbrudd mot port $($Endpoint.Port) etter $TimeoutSeconds sekunder." `
                -Remedy "Åpne utgående TCP $($Endpoint.Port) i brannmur/proxy mot $($Endpoint.Hostname)."
        }

        $client.EndConnect($async)
        return New-TestResult -Endpoint $Endpoint.Name -Test 'TCP-tilkobling' -Status 'OK' `
            -Details "Port $($Endpoint.Port) svarer."
    }
    catch {
        return New-TestResult -Endpoint $Endpoint.Name -Test 'TCP-tilkobling' -Status 'Feil' `
            -Details $_.Exception.Message `
            -Remedy "Åpne utgående TCP $($Endpoint.Port) i brannmur/proxy mot $($Endpoint.Hostname)."
    }
    finally {
        $client.Dispose()
    }
}

function Test-EndpointHttps {
    param([pscustomobject]$Endpoint)

    Write-TestCommand "Invoke-WebRequest -Uri '$($Endpoint.Uri)' -UseBasicParsing -TimeoutSec $TimeoutSeconds"
    try {
        $params = @{
            Uri             = $Endpoint.Uri
            TimeoutSec      = $TimeoutSeconds
            UseBasicParsing = $true
            ErrorAction     = 'Stop'
        }
        if ($PSVersionTable.PSVersion.Major -ge 6) {
            $params['SkipHttpErrorCheck'] = $true
        }

        $response = Invoke-WebRequest @params
        return New-TestResult -Endpoint $Endpoint.Name -Test 'HTTPS-svar' -Status 'OK' `
            -Details "HTTP $([int]$response.StatusCode) fra $($Endpoint.Uri)"
    }
    catch [System.Net.WebException] {
        if ($Endpoint.ExpectEmptyResponse -and $_.Exception.Message -match 'response ended prematurely|ResponseEnded|empty response|forbindelsen ble lukket|tilkoblingen ble lukket|connection was closed') {
            return New-TestResult -Endpoint $Endpoint.Name -Test 'HTTPS-svar' -Status 'OK' `
                -Details 'Tom respons fra tjenesten – dette er forventet oppførsel for dette endepunktet.'
        }

        $webResponse = $_.Exception.Response
        if ($webResponse) {
            # HTTP-feilkode betyr at tjenesten faktisk svarer, altså er nettverksveien åpen.
            return New-TestResult -Endpoint $Endpoint.Name -Test 'HTTPS-svar' -Status 'Advarsel' `
                -Details "HTTP $([int]$webResponse.StatusCode) fra $($Endpoint.Uri) (tjenesten svarer)." `
                -Remedy 'Nettverksveien er åpen, men tjenesten returnerer en feilkode. Kontroller portalkonfigurasjonen.'
        }
        return New-TestResult -Endpoint $Endpoint.Name -Test 'HTTPS-svar' -Status 'Feil' `
            -Details $_.Exception.Message `
            -Remedy 'Kontroller brannmur, proxy og TLS-inspeksjon for dette endepunktet.'
    }
    catch {
        $message = $_.Exception.Message
        $inner = $_.Exception.InnerException
        while ($inner) {
            $message += " → $($inner.Message)"
            $inner = $inner.InnerException
        }

        if ($Endpoint.ExpectEmptyResponse -and $message -match 'response ended prematurely|ResponseEnded|empty response|forbindelsen ble lukket|tilkoblingen ble lukket|connection was closed') {
            return New-TestResult -Endpoint $Endpoint.Name -Test 'HTTPS-svar' -Status 'OK' `
                -Details 'Tom respons fra tjenesten – dette er forventet oppførsel for dette endepunktet.'
        }

        return New-TestResult -Endpoint $Endpoint.Name -Test 'HTTPS-svar' -Status 'Feil' `
            -Details $message `
            -Remedy 'Kontroller brannmur, proxy og TLS-inspeksjon for dette endepunktet.'
    }
}

function Test-EndpointCertificate {
    param([pscustomobject]$Endpoint)

    Write-TestCommand "[System.Net.Security.SslStream] mot $($Endpoint.Hostname):$($Endpoint.Port)"
    $client = [System.Net.Sockets.TcpClient]::new()
    $stream = $null
    try {
        $client.ReceiveTimeout = $TimeoutSeconds * 1000
        $client.SendTimeout = $TimeoutSeconds * 1000
        $client.Connect($Endpoint.Hostname, $Endpoint.Port)

        $validationOk = $true
        $callback = [System.Net.Security.RemoteCertificateValidationCallback] {
            param($theSender, $certificate, $chain, $sslPolicyErrors)
            $script:CertPolicyErrors = $sslPolicyErrors
            return $true
        }
        $script:CertPolicyErrors = [System.Net.Security.SslPolicyErrors]::None

        $stream = [System.Net.Security.SslStream]::new($client.GetStream(), $false, $callback)
        $stream.AuthenticateAsClient($Endpoint.Hostname)

        $cert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($stream.RemoteCertificate)
        $daysLeft = [math]::Floor(($cert.NotAfter - (Get-Date)).TotalDays)
        $details = "Utsteder '$($cert.Issuer)', gyldig til $($cert.NotAfter.ToString('yyyy-MM-dd')) ($daysLeft dager igjen)."

        if ($script:CertPolicyErrors -ne [System.Net.Security.SslPolicyErrors]::None) {
            return New-TestResult -Endpoint $Endpoint.Name -Test 'TLS-sertifikat' -Status 'Advarsel' `
                -Details "$details Valideringsfeil: $($script:CertPolicyErrors)." `
                -Remedy 'Sertifikatet validerer ikke. Vanlig årsak er TLS-inspeksjon i brannmur eller manglende rot-CA på klienten.'
        }
        if ($daysLeft -lt 0) {
            return New-TestResult -Endpoint $Endpoint.Name -Test 'TLS-sertifikat' -Status 'Feil' `
                -Details "$details Sertifikatet er utløpt." `
                -Remedy 'Forny sertifikatet på tjenesten.'
        }
        if ($daysLeft -lt 30) {
            return New-TestResult -Endpoint $Endpoint.Name -Test 'TLS-sertifikat' -Status 'Advarsel' `
                -Details $details `
                -Remedy 'Sertifikatet utløper snart. Planlegg fornyelse.'
        }

        $validationOk | Out-Null
        return New-TestResult -Endpoint $Endpoint.Name -Test 'TLS-sertifikat' -Status 'OK' -Details $details
    }
    catch {
        return New-TestResult -Endpoint $Endpoint.Name -Test 'TLS-sertifikat' -Status 'Feil' `
            -Details $_.Exception.Message `
            -Remedy 'TLS-handshake feilet. Kontroller TLS-versjon, proxy og sertifikatkjede.'
    }
    finally {
        if ($stream) { $stream.Dispose() }
        $client.Dispose()
    }
}

function Test-FortiClientInstallation {
    Write-TestCommand "Get-ItemProperty 'HKLM:\SOFTWARE\*\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object DisplayName -like 'FortiClient*'"

    $uninstallPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    try {
        $installed = @(
            Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue |
                Where-Object { $_.PSObject.Properties.Name -contains 'DisplayName' -and $_.DisplayName -like 'FortiClient*' } |
                Select-Object DisplayName, DisplayVersion
        )

        if (-not $installed) {
            # Enkelte installasjoner registrerer seg ikke i Uninstall-nøkkelen; sjekk kjørbar fil.
            $exe = Get-ChildItem -Path 'C:\Program Files\Fortinet\FortiClient\FortiClient.exe' -ErrorAction SilentlyContinue
            if ($exe) {
                $version = $exe.VersionInfo.ProductVersion
                return New-TestResult -Endpoint 'Klient' -Test 'FortiClient installert' -Status 'OK' `
                    -Details "FortiClient funnet ($($exe.FullName)), versjon $version."
            }

            return New-TestResult -Endpoint 'Klient' -Test 'FortiClient installert' -Status 'Feil' `
                -Details 'FortiClient ble ikke funnet på maskinen.' `
                -Remedy 'Installer FortiClient (7.0 eller nyere kreves for IPsec VPN med SAML-autentisering).'
        }

        $names = ($installed | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)" }) -join '; '
        $versions = @(
            $installed.DisplayVersion |
                Where-Object { $_ } |
                ForEach-Object { [version]($_ -replace '^(\d+(\.\d+){0,3}).*$', '$1') }
        )
        $newest = ($versions | Sort-Object -Descending | Select-Object -First 1)

        if ($newest -and $newest.Major -lt 7) {
            return New-TestResult -Endpoint 'Klient' -Test 'FortiClient installert' -Status 'Advarsel' `
                -Details "$names (versjon $newest)." `
                -Remedy 'SAML-autentisering for IPsec krever FortiClient 7.0 eller nyere. Oppgrader klienten.'
        }

        return New-TestResult -Endpoint 'Klient' -Test 'FortiClient installert' -Status 'OK' -Details $names
    }
    catch {
        return New-TestResult -Endpoint 'Klient' -Test 'FortiClient installert' -Status 'Feil' `
            -Details $_.Exception.Message `
            -Remedy 'Kunne ikke lese installasjonsinformasjon. Kjør scriptet på nytt, eventuelt som administrator.'
    }
}

function Test-FortiClientService {
    Write-TestCommand "Get-Service -Name 'FA_Scheduler','FortiSSLVPNdaemon','FortiESNAC'"

    $serviceNames = @('FA_Scheduler', 'FortiSSLVPNdaemon', 'FortiESNAC', 'FortiClientService')
    $services = @(Get-Service -Name $serviceNames -ErrorAction SilentlyContinue)

    if (-not $services) {
        return New-TestResult -Endpoint 'Klient' -Test 'FortiClient-tjenester' -Status 'Advarsel' `
            -Details 'Fant ingen FortiClient-tjenester.' `
            -Remedy 'Kontroller at FortiClient er korrekt installert.'
    }

    $stopped = @($services | Where-Object Status -NE 'Running')
    $summary = ($services | ForEach-Object { "$($_.Name)=$($_.Status)" }) -join ', '

    if ($stopped) {
        return New-TestResult -Endpoint 'Klient' -Test 'FortiClient-tjenester' -Status 'Advarsel' `
            -Details $summary `
            -Remedy "Start tjenesten(e): $(($stopped.Name) -join ', ')."
    }

    return New-TestResult -Endpoint 'Klient' -Test 'FortiClient-tjenester' -Status 'OK' -Details $summary
}

function Show-Plan {

    Write-Section 'Forutsetningssjekk for IPsec VPN med SAML-autentisering'
   if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Host ""
    Write-Warning "  ADVARSEL: Du kjører scriptet i en eldre versjon av PowerShell."
    Write-Warning "  Dette scriptet kjøres i PowerShell $($PSVersionTable.PSVersion). Parsing av IdP-responsen kan bli unøyaktig i Windows PowerShell 5.1. Kjør scriptet i PowerShell 7.x for mest korrekt resultat."
    Write-Host ""
}
 Write-Host '  Dette scriptet gjør kun lesende nettverkstester. Ingenting endres på maskinen.'
    Write-Host ''
    Write-Host '  Lokal klient kontrolleres:' -ForegroundColor White
    Write-Host '     • FortiClient er installert, og hvilken versjon'
    Write-Host '     • FortiClient-tjenester kjører'
    Write-Host ''
    Write-Host '  Følgende endepunkter kontrolleres:' -ForegroundColor White

    foreach ($endpoint in $Endpoints) {
        Write-Host ''
        Write-Host "   • $($endpoint.Name)" -ForegroundColor White
        Write-Host "     URL:        $($endpoint.Uri)"
        Write-Host "     Port:       TCP $($endpoint.Port)"
        Write-Host "     Hensikt:    $($endpoint.Description)"
        if ($endpoint.ExpectEmptyResponse) {
            Write-Host '     Merk:       Tom HTTPS-respons er forventet og regnes som OK.' -ForegroundColor DarkGray
        }
    }

    Write-Host ''
    Write-Host '  For hvert endepunkt kjøres disse testene:' -ForegroundColor White
    Write-Host '     1. DNS-oppslag        (Resolve-DnsName)'
    Write-Host '     2. TCP-tilkobling     (TcpClient / Test-NetConnection)'
    Write-Host '     3. HTTPS-svar         (Invoke-WebRequest)'
    Write-Host '     4. TLS-sertifikat     (SslStream)'
    Write-Host ''
    Write-Host "  Tidsavbrudd per test: $TimeoutSeconds sekunder." -ForegroundColor DarkGray
}

function Confirm-Run {
    if ($SkipConfirmation) {
        Write-Host '  Godkjenning hoppet over (-SkipConfirmation).' -ForegroundColor DarkGray
        return $true
    }

    Write-Host ''
    $answer = Read-Host '  Vil du starte testene? (J/N)'
    return $answer -match '^(j|ja|y|yes)$'
}

function Show-Summary {
    param([System.Collections.IEnumerable]$Results)

    Write-Section 'Oppsummering'

    $Results |
        Format-Table -Property Endepunkt, Test, Status, Detaljer -AutoSize -Wrap |
        Out-String -Width 200 |
        Write-Host

    $failed = @($Results | Where-Object Status -EQ 'Feil')
    $warned = @($Results | Where-Object Status -EQ 'Advarsel')
    $passed = @($Results | Where-Object Status -EQ 'OK')

    Write-Host ("  Bestått: {0}    Advarsler: {1}    Feil: {2}" -f $passed.Count, $warned.Count, $failed.Count)

    if ($failed.Count -or $warned.Count) {
        Write-Host ''
        Write-Host '  Anbefalte tiltak:' -ForegroundColor Yellow
        foreach ($item in ($failed + $warned)) {
            if ($item.Tiltak) {
                Write-Host "   • [$($item.Endepunkt) / $($item.Test)] $($item.Tiltak)" -ForegroundColor Yellow
            }
        }
    }

    Write-Host ''
    if ($failed.Count -eq 0 -and $warned.Count -eq 0) {
        Write-Host '  RESULTAT: Alle forutsetninger er oppfylt. IPsec VPN med SAML bør fungere.' -ForegroundColor Green
        return 0
    }
    if ($failed.Count -eq 0) {
        Write-Host '  RESULTAT: Grunnleggende tilgang er på plass, men se advarslene over.' -ForegroundColor Yellow
        return 0
    }

    Write-Host '  RESULTAT: Én eller flere forutsetninger er ikke oppfylt. SAML-pålogging vil trolig feile.' -ForegroundColor Red
    return 1
}

# --- Kjøring ------------------------------------------------------------------

Show-Plan

if (-not (Confirm-Run)) {
    Write-Host ''
    Write-Host '  Avbrutt av bruker. Ingen tester ble kjørt.' -ForegroundColor Yellow
    return
}

$results = [System.Collections.Generic.List[object]]::new()

Write-Section 'Lokal klient – FortiClient'
foreach ($clientTest in @({ Test-FortiClientInstallation }, { Test-FortiClientService })) {
    $result = & $clientTest
    Write-TestOutcome -Result $result
    $results.Add($result)
    Write-Host ''
}

foreach ($endpoint in $Endpoints) {
    Write-Section "$($endpoint.Name) – $($endpoint.Uri)"

    foreach ($test in @(
            { Test-EndpointDns -Endpoint $endpoint },
            { Test-EndpointTcp -Endpoint $endpoint },
            { Test-EndpointHttps -Endpoint $endpoint },
            { Test-EndpointCertificate -Endpoint $endpoint }
        )) {
        $result = & $test
        Write-TestOutcome -Result $result
        $results.Add($result)
        Write-Host ''
    }
}

$exitCode = Show-Summary -Results $results

if ($MyInvocation.InvocationName -ne '.') {
    exit $exitCode
}
