# Build the mod's native DLL (tools\native, a Rust crate) into OutDir: WOTCCoopNative.asi, its .pdb and the default
# WOTCCoopNative.ini. Players get the three from install.ps1, in <game>\Binaries\Win64\scripts, where Ultimate ASI
# Loader loads the .asi.
# -Lab builds the lab's DLL instead: the same DLL with the cargo feature "lab" (the heap check and the net probe, which
# the lab turns on per game start; coopkit.build.build_native). A player build must not hold them: the build stops when
# the player .asi names an API or a switch only the lab uses.
# Needs cargo (the Rust toolchain, x86_64-pc-windows-msvc). Cargo builds into <repo>\.build\native (-Lab: native-lab).
param([Parameter(Mandatory)][string]$OutDir, [switch]$Lab)
$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot -Parent
$crate = "$repo\tools\native"
$target = if ($Lab) { "$repo\.build\native-lab" } else { "$repo\.build\native" }
$features = if ($Lab) { @("--features", "lab") } else { @() }
& cargo build --release --quiet --manifest-path "$crate\Cargo.toml" --target-dir $target @features
if ($LASTEXITCODE -ne 0) { throw "cargo build failed ($LASTEXITCODE)" }

$dll = "$target\release\WOTCCoopNative.dll"
if (-not $Lab) {
  $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($dll))
  foreach ($name in "CreateRemoteThread", "WriteProcessMemory", "VirtualAllocEx", "COOPHOOK") {
    if ($text.Contains($name)) { throw "the player build holds $name, which only the lab build may use: $dll" }
  }
}
New-Item -ItemType Directory -Force $OutDir | Out-Null
Copy-Item $dll "$OutDir\WOTCCoopNative.asi" -Force
Copy-Item "$target\release\WOTCCoopNative.pdb" "$OutDir\WOTCCoopNative.pdb" -Force
Copy-Item "$crate\WOTCCoopNative.ini" "$OutDir\WOTCCoopNative.ini" -Force
