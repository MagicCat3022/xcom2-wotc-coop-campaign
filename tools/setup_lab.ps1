# Create the test copies of the game under COOP_WORKSPACE (never touches the install you play).
#   clean-reference : a full copy of the game, made once from -GamePath and never written again
#   test-install, test-install-b, -c, -d : hard-link clones of clean-reference (hardlink_clone.py)
# Writes clean-reference.manifest.tsv (path, size, write time); preflight.ps1 checks it.
# -NativeLoader: each copy gets Ultimate ASI Loader as Binaries\Win64\dinput8.dll (the release zip of
# tools\native_pins.json, checked by its SHA-256 and kept in <workspace>\native), so its game loads
# Binaries\Win64\scripts\WOTCCoopNative.asi at its start, as a player's game does. coopkit.game.prepare then puts each
# run's lab build of the DLL there, and coopkit.game.start no longer loads the DLL into the running game.
# -NoNativeLoader takes the loader and the DLL out of each copy again.
# Usage: tools\setup_lab.ps1 [-GamePath "<Steam>\steamapps\common\XCOM 2"] [-Instances 2] [-NativeLoader|-NoNativeLoader]
param(
  [string]$GamePath = "${env:ProgramFiles(x86)}\Steam\steamapps\common\XCOM 2",
  [ValidateRange(1, 4)][int]$Instances = 2,
  [switch]$NativeLoader,
  [switch]$NoNativeLoader
)
$ErrorActionPreference = "Stop"
$root = $env:COOP_WORKSPACE
if (-not $root) { throw "set COOP_WORKSPACE" }
$ref = Join-Path $root "clean-reference"
$manifest = Join-Path $root "clean-reference.manifest.tsv"

if (-not (Test-Path $ref)) {
  if (-not (Test-Path "$GamePath\XCom2-WarOfTheChosen\Binaries\Win64\XCom2.exe")) { throw "no WotC install at $GamePath" }
  robocopy $GamePath $ref /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /MT:16 /NFL /NDL /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
}
if (-not (Test-Path $manifest)) {
  Get-ChildItem $ref -Recurse -File | ForEach-Object {
    "{0}`t{1}`t{2}" -f $_.FullName.Substring($ref.Length + 1), $_.Length, $_.LastWriteTimeUtc.Ticks
  } | Set-Content $manifest -Encoding utf8
}
$names = @("test-install", "test-install-b", "test-install-c", "test-install-d")[0..($Instances - 1)]
foreach ($n in $names) {
  $dst = Join-Path $root $n
  if (Test-Path $dst) { Write-Host "$n exists"; continue }
  Write-Host "$n`: $(python -I "$PSScriptRoot\hardlink_clone.py" $ref $dst)"
}

if ($NativeLoader -or $NoNativeLoader) {
  $ual = (Get-Content -Raw "$PSScriptRoot\native_pins.json" | ConvertFrom-Json).ual
  $loader = $null
  if ($NativeLoader) {
    $cache = New-Item -ItemType Directory -Force (Join-Path $root "native")
    $zip = Join-Path $cache (Split-Path $ual.url -Leaf)
    if (-not (Test-Path $zip)) { Invoke-WebRequest $ual.url -OutFile $zip -UseBasicParsing }
    $sha = (Get-FileHash $zip -Algorithm SHA256).Hash
    if ($sha -ne $ual.sha256) { Remove-Item $zip; throw "$zip has SHA-256 $sha, not the pinned $($ual.sha256)" }
    $loader = Join-Path $cache "$($ual.version)-$($ual.file)"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
      $entry = $archive.Entries | Where-Object { $_.Name -eq $ual.file } | Select-Object -First 1
      if (-not $entry) { throw "$zip holds no $($ual.file)" }
      [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $loader, $true)
    } finally { $archive.Dispose() }
  }
  foreach ($n in $names) {
    $bin = Join-Path $root "$n\XCom2-WarOfTheChosen\Binaries\Win64"
    if (-not (Test-Path $bin)) { continue }
    # a copy's own new files, never hard links to clean-reference
    Remove-Item -Force -ErrorAction SilentlyContinue "$bin\$($ual.file)", "$bin\scripts\WOTCCoopNative.asi",
      "$bin\scripts\WOTCCoopNative.ini"
    if ($loader) {
      Copy-Item $loader "$bin\$($ual.file)"
      New-Item -ItemType Directory -Force "$bin\scripts" | Out-Null
      Write-Host "$n`: Ultimate ASI Loader $($ual.version) as $($ual.file)"
    } else {
      Write-Host "$n`: no native loader"
    }
  }
}
