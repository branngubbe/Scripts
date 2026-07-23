Get-ADGroupMember "domain admins" |ForEach-Object {
	if ($_.ObjectClass -eq "user") {
		Get-ADUser $_.SamAccountName -Properties * |
		Select-Object Name, SamAccountName, Enabled, Description, LastLogonDate
	}
	else {
		$_ |
		Select-Object Name, SamAccountName, Enabled, Description, LastLogonDate
	}
} |
Sort-Object -Property Enabled |Format-Table

