# Builds the release zip .build\release\WOTCCoopCampaign-<Tag>.zip:
#   WOTCCoopCampaign\                 the mod package (build_mod.ps1)
#   Native\WOTCCoopNative.asi, .ini    the native DLL (-NativeDir, else tools\build_native.ps1)
#   Native\dinput8.dll                 Ultimate ASI Loader, downloaded from the pinned URL and checked against its SHA-256
#   Native\UltimateASILoader-LICENSE.txt, Native\native_pins.json
#   install.ps1, install.cmd, collect_logs.ps1
#   SHA256SUMS.txt                     a SHA-256 for every other file (sha256sum format), which install.ps1 checks
# The DLL's .pdb goes beside the zip as WOTCCoopNative-<Tag>.pdb, for reading crash dumps; players do not need it.
# Env as build_mod.ps1 (XCOM2_SDK, COOP_WORKSPACE).
param(
  [Parameter(Mandatory)][string]$Tag,
  # a folder that holds WOTCCoopNative.asi, .ini and .pdb, instead of building the DLL here
  [string]$NativeDir = ""
)
$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot -Parent
$out = "$repo\.build\release"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
$stage = "$out\stage"

function Get-Sha256([string]$path) {
  $stream = [IO.File]::OpenRead($path)
  try { return ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($stream)) -replace '-', '').ToLowerInvariant() }
  finally { $stream.Dispose() }
}

if (-not $NativeDir) {
  $buildNative = "$PSScriptRoot\build_native.ps1"
  if (-not (Test-Path $buildNative)) { throw "tools\build_native.ps1 is missing: pass -NativeDir <folder with WOTCCoopNative.asi and .ini>." }
  $NativeDir = "$out\native"
  & $buildNative -OutDir $NativeDir
}
foreach ($name in "WOTCCoopNative.asi", "WOTCCoopNative.ini") {
  if (-not (Test-Path (Join-Path $NativeDir $name))) { throw "$NativeDir has no $name." }
}

& "$PSScriptRoot\build_mod.ps1" -OutDir "$out\Mods"
New-Item -ItemType Directory "$stage\Native" | Out-Null
Copy-Item -Recurse "$out\Mods\WOTCCoopCampaign" "$stage\WOTCCoopCampaign"
Copy-Item "$repo\install.ps1", "$repo\install.cmd", "$PSScriptRoot\collect_logs.ps1" $stage
Copy-Item (Join-Path $NativeDir "WOTCCoopNative.asi"), (Join-Path $NativeDir "WOTCCoopNative.ini") "$stage\Native"
Copy-Item "$PSScriptRoot\native_pins.json" "$stage\Native"

# Ultimate ASI Loader: the pinned download (a zip whose member ual.file is the DLL, or the DLL itself)
$ual = (Get-Content -Raw "$PSScriptRoot\native_pins.json" | ConvertFrom-Json).ual
if ($ual.url -notmatch '^https://github\.com/([^/]+/[^/]+)/releases/download/') { throw "native_pins.json ual.url is not a GitHub release download: $($ual.url)" }
$ualRepo = $Matches[1]
$download = "$out\ual-download"
New-Item -ItemType Directory $download | Out-Null
$file = Join-Path $download ([IO.Path]::GetFileName($ual.url))
Invoke-WebRequest $ual.url -OutFile $file -UseBasicParsing
$got = Get-Sha256 $file
if ($got -ne $ual.sha256) { throw "$($ual.url) has SHA-256 $got, native_pins.json pins $($ual.sha256)." }
if ($file.EndsWith(".zip")) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [IO.Compression.ZipFile]::OpenRead($file)
  try {
    $entry = $zip.Entries | Where-Object { $_.FullName -eq $ual.file } | Select-Object -First 1
    if (-not $entry) { throw "$($ual.url) has no $($ual.file)." }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, "$stage\Native\dinput8.dll")
  } finally { $zip.Dispose() }
} else {
  Copy-Item $file "$stage\Native\dinput8.dll"
}
Invoke-WebRequest "https://raw.githubusercontent.com/$ualRepo/$($ual.version)/license" -OutFile "$stage\Native\UltimateASILoader-LICENSE.txt" -UseBasicParsing

$root = (Resolve-Path $stage).Path + "\"
$sums = Get-ChildItem $stage -Recurse -File | Sort-Object FullName | ForEach-Object {
  "$(Get-Sha256 $_.FullName)  $($_.FullName.Substring($root.Length).Replace('\', '/'))"
}
[IO.File]::WriteAllText("$stage\SHA256SUMS.txt", (($sums -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
Compress-Archive -Path "$stage\*" -DestinationPath "$out\WOTCCoopCampaign-$Tag.zip"
$pdb = Join-Path $NativeDir "WOTCCoopNative.pdb"
if (Test-Path $pdb) { Copy-Item $pdb "$out\WOTCCoopNative-$Tag.pdb" }
Remove-Item -Recurse -Force $download
Write-Host "$out\WOTCCoopCampaign-$Tag.zip"
