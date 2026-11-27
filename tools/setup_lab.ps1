# Create the test copies of the game under COOP_WORKSPACE (never touches the install you play).
#   clean-reference : a full copy of the game, made once from -GamePath and never written again
#   test-install, test-install-b, -c, -d : hard-link clones of clean-reference (hardlink_clone.py)
# Writes clean-reference.manifest.tsv (path, size, write time); preflight.ps1 checks it.
# Usage: tools\setup_lab.ps1 [-GamePath "<Steam>\steamapps\common\XCOM 2"] [-Instances 2]
param(
  [string]$GamePath = "${env:ProgramFiles(x86)}\Steam\steamapps\common\XCOM 2",
  [ValidateRange(1, 4)][int]$Instances = 2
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
