
#http://stackoverflow.com/questions/3487265/powershell-script-to-return-versions-of-net-framework-on-a-machine
#https://msdn.microsoft.com/en-us/library/hh925568

Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP' -recurse |
Get-ItemProperty -name Version,Release -EA 0 |Where-Object { $_.PSChildName -match '^(?!S)\p{L}'} |Select-Object PSChildName, Version, Release, @{
  name="Product"
  expression={
      switch -regex ($_.Release) {
378389 { [Version]"4.5" }
        378675 { [Version]"4.5.1" }
        378758 { [Version]"4.5.1" }
        379893 { [Version]"4.5.2" }
        393295 { [Version]"4.6" }
        393297 { [Version]"4.6" }
        394254 { [Version]"4.6.1" }
        394271 { [Version]"4.6.1" }
        394802 { [Version]"4.6.2" }
        394806 { [Version]"4.6.2" }
        460798 { [Version]"4.7" }
        460805 { [Version]"4.7" }
        461308 { [Version]"4.7.1" }
        461310 { [Version]"4.7.1" }
        528040 { [version]"4.8" }
        528049 { [version]"4.8" }
        533320 { [version]"4.8.1" }
		533509 { "4.8.1 -Windows 11-25H2" }
        #533509 { [version]"4.8.1.0"}
        {$_ -gt 533510 } { "Undocumented 4.8.1 or higher, please update script" }
      }
    }
}



# bare net version
"Kun versjons nummer: {0}" -f,(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full').release 
#Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' |Select Release
