# Run this script in an elevated PowerShell session (Run as Administrator)
# You must be logged in with a domain account that has permission to reset the computer account in AD.

try {
    # Test the secure channel between the computer and the domain
    if (-not (Test-ComputerSecureChannel -Verbose)) {
        Write-Host "Trust relationship is broken. Attempting to reset..." -ForegroundColor Yellow
        
        # Prompt for domain credentials
        $cred = Get-Credential -Message "Enter domain admin credentials"
        
        # Reset the computer's secure channel password
        if (Test-ComputerSecureChannel -Repair -Credential $cred -Verbose) {
            Write-Host "Domain trust successfully repaired." -ForegroundColor Green
        }
        else {
            Write-Host "Failed to repair domain trust." -ForegroundColor Red
        }
    }
    else {
        Write-Host "Domain trust is healthy. No action needed." -ForegroundColor Green
    }
}
catch {
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
}
