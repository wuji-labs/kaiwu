# Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
# Static contract test for upgrade-local-detached.ps1 (no side effects: never launches or restarts).
$ErrorActionPreference = 'Stop'
$target = Join-Path $PSScriptRoot 'upgrade-local-detached.ps1'
$failed = 0
function Assert-That([string]$name, [bool]$ok) {
    if ($ok) { Write-Host "  [PASS] $name" } else { Write-Host "  [FAIL] $name"; $script:failed++ }
}

$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($target, [ref]$tokens, [ref]$errors)
Assert-That 'script parses without errors' ($errors.Count -eq 0)

$src = Get-Content -LiteralPath $target -Raw
Assert-That 'detaches via Win32_Process.Create (outside the session process tree)' ($src -match 'Win32_Process\s+-MethodName\s+Create')
Assert-That 'detached child re-enters with -Worker' ($src -match '-File `"\$PSCommandPath`" -Worker')
Assert-That 'launcher fails closed on non-zero Create return code' ($src -match 'ReturnValue -ne 0\) \{ throw')
Assert-That 'worker waits DelaySeconds before acting' ($src -match 'Start-Sleep -Seconds \$DelaySeconds')
Assert-That 'worker installs from the repo install.ps1 (resolves latest.json)' ($src -match "apps\\website\\public\\install\.ps1")
Assert-That 'worker restarts the daemon service' ($src -match 'service restart')
Assert-That 'worker records daemon status after restart' ($src -match 'daemon status')
Assert-That 'no hard-coded release version' ($src -notmatch '0\.\d+\.\d+')

$params = $ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }
Assert-That 'exposes DelaySeconds / LogPath / Worker parameters' ((@('DelaySeconds', 'LogPath', 'Worker') | Where-Object { $params -notcontains $_ }).Count -eq 0)

if ($failed -gt 0) { Write-Host "FAILED: $failed"; exit 1 }
Write-Host 'ALL PASS'
