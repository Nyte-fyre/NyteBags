# Links this repo into the WoW: Forever AddOns folder as "NyteBags" (a directory
# junction, so edits are live after /reload; no admin rights needed).
#   powershell -ExecutionPolicy Bypass -File tools\install.ps1
# Set WOW_ADDONS_DIR to override the default AddOns path.
# Also makes sure the embedded NyteCore exists: Libs\NyteCore -> ..\NyteCore
# (a junction for development; the CurseForge packager fills it from .pkgmeta).
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot

$lib = Join-Path $repo "Libs\NyteCore"
if (-not (Test-Path $lib)) {
    $core = Join-Path (Split-Path -Parent $repo) "NyteCore"
    if (-not (Test-Path $core)) { throw "NyteCore repo not found next to NyteBags: $core" }
    New-Item -ItemType Directory -Force -Path (Join-Path $repo "Libs") | Out-Null
    New-Item -ItemType Junction -Path $lib -Target $core | Out-Null
    Write-Host "Linked $lib -> $core"
}

$addons = $env:WOW_ADDONS_DIR
if (-not $addons) {
    $addons = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns"
}
if (-not (Test-Path $addons)) { throw "AddOns folder not found: $addons (set WOW_ADDONS_DIR)" }
$target = Join-Path $addons "NyteBags"
if (Test-Path $target) {
    $item = Get-Item $target -Force
    if ($item.LinkType -eq "Junction" -or $item.LinkType -eq "SymbolicLink") {
        Write-Host "Already linked: $target -> $($item.Target)"
        return
    }
    throw "$target exists and is a real folder. Move or delete it yourself, then re-run."
}
New-Item -ItemType Junction -Path $target -Target $repo | Out-Null
Write-Host "Linked $target -> $repo"
