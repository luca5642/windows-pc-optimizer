<#  Verify-PlanA.ps1  -  プランA適用結果の PASS/FAIL  #>
function Check($n,$c){ $r=if($c){'PASS'}else{'FAIL'}; Write-Host ("{0,-42} {1}" -f $n,$r) -ForegroundColor $(if($c){'Green'}else{'Red'}) }
$iface='Wi-Fi'

$pm=(Get-NetAdapterPowerManagement -Name $iface -ErrorAction SilentlyContinue).AllowComputerToTurnOffDevice
Check "NIC 省電力オフ" ($pm -ne 'Enabled')

$la=(fsutil behavior query DisableLastAccess) -join ' '
Check "NTFS 最終アクセス更新 停止(=1)" ($la -match 'DisableLastAccess\s*=\s*1')

$ff=@(Get-ScheduledTask | Where-Object { $_.TaskPath -like '\Mozilla\*' })
Check "Firefox エージェント無効" (($ff.Count -eq 0) -or (($ff.State|Select-Object -Unique) -eq 'Disabled'))

$dns=((Get-DnsClientServerAddress -InterfaceAlias $iface -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses) -join ', '
Write-Host "現在のDNS(IPv4): $dns"

$gw=(Get-NetIPConfiguration -InterfaceAlias $iface -ErrorAction SilentlyContinue).IPv4DefaultGateway.NextHop
$p=@(Test-Connection $gw -Count 5 -ErrorAction SilentlyContinue)
Check "ゲートウェイ疎通OK" ($p.Count -gt 0)
$e=@(Test-Connection '1.1.1.1' -Count 5 -ErrorAction SilentlyContinue)
Check "インターネット疎通OK (1.1.1.1)" ($e.Count -gt 0)
