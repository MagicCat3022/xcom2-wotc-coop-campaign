# Installs WOTC Co-op Campaign into XCOM 2: War of the Chosen and turns it on.
#
# From PowerShell, newest release:
#   irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1 | iex
# From an unzipped release: double-click install.cmd (it installs the files next to it).
# With options:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/MagicCat3022/xcom2-wotc-coop-campaign/master/install.ps1))) -Uninstall
#
# -GameDir    the XCom2-WarOfTheChosen folder, when the script cannot find it in the Steam libraries
# -SteamDir   the Steam folder, when it is not where the Steam client says
# -ConfigDir  the game's settings folder (Documents\My Games\XCOM2 War of the Chosen\XComGame\Config)
# -Version    a release tag such as v0.1.0 (default: the newest release)
# -Uninstall  removes the files the installer added and turns the mod off
# Runs in Windows PowerShell 5.1 and PowerShell 7. Needs no administrator rights.
#
# A release from v0.3.0 on carries the native DLL (Native\ in the zip). Before it writes anything the installer checks
# the release files against SHA256SUMS.txt, XCom2.exe against Native\native_pins.json, Smart App Control, a Workshop
# copy of the mod, the Community Highlander, and the DLL names Ultimate ASI Loader (UAL) can run as. It warns, and still
# installs, when Alien Hunters is installed without the Community Highlander's component for it. It installs:
# - the mod in XComGame\Mods\WOTCCoopCampaign;
# - WOTCCoopNative.asi and WOTCCoopNative.ini in Binaries\Win64\scripts, where UAL loads plugins from;
# - UAL as Binaries\Win64\dinput8.dll, with its licence, only when no UAL is there under any name.
# It lists every file it added in WOTCCoopCampaign.install.json in the game folder; -Uninstall removes only those.
param(
  [string]$GameDir = "",
  [string]$SteamDir = "",
  [string]$ConfigDir = "",
  [string]$Version = "",
  [switch]$Uninstall
)
$Repo = "MagicCat3022/xcom2-wotc-coop-campaign"
$Mod = "WOTCCoopCampaign"
$Native = "WOTCCoopNative"
$Chl = "X2WOTCCommunityHighlander"
$ChlWorkshopId = "1134256495"
# CHL's Alien Hunters component: CHL needs it in a game with that DLC (XComGame\DLC\DLC_2), co-op does not
$Dlc2Chl = "DLC2CommunityHighlander"
$Dlc2ChlWorkshopId = "2534737016"
$UalLicense = "UltimateASILoader-LICENSE.txt"
# The x64 DLL names UAL runs as (its readme, v10.1.2). XCom2.exe imports dinput8.dll, so a UAL the installer adds goes
# there; a UAL another mod added may use any of these names.
$UalHosts = @("dinput8", "version", "winmm", "wininet", "winhttp", "dsound", "d3d9", "d3d10", "d3d11", "d3d12", "dxgi",
  "binkw64", "bink2w64", "xinput1_1", "xinput1_2", "xinput1_3", "xinput1_4", "xinput9_1_0", "xinputuap")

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

# The folder that holds WOTCCoopCampaign\ (and Native\ in a release with the DLL).
function Get-Package([string]$tag) {
  # $PSScriptRoot is empty when the script runs through irm | iex
  if ($PSScriptRoot -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot "$Mod\$Mod.XComMod"))) { return $PSScriptRoot }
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
  return $temp
}

# .NET instead of Get-FileHash: Windows PowerShell started from PowerShell 7 can fail to load Get-FileHash.
function Get-Sha256([string]$path) {
  $stream = [IO.File]::OpenRead($path)
  try { return ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($stream)) -replace '-', '').ToLowerInvariant() }
  finally { $stream.Dispose() }
}

# Checks every file SHA256SUMS.txt lists. Returns $true for a release with the native DLL, $false for an older release
# (no SHA256SUMS.txt and no Native folder), which installs the mod alone.
function Test-Package([string]$root) {
  $sums = Join-Path $root "SHA256SUMS.txt"
  if (-not (Test-Path -LiteralPath $sums)) {
    if (Test-Path -LiteralPath (Join-Path $root "Native")) { throw (Get-DamagedText "SHA256SUMS.txt") }
    return $false
  }
  foreach ($line in Get-Content -LiteralPath $sums) {
    if ($line -notmatch '^([0-9a-fA-F]{64}) [ *](.+)$') { continue }
    $want = $Matches[1].ToLowerInvariant()
    $name = $Matches[2]
    $file = Join-Path $root ($name -replace '/', '\')
    if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-Sha256 $file) -ne $want) { throw (Get-DamagedText $name) }
  }
  foreach ($name in "$Native.asi", "$Native.ini", "dinput8.dll", $UalLicense, "native_pins.json") {
    if (-not (Test-Path -LiteralPath (Join-Path $root "Native\$name"))) { throw (Get-DamagedText "Native/$name") }
  }
  return $true
}

function Get-DamagedText([string]$name) {
  return "The release files are damaged or incomplete ($name). Download the release again. Nothing was installed."
}

# The pinned row's name for this XCom2.exe; stops on an exe the native DLL was not built for.
function Assert-GameExe([string]$game, $pins) {
  $exe = Join-Path $game "Binaries\Win64\XCom2.exe"
  if (-not (Test-Path -LiteralPath $exe)) { throw "$exe is missing. Check the game's files in Steam, then run the installer again. Nothing was installed." }
  $hash = Get-Sha256 $exe
  $row = @($pins.exe) | Where-Object { $_.sha256 -eq $hash } | Select-Object -First 1
  if (-not $row) {
    $known = (@($pins.exe) | ForEach-Object { $_.name }) -join ", "
    throw ("This version of XCOM 2 is not supported: XCom2.exe has SHA-256 $hash. The mod supports $known, the Steam " +
      "version of War of the Chosen. If Steam updated the game, wait for a new release of the mod. Nothing was installed.")
  }
  return $row.name
}

# Smart App Control: VerifiedAndReputablePolicyState is 0 off, 1 on, 2 evaluation (learn.microsoft.com, "Test App
# Signatures with Smart App Control"). WOTCCOOP_SAC_KEY points the read at another key for the installer's tests.
function Get-SmartAppControl {
  $key = "HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy"
  if ($env:WOTCCOOP_SAC_KEY) { $key = $env:WOTCCOOP_SAC_KEY }
  $item = Get-ItemProperty -LiteralPath $key -Name VerifiedAndReputablePolicyState -ErrorAction SilentlyContinue
  if ($item) { return [int]$item.VerifiedAndReputablePolicyState }
  return 0
}

# Workshop item folders of the game's Steam library that hold <dlc>.XComMod (the launchers read a mod's name there).
function Find-WorkshopMod([string]$game, [string]$dlc) {
  $steamapps = Split-Path (Split-Path (Split-Path $game -Parent) -Parent) -Parent
  $content = Join-Path $steamapps "workshop\content\268500"
  if (-not (Test-Path -LiteralPath $content)) { return @() }
  return @(Get-ChildItem -LiteralPath $content -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "$dlc.XComMod") } |
      ForEach-Object { $_.FullName })
}

# Folders of the Workshop and of the game's Mods folder that hold <dlc>.XComMod.
function Find-Mod([string]$game, [string]$dlc) {
  return @(Find-WorkshopMod $game $dlc) + @(Get-ChildItem -LiteralPath (Join-Path $game "XComGame\Mods") -Directory -ErrorAction SilentlyContinue |
      Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "$dlc.XComMod") } | ForEach-Object { $_.FullName })
}

# A UAL build of any age names the plugin entry point InitializeASI; the game's own DLLs do not.
function Test-Ual([string]$path) {
  return [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($path)).Contains("InitializeASI")
}

# Plugins other than this mod's in the folders UAL loads from.
function Find-OtherPlugins([string]$bin) {
  $found = @(Get-ChildItem -LiteralPath $bin -Filter *.asi -File -ErrorAction SilentlyContinue)
  foreach ($sub in "scripts", "plugins") {
    $found += @(Get-ChildItem -LiteralPath (Join-Path $bin $sub) -Filter *.asi -File -Recurse -ErrorAction SilentlyContinue)
  }
  return @($found | Where-Object { $_.Name -ne "$Native.asi" } | ForEach-Object { $_.Name })
}

# Removes the empty folders under $dir, then $dir when it is empty.
function Remove-EmptyTree([string]$dir) {
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return }
  $subs = @(Get-ChildItem -LiteralPath $dir -Directory -Recurse -Force | Sort-Object { $_.FullName.Length } -Descending)
  foreach ($sub in $subs + @(Get-Item -LiteralPath $dir -Force)) {
    if (-not (Get-ChildItem -LiteralPath $sub.FullName -Force | Select-Object -First 1)) { Remove-Item -LiteralPath $sub.FullName -Force }
  }
}

function Test-ModLine([string]$line, [string]$name) {
  return $line -match ('^\s*[+.]?ActiveMods\s*=\s*"?' + [regex]::Escape($name) + '"?\s*$')
}

# Adds or removes ActiveMods=WOTCCoopCampaign in XComModOptions.ini; keeps every other line.
function Set-ModActive([string]$dir, [bool]$active) {
  $ini = Join-Path $dir "XComModOptions.ini"
  $lines = @()
  if (Test-Path -LiteralPath $ini) { $lines = @(Get-Content -LiteralPath $ini) }
  elseif (-not $active) { return }
  $present = @($lines | Where-Object { Test-ModLine $_ $Mod }).Count -gt 0
  if ($active -eq $present) { return }
  if ($active) {
    $at = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s*\[Engine\.XComModOptions\]\s*$') { $at = $i; break } }
    if ($at -lt 0) { $lines += "[Engine.XComModOptions]"; $at = $lines.Count - 1 }
    $lines = @($lines[0..$at]) + "ActiveMods=$Mod" + @($lines | Select-Object -Skip ($at + 1))
  } else {
    $lines = @($lines | Where-Object { -not (Test-ModLine $_ $Mod) })
  }
  New-Item -ItemType Directory -Force $dir | Out-Null
  if (Test-Path -LiteralPath $ini) { Copy-Item -LiteralPath $ini "$ini.bak" -Force }
  [IO.File]::WriteAllText($ini, (($lines -join "`r`n") + "`r`n"), (New-Object Text.UTF8Encoding $false))
}

# Removes the files and folders a manifest lists. The UAL it added stays when it changed since (another program
# replaced it) or when another mod's plugin needs it and no other UAL ($otherLoader) loads that plugin.
function Remove-Installed([string]$game, $manifest, [bool]$otherLoader) {
  $bin = Join-Path $game "Binaries\Win64"
  $keepUal = ""
  if ($manifest.ual) {
    $ual = Join-Path $game $manifest.ual.path
    $others = @(Find-OtherPlugins $bin)
    if ((Test-Path -LiteralPath $ual) -and (Get-Sha256 $ual) -ne $manifest.ual.sha256) { $keepUal = "another program replaced it" }
    elseif ($others.Count -gt 0 -and -not $otherLoader) { $keepUal = "other plugins use it: " + ($others -join ", ") }
    if ($keepUal) { Write-Host "Kept $ual, because $keepUal." }
  }
  foreach ($file in @($manifest.files)) {
    if ($keepUal -and ($file -eq $manifest.ual.path -or $file -eq "Binaries\Win64\$UalLicense")) { continue }
    $path = Join-Path $game $file
    if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force }
  }
  foreach ($dir in @($manifest.dirs)) { Remove-EmptyTree (Join-Path $game $dir) }
}

# A child scope: under irm | iex the preference and the variables stay out of the user's session.
& {
  $ErrorActionPreference = "Stop"
  try {
    if (-not $GameDir) { $GameDir = Find-WotcDir $SteamDir }
    if (-not (Test-Path -LiteralPath (Join-Path $GameDir "XComGame"))) {
      throw "$GameDir has no XComGame folder. -GameDir is the XCom2-WarOfTheChosen folder inside the XCOM 2 install."
    }
    $GameDir = (Resolve-Path -LiteralPath $GameDir).Path.TrimEnd("\")
    if (-not $ConfigDir) {
      $ConfigDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\XCOM2 War of the Chosen\XComGame\Config"
    }
    # CIM, not Get-Process: reading Path for every process takes seconds
    $prefix = (Split-Path $GameDir -Parent) + "\"
    $running = @(Get-CimInstance Win32_Process -Property Name, ExecutablePath | Where-Object {
        $_.ExecutablePath -and $_.ExecutablePath.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
    if ($running.Count -gt 0) { throw "Close XCOM 2 and its launcher first ($($running[0].Name) is running)." }

    $target = Join-Path $GameDir "XComGame\Mods\$Mod"
    $bin = Join-Path $GameDir "Binaries\Win64"
    $manifestPath = Join-Path $GameDir "$Mod.install.json"
    $old = $null
    if (Test-Path -LiteralPath $manifestPath) { $old = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json }
    $workshop = @(Find-WorkshopMod $GameDir $Mod)

    if ($Uninstall) {
      if ($old) {
        Remove-Installed $GameDir $old $false
        Remove-Item -LiteralPath $manifestPath -Force
      } elseif (Test-Path -LiteralPath $target) {
        Remove-Item -LiteralPath $target -Recurse -Force
      }
      if ($workshop.Count -gt 0) { Write-Host "Kept the mod turned on for the Workshop copy in $($workshop[0])." }
      else { Set-ModActive $ConfigDir $false }
      Write-Host "Removed WOTC Co-op Campaign from $GameDir."
      return
    }

    # Every check runs before the first write.
    $package = Get-Package $Version
    $withNative = Test-Package $package
    if ($workshop.Count -gt 0) {
      throw ("WOTC Co-op Campaign is also installed from the Steam Workshop ($($workshop[0])). With two copies the game " +
        "may load either one. Unsubscribe from the Workshop item and run the installer again, or keep the Workshop copy " +
        "and run the installer with -Uninstall. Nothing was installed.")
    }
    $installUal = $false
    $ualFound = ""
    if ($withNative) {
      $nativeDir = Join-Path $package "Native"
      $pins = Get-Content -Raw -LiteralPath (Join-Path $nativeDir "native_pins.json") | ConvertFrom-Json
      $exeName = Assert-GameExe $GameDir $pins
      $sac = Get-SmartAppControl
      if ($sac -eq 1) {
        throw ("Smart App Control is on. Windows blocks the mod's DLL while it is on, and then XCOM 2 does not start. " +
          "Turn Smart App Control off in Windows Security > App & browser control > Smart App Control settings, then " +
          "run the installer again. Windows may not let you turn Smart App Control back on later. Nothing was installed.")
      }
      $chlDirs = @(Find-Mod $GameDir $Chl)
      if ($chlDirs.Count -eq 0) {
        throw ("WOTC Co-op Campaign needs the Community Highlander ($Chl), and it is not installed. Subscribe to " +
          "`"[WOTC] Community Highlander`" on the Steam Workshop (item $ChlWorkshopId, " +
          "https://steamcommunity.com/sharedfiles/filedetails/?id=$ChlWorkshopId), wait until Steam has downloaded it, " +
          "then run the installer again. Nothing was installed.")
      }
      $alienHunters = Test-Path -LiteralPath (Join-Path $GameDir "XComGame\DLC\DLC_2\DLC_2.XComDLC")
      $dlc2Missing = $alienHunters -and @(Find-Mod $GameDir $Dlc2Chl).Count -eq 0
      # A UAL counts as this installer's when the manifest lists it and it is unchanged since.
      $ours = ""
      $foreign = @()
      foreach ($name in $UalHosts) {
        $path = Join-Path $bin "$name.dll"
        if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or -not (Test-Ual $path)) { continue }
        if ($old -and $old.ual -and $old.ual.path -eq "Binaries\Win64\$name.dll" -and (Get-Sha256 $path) -eq $old.ual.sha256) { $ours = $path }
        else { $foreign += $path }
      }
      if ($foreign.Count -gt 0) { $ualFound = $foreign[0] }
      else {
        $installUal = $true
        $dinput = Join-Path $bin "dinput8.dll"
        if (-not $ours -and (Test-Path -LiteralPath $dinput)) {
          throw ("$dinput is not Ultimate ASI Loader, which the mod needs under that name. It may come from another mod. " +
            "Remove or rename it, then run the installer again. Nothing was installed.")
        }
      }
    }

    $files = New-Object Collections.Generic.List[string]
    $dirs = New-Object Collections.Generic.List[string]
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
    New-Item -ItemType Directory -Force (Split-Path $target -Parent) | Out-Null
    Copy-Item -LiteralPath (Join-Path $package $Mod) $target -Recurse
    $dirs.Add("XComGame\Mods\$Mod")
    foreach ($file in Get-ChildItem -LiteralPath $target -Recurse -File -Force) { $files.Add($file.FullName.Substring($GameDir.Length + 1)) }
    $ualRecord = $null
    if ($withNative) {
      $scripts = Join-Path $bin "scripts"
      if (-not (Test-Path -LiteralPath $scripts)) { New-Item -ItemType Directory $scripts | Out-Null; $dirs.Add("Binaries\Win64\scripts") }
      elseif ($old -and @($old.dirs) -contains "Binaries\Win64\scripts") { $dirs.Add("Binaries\Win64\scripts") }
      Copy-Item -LiteralPath (Join-Path $nativeDir "$Native.asi") $scripts -Force
      $files.Add("Binaries\Win64\scripts\$Native.asi")
      # The release's switches replace the player's: a switch turned off for one bug would stay off after the release
      # that fixes it, and both players' logs assume the settings the release was tested with.
      $ini = Join-Path $scripts "$Native.ini"
      $newIni = Join-Path $nativeDir "$Native.ini"
      if ((Test-Path -LiteralPath $ini) -and (Get-Sha256 $ini) -ne (Get-Sha256 $newIni)) {
        Copy-Item -LiteralPath $ini "$ini.bak" -Force
        Write-Host "Replaced $ini with the release's settings; your old file is $ini.bak."
      }
      Copy-Item -LiteralPath $newIni $ini -Force
      $files.Add("Binaries\Win64\scripts\$Native.ini")
      if ($installUal) {
        Copy-Item -LiteralPath (Join-Path $nativeDir "dinput8.dll") (Join-Path $bin "dinput8.dll") -Force
        Copy-Item -LiteralPath (Join-Path $nativeDir $UalLicense) (Join-Path $bin $UalLicense) -Force
        $files.Add("Binaries\Win64\dinput8.dll")
        $files.Add("Binaries\Win64\$UalLicense")
        $ualRecord = [ordered]@{ path = "Binaries\Win64\dinput8.dll"; sha256 = (Get-Sha256 (Join-Path $bin "dinput8.dll")) }
      }
    }
    # Files of the previous install this release no longer has (a release without the DLL, or a UAL another mod
    # brought since).
    if ($old) {
      $stale = [pscustomobject]@{ files = @($old.files | Where-Object { -not $files.Contains($_) }); dirs = @($old.dirs | Where-Object { -not $dirs.Contains($_) }); ual = $old.ual }
      if ($installUal) { $stale.ual = $null }
      Remove-Installed $GameDir $stale ($ualFound -ne "")
    }
    $manifest = [ordered]@{ files = @($files); dirs = @($dirs); ual = $ualRecord }
    [IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
    Set-ModActive $ConfigDir $true

    Write-Host "Installed WOTC Co-op Campaign in $target."
    if ($withNative) {
      Write-Host "Installed $Native.asi in $scripts for XCOM 2 $exeName."
      if ($installUal) { Write-Host "Installed Ultimate ASI Loader as $bin\dinput8.dll; it loads $Native.asi when the game starts." }
      else { Write-Host "Ultimate ASI Loader is already in $ualFound; it loads $Native.asi when the game starts." }
      if ($sac -eq 2) {
        Write-Warning ("Smart App Control is in evaluation mode. If Windows turns it on later, XCOM 2 does not start with " +
          "the mod's DLL: turn it off in Windows Security, or run this installer with -Uninstall.")
      }
      $activeMods = @(Get-Content -LiteralPath (Join-Path $ConfigDir "XComModOptions.ini"))
      if (@($activeMods | Where-Object { Test-ModLine $_ $Chl }).Count -eq 0) { Write-Host "Tick $Chl (Community Highlander) in the launcher's mod list too." }
      if ($dlc2Missing) {
        Write-Warning ("Alien Hunters is installed, and its Community Highlander ($Dlc2Chl) is not. The Community " +
          "Highlander needs it with Alien Hunters; co-op works without it. Subscribe to `"[WOTC] Alien Hunters Community " +
          "Highlander`" on the Steam Workshop (item $Dlc2ChlWorkshopId, " +
          "https://steamcommunity.com/sharedfiles/filedetails/?id=$Dlc2ChlWorkshopId) and tick it in the launcher's mod list.")
      } elseif ($alienHunters -and @($activeMods | Where-Object { Test-ModLine $_ $Dlc2Chl }).Count -eq 0) {
        Write-Host "Tick $Dlc2Chl (Alien Hunters Community Highlander) in the launcher's mod list too."
      }
      Write-Host ("The mod keeps the logs of your last 10 co-op games in " + (Join-Path (Split-Path $ConfigDir -Parent) "CoopLogs") +
        ". For a bug report, collect_logs.ps1 puts them in one zip: see Logs and bug reports in the README.")
    }
    Write-Host "In Steam, choose Play > Open Original Mod Launcher, or use Alternative Mod Launcher."
    Write-Host "Open New Mod Launcher can omit this local install."
    Write-Host "Select War of the Chosen, enable WOTC Co-op Campaign, and look for JOIN CO-OP on the main menu."
  } catch {
    # One plain message for the player instead of PowerShell's error record
    Write-Host $_.Exception.Message -ForegroundColor Red
    if ($PSCommandPath) { exit 1 }
  }
}
