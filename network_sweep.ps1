


$subnet = "192.168.5"
#ping sweep for live hosts
$alive = @()
1..59 | ForEach-Object {
    $ip = "$subnet.$_"
    Write-Host "Pinging $ip..."
    if (Test-Connection -ComputerName $ip -Count 1 -Quiet -TimeoutSeconds 1) {
        $ip
        $alive += [PSCustomObject]@{
            IP = $ip
            Status = "Alive"
        }

    }
}
$alive | Format-Table -AutoSize 



#server sweep for common ports
1..59| ForEach-Object {
     $ip = "$subnet.$_"

     foreach ($port in 443,902,22,3389,5985,5986,8006,8443) {
         $tcp = New-Object System.Net.Sockets.TcpClient
         try {
            write-host "Checking $ip on port $port..."
             if ($tcp.ConnectAsync($ip,$port).Wait(200)) {
                  [PSCustomObject]@{
                      IP   = $ip
                      Port = $port
                  }
              }
          } catch {}
          finally {
              $tcp.Dispose()
          }
      }
  } | Format-Table -AutoSize