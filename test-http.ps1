function Test-WebConnection {
    <#
    .SYNOPSIS
        Tester HTTP- og HTTPS-tilkobling til ett eller flere vertsnavn eller URL-er.

    .DESCRIPTION
        Test-WebConnection sender en HEAD-forespørsel til adressen. Hvis serveren
        ikke støtter HEAD (statuskode 405 eller 501), prøves GET i stedet.

        Et vertsnavn testes både med HTTP og HTTPS. Oppgis en full HTTP- eller
        HTTPS-URL, testes bare den angitte protokollen.

        Statuskoder fra 200 til 399 regnes som vellykkede. Resultatet returneres
        som én enkel rad per navn med status for HTTPS og HTTP.

    .PARAMETER Name
        Ett eller flere vertsnavn eller HTTP-/HTTPS-URL-er.

        Parameteren støtter også input fra PowerShell pipeline.

    .PARAMETER TimeoutSec
        Maksimal tid i sekunder for hver forespørsel. Standard er 10 sekunder.

    .INPUTS
        System.String

        Vertsnavn eller URL-er kan sendes inn via pipeline.

    .OUTPUTS
        PSCustomObject

        Returnerer objekter med følgende properties:
        Name  - Vertsnavnet eller URL-en som ble testet
        HTTPS - OK, Ikke OK eller Ikke testet
        HTTP  - OK, Ikke OK eller Ikke testet

    .EXAMPLE
        Test-WebConnection -Name "example.com"

        Tester både http://example.com og https://example.com.

    .EXAMPLE
        Test-WebConnection -Name "https://example.com/path"

        Tester den oppgitte HTTPS-URL-en. HTTP vises som "Ikke testet".

    .EXAMPLE
        Get-Content .\webnames.txt | Test-WebConnection -TimeoutSec 5

        Tester vertsnavn fra en tekstfil og begrenser hver forespørsel til fem sekunder.

    .EXAMPLE
        Get-Content .\webnames.txt |
            Test-WebConnection |
            Export-Csv .\web-result.csv -NoTypeInformation -Encoding UTF8

        Tester alle vertsnavn og eksporterer resultatet til CSV.
    #>

    [CmdletBinding()]
    param (
        [Parameter(
            Mandatory,
            ValueFromPipeline,
            ValueFromPipelineByPropertyName
        )]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name,

        [Parameter()]
        [ValidateRange(1, 300)]
        [int]$TimeoutSec = 10
    )

    begin {
        $Handler = [System.Net.Http.HttpClientHandler]::new()
        $Handler.AllowAutoRedirect = $true
        $Client = [System.Net.Http.HttpClient]::new($Handler)
        $Client.Timeout = [TimeSpan]::FromSeconds($TimeoutSec)
    }

    process {
        foreach ($Target in $Name) {
            $Target = $Target.Trim()

            if ([string]::IsNullOrWhiteSpace($Target)) {
                continue
            }

            if ($Target -match '^https?://') {
                $UrlsToTest = @($Target)
                $HttpsResult = 'Ikke testet'
                $HttpResult = 'Ikke testet'
            }
            else {
                $UrlsToTest = @(
                    [PSCustomObject]@{ Url = "https://$Target"; Protocol = 'HTTPS' },
                    [PSCustomObject]@{ Url = "http://$Target"; Protocol = 'HTTP' }
                )
                $HttpsResult = 'Ikke OK'
                $HttpResult = 'Ikke OK'
            }

            foreach ($UrlEntry in $UrlsToTest) {
                if ($UrlEntry -is [string]) {
                    $Url = $UrlEntry
                    $Protocol = if ($Url -match '^https://') { 'HTTPS' } else { 'HTTP' }
                }
                else {
                    $Url = $UrlEntry.Url
                    $Protocol = $UrlEntry.Protocol
                }

                $Uri = $null
                $StatusCode = 'NA'
                $Reachable = $false
                $Request = $null
                $Response = $null

                try {
                    if (-not [System.Uri]::TryCreate(
                        $Url,
                        [System.UriKind]::Absolute,
                        [ref]$Uri
                    )) {
                        throw "Ugyldig URL: $Url"
                    }

                    $Request = [System.Net.Http.HttpRequestMessage]::new(
                        [System.Net.Http.HttpMethod]::Head,
                        $Uri
                    )
                    $Response = $Client.SendAsync(
                        $Request,
                        [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead
                    ).GetAwaiter().GetResult()
                    $StatusCode = [int]$Response.StatusCode

                    if ($StatusCode -in @(405, 501)) {
                        $Response.Dispose()
                        $Request.Dispose()
                        $Response = $null
                        $Request = [System.Net.Http.HttpRequestMessage]::new(
                            [System.Net.Http.HttpMethod]::Get,
                            $Uri
                        )
                        $Response = $Client.SendAsync(
                            $Request,
                            [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead
                        ).GetAwaiter().GetResult()
                        $StatusCode = [int]$Response.StatusCode
                    }

                    $Reachable = ($StatusCode -ge 200 -and $StatusCode -lt 400 -or  $StatusCode -eq 403)
                }
                catch {
                    Write-Verbose ("{0} test failed for {1}: {2}" -f $Protocol, $Target, $_.Exception.Message)
                }
                finally {
                    if ($Response) {
                        $Response.Dispose()
                    }

                    if ($Request) {
                        $Request.Dispose()
                    }
                }

                $Result = if ($Reachable) { 'OK' } else { 'Ikke OK' }
                if ($Protocol -eq 'HTTPS') {
                    $HttpsResult = $Result
                }
                else {
                    $HttpResult = $Result
                }
            }

            [PSCustomObject]@{
                Name  = $Target
                HTTPS = $HttpsResult
                HTTP  = $HttpResult
            }
        }
    }

    end {
        $Client.Dispose()
        $Handler.Dispose()
    }
}
