$folder = "C:\Logs\Ping\"

function ConvertTo-LogTimestamp {
	param(
		[Parameter(Mandatory)]
		[string]$Value
	)

	$formats = @(
		'yyyy-MM-dd HH:mm:ss',
		'dd.MM.yyyy HH:mm:ss'
	)

	foreach ($format in $formats) {
		try {
			return [datetime]::ParseExact($Value, $format, [System.Globalization.CultureInfo]::InvariantCulture)
		}
		catch {
			# Try next known timestamp format.
		}
	}

	return $null
}

function Get-SimultaneousDrops {
	param(
		[Parameter(Mandatory)]
		[array]$Events,
		[int]$MinimumHosts = 2
	)

	$Events |
		Where-Object { $_.IsTimeout -and $_.Timestamp } |
		Group-Object Timestamp |
		ForEach-Object {
			$hosts = $_.Group.Host | Sort-Object -Unique
			if ($hosts.Count -ge $MinimumHosts) {
				[pscustomobject]@{
					Timestamp = ($_.Group | Select-Object -First 1).Timestamp
					HostCount = $hosts.Count
					Hosts     = $hosts -join ', '
				}
			}
		} |
		Sort-Object Timestamp
}

$events = Get-ChildItem $folder -Filter "*.log" |
	Select-String -Pattern '\[(\d{1,3}(?:\.\d{1,3}){3})\]' |
	ForEach-Object {
		if ($_.Line -match '\[(\d{1,3}(?:\.\d{1,3}){3})\]') {
			$hostIp = $Matches[1]
			$timestamp = $null
			$responseTimeMs = $null
			if ($_.Line -match '^(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}|\d{2}\.\d{2}\.\d{4} \d{2}:\d{2}:\d{2})') {
				$timestamp = ConvertTo-LogTimestamp -Value $Matches[1]
			}
			if ($_.Line -match 'time[=<]\s*(\d+)\s*ms') {
				$responseTimeMs = [double]$Matches[1]
			}

			[pscustomobject]@{
				Host           = $hostIp
				IsTimeout      = $_.Line -match 'Request timed out'
				Timestamp      = $timestamp
				ResponseTimeMs = $responseTimeMs
			}
		}
	}

$timeRange = $events |
	Where-Object Timestamp |
	Measure-Object -Property Timestamp -Minimum -Maximum

if ($timeRange.Count -gt 0) {
	Write-Host ("Tidsintervall: {0:yyyy-MM-dd HH:mm:ss} -> {1:yyyy-MM-dd HH:mm:ss}" -f $timeRange.Minimum, $timeRange.Maximum)
	$durationMinutes = [math]::Round((New-TimeSpan -Start $timeRange.Minimum -End $timeRange.Maximum).TotalMinutes, 2)
	Write-Host ("Varighet: {0} minutter" -f $durationMinutes)
}
else {
	Write-Host "Tidsintervall: fant ingen gyldige timestamps i loggene"
}

$responseTimes = $events |
	Where-Object ResponseTimeMs |
	Select-Object -ExpandProperty ResponseTimeMs |
	Measure-Object -Minimum -Maximum -Average

if ($responseTimes.Count -gt 0) {
	Write-Host ("Svartid: min {0} ms, maks {1} ms, snitt {2} ms" -f `
		$responseTimes.Minimum, $responseTimes.Maximum, [math]::Round($responseTimes.Average, 2))
}
else {
	Write-Host "Svartid: fant ingen gyldige svartider i loggene"
}

$events |
	Group-Object Host |
	ForEach-Object {
		$totalChecks = $_.Count
		$timeouts = ($_.Group | Where-Object IsTimeout).Count
		$hostResponseTimes = $_.Group |
			Where-Object ResponseTimeMs |
			Select-Object -ExpandProperty ResponseTimeMs |
			Measure-Object -Minimum -Maximum -Average

		[pscustomobject]@{
			Host             = $_.Name
			Timeouts         = $timeouts
			TotalChecks      = $totalChecks
			ErrorRatePct     = [math]::Round(($timeouts / [double]$totalChecks) * 100, 2)
			MinResponseMs    = $hostResponseTimes.Minimum
			MaxResponseMs    = $hostResponseTimes.Maximum
			AverageResponseMs = if ($hostResponseTimes.Count -gt 0) { [math]::Round($hostResponseTimes.Average, 2) }
		}
	} |
	Sort-Object -Property ErrorRatePct, Timeouts -Descending

""
"Samtidige dropp (2+ hosts samme tidspunkt):"
$simultaneousDrops = Get-SimultaneousDrops -Events $events -MinimumHosts 2

if ($simultaneousDrops) {
	$simultaneousDrops |
		Select-Object @{ Name = 'Tidspunkt'; Expression = { $_.Timestamp.ToString('yyyy-MM-dd HH:mm:ss') } }, HostCount, Hosts |
		Format-Table -AutoSize
}
else {
	"Ingen samtidige dropp funnet."
}