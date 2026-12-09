# SPDX-License-Identifier: MIT
# ULANA killed in the middle of a conversation, absent for a while, then restarted (tests/reconnect/run_reconnect.lua).
#   .\tools\test_reconnect.ps1 [-Ulana <ULANA folder>]   (default: $env:ULANA_DIR, else Documents\ULANA)
param([string]$Ulana = $(if ($env:ULANA_DIR) { $env:ULANA_DIR } else { Join-Path $env:USERPROFILE "Documents\ULANA" }))

$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot -Parent
$fake = Join-Path $Ulana "build\bench\tools\fake_game.exe"
$lua = Join-Path $Ulana "build\bench\lua53.exe"
$schemas = Join-Path $Ulana "protocol\schemas"
$root = Join-Path $env:TEMP "ulana_bg3_reconnect"
$signal = Join-Path $root "phase3.txt"

if (Test-Path $root) { Remove-Item -Recurse -Force $root }
New-Item -ItemType Directory -Force (Join-Path $root "ulana\to_ulana"), (Join-Path $root "ulana\from_ulana") | Out-Null

function Start-Fake([string]$name, [int]$seconds) {
  Start-Process -FilePath $fake -ArgumentList @("--as-ulana", "--file", "`"$root`"", "--seconds", "$seconds",
      "--schemas", "`"$schemas`"") -RedirectStandardOutput (Join-Path $root "$name.txt") `
      -RedirectStandardError (Join-Path $root "$name.err.txt") -NoNewWindow -PassThru
}

$first = Start-Fake "fake1" 8
Start-Sleep -Milliseconds 800
$mod = Start-Process -FilePath $lua -ArgumentList @("tests/reconnect/run_reconnect.lua", "`"$root`"", "`"$signal`"") `
    -WorkingDirectory $repo -NoNewWindow -PassThru -RedirectStandardOutput (Join-Path $root "mod.txt")

# Kill the first fake hard at 6 s (no goodbye), as a crashed ULANA would.
Start-Sleep -Seconds 6
if (-not $first.HasExited) { Stop-Process -Id $first.Id -Force }

while (-not (Test-Path $signal) -and -not $mod.HasExited) { Start-Sleep -Milliseconds 200 }
$second = Start-Fake "fake2" 40
$mod.WaitForExit(90000) | Out-Null
$second.WaitForExit(45000) | Out-Null
if (-not $second.HasExited) { Stop-Process -Id $second.Id -Force }

Get-Content (Join-Path $root "mod.txt")
Write-Host "---- fake ULANA (second run) ----"
Get-Content (Join-Path $root "fake2.txt") | Where-Object { $_ -match "^FAIL|^summary|fake ULANA run" }
if ($mod.ExitCode -eq 0) { exit 0 } else { exit 1 }
