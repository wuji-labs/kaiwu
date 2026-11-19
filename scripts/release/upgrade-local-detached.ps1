# Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
<#
.SYNOPSIS
  Upgrade this machine's Kaiwu CLI to the published latest and restart the daemon service,
  running OUTSIDE the calling Kaiwu session's process tree.

.DESCRIPTION
  `kaiwu service restart` kills the daemon and every session process tree it owns, so running it
  from inside a Kaiwu session kills the caller mid-way (release-runbook section 2). This launcher
  re-spawns itself through Win32_Process.Create (detached from the session tree), waits
  -DelaySeconds so the caller can finish its reply, then runs install.ps1 (resolves the version
  from releases/cli/latest.json), restarts the service and records daemon status.

.EXAMPLE
  pwsh -File scripts/release/upgrade-local-detached.ps1            # detach, wait 120s, upgrade
  pwsh -File scripts/release/upgrade-local-detached.ps1 -DelaySeconds 30
#>
param(
    [int]$DelaySeconds = 120,
    [string]$LogPath = (Join-Path $env:LOCALAPPDATA 'kaiwu-upgrade-local.log'),
    [switch]$Worker
)

$ErrorActionPreference = 'Continue'
$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$installer = Join-Path $repoRoot 'apps\website\public\install.ps1'
$kaiwu = Join-Path $env:USERPROFILE '.kaiwu\bin\kaiwu.exe'

if (-not $Worker) {
    $pwsh = (Get-Command pwsh -ErrorAction Stop).Source
    $cmd = "`"$pwsh`" -NoProfile -WindowStyle Hidden -File `"$PSCommandPath`" -Worker -DelaySeconds $DelaySeconds -LogPath `"$LogPath`""
    $r = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd; CurrentDirectory = $repoRoot }
    if ($r.ReturnValue -ne 0) { throw "Win32_Process.Create failed rc=$($r.ReturnValue)" }
    "detached upgrade pid=$($r.ProcessId) delay=${DelaySeconds}s log=$LogPath"
    return
}

function Write-Log([string]$m) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" | Out-File -Append -Encoding utf8 $LogPath }
Write-Log "waiting ${DelaySeconds}s before upgrade"
Start-Sleep -Seconds $DelaySeconds
Write-Log "running $installer"
& pwsh -NoProfile -File $installer *>&1 | Out-File -Append -Encoding utf8 $LogPath
Write-Log "install exit $LASTEXITCODE"
& $kaiwu --version *>&1 | Out-File -Append -Encoding utf8 $LogPath
Write-Log 'kaiwu service restart'
& $kaiwu service restart *>&1 | Out-File -Append -Encoding utf8 $LogPath
Write-Log "restart exit $LASTEXITCODE"
Start-Sleep -Seconds 20
& $kaiwu daemon status *>&1 | Out-File -Append -Encoding utf8 $LogPath
Write-Log 'done'
