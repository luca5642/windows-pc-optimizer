<#
  Apply-PCOpt.ps1  -  プランS（ほぼノーリスク枠）適用スクリプト
  ------------------------------------------------------------
  実行前に %USERPROFILE%\PCOpt-Backup\<日時>\ へ完全バックアップを取り、
  以下だけを適用します（いずれも可逆・Rollback-PCOpt.ps1 で復元可能）:
    1) ブラウザのキャッシュ掃除（Cookie / ログイン / パスワード / 拡張データは対象外）
    2) Chrome / Edge のバックグラウンド自動起動（HKCU Run）の停止
    3) Lenovo 販促タスク（SoftLanding 広告 / LenovoNow）の無効化
    4) Delivery Optimization の P2P 配信を停止（HTTP のみ・管理者必要）

  絶対に触れないもの:
    - Defender / ファイアウォール / Windows Update / セキュリティ機能
    - 個人ファイル / Cookie / ログイン状態 / パスワード / ブックマーク
    - ユーザー自作の定期タスク（BTC / Invest / Codex 等）、key_remap.ahk

  使い方:  管理者 PowerShell で
    powershell -ExecutionPolicy Bypass -File .\Apply-PCOpt.ps1
  キャッシュ掃除を除く場合:  -SkipCache を付ける
#>
[CmdletBinding()]
param([switch]$SkipCache)

$ErrorActionPreference = 'Stop'
function Log($m){ Write-Host "[PCOpt] $m" -ForegroundColor Cyan }

$ts   = Get-Date -Format 'yyyyMMdd-HHmmss'
$root = Join-Path $env:USERPROFILE "PCOpt-Backup\$ts"
New-Item -ItemType Directory -Force -Path $root | Out-Null
Start-Transcript -Path (Join-Path $root 'apply-log.txt') | Out-Null

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
         ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Log ("管理者権限: {0}" -f $admin)

# ===== 0. BEFORE スナップショット & バックアップ =====
$osB = Get-CimInstance Win32_OperatingSystem
$beforeFree = [math]::Round($osB.FreePhysicalMemory/1024)
[ordered]@{ Timestamp=$ts; FreeMB=$beforeFree } | ConvertTo-Json |
    Set-Content (Join-Path $root 'before.json')

# HKCU Run のバックアップ
reg export "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" (Join-Path $root 'HKCU_Run.reg') /y | Out-Null

# 対象タスクの現在状態をバックアップ
$tasks = Get-ScheduledTask | Where-Object {
    $_.TaskPath -like '\SoftLanding\*' -or $_.TaskName -like 'LenovoNow*'
}
$tasks | Select-Object TaskPath,TaskName,State |
    Export-Csv -NoTypeInformation -Encoding UTF8 (Join-Path $root 'tasks_before.csv')

# Delivery Optimization の現在値をバックアップ
$doPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
$doPrev = (Get-ItemProperty -Path $doPath -Name DODownloadMode -ErrorAction SilentlyContinue).DODownloadMode
"$doPrev" | Set-Content (Join-Path $root 'do_prev.txt')

Log "バックアップ完了 -> $root"

# ===== 1. ブラウザキャッシュ掃除（安全対象のみ） =====
if(-not $SkipCache){
    $local = $env:LOCALAPPDATA
    $cacheDirs = @(
        "$local\Google\Chrome\User Data\Default\Cache",
        "$local\Google\Chrome\User Data\Default\Code Cache",
        "$local\Google\Chrome\User Data\Default\GPUCache",
        "$local\Google\Chrome\User Data\GrShaderCache",
        "$local\Google\Chrome\User Data\ShaderCache",
        "$local\Google\Chrome\User Data\GraphiteDawnCache",
        "$local\Microsoft\Edge\User Data\Default\Cache",
        "$local\Microsoft\Edge\User Data\Default\Code Cache",
        "$local\Microsoft\Edge\User Data\GrShaderCache",
        "$local\Microsoft\Edge\User Data\ShaderCache"
    )
    $freed = 0
    foreach($d in $cacheDirs){
        if(Test-Path $d){
            $sz = (Get-ChildItem -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue |
                   Measure-Object Length -Sum).Sum
            Get-ChildItem -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
            $freed += [int]($sz/1MB)
        }
    }
    Log ("ブラウザキャッシュ掃除: 約 {0}MB 対象（使用中ファイルはスキップ。ブラウザを閉じて再実行すると完全）" -f $freed)
}

# ===== 2. Chrome / Edge バックグラウンド自動起動を停止 =====
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
foreach($n in (Get-Item $run).Property){
    if($n -like 'GoogleChromeAutoLaunch_*' -or $n -like 'MicrosoftEdgeAutoLaunch_*'){
        Remove-ItemProperty -Path $run -Name $n -ErrorAction SilentlyContinue
        Log "自動起動エントリを削除: $n"
    }
}

# ===== 3. Lenovo 販促タスクを無効化 =====
foreach($t in $tasks){
    try{
        Disable-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName -ErrorAction Stop | Out-Null
        Log ("タスク無効化: {0}{1}" -f $t.TaskPath,$t.TaskName)
    }catch{
        Log ("無効化不可（権限等）: {0}{1}" -f $t.TaskPath,$t.TaskName)
    }
}

# ===== 4. Delivery Optimization の P2P を停止（管理者のみ） =====
if($admin){
    New-Item -Path $doPath -Force | Out-Null
    New-ItemProperty -Path $doPath -Name DODownloadMode -PropertyType DWord -Value 0 -Force | Out-Null
    Log "Delivery Optimization を HTTP のみ（DODownloadMode=0, P2P配信オフ）に設定"
}else{
    Log "Delivery Optimization はスキップ（管理者で再実行すると適用）"
}

# ===== AFTER =====
Start-Sleep -Seconds 1
$osA = Get-CimInstance Win32_OperatingSystem
$afterFree = [math]::Round($osA.FreePhysicalMemory/1024)
Log ("空きRAM: 適用前 {0}MB -> 適用後 {1}MB" -f $beforeFree,$afterFree)
Log  "完了。検証:  powershell -ExecutionPolicy Bypass -File .\Verify-PCOpt.ps1"
Log ("復元:  powershell -ExecutionPolicy Bypass -File .\Rollback-PCOpt.ps1   （バックアップ: {0}）" -f $root)
Stop-Transcript | Out-Null
