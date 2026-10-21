function Test-DnsAddress {
    <#
    .SYNOPSIS
        Slår opp en liste med DNS-navn og returnerer tilhørende IPv4-adresse.

    .DESCRIPTION
        Test-DnsAddress tar ett eller flere DNS-navn og forsøker å slå opp
        A-record via DNS ved hjelp av Resolve-DnsName.

        Hvis navnet finnes, returneres IPv4-adressen.
        Hvis navnet ikke finnes, eller DNS-oppslaget feiler, returneres "NA".

        Funksjonen returnerer PowerShell-objekter slik at resultatet enkelt
        kan vises, filtreres eller eksporteres videre.

    .PARAMETER Name
        Ett eller flere DNS-navn som skal slås opp.

        Parameteren støtter også input fra PowerShell pipeline.

    .INPUTS
        System.String

        DNS-navn kan sendes inn via pipeline.

    .OUTPUTS
        PSCustomObject

        Returnerer objekter med følgende properties:
        DNSName   - DNS-navnet som ble slått opp
        IPAddress - IPv4-adressen, eller "NA" dersom oppslaget feilet

    .EXAMPLE
        Test-DnsAddress -Name "server01.contoso.com"

        Slår opp ett enkelt DNS-navn.

    .EXAMPLE
        Test-DnsAddress -Name @(
            "server01.contoso.com",
            "server02.contoso.com",
            "doesnotexist.contoso.com"
        )

        Slår opp flere DNS-navn.

    .EXAMPLE
        Get-Content .\dnsnames.txt | Test-DnsAddress

        Leser DNS-navn fra en tekstfil og sender dem til funksjonen via pipeline.

    .EXAMPLE
        Get-Content .\dnsnames.txt |
            Test-DnsAddress |
            Export-Csv .\dns-result.csv -NoTypeInformation -Encoding UTF8

        Slår opp alle DNS-navn og eksporterer resultatet til CSV.

    .LINK
        https://learn.microsoft.com/powershell/module/dnsclient/resolve-dnsname
    #>

    [CmdletBinding()]
    param (
        [Parameter(
            Mandatory,
            ValueFromPipeline,
            ValueFromPipelineByPropertyName
        )]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name
    )

    process {

        foreach ($DnsName in $Name) {

            # Fjern eventuelle mellomrom før/etter DNS-navnet.
            $DnsName = $DnsName.Trim()

            # Hopp over tomme linjer, for eksempel fra en tekstfil.
            if ([string]::IsNullOrWhiteSpace($DnsName)) {
                continue
            }

            try {
                # Vi spør eksplisitt etter A-records siden ønsket
                # output er IPv4-adressen.
                $DnsResult = Resolve-DnsName `
                    -Name $DnsName `
                    -Type A `
                    -DnsOnly `
                    -ErrorAction Stop

                # Et DNS-navn kan ha flere A-records.
                $IpAddresses = $DnsResult |
                    Where-Object { $_.Type -eq 'A' } |
                    Select-Object -ExpandProperty IPAddress -Unique

                if ($IpAddresses) {

                    foreach ($IpAddress in $IpAddresses) {

                        [PSCustomObject]@{
                            DNSName   = $DnsName
                            IPAddress = $IpAddress
                        }
                    }
                }
                else {

                    [PSCustomObject]@{
                        DNSName   = $DnsName
                        IPAddress = 'NA'
                    }
                }
            }
            catch {

                # NXDOMAIN, timeout eller andre DNS-feil
                # presenteres enkelt som NA.
                [PSCustomObject]@{
                    DNSName   = $DnsName
                    IPAddress = 'NA'
                }
            }
        }
    }
}

