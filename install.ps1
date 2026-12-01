# Installs WOTC Co-op Campaign into XCOM 2: War of the Chosen and turns it on.
#
# From PowerShell, newest release:
#   irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1 | iex
# From an unzipped release: double-click install.cmd (it installs the WOTCCoopCampaign folder next to it).
# With options:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1))) -Uninstall
#
# -GameDir    the XCom2-WarOfTheChosen folder, when the script cannot find it in the Steam libraries
# -SteamDir   the Steam folder, when it is not where the Steam client says
# -ConfigDir  the game's settings folder (Documents\My Games\XCOM2 War of the Chosen\XComGame\Config)
# -Version    a release tag such as v0.1.0 (default: the newest release)
# -Uninstall  removes the mod and turns it off
# Runs in Windows PowerShell 5.1 and PowerShell 7. Needs no administrator rights.
param(
  [string]$GameDir = "",
  [string]$SteamDir = "",
  [string]$ConfigDir = "",
  [string]$Version = "",
  [switch]$Uninstall
)
$Repo = "MagicCat3022/xcom2-wotc-coop-campaign"
$Mod = "WOTCCoopCampaign"

function Find-WotcDir([string]$steam) {
  if (-not $steam) {
    $reg = Get-ItemProperty "HKCU:\Software\Valve\Steam" -ErrorAction SilentlyContinue
    if ($reg -and $reg.SteamPath) { $steam = $reg.SteamPath } else { $steam = Join-Path ${env:ProgramFiles(x86)} "Steam" }
  }
  $libraries = @($steam)
  $vdf = Join-Path $steam "steamapps\libraryfolders.vdf"
  if (Test-Path -LiteralPath $vdf) {
    foreach ($line in Get-Content -LiteralPath $vdf) {
      if ($line -match '^\s*"path"\s+"(.+)"\s*$') { $libraries += $Matches[1] -replace '\\\\', '\' }
    }
  }
  foreach ($library in $libraries) {
    $dir = Join-Path $library "steamapps\common\XCOM 2\XCom2-WarOfTheChosen"
    if (Test-Path -LiteralPath (Join-Path $dir "XComGame")) { return $dir }
  }
  throw "XCOM 2: War of the Chosen was not found in the Steam libraries of $steam. Run the script again with -GameDir `"<...>\XCOM 2\XCom2-WarOfTheChosen`"."
}

function Get-Package([string]$tag) {
  # $PSScriptRoot is empty when the script runs through irm | iex
  if ($PSScriptRoot) {
    $local = Join-Path $PSScriptRoot $Mod
    if (Test-Path -LiteralPath (Join-Path $local "$Mod.XComMod")) { return $local }
  }
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  if ($tag) { $release = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/tags/$tag" }
  else { $release = @(Invoke-RestMethod "https://api.github.com/repos/$Repo/releases?per_page=1")[0] }
  $asset = $release.assets | Where-Object { $_.name -like "$Mod-*.zip" } | Select-Object -First 1
  if (-not $asset) { throw "Release $($release.tag_name) has no $Mod zip." }
  $temp = Join-Path ([IO.Path]::GetTempPath()) ("$Mod-" + [Guid]::NewGuid().ToString("N"))
  New-Item -ItemType Directory $temp | Out-Null
  $zip = Join-Path $temp $asset.name
  Write-Host "Downloading $($asset.name) ($($release.tag_name))"
  Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing
  # ZipFile, not Expand-Archive: Windows PowerShell started from PowerShell 7 can load 7's Archive module, which fails there
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  [IO.Compression.ZipFile]::ExtractToDirectory($zip, $temp)
  return Join-Path $temp $Mod
}

# Adds or removes ActiveMods=WOTCCoopCampaign in XComModOptions.ini; keeps every other line.
function Set-ModActive([string]$dir, [bool]$active) {
  $ini = Join-Path $dir "XComModOptions.ini"
  $entry = '^\s*[+.]?ActiveMods\s*=\s*"?' + $Mod + '"?\s*$'
  $lines = @()
  if (Test-Path -LiteralPath $ini) { $lines = @(Get-Content -LiteralPath $ini) }
  elseif (-not $active) { return }
  $present = @($lines | Where-Object { $_ -match $entry }).Count -gt 0
  if ($active -eq $present) { return }
  if ($active) {
    $at = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s*\[Engine\.XComModOptions\]\s*$') { $at = $i; break } }
    if ($at -lt 0) { $lines += "[Engine.XComModOptions]"; $at = $lines.Count - 1 }
    $lines = @($lines[0..$at]) + "ActiveMods=$Mod" + @($lines | Select-Object -Skip ($at + 1))
  } else {
    $lines = @($lines | Where-Object { $_ -notmatch $entry })
  }
  New-Item -ItemType Directory -Force $dir | Out-Null
  if (Test-Path -LiteralPath $ini) { Copy-Item -LiteralPath $ini "$ini.bak" -Force }
  [IO.File]::WriteAllText($ini, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
}

# A child scope: under irm | iex the preference and the variables stay out of the user's session.
& {
  $ErrorActionPreference = "Stop"
  if (-not $GameDir) { $GameDir = Find-WotcDir $SteamDir }
  if (-not (Test-Path -LiteralPath (Join-Path $GameDir "XComGame"))) {
    throw "$GameDir has no XComGame folder. -GameDir is the XCom2-WarOfTheChosen folder inside the XCOM 2 install."
  }
  if (-not $ConfigDir) {
    $ConfigDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\XCOM2 War of the Chosen\XComGame\Config"
  }
  $running = @(Get-Process -ErrorAction SilentlyContinue | Where-Object {
      $_.Path -and $_.Path.StartsWith((Split-Path $GameDir -Parent) + "\", [StringComparison]::OrdinalIgnoreCase) })
  if ($running.Count -gt 0) { throw "Close XCOM 2 and its launcher first ($($running[0].ProcessName) is running)." }

  $target = Join-Path $GameDir "XComGame\Mods\$Mod"
  if ($Uninstall) {
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    Set-ModActive $ConfigDir $false
    Write-Host "Removed WOTC Co-op Campaign from $GameDir."
    return
  }

  $package = Get-Package $Version
  if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
  New-Item -ItemType Directory -Force (Split-Path $target -Parent) | Out-Null
  Copy-Item -LiteralPath $package $target -Recurse
  Set-ModActive $ConfigDir $true
  Write-Host "Installed WOTC Co-op Campaign in $target."
  Write-Host "Start XCOM 2 and check that WOTC Co-op Campaign is ticked in the launcher's mod list. Every player needs the same version and the same mods."
}
