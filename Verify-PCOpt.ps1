<#
  Verify-PCOpt.ps1  -  プランS適用結果の PASS / FAIL チェック
  実行:  powershell -ExecutionPolicy Bypass -File .\Verify-PCOpt.ps1
#>
function Check($name,$cond){
    $r = if($cond){'PASS'}else{'FAIL'}
    $c = if($cond){'Green'}else{'Red'}
    Write-Host ("{0,-50} {1}" -f $name,$r) -ForegroundColor $c
}

$run   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$props = (Get-Item $run).Property
Check "Chrome 自動起動の停止"        (-not ($props -like 'GoogleChromeAutoLaunch_*'))
Check "Edge 自動起動の停止"          (-not ($props -like 'MicrosoftEdgeAutoLaunch_*'))

$sl = @(Get-ScheduledTask | Where-Object { $_.TaskPath -like '\SoftLanding\*' })
Check "Lenovo SoftLanding(広告) 無効" (($sl.Count -eq 0) -or (($sl.State | Select-Object -Unique) -eq 'Disabled'))

$ln = @(Get-ScheduledTask | Where-Object { $_.TaskName -like 'LenovoNow*' })
Check "LenovoNow 販促タスク 無効"     (($ln.Count -eq 0) -or (($ln.State | Select-Object -Unique) -eq 'Disabled'))

$do = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name DODownloadMode -ErrorAction SilentlyContinue).DODownloadMode
Check "Delivery Optimization P2P オフ" ($do -eq 0)

$os = Get-CimInstance Win32_OperatingSystem
Write-Host ("`n空きRAM(現在): {0} MB / 全体 {1} MB" -f [math]::Round($os.FreePhysicalMemory/1024), [math]::Round($os.TotalVisibleMemorySize/1024))
