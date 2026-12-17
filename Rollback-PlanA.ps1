<#  Rollback-PlanA.ps1  -  プランAを元に戻す（最新 PCOpt-Backup-A を自動検出）  #>
$ErrorActionPreference='SilentlyContinue'
$iface='Wi-Fi'
$base=Join-Path $env:USERPROFILE 'PCOpt-Backup-A'
$dir=Get-ChildItem $base -Directory | Sort-Object Name -Descending | Select-Object -First 1
if(-not $dir){ Write-Host '[PlanA] バックアップが見つかりません。' -ForegroundColor Red; return }
$here=$dir.FullName
Write-Host "[PlanA] 復元元: $here" -ForegroundColor Cyan

# 1) NIC 省電力
if(Test-Path (Join-Path $here 'nic_pm.txt')){
  $v=Get-Content (Join-Path $here 'nic_pm.txt')
  if($v -in 'Enabled','Disabled'){
    $pm=Get-NetAdapterPowerManagement -Name $iface
    if($pm){ $pm.AllowComputerToTurnOffDevice=$v; Set-NetAdapterPowerManagement -InputObject $pm; Write-Host "[PlanA] NIC省電力を $v に復元" }
  }
}
# 2) DNS（元はDHCP配布 → 自動取得へ戻す）
if(Test-Path (Join-Path $here 'dns_before.json')){
  Set-DnsClientServerAddress -InterfaceAlias $iface -ResetServerAddresses
  Clear-DnsClientCache
  Write-Host '[PlanA] DNS を自動取得(DHCP)へ復元'
}
# 3) NTFS
if(Test-Path (Join-Path $here 'ntfs_lastaccess.txt')){
  $la=Get-Content (Join-Path $here 'ntfs_lastaccess.txt')
  fsutil behavior set DisableLastAccess ([int]$la) | Out-Null
  Write-Host "[PlanA] NTFS DisableLastAccess=$la に復元"
}
# 4) Firefox タスク
if(Test-Path (Join-Path $here 'mozilla_tasks_before.csv')){
  Import-Csv (Join-Path $here 'mozilla_tasks_before.csv') | ForEach-Object {
    if($_.State -ne 'Disabled'){ Enable-ScheduledTask -TaskPath $_.TaskPath -TaskName $_.TaskName | Out-Null }
  }
  Write-Host '[PlanA] Firefox タスクを復元'
}
# 5) WSL
if(Test-Path (Join-Path $here 'wslconfig.bak')){ Copy-Item (Join-Path $here 'wslconfig.bak') (Join-Path $env:USERPROFILE '.wslconfig') -Force; Write-Host '[PlanA] .wslconfig を復元' }
elseif(Test-Path (Join-Path $here 'wslconfig.none')){ Remove-Item (Join-Path $env:USERPROFILE '.wslconfig') -Force; Write-Host '[PlanA] .wslconfig を削除（元は無し）' }

Write-Host '[PlanA] 復元完了。' -ForegroundColor Green
