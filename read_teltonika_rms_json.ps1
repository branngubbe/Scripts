[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$InputPath,

	[string]$OutputPath = $(Join-Path -Path (Split-Path -Path $InputPath -Parent) -ChildPath ((Split-Path -Path $InputPath -LeafBase) + '.updated.json')),

	[int]$Depth = 100,

	[hashtable]$PropertyUpdates,

	[scriptblock]$Transform
)

if (-not (Test-Path -LiteralPath $InputPath)) {
	throw "Input file not found: $InputPath"
}

$jsonObject = Get-Content -LiteralPath $InputPath -Raw | ConvertFrom-Json -Depth $Depth

function Update-JsonProperties {
	param(
		[object]$Node,
		[hashtable]$Updates
	)

	if ($null -eq $Node) {
		return
	}

	if ($Node -is [System.Collections.IDictionary]) {
		foreach ($key in @($Node.Keys)) {
			if ($Updates.ContainsKey($key)) {
				$Node[$key] = $Updates[$key]
			}

			Update-JsonProperties -Node $Node[$key] -Updates $Updates
		}
		return
	}

	if ($Node -is [System.Collections.IEnumerable] -and $Node -isnot [string]) {
		foreach ($item in $Node) {
			Update-JsonProperties -Node $item -Updates $Updates
		}
		return
	}

	$properties = $Node.PSObject.Properties
	foreach ($property in $properties) {
		if ($Updates.ContainsKey($property.Name)) {
			$property.Value = $Updates[$property.Name]
		}

		Update-JsonProperties -Node $property.Value -Updates $Updates
	}
}

if ($PropertyUpdates) {
	Update-JsonProperties -Node $jsonObject -Updates $PropertyUpdates
}

if ($Transform) {
	$result = & $Transform $jsonObject
	if ($null -ne $result) {
		$jsonObject = $result
	}
}

if ($OutputPath) {
	$jsonObject | ConvertTo-Json -Depth $Depth | Set-Content -LiteralPath $OutputPath -Encoding UTF8
}

$jsonObject

# Example:
# .\read_teltonika_rms_json.ps1 -InputPath .\configuration.json -OutputPath .\configuration.updated.json -Transform {
#     param($doc)
#     $doc.deviceName = 'New name'
#     $doc.interfaces[0].address = '10.0.0.1'
#     $doc
# }
#

<# Example targeted update:
 .\read_teltonika_rms_json.ps1 -InputPath $InputPath     -PropertyUpdates @{ 
     local_subnet = @('192.168.143.252/28')
     ipaddr = '192.168.143.253'
 }
     #>
