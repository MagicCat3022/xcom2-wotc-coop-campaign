# Check the development environment before a build or a test run. Prints PASS/FAIL per check
# and exits 1 on any failure. Env as for build_mod.ps1, plus SYSINTERNALS_HANDLE (handle64.exe).
$ErrorActionPreference = "Stop"
$failed = 0
function Check([string]$name, [bool]$ok, [string]$detail = "") {
  Write-Host ("{0} {1}{2}" -f $(if ($ok) { "PASS" } else { "FAIL" }), $name, $(if ($detail) { ": $detail" }))
  if (-not $ok) { $script:failed++ }
}

Check "PowerShell 7+" ($PSVersionTable.PSVersion.Major -ge 7) "$($PSVersionTable.PSVersion)"
foreach ($c in "git", "python") { Check "$c on PATH" ([bool](Get-Command $c -ErrorAction SilentlyContinue)) }

$sdk = $env:XCOM2_SDK
Check "XCOM2_SDK set" ([bool]$sdk) "$sdk"
if ($sdk) {
  Check "SDK compiler" (Test-Path "$sdk\Binaries\Win64\XComGame.com")
  Check "SDK script source" (Test-Path "$sdk\Development\SrcOrig\XComGame")
}

$handle = if ($env:SYSINTERNALS_HANDLE) { $env:SYSINTERNALS_HANDLE } else { "$env:COOP_WORKSPACE\tools\sysinternals\handle\handle64.exe" }
Check "handle64" (Test-Path $handle) $handle

$root = $env:COOP_WORKSPACE
Check "COOP_WORKSPACE set" ([bool]$root -and (Test-Path $root)) "$root"
if (-not $root -or -not (Test-Path $root)) { exit 1 }
$root = (Resolve-Path $root).Path
Check "workspace outside Steam libraries" ($root -notmatch '\\steamapps(\\|$)') $root

# clean-reference must match the manifest setup_lab.ps1 wrote: a game write through a hard link shows here
$ref = Join-Path $root "clean-reference"
$manifest = Join-Path $root "clean-reference.manifest.tsv"
if ((Test-Path $ref) -and (Test-Path $manifest)) {
  $want = @{}
  foreach ($l in [IO.File]::ReadLines($manifest)) { $p = $l.Split("`t"); $want[$p[0]] = "$($p[1])`t$($p[2])" }
  $diff = [Collections.Generic.List[string]]::new()
  $matched = 0
  foreach ($f in Get-ChildItem $ref -Recurse -File) {
    $rel = $f.FullName.Substring($ref.Length + 1)
    if (-not $want.ContainsKey($rel)) { $diff.Add("added $rel"); continue }
    $matched++
    if ($want[$rel] -ne "$($f.Length)`t$($f.LastWriteTimeUtc.Ticks)") { $diff.Add("changed $rel") }
  }
  if ($matched -ne $want.Count) { $diff.Add("$($want.Count - $matched) removed") }
  Check "clean-reference unchanged" ($diff.Count -eq 0) $(if ($diff.Count) { ($diff | Select-Object -First 5) -join "; " } else { "$matched files" })
} else {
  Check "clean-reference and manifest" $false "run tools\setup_lab.ps1"
}

$refDrive = [IO.Path]::GetPathRoot($ref)
foreach ($n in "test-install", "test-install-b", "test-install-c", "test-install-d") {
  $dir = Join-Path $root $n
  if (-not (Test-Path $dir)) {
    if ($n -in "test-install", "test-install-b") { Check $n $false "missing; run tools\setup_lab.ps1" }
    continue
  }
  Check "$n game exe" (Test-Path "$dir\XCom2-WarOfTheChosen\Binaries\Win64\XCom2.exe")
  Check "$n on the clean-reference volume" ([IO.Path]::GetPathRoot($dir) -eq $refDrive)
  $linked = Get-ChildItem $dir -Recurse -File -Include *.ini, *.XComMod -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\(Config|Mods)\\' -and $_.LinkType -eq "HardLink" }
  Check "$n Config and Mods not hard-linked" (-not $linked) $(if ($linked) { "$(@($linked).Count) files, e.g. $(@($linked)[0].FullName)" })
}

$running = @(Get-Process XCom2 -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$root\*" })
Check "no test copy running" ($running.Count -eq 0) $(if ($running.Count) { "pids $($running.Id -join ',')" })

if ($failed) { Write-Host "=== $failed check(s) failed ==="; exit 1 }
Write-Host "=== preflight OK ==="
