<#
  Rollback-PCOpt.ps1  -  プランSを元に戻す（最新バックアップを自動検出）
  実行:  管理者 PowerShell で
         powershell -ExecutionPolicy Bypass -File .\Rollback-PCOpt.ps1
#>
$ErrorActionPreference = 'SilentlyContinue'
$base = Join-Path $env:USERPROFILE 'PCOpt-Backup'
$dir  = Get-ChildItem $base -Directory | Sort-Object Name -Descending | Select-Object -First 1
if(-not $dir){ Write-Host '[PCOpt] バックアップが見つかりません。' -ForegroundColor Red; return }
$here = $dir.FullName
Write-Host "[PCOpt] 復元元: $here" -ForegroundColor Cyan

# 1) Run エントリ（自動起動）を復元
reg import (Join-Path $here 'HKCU_Run.reg') | Out-Null
Write-Host "[PCOpt] HKCU Run を復元"

# 2) 無効化したタスクを元の状態へ
Import-Csv (Join-Path $here 'tasks_before.csv') | ForEach-Object {
    if($_.State -ne 'Disabled'){
        Enable-ScheduledTask -TaskPath $_.TaskPath -TaskName $_.TaskName | Out-Null
    }
}
Write-Host "[PCOpt] スケジュールタスクを復元"

# 3) Delivery Optimization を元の値へ
$doPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
$prev   = Get-Content (Join-Path $here 'do_prev.txt')
if([string]::IsNullOrWhiteSpace($prev)){
    Remove-ItemProperty -Path $doPath -Name DODownloadMode -ErrorAction SilentlyContinue
}else{
    New-ItemProperty -Path $doPath -Name DODownloadMode -PropertyType DWord -Value ([int]$prev) -Force | Out-Null
}
Write-Host "[PCOpt] Delivery Optimization を復元"
Write-Host "[PCOpt] 復元完了。（ブラウザキャッシュは自動再生成されるため復元不要）" -ForegroundColor Green
