# SPDX-License-Identifier: MIT
# Runs the mod (stubbed game, tests/scenario/run_fake_ulana.lua) against ULANA's fake (fake_game --as-ulana) over the
# file bridge, in a temporary folder (never the real Script Extender folder), and prints both verdicts.
#   .\tools\test_fake_ulana.ps1 [-Ulana <ULANA folder>]   (default: $env:ULANA_DIR, else Documents\ULANA)
param([string]$Ulana = $(if ($env:ULANA_DIR) { $env:ULANA_DIR } else { Join-Path $env:USERPROFILE "Documents\ULANA" }))

$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot -Parent
$fake = Join-Path $Ulana "build\bench\tools\fake_game.exe"
$lua = Join-Path $Ulana "build\bench\lua53.exe"
$schemas = Join-Path $Ulana "protocol\schemas"
$root = Join-Path $env:TEMP "ulana_bg3_test"

if (Test-Path $root) { Remove-Item -Recurse -Force $root }
New-Item -ItemType Directory -Force (Join-Path $root "ulana\to_ulana"), (Join-Path $root "ulana\from_ulana") | Out-Null
$fakeOut = Join-Path $root "fake.txt"

$p = Start-Process -FilePath $fake -ArgumentList @("--as-ulana", "--file", "`"$root`"", "--seconds", "150",
    "--schemas", "`"$schemas`"") -RedirectStandardOutput $fakeOut -RedirectStandardError (Join-Path $root "fake_err.txt") `
    -NoNewWindow -PassThru
Start-Sleep -Milliseconds 800

Push-Location $repo
try {
  & $lua tests/scenario/run_fake_ulana.lua $root
  $modOk = ($LASTEXITCODE -eq 0)
} finally { Pop-Location }

$p.WaitForExit(20000) | Out-Null
if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }

$text = Get-Content $fakeOut
$fails = $text | Where-Object { $_ -match "^FAIL" }
Write-Host ""
Write-Host "---- fake ULANA ----"
$fails | ForEach-Object { Write-Host $_ }
$text | Where-Object { $_ -match "^summary|fake ULANA run" } | ForEach-Object { Write-Host $_ }
Write-Host "(full log: $fakeOut)"
if ($modOk -and -not $fails -and ($text -match "PASS fake ULANA run")) { exit 0 } else { exit 1 }
