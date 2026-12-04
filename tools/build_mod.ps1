# Build the mod into OutDir (default: <repo>\.build\Mods\WOTCCoopCampaign). Never builds into a game install;
# the test runner (coopkit) copies the package into the test copies it leases.
# Env: XCOM2_SDK = "...\XCOM 2 War of the Chosen SDK"; COOP_WORKSPACE (holds locks\ and test-install).
# The build compiles inside the SDK (Development\Src, XComGame\Script, XComGame\Mods), so one build runs at a
# time on this PC: the build waits for locks\sdk.lock. Each compiler process closes the game's single-instance mutex right
# after it starts (tools\sdk_mutex.ps1, under locks\mutex.lock), so a lab game start does not wait for the build.
# Each build writes the build id of the mod's source (build_id.ps1) into the copies of CoopBuildInfo.uc that the SDK
# compiles and ships (.scripts\build.ps1); the repo's CoopBuildInfo.uc keeps "unstamped".
# -ScriptTests builds the script test project instead (tests\script\WOTCCoopScriptTests, compiled with the mod's
# source) into OutDir\WOTCCoopScriptTests, and copies every script package of the SDK into its Script folder
# while the lock is held: coopkit.scriptunit runs the tests on that copy, never on the SDK's shared packages.
param([string]$Config = "default", [string]$OutDir = "", [switch]$ScriptTests)
$ErrorActionPreference = "Stop"
if (-not $env:XCOM2_SDK -or -not $env:COOP_WORKSPACE) { throw "set XCOM2_SDK and COOP_WORKSPACE" }
$repo = Split-Path $PSScriptRoot -Parent
if (-not $OutDir) { $OutDir = "$repo\.build\Mods" }
New-Item -ItemType Directory -Force $OutDir, "$env:COOP_WORKSPACE\locks" | Out-Null

$lockPath = "$env:COOP_WORKSPACE\locks\sdk.lock"
$lock = $null
$by = (Get-Date).AddMinutes(15)
while (-not $lock) {
  try { $lock = [IO.File]::Open($lockPath, "OpenOrCreate", "ReadWrite", "None") }
  catch [IO.IOException] {
    if ((Get-Date) -gt $by) { throw "SDK lock still held after 15 minutes: $lockPath" }
    Start-Sleep -Milliseconds 500
  }
}
try {
  # X2ModBuildCommon installs into $env:X2MBC_MODS_ROOT; -gamePath only has to exist (no asset cooking here).
  $env:X2MBC_MODS_ROOT = (Resolve-Path $OutDir).Path
  # X2ModBuildCommon needs Windows PowerShell 5.1: under PowerShell 7 its package list holds full
  # paths (DirectoryInfo.ToString), and the copy of the compiled .u files fails.
  $common = @("-sdkPath", $env:XCOM2_SDK, "-gamePath", "$env:COOP_WORKSPACE\clean-reference\XCom2-WarOfTheChosen", "-config", $Config)
  if ($ScriptTests) {
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass `
      -File "$repo\.scripts\build.ps1" -srcDirectory "$repo\tests\script" @common -mod WOTCCoopScriptTests `
      -include "$repo\WOTCCoopCampaign\Src"
    if ($LASTEXITCODE -ne 0) { throw "build failed ($LASTEXITCODE)" }
    Copy-Item "$env:XCOM2_SDK\XComGame\Script\*.u" "$OutDir\WOTCCoopScriptTests\Script" -Force
    # the SDK keeps the mod's packages only, as after a build of the mod
    Remove-Item -Recurse -Force "$env:XCOM2_SDK\XComGame\Script\WOTCCoopScriptTests.u", "$env:XCOM2_SDK\XComGame\Mods\WOTCCoopScriptTests",
      "$env:XCOM2_SDK\Development\Src\WOTCCoopScriptTests" -ErrorAction SilentlyContinue
  } else {
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass `
      -File "$repo\.scripts\build.ps1" -srcDirectory $repo @common
    if ($LASTEXITCODE -ne 0) { throw "build failed ($LASTEXITCODE)" }
  }
} finally {
  $lock.Dispose()
}
