# Prints the build id of a mod source folder (default <repo>\WOTCCoopCampaign): the first 8 hex digits of a SHA-256
# over its files, by path relative to the folder and by content. A file without a NUL byte counts with LF line endings,
# so a checkout with CRLF and one with LF get the same id; a file with NUL bytes (the UTF-16 .rus) counts as it is. The
# .x2proj stays out: the package does not ship it. Two builds of the same source get the same id; a change to any other
# file gives a new one. .scripts\build.ps1 writes the id into the package (CoopBuildInfo.BUILD_ID), and CoopModCheck
# refuses a partner whose id differs.
param([string]$Source = "")
$ErrorActionPreference = "Stop"
if (-not $Source) { $Source = Join-Path (Split-Path $PSScriptRoot -Parent) "WOTCCoopCampaign" }
$root = (Resolve-Path -LiteralPath $Source).Path.TrimEnd("\") + "\"
[string[]]$files = Get-ChildItem -LiteralPath $root -Recurse -File -Force | Where-Object { $_.Extension -ne ".x2proj" } |
  ForEach-Object { $_.FullName.Substring($root.Length).Replace("\", "/") }
[Array]::Sort($files, [StringComparer]::Ordinal)
$sha = [Security.Cryptography.SHA256]::Create()
$latin1 = [Text.Encoding]::GetEncoding(28591)
$manifest = foreach ($file in $files) {
  $bytes = [IO.File]::ReadAllBytes((Join-Path $root $file))
  if ([Array]::IndexOf($bytes, [byte]0) -lt 0) { $bytes = $latin1.GetBytes($latin1.GetString($bytes).Replace("`r`n", "`n")) }
  [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace("-", "") + " " + $file
}
$digest = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($manifest -join "`n")))
[BitConverter]::ToString($digest).Replace("-", "").Substring(0, 8).ToLowerInvariant()
