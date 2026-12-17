<#
  Apply-PlanA.ps1  -  プランA（効果大・要確認枠）適用スクリプト
  ------------------------------------------------------------
  ネットワーク変更は「適用→疎通/遅延 再計測→悪化・切断なら即 自動ロールバック」
  のガード付き。管理者 PowerShell が必要です。

  適用内容:
    1) Wi-Fi NIC の省電力(自動電源オフ)を無効化  ※自動復旧ガード付き
    2) [任意 -SetDNS] DNS を Cloudflare(1.1.1.1) に変更  ※自動復旧ガード付き
    3) NTFS 最終アクセス時刻の更新を停止 (DisableLastAccess=1)
    4) Firefox 既定ブラウザエージェント等のタスク無効化
    5) [任意 -WslCap] WSL のメモリ上限を 2GB に制限

  触れないもの: Defender/FW/Update、個人データ、ユーザー自作タスク、Elevoc 等の音声常駐
  バックアップ: %USERPROFILE%\PCOpt-Backup-A\<日時>\   (Rollback-PlanA.ps1 で復元)

  使い方（管理者PowerShell）:
    powershell -ExecutionPolicy Bypass -File .\Apply-PlanA.ps1
    （DNSも変える場合）   ... -File .\Apply-PlanA.ps1 -SetDNS
    （WSLも制限する場合） ... -File .\Apply-PlanA.ps1 -WslCap
#>
[CmdletBinding()]
param([switch]$SetDNS,[switch]$WslCap,[switch]$NoNicPower)
$ErrorActionPreference='Stop'
function Log($m){ Write-Host "[PlanA] $m" -ForegroundColor Cyan }

$iface='Wi-Fi'
$ts=Get-Date -Format 'yyyyMMdd-HHmmss'
$root=Join-Path $env:USERPROFILE "PCOpt-Backup-A\$ts"
New-Item -ItemType Directory -Force -Path $root | Out-Null
Start-Transcript -Path (Join-Path $root 'apply-log.txt') | Out-Null

$admin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not $admin){ Log '管理者権限で実行してください（NIC/DNS/NTFS 変更に必要）。中止します。'; Stop-Transcript|Out-Null; return }

function PingStat($t,$n){
  $res=Test-Connection $t -Count $n -ErrorAction SilentlyContinue
  $vals=@()
  foreach($x in $res){
    $p=$x.PSObject.Properties.Name
    if($p -contains 'ResponseTime'){ $vals+=[int]$x.ResponseTime }
    elseif($p -contains 'Latency'){ $vals+=[int]$x.Latency }
  }
  $recv=$vals.Count
  [pscustomobject]@{ Target=$t; Sent=$n; Recv=$recv;
    Loss=[math]::Round(100*($n-$recv)/$n);
    Avg=$(if($recv){[math]::Round(($vals|Measure-Object -Average).Average,1)}else{$null}) }
}
function Test-NetOK($refGw){
  $a=PingStat $refGw.Target 15
  $e=PingStat '1.1.1.1' 10
  $connected=($a.Recv -gt 0 -and $e.Recv -gt 0)
  $worse=$false
  if($connected){
    if($a.Loss -gt ($refGw.Loss+10)){ $worse=$true }
    if($refGw.Avg -and $a.Avg -and $a.Avg -gt [math]::Max(($refGw.Avg*2),($refGw.Avg+15))){ $worse=$true }
  }
  [pscustomobject]@{ OK=($connected -and -not $worse); Connected=$connected; Worse=$worse; Gw=$a; Ext=$e }
}

$gw=(Get-NetIPConfiguration -InterfaceAlias $iface -ErrorAction SilentlyContinue).IPv4DefaultGateway.NextHop
if(-not $gw){ $gw=(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop }
Log "ゲートウェイ: $gw"
Log '基準計測中...'
$gwB=PingStat $gw 15
$extB=PingStat '1.1.1.1' 10
Log ("基準  GW: loss {0}% avg {1}ms | 1.1.1.1: loss {2}% avg {3}ms" -f $gwB.Loss,$gwB.Avg,$extB.Loss,$extB.Avg)
@{ gw=$gw; gwBefore=$gwB; extBefore=$extB } | ConvertTo-Json | Set-Content (Join-Path $root 'net_before.json')

# ===== 1. NIC 省電力オフ（自動復旧ガード付き） =====
if(-not $NoNicPower){
  try{
    $pm=Get-NetAdapterPowerManagement -Name $iface -ErrorAction Stop
    "$($pm.AllowComputerToTurnOffDevice)" | Set-Content (Join-Path $root 'nic_pm.txt')
    if($pm.AllowComputerToTurnOffDevice -eq 'Enabled'){
      $pm.AllowComputerToTurnOffDevice='Disabled'
      Set-NetAdapterPowerManagement -InputObject $pm
      Start-Sleep 3
      $chk=Test-NetOK $gwB
      if(-not $chk.OK){
        $pm2=Get-NetAdapterPowerManagement -Name $iface
        $pm2.AllowComputerToTurnOffDevice='Enabled'
        Set-NetAdapterPowerManagement -InputObject $pm2
        Log "NIC省電力オフ→通信が悪化/切断のため自動ロールバック (connected=$($chk.Connected), worse=$($chk.Worse))"
      }else{
        Log ("NIC省電力をオフに適用 (GW avg {0}->{1}ms, loss {2}->{3}%)" -f $gwB.Avg,$chk.Gw.Avg,$gwB.Loss,$chk.Gw.Loss)
      }
    }else{ Log "NIC省電力は既にオフ/非対応 ($($pm.AllowComputerToTurnOffDevice)) スキップ" }
  }catch{ Log "NIC省電力設定をスキップ: $($_.Exception.Message)" }
}

# ===== 2. DNS を Cloudflare に（任意 -SetDNS・ガード付き） =====
if($SetDNS){
  $d4=(Get-DnsClientServerAddress -InterfaceAlias $iface -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses
  $d6=(Get-DnsClientServerAddress -InterfaceAlias $iface -AddressFamily IPv6 -ErrorAction SilentlyContinue).ServerAddresses
  @{ v4=$d4; v6=$d6 } | ConvertTo-Json | Set-Content (Join-Path $root 'dns_before.json')
  try{
    Set-DnsClientServerAddress -InterfaceAlias $iface -ServerAddresses @('1.1.1.1','1.0.0.1','2606:4700:4700::1111','2606:4700:4700::1001')
    Clear-DnsClientCache
    Start-Sleep 2
    $r=Resolve-DnsName 'www.google.com' -ErrorAction SilentlyContinue
    $chk=Test-NetOK $gwB
    if((-not $r) -or (-not $chk.OK)){
      Set-DnsClientServerAddress -InterfaceAlias $iface -ResetServerAddresses
      Log 'DNS変更→名前解決/通信が悪化のため自動ロールバック（DHCP配布へ）'
    }else{ Log 'DNS を Cloudflare(1.1.1.1 / 1.0.0.1) に適用' }
  }catch{ Set-DnsClientServerAddress -InterfaceAlias $iface -ResetServerAddresses; Log "DNS変更失敗→DHCPへ: $($_.Exception.Message)" }
}

# ===== 3. NTFS 最終アクセス時刻の更新を停止 =====
$laRaw=(fsutil behavior query DisableLastAccess) -join ' '
$laBefore= if($laRaw -match 'DisableLastAccess\s*=\s*(\d)'){ $Matches[1] } else { '2' }
$laBefore | Set-Content (Join-Path $root 'ntfs_lastaccess.txt')
fsutil behavior set DisableLastAccess 1 | Out-Null
Log "NTFS DisableLastAccess: $laBefore -> 1"

# ===== 4. Firefox 系タスク無効化 =====
$ff=@(Get-ScheduledTask | Where-Object { $_.TaskPath -like '\Mozilla\*' })
$ff | Select-Object TaskPath,TaskName,State | Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $root 'mozilla_tasks_before.csv')
foreach($t in $ff){ try{ Disable-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName | Out-Null; Log "タスク無効化: $($t.TaskPath)$($t.TaskName)" }catch{} }

# ===== 5. WSL メモリ上限（任意 -WslCap） =====
if($WslCap){
  $cfg=Join-Path $env:USERPROFILE '.wslconfig'
  if(Test-Path $cfg){ Copy-Item $cfg (Join-Path $root 'wslconfig.bak') -Force } else { 'NONE' | Set-Content (Join-Path $root 'wslconfig.none') }
  "[wsl2]`r`nmemory=2GB`r`nswap=2GB`r`nprocessors=2`r`n" | Set-Content $cfg -Encoding ASCII
  Log 'WSL を memory=2GB / swap=2GB / processors=2 に制限（wsl --shutdown 後に有効）'
}

$fin=Test-NetOK $gwB
Log ("最終ネット: connected=$($fin.Connected)  GW avg {0}ms loss {1}% / 1.1.1.1 avg {2}ms loss {3}%" -f $fin.Gw.Avg,$fin.Gw.Loss,$fin.Ext.Avg,$fin.Ext.Loss)
Log "完了。検証: .\Verify-PlanA.ps1 / 復元: .\Rollback-PlanA.ps1  （バックアップ: $root）"
Stop-Transcript | Out-Null
