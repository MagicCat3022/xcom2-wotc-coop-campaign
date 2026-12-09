# The bug report in one step: puts every log the mod keeps on this PC into one zip, or with -Check prints how the mod is
# installed. The release zip carries this script. Run it in PowerShell, with XCOM 2 open or closed:
#   powershell -NoProfile -ExecutionPolicy Bypass -File collect_logs.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File collect_logs.ps1 -Check
#
# -Check prints the mod's build id, the ActiveMods list, a Workshop copy of the mod, the game's build (Version.txt and
# the Steam appmanifest), the Community Highlander, the native DLL and its last status line in Launch.log.
# Without -Check it writes a zip (default: on the Desktop) with:
# - CoopLogs\*: the last 10 co-op games the native DLL kept, each with its Launch.log, the DLL's log, crash records,
#   co-op settings and, on a host, each guest's log (tools\native\src\archive.rs);
# - the state since the last game start, which the DLL keeps at the next start: Logs\Launch.log with each guest's log
#   in it decoded as Logs\guest-<player>-<session>.log, and the Launch backups, game crash folders and Windows crash
#   dumps of XCom2.exe from the last -Hours hours;
# - Logs\WOTCCoopNative\* (the native DLL's log, start marker and crash dumps);
# - Config\XComModOptions.ini and the co-op ini files (XComCoop*.ini);
# - the saves whose names match -Saves (default Playtest*);
# - manifest.json: build id, mods, game build, Windows build, GPU, the step marks and the files in the zip.
#
# -GameDir, -SteamDir  as install.ps1
# -MyGamesDir          Documents\My Games\XCOM2 War of the Chosen
# -Marks               a playtest's step marks such as "3 20:41"; several in one string split at ';'
# -Saves               save names, wildcards allowed; several in one string split at ';'
# -Hours               how far back backups, crash folders and dumps go (default 24)
# -Out                 the zip's path
param(
  [switch]$Check,
  [string]$GameDir = "",
  [string]$SteamDir = "",
  [string]$MyGamesDir = "",
  [string[]]$Marks = @(),
  [string[]]$Saves = @("Playtest*"),
  [int]$Hours = 24,
  [string]$Out = ""
)
$ErrorActionPreference = "Stop"
$Mod = "WOTCCoopCampaign"
$Chl = "X2WOTCCommunityHighlander"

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
  return ""
}

function Find-WorkshopMod([string]$steamapps, [string]$dlc) {
  $content = Join-Path $steamapps "workshop\content\268500"
  if (-not (Test-Path -LiteralPath $content)) { return @() }
  return @(Get-ChildItem -LiteralPath $content -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "$dlc.XComMod") } |
      ForEach-Object { $_.FullName })
}

function Get-Sha256([string]$path) {
  $stream = [IO.File]::Open($path, "Open", "Read", "ReadWrite")
  try { return ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($stream)) -replace '-', '').ToLowerInvariant() }
  finally { $stream.Dispose() }
}

# The text of a file the game may hold open for writing.
function Read-SharedText([string]$path) {
  $stream = [IO.File]::Open($path, "Open", "Read", "ReadWrite")
  $reader = New-Object IO.StreamReader $stream
  try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Read-Shared([string]$path) {
  return (Read-SharedText $path) -split "`r?`n"
}

# Each guest's log in a host's log text: the CoopGuestLog chunk lines (CoopGuestLogLink.Received), decoded and put
# together by offset, with "[... N characters missing ...]" where chunks never came, as tools\extract_guest_log.py and
# the native DLL do. File name (guest-<player>-<session>.log) -> text.
function Get-GuestLogs([string]$text) {
  $chunk = 'CoopGuestLog: player (\d+) \((.*)\) session (\S+) chunk \d+/\d+ at (\d+) \(\d+ characters\): ([A-Za-z0-9+/=]*)\s*$'
  $sessions = [ordered]@{}
  foreach ($m in [regex]::Matches($text, $chunk, [Text.RegularExpressions.RegexOptions]::Multiline)) {
    $name = "guest-$($m.Groups[1].Value)-$($m.Groups[3].Value).log"
    if (-not $sessions.Contains($name)) { $sessions[$name] = New-Object 'Collections.Generic.SortedDictionary[int,string]' }
    $sessions[$name][[int]$m.Groups[4].Value] = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($m.Groups[5].Value))
  }
  $guests = [ordered]@{}
  foreach ($name in $sessions.Keys) {
    $out = New-Object Text.StringBuilder
    $pos = -1
    foreach ($piece in $sessions[$name].GetEnumerator()) {
      $offset = $piece.Key
      if ($pos -lt 0) { $pos = $offset }
      if ($offset -gt $pos) {
        if ($out.Length -gt 0 -and $out.Chars($out.Length - 1) -ne [char]10) { [void]$out.Append("`n") }
        [void]$out.Append("[... $($offset - $pos) characters missing ...]`n").Append($piece.Value)
      } else {
        [void]$out.Append($piece.Value.Substring([Math]::Min($pos - $offset, $piece.Value.Length)))
      }
      $pos = [Math]::Max($pos, $offset + $piece.Value.Length)
    }
    $guests[$name] = $out.ToString()
  }
  return $guests
}

function Split-List([string[]]$items) {
  return @($items | ForEach-Object { $_ -split ';' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

if (-not $GameDir) { $GameDir = Find-WotcDir $SteamDir }
if (-not $MyGamesDir) { $MyGamesDir = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "My Games\XCOM2 War of the Chosen" }
$logs = Join-Path $MyGamesDir "XComGame\Logs"
$config = Join-Path $MyGamesDir "XComGame\Config"
$launch = Join-Path $logs "Launch.log"

# What -Check prints and manifest.json records.
$state = [ordered]@{ game_dir = $GameDir; build_id = $null; active_mods = @(); workshop_copies = @(); highlander = @();
  game_changelist = $null; steam_buildid = $null; exe_sha256 = $null; native_dll = $false; native_loader = $null; native_status = $null }
$modOptions = Join-Path $config "XComModOptions.ini"
if (Test-Path -LiteralPath $modOptions) {
  $state.active_mods = @(Get-Content -LiteralPath $modOptions | Where-Object { $_ -match '^\s*[+.]?ActiveMods\s*=\s*"?([^"]+?)"?\s*$' } |
      ForEach-Object { $Matches[1] })
}
if ($launch -and (Test-Path -LiteralPath $launch)) {
  $status = @(Read-Shared $launch | Where-Object { $_ -match 'CoopNative: status' }) | Select-Object -Last 1
  if ($status) { $state.native_status = $status.Trim() }
}
if ($GameDir) {
  $steamapps = Split-Path (Split-Path (Split-Path $GameDir -Parent) -Parent) -Parent
  $buildInfo = Join-Path $GameDir "XComGame\Mods\$Mod\Src\$Mod\Classes\CoopBuildInfo.uc"
  if ((Test-Path -LiteralPath $buildInfo) -and ((Get-Content -Raw -LiteralPath $buildInfo) -match 'BUILD_ID\s*=\s*"([^"]*)"')) { $state.build_id = $Matches[1] }
  $state.workshop_copies = @(Find-WorkshopMod $steamapps $Mod)
  $state.highlander = @(Find-WorkshopMod $steamapps $Chl) + @(Get-ChildItem -LiteralPath (Join-Path $GameDir "XComGame\Mods") -Directory -ErrorAction SilentlyContinue |
      Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName "$Chl.XComMod") } | ForEach-Object { $_.FullName })
  $bin = Join-Path $GameDir "Binaries\Win64"
  $versionTxt = Join-Path $bin "Version.txt"
  if ((Test-Path -LiteralPath $versionTxt) -and ((Get-Content -Raw -LiteralPath $versionTxt) -match 'Changelist:\s*(\d+)')) { $state.game_changelist = $Matches[1] }
  $acf = Join-Path $steamapps "appmanifest_268500.acf"
  if ((Test-Path -LiteralPath $acf) -and ((Get-Content -Raw -LiteralPath $acf) -match '"buildid"\s+"(\d+)"')) { $state.steam_buildid = $Matches[1] }
  if (Test-Path -LiteralPath (Join-Path $bin "XCom2.exe")) { $state.exe_sha256 = Get-Sha256 (Join-Path $bin "XCom2.exe") }
  $state.native_dll = Test-Path -LiteralPath (Join-Path $bin "scripts\WOTCCoopNative.asi")
  foreach ($name in "dinput8", "version", "winmm", "wininet", "winhttp", "dsound", "d3d9", "d3d10", "d3d11", "d3d12", "dxgi",
    "binkw64", "bink2w64", "xinput1_1", "xinput1_2", "xinput1_3", "xinput1_4", "xinput9_1_0", "xinputuap") {
    $dll = Join-Path $bin "$name.dll"
    if ((Test-Path -LiteralPath $dll) -and [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($dll)).Contains("InitializeASI")) {
      $state.native_loader = "$name.dll"
      break
    }
  }
}

if ($Check) {
  if (-not $GameDir) { Write-Host "Game:            not found; run again with -GameDir `"<...>\XCOM 2\XCom2-WarOfTheChosen`"" -ForegroundColor Red }
  else { Write-Host "Game:            $GameDir" }
  Write-Host "Game build:      changelist $($state.game_changelist) (Version.txt), Steam build $($state.steam_buildid)"
  Write-Host "XCom2.exe:       SHA-256 $($state.exe_sha256)"
  if ($state.build_id) { Write-Host "Mod build id:    $($state.build_id)" } else { Write-Host "Mod build id:    none, the mod is not in XComGame\Mods" -ForegroundColor Red }
  Write-Host "ActiveMods:      $($state.active_mods -join ', ')"
  if (@($state.highlander).Count -gt 0) { Write-Host "Highlander:      $(@($state.highlander)[0])" }
  else { Write-Host "Highlander:      MISSING: subscribe to Workshop item 1134256495" -ForegroundColor Red }
  foreach ($copy in $state.workshop_copies) {
    Write-Host "WARNING: a Workshop copy of the mod is in $copy. Unsubscribe from it or uninstall the GitHub copy; with both the game may load either." -ForegroundColor Yellow
  }
  Write-Host "Native DLL:      $(if ($state.native_dll) { 'Binaries\Win64\scripts\WOTCCoopNative.asi' } else { 'missing' }), loader $(if ($state.native_loader) { $state.native_loader } else { 'missing' })"
  Write-Host "Native status:   $(if ($state.native_status) { $state.native_status } else { 'no status line in Launch.log' })"
  return
}

$Marks = Split-List $Marks

$since = (Get-Date).AddHours(-$Hours)
# zip entry name -> source file
$pick = [ordered]@{}
function Add-Pick([string]$entry, [IO.FileInfo]$file) { $pick[$entry] = $file.FullName }
# zip entry name -> text the script made
$texts = [ordered]@{}
$coopLogs = Join-Path $MyGamesDir "XComGame\CoopLogs"
foreach ($file in Get-ChildItem -LiteralPath $coopLogs -File -Recurse -ErrorAction SilentlyContinue) {
  Add-Pick ("CoopLogs/" + $file.FullName.Substring($coopLogs.Length + 1).Replace('\', '/')) $file
}
if (Test-Path -LiteralPath $launch) {
  Add-Pick "Logs/Launch.log" (Get-Item -LiteralPath $launch)
  $guests = Get-GuestLogs (Read-SharedText $launch)
  foreach ($name in $guests.Keys) { $texts["Logs/$name"] = $guests[$name] }
}
foreach ($file in Get-ChildItem -LiteralPath $logs -Filter "Launch-backup-*.log" -File -ErrorAction SilentlyContinue) {
  if ($file.LastWriteTime -ge $since) { Add-Pick "Logs/$($file.Name)" $file }
}
foreach ($dir in Get-ChildItem -LiteralPath $logs -Filter "XCom-*-Crash" -Directory -ErrorAction SilentlyContinue) {
  if ($dir.LastWriteTime -lt $since) { continue }
  foreach ($file in Get-ChildItem -LiteralPath $dir.FullName -File -Recurse) { Add-Pick ("Logs/$($dir.Name)/" + $file.FullName.Substring($dir.FullName.Length + 1).Replace('\', '/')) $file }
}
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $logs "WOTCCoopNative") -File -ErrorAction SilentlyContinue) { Add-Pick "Logs/WOTCCoopNative/$($file.Name)" $file }
foreach ($file in Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA "CrashDumps") -Filter "XCom2.exe*.dmp" -File -ErrorAction SilentlyContinue) {
  if ($file.LastWriteTime -ge $since) { Add-Pick "CrashDumps/$($file.Name)" $file }
}
foreach ($file in Get-ChildItem -LiteralPath $config -File -ErrorAction SilentlyContinue) {
  if ($file.Name -eq "XComModOptions.ini" -or $file.Name -like "XComCoop*.ini") { Add-Pick "Config/$($file.Name)" $file }
}
foreach ($name in Split-List $Saves) {
  foreach ($file in Get-ChildItem -LiteralPath (Join-Path $MyGamesDir "XComGame\SaveData") -Filter "save_$name" -File -ErrorAction SilentlyContinue) {
    Add-Pick "SaveData/$($file.Name)" $file
  }
}

$windows = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
$gpu = @()
try { $gpu = @(Get-CimInstance Win32_VideoController | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" }) } catch { $gpu = @("unknown: $($_.Exception.Message)") }
$now = Get-Date
$manifest = [ordered]@{
  collected = $now.ToString("yyyy-MM-ddTHH:mm:sszzz")
  marks = @($Marks)
  windows = "$($windows.ProductName) $($windows.DisplayVersion) build $($windows.CurrentBuild).$($windows.UBR)"
  gpu = $gpu
}
foreach ($key in $state.Keys) { $manifest[$key] = $state[$key] }
$manifest.files = @($pick.Keys) + @($texts.Keys)

if (-not $Out) { $Out = Join-Path ([Environment]::GetFolderPath("Desktop")) ("WOTCCoop-logs-" + $now.ToString("yyyyMMdd-HHmmss") + ".zip") }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Force }
$zip = [IO.Compression.ZipFile]::Open($Out, "Create")
try {
  foreach ($entry in $pick.Keys) {
    # Shared read: the game keeps Launch.log open while it runs
    $source = [IO.File]::Open($pick[$entry], "Open", "Read", "ReadWrite")
    try {
      $target = $zip.CreateEntry($entry).Open()
      try { $source.CopyTo($target) } finally { $target.Dispose() }
    } finally { $source.Dispose() }
  }
  foreach ($entry in $texts.Keys) {
    $writer = New-Object IO.StreamWriter ($zip.CreateEntry($entry).Open()), (New-Object Text.UTF8Encoding $false)
    try { $writer.Write($texts[$entry]) } finally { $writer.Dispose() }
  }
  $writer = New-Object IO.StreamWriter ($zip.CreateEntry("manifest.json").Open()), (New-Object Text.UTF8Encoding $false)
  try { $writer.Write(($manifest | ConvertTo-Json -Depth 4)) } finally { $writer.Dispose() }
} finally { $zip.Dispose() }
$sessions = @(Get-ChildItem -LiteralPath $coopLogs -Directory -ErrorAction SilentlyContinue).Count
Write-Host "Wrote $Out ($($pick.Count + $texts.Count) files, $sessions co-op game(s) from CoopLogs). Send this file with your bug report."
