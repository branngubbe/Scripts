# Functions to get and set the fMinimizeConnections policy in the Windows registry.
# https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-admx-wcm
# WCM_MinimizeConnections
# Value 3 prevents users from connecting to WLAN manually while Ethernet is connected.

function Get-FMinimizeConnections {
    $response = Get-ItemProperty `
        -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WcmSvc\GroupPolicy' `
        -Name 'fMinimizeConnections' `
        -ErrorAction SilentlyContinue |
        Select-Object -ExpandProperty fMinimizeConnections

    if ($null -eq $response) {
        return 'Setting not defined in policy.'
    }

    $description = switch ([int] $response) {
        0 {
            'A computer can have simultaneous connections to the internet, to a Windows domain, or to both. Internet traffic can be routed over any connection, including a cellular connection and any metered network. This was previously the Disabled state for this policy setting. This option was first available in Windows 8.'
        }
        1 {
            'Any new automatic internet connection is blocked when the computer has at least one active internet connection to a preferred type of network. Preference order: Ethernet, WLAN, then cellular. Ethernet is always preferred when connected. Users can still manually connect to any network. This was previously the Enabled state for this policy setting. This option was first available in Windows 8.'
        }
        2 {
            'The behavior is similar to 1. However, if a cellular data connection is available, it will always stay connected for services that require a cellular connection. When the user is connected to a WLAN or Ethernet connection, no internet traffic will be routed over the cellular connection. This option was first available in Windows 10 (Version 1703).'
        }
        3 {
            'The behavior is similar to 2. However, if there is an Ethernet connection, Windows will not allow users to connect to a WLAN manually. A WLAN can only be connected automatically or manually when there is no Ethernet connection.'
        }
        default {
            "No explanation is available for value $response."
        }
    }

    [PSCustomObject]@{
        Value       = [int] $response
        Description = $description
    }
}

function Set-FMinimizeConnections {
    [CmdletBinding(SupportsShouldProcess)]
    param (
        [Parameter(Mandatory)]
        [ValidateSet(0, 1,2,3)]
        [int] $Value
    )

    $path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WcmSvc\GroupPolicy'

    if ($PSCmdlet.ShouldProcess($path, "Set fMinimizeConnections to $Value")) {
        if (-not (Test-Path $path)) {
            New-Item -Path $path -Force | Out-Null
        }

        New-ItemProperty `
            -Path $path `
            -Name 'fMinimizeConnections' `
            -PropertyType DWord `
            -Value $Value `
            -Force
    }
}
