# Prints the build id of a mod source folder (default <repo>\WOTCCoopCampaign): the first 8 hex digits of a SHA-256
# over every file in it, by path relative to the folder and by content. Two builds of the same source get the same id;
# a change to any file gives a new one. build_mod.ps1 writes the id into the package (CoopBuildInfo.BUILD_ID), and
# CoopModCheck refuses a partner whose id differs.
param([string]$Source = "")
$ErrorActionPreference = "Stop"
if (-not $Source) { $Source = Join-Path (Split-Path $PSScriptRoot -Parent) "WOTCCoopCampaign" }
$root = (Resolve-Path -LiteralPath $Source).Path.TrimEnd("\") + "\"
[string[]]$files = Get-ChildItem -LiteralPath $root -Recurse -File -Force |
  ForEach-Object { $_.FullName.Substring($root.Length).Replace("\", "/") }
[Array]::Sort($files, [StringComparer]::Ordinal)
$sha = [Security.Cryptography.SHA256]::Create()
$manifest = foreach ($file in $files) {
  [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes((Join-Path $root $file)))).Replace("-", "") + " " + $file
}
$digest = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($manifest -join "`n")))
[BitConverter]::ToString($digest).Replace("-", "").Substring(0, 8).ToLowerInvariant()
