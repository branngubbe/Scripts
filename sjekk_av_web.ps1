[CmdletBinding()]
param(
	[Parameter()]
	[string]$M3uPath = "C:\Users\oddgroen\Downloads\auto.m3u",

	[Parameter()]
	[int]$TimeoutSec = 4,

	[Parameter()]
	[string]$ReachableM3uPath,

	[Parameter()]
	[string]$ExportCsvPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if (-not (Test-Path -Path $M3uPath)) {
	throw "File not found: $M3uPath"
}

$lines = Get-Content -Path $M3uPath

$baseName = [System.IO.Path]::GetFileNameWithoutExtension($M3uPath)
$folder = [System.IO.Path]::GetDirectoryName($M3uPath)

if (-not $ReachableM3uPath) {
	$ReachableM3uPath = Join-Path -Path $folder -ChildPath ("{0}_reachable.m3u" -f $baseName)
}

if (-not $ExportCsvPath) {
	$ExportCsvPath = Join-Path -Path $folder -ChildPath ("{0}_reachable.csv" -f $baseName)
}

$headerLines = New-Object "System.Collections.Generic.List[string]"
$entries = New-Object "System.Collections.Generic.List[object]"
$pendingLines = New-Object "System.Collections.Generic.List[string]"

foreach ($line in $lines) {
	$trimmed = $line.Trim()

	if ($trimmed -match "^[a-zA-Z][a-zA-Z0-9+.-]*://") {
		$entries.Add([pscustomobject]@{
			Url      = $trimmed
			UrlRaw   = $line
			Meta     = @($pendingLines)
		}) | Out-Null

		$pendingLines.Clear()
		continue
	}

	if ($entries.Count -eq 0 -and $trimmed -match "^#EXTM3U") {
		$headerLines.Add($line) | Out-Null
		continue
	}

	$pendingLines.Add($line) | Out-Null
}

$initialM3u = @()
if ($headerLines.Count -gt 0) {
	$initialM3u += @($headerLines)
}
else {
	$initialM3u += "#EXTM3U"
}

Set-Content -Path $ReachableM3uPath -Value $initialM3u -Encoding UTF8

if (Test-Path -Path $ExportCsvPath) {
	Remove-Item -Path $ExportCsvPath -Force
}

"Url,Status,Method,Reachable,Error" | Set-Content -Path $ExportCsvPath -Encoding UTF8

$handler = [System.Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $true
$client = [System.Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds($TimeoutSec)

$results = New-Object "System.Collections.Generic.List[object]"

Write-Host "Starting URL validation..."
Write-Host ""

$httpEntries = $entries | Where-Object { $_.Url -match "^https?://" }
$nonHttpEntries = $entries | Where-Object { $_.Url -notmatch "^https?://" }

$httpTotal = $httpEntries.Count
$httpIndex = 0

foreach ($entry in $httpEntries) {
	$httpIndex++
	$url = $entry.Url
	$statusCode = $null
	$isReachable = $false
	$errorMessage = $null
	$methodUsed = "HEAD"

	Write-Host ("[{0}/{1}] Testing: {2}" -f $httpIndex, $httpTotal, $url) -ForegroundColor Cyan

	try {
		$headRequest = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Head, $url)
		$headResponse = $client.SendAsync($headRequest, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
		$statusCode = [int]$headResponse.StatusCode

		if ($statusCode -in @(405, 501)) {
			$methodUsed = "GET (fallback)"
			$getRequest = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, $url)
			$getResponse = $client.SendAsync($getRequest, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
			$statusCode = [int]$getResponse.StatusCode
		}

		$isReachable = ($statusCode -ge 200 -and $statusCode -lt 400)

		if ($isReachable) {
			Write-Host ("      OK     Method={0} Status={1}" -f $methodUsed, $statusCode) -ForegroundColor Green
		}
		else {
			Write-Host ("      FAIL   Method={0} Status={1}" -f $methodUsed, $statusCode) -ForegroundColor Yellow
		}
	}
	catch {
		$errorMessage = $_.Exception.Message
		Write-Host ("      ERROR  {0}" -f $errorMessage) -ForegroundColor Red
	}

	$results.Add([pscustomobject]@{
		Url       = $url
		Scheme    = "http/https"
		Reachable = $isReachable
		Status    = $statusCode
		Method    = $methodUsed
		Error     = $errorMessage
	}) | Out-Null

	if ($isReachable) {
		$m3uLinesToAppend = @()
		$m3uLinesToAppend += @($entry.Meta)
		$m3uLinesToAppend += $entry.UrlRaw
		Add-Content -Path $ReachableM3uPath -Value $m3uLinesToAppend -Encoding UTF8

		[pscustomobject]@{
			Url       = $url
			Status    = $statusCode
			Method    = $methodUsed
			Reachable = $true
			Error     = ""
		} | Export-Csv -Path $ExportCsvPath -NoTypeInformation -Encoding UTF8 -Append
	}
}

$nonHttpTotal = $nonHttpEntries.Count
$nonHttpIndex = 0

foreach ($entry in $nonHttpEntries) {
	$nonHttpIndex++
	$url = $entry.Url
	Write-Host ("[skip {0}/{1}] {2}" -f $nonHttpIndex, $nonHttpTotal, $url) -ForegroundColor DarkYellow

	$results.Add([pscustomobject]@{
		Url       = $url
		Scheme    = ($url -split ":", 2)[0]
		Reachable = $null
		Status    = $null
		Error     = "Skipped: not HTTP/HTTPS"
	}) | Out-Null
}

$client.Dispose()
$handler.Dispose()

$tested = $results | Where-Object { $_.Scheme -eq "http/https" }
$ok = $tested | Where-Object { $_.Reachable }
$failed = $tested | Where-Object { -not $_.Reachable }
$skipped = $results | Where-Object { $_.Scheme -ne "http/https" }

Write-Host "Input file           : $M3uPath"
Write-Host "Unique URLs found    : $($results.Count)"
Write-Host "HTTP/HTTPS tested    : $($tested.Count)"
Write-Host "Reachable            : $($ok.Count)"
Write-Host "Failed               : $($failed.Count)"
Write-Host "Skipped (non-HTTP)   : $($skipped.Count)"
Write-Host ""

if ($ok.Count -gt 0) {
	Write-Host "Reachable URLs:"
	$ok | Select-Object Url, Status | Format-Table -AutoSize
	Write-Host ""
}

if ($failed.Count -gt 0) {
	Write-Host "Failed URLs:"
	$failed | Select-Object Url, Status, Method, Error | Format-Table -AutoSize
	Write-Host ""
}

Write-Host "Reachable M3U written to : $ReachableM3uPath"
Write-Host "Reachable CSV written to : $ExportCsvPath"
