# Start-EngineProcess: starts a process of the SDK's engine (XComGame.com make, a commandlet, the editor) without letting
# it hold the game's single-instance mutex "UnrealEngine3_8" for its whole run. The mutex makes XCom2.exe exit at start
# (and a second engine process too), so a lab game start would otherwise wait for a whole build (coopkit.game).
# The process starts under locks\mutex.lock, which every lab game start takes too (coopkit.game.start), and the lock is
# held until the engine's handle of the mutex is closed (a few seconds); the engine does not use the mutex again.
# Same as coopkit.game.release_mutex: handle64.exe ($env:SYSINTERNALS_HANDLE) finds the handle, DuplicateHandle with
# DUPLICATE_CLOSE_SOURCE closes it inside the process (same user, no admin).
# Without handle64 the lock stays held until the process ends, as a build held the SDK lock before.
# Windows PowerShell 5.1 (X2ModBuildCommon runs there); .scripts\build.ps1 sets $global:StartEditorProcess to this.
if (-not ("SdkMutex" -as [type])) {
  Add-Type -TypeDefinition @"
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
public static class SdkMutex {
  [DllImport("kernel32.dll", SetLastError = true)]
  static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
  [DllImport("kernel32.dll", SetLastError = true)]
  static extern bool DuplicateHandle(IntPtr sourceProcess, IntPtr sourceHandle, IntPtr targetProcess, IntPtr target,
                                     uint access, bool inherit, uint options);
  [DllImport("kernel32.dll")]
  static extern bool CloseHandle(IntPtr handle);
  public static void CloseRemote(uint pid, long handle) {
    IntPtr process = OpenProcess(0x40, false, pid);   // PROCESS_DUP_HANDLE
    if (process == IntPtr.Zero) throw new Win32Exception();
    try {
      // DUPLICATE_CLOSE_SOURCE: no target, the source handle closes
      if (!DuplicateHandle(process, new IntPtr(handle), IntPtr.Zero, IntPtr.Zero, 0, false, 1)) throw new Win32Exception();
    } finally { CloseHandle(process); }
  }
}
"@
}

function Start-EngineProcess {
  param([System.Diagnostics.Process] $process)
  $lockPath = "$env:COOP_WORKSPACE\locks\mutex.lock"
  $by = (Get-Date).AddMinutes(10)
  $lock = $null
  while (-not $lock) {
    try { $lock = [IO.File]::Open($lockPath, "OpenOrCreate", "ReadWrite", "None") }
    catch [IO.IOException] {
      if ((Get-Date) -gt $by) { throw "mutex lock still held after 10 minutes: $lockPath" }
      Start-Sleep -Milliseconds 100
    }
  }
  try {
    $process.Start() | Out-Null
    $process.BeginOutputReadLine()
    $process.BeginErrorReadLine()
    $handle = if ($env:SYSINTERNALS_HANDLE) { $env:SYSINTERNALS_HANDLE } else { "$env:COOP_WORKSPACE\tools\sysinternals\handle\handle64.exe" }
    if (-not (Test-Path $handle)) {
      Write-Warning "handle64.exe not found (set SYSINTERNALS_HANDLE): the mutex lock stays held until the engine ends"
      while (-not $process.HasExited) { Start-Sleep -Milliseconds 200 }
      return
    }
    $deadline = (Get-Date).AddSeconds(60)
    while ((Get-Date) -lt $deadline) {
      Start-Sleep -Milliseconds 200
      if ($process.HasExited) { return }
      # the children that can hold the mutex (XComGame.com starts XComGame.exe, behind a conhost.exe), else the process
      $holders = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($process.Id)" |
                   Where-Object { $_.Name -ne "conhost.exe" } | ForEach-Object { $_.ProcessId })
      if ($holders.Count -eq 0) { $holders = @($process.Id) }
      foreach ($owner in $holders) {
        # handle64 looks at one process (-p): without -p it asks every process for its handles' names, and a process
        # whose query blocks holds it for minutes. 30 s at most, then look again.
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $handle
        $psi.Arguments = "-accepteula -nobanner -a -p $owner UnrealEngine3_"
        $psi.RedirectStandardOutput = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $look = [System.Diagnostics.Process]::Start($psi)
        $text = $look.StandardOutput.ReadToEndAsync()
        if (-not $look.WaitForExit(30000)) { $look.Kill(); continue }
        # "XComGame.exe  pid: 123  type: Mutant  41C: \Sessions\1\BaseNamedObjects\UnrealEngine3_8"
        $found = [regex]::Match($text.Result, '\s([0-9A-Fa-f]+):\s+\\\S*\\UnrealEngine3_\d+')
        if ($found.Success) {
          [SdkMutex]::CloseRemote($owner, [Convert]::ToInt64($found.Groups[1].Value, 16))
          return
        }
      }
    }
    Write-Warning "no UnrealEngine3_8 mutex of pid $($process.Id) within 60 s: the engine keeps it until it ends"
  } catch {
    $failure = $_
    try { $process.Kill() } catch { }
    throw $failure
  } finally {
    $lock.Dispose()
  }
}
