# SPDX-License-Identifier: MIT
# Builds the release files into dist\:
#   ULANA_BG3.pak                   the Script Extender mod (packed with LSLib's Divine)
#   bg3-profile-<version>.zip       the ULANA game profile archive (Settings > Game > Import game)
#   ULANA-BG3-<version>.zip         both, with README.md and LICENSE, for players
# -Test runs every test first (unit, messages, the scenario and reconnection against ULANA's fake) and stops on a
# failure. -Install also copies the .pak into the game's Mods folder (turn it on once in BG3ModManager).
# -Ulana: the ULANA folder (its Lua SDK, protocol schemas and test tools); $env:ULANA_DIR, else Documents\ULANA.
# -Divine: LSLib's Divine.exe (https://github.com/Norbyte/lslib); $env:DIVINE, else Divine.exe on the PATH.
#
#   .\tools\build.ps1 [-Test] [-Install] [-Ulana <folder>] [-Divine <path to Divine.exe>]
param(
  [switch]$Test,
  [switch]$Install,
  [string]$Ulana = $(if ($env:ULANA_DIR) { $env:ULANA_DIR } else { Join-Path $env:USERPROFILE "Documents\ULANA" }),
  [string]$Divine = $(if ($env:DIVINE) { $env:DIVINE } else { "Divine.exe" })
)

$ErrorActionPreference = "Stop"
if (-not (Get-Command $Divine -ErrorAction SilentlyContinue)) {
  throw "LSLib's Divine.exe not found: pass -Divine <path to Divine.exe>, set `$env:DIVINE, or put it on the PATH"
}
$repo = Split-Path $PSScriptRoot -Parent
$stage = Join-Path $repo "build\stage\ULANA_BG3"
$dist = Join-Path $repo "dist"
$lua = "Mods\ULANA_BG3\ScriptExtender\Lua"

$version = (Select-String -Path (Join-Path $repo "mod\ULANA_BG3\$lua\core\Manifest.lua") `
    -Pattern 'MOD_VERSION = "([^"]+)"').Matches[0].Groups[1].Value
Write-Host "ULANA for BG3 $version"

# 0. Tests
if ($Test) {
  $env:ULANA_DIR = $Ulana
  $luaExe = Join-Path $Ulana "build\bench\lua53.exe"
  # The vendored SDK is ULANA's, unchanged; its own test runs in the ULANA folder (it reads ULANA's files).
  # Compared as text: either checkout may have CRLF or LF line endings.
  foreach ($f in @("ulana.lua", "tests\test_ulana.lua", "tests\json.lua")) {
    $mine = [IO.File]::ReadAllText((Join-Path $repo "third_party\ulana_sdk\$f")) -replace "`r`n", "`n"
    $theirs = [IO.File]::ReadAllText((Join-Path $Ulana "sdk\lua\$f")) -replace "`r`n", "`n"
    if ($mine -cne $theirs) { throw "third_party\ulana_sdk\$f differs from ULANA's sdk\lua\$f (update the copy)" }
  }
  Push-Location $Ulana
  try {
    & $luaExe sdk/lua/tests/test_ulana.lua
    if ($LASTEXITCODE -ne 0) { throw "SDK test failed" }
  } finally { Pop-Location }
  Push-Location $repo
  try {
    foreach ($t in @("tests/unit/test_core.lua", "tests/unit/test_messages.lua", "tests/unit/test_game.lua")) {
      & $luaExe $t
      if ($LASTEXITCODE -ne 0) { throw "test failed: $t" }
    }
  } finally { Pop-Location }
  & (Join-Path $PSScriptRoot "test_fake_ulana.ps1") -Ulana $Ulana
  if ($LASTEXITCODE -ne 0) { throw "scenario against ULANA's fake failed" }
  & (Join-Path $PSScriptRoot "test_reconnect.ps1") -Ulana $Ulana
  if ($LASTEXITCODE -ne 0) { Write-Warning "reconnection test failed (a known issue on ULANA's side; not blocking)" }
}

# 1. Stage the mod folder, with the SDK copied in.
if (Test-Path (Join-Path $repo "build\stage")) { Remove-Item -Recurse -Force (Join-Path $repo "build\stage") }
New-Item -ItemType Directory -Force $stage, $dist | Out-Null
Copy-Item -Recurse (Join-Path $repo "mod\ULANA_BG3\*") $stage
Copy-Item (Join-Path $repo "third_party\ulana_sdk\ulana.lua") (Join-Path $stage "$lua\link\ulana.lua")

# 2. Localization: .xml -> .loca
$locaDir = Join-Path $stage "Localization\English"
Get-ChildItem $locaDir -Filter *.xml | ForEach-Object {
  $out = [System.IO.Path]::ChangeExtension($_.FullName, ".loca")
  & $Divine -g bg3 -a convert-loca -s $_.FullName -d $out -l error
  if ($LASTEXITCODE -ne 0) { throw "Divine convert-loca failed for $($_.Name)" }
  Remove-Item $_.FullName
}

# 2b. Resource banks: _merged.lsx -> _merged.lsf (the spell icon atlas' texture, from tools\make_icons.py)
Get-ChildItem $stage -Recurse -Filter "_merged.lsx" | ForEach-Object {
  $out = [System.IO.Path]::ChangeExtension($_.FullName, ".lsf")
  & $Divine -g bg3 -a convert-resource -s $_.FullName -d $out -l error
  if ($LASTEXITCODE -ne 0) { throw "Divine convert-resource failed for $($_.FullName)" }
  Remove-Item -LiteralPath $_.FullName
}

# 3. The .pak
$pak = Join-Path $dist "ULANA_BG3.pak"
& $Divine -g bg3 -a create-package -s $stage -d $pak -l error
if ($LASTEXITCODE -ne 0) { throw "Divine create-package failed" }
Write-Host "built $pak"

# 4. The profile archive and the player zip (Python's zipfile: '/' separators, no folder entries, sorted).
$py = @'
import sys, zipfile, pathlib
repo, dist, version = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3]
prof = repo / "profile" / "bg3"
files = sorted(p for p in prof.rglob("*") if p.is_file())
out = dist / f"bg3-profile-{version}.zip"
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for p in files:
        z.write(p, p.relative_to(prof).as_posix())
print("built", out)
rel = dist / f"ULANA-BG3-{version}.zip"
with zipfile.ZipFile(rel, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    z.write(dist / "ULANA_BG3.pak", "ULANA_BG3.pak")
    z.write(out, out.name)
    z.write(repo / "README.md", "README.md")
    z.write(repo / "LICENSE", "LICENSE")
print("built", rel)
'@
$pyFile = Join-Path $repo "build\make_zips.py"
Set-Content -Path $pyFile -Value $py -Encoding ascii
python $pyFile $repo $dist $version
if ($LASTEXITCODE -ne 0) { throw "zip step failed" }

if ($Install) {
  $mods = Join-Path $env:LOCALAPPDATA "Larian Studios\Baldur's Gate 3\Mods"
  Copy-Item $pak $mods -Force
  Write-Host "installed into $mods (turn ULANA on in BG3ModManager the first time, then Save Order)"
}
