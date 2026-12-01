# Builds the release zip .build\release\WOTCCoopCampaign-<Tag>.zip: the mod package, install.ps1 and install.cmd.
# Env as build_mod.ps1 (XCOM2_SDK, COOP_WORKSPACE).
param([Parameter(Mandatory)][string]$Tag)
$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot -Parent
$out = "$repo\.build\release"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
$stage = "$out\stage"
& "$PSScriptRoot\build_mod.ps1" -OutDir "$out\Mods"
New-Item -ItemType Directory $stage | Out-Null
Copy-Item -Recurse "$out\Mods\WOTCCoopCampaign" "$stage\WOTCCoopCampaign"
Copy-Item "$repo\install.ps1", "$repo\install.cmd" $stage
Compress-Archive -Path "$stage\*" -DestinationPath "$out\WOTCCoopCampaign-$Tag.zip"
Write-Host "$out\WOTCCoopCampaign-$Tag.zip"
