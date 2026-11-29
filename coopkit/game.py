"""Start, script and stop test copies of the game.

The game refuses a second instance while another holds the mutex "UnrealEngine3_<n>". Every copy started here
has that handle closed inside it right after start (same user, no admin), under a machine-wide launch lock, so
any number of copies from any runner can start one after the other.
"""
import ctypes
import os
import re
import shutil
import subprocess
import time
from ctypes import wintypes as w
from pathlib import Path

from coopkit import desktop
from coopkit.lab import MOD, Copy, lock, workspace

# no -log: it opens a console window, and Launch.log is written without it. No -nosound: without an audio device
# UINarrativeMgr.FinishConversation0 hits a None AudioComponent, the conversation never ends, and the next
# X2Action_PlayNarrative stalls the visualizer (the host's turn never comes). The desktop helper mutes each copy.
ARGS = ["-allowconsole", "-nohomedir", "-windowed", "ResX=960", "ResY=540", "-nostartupmovies"]
# handle64 with a name filter prints "XCom2.exe  pid: 123  type: <Unknown type>  2F4: \Sessions\1\...\UnrealEngine3_8"
MUTEX = re.compile(r"\s([0-9A-F]+):\s+\\\S*\\UnrealEngine3_\d+", re.I)
# [SystemSettings] of each copy's XComEngine.ini: lowest textures, shadows and post effects, to cut the copy's memory;
# the tests check game logic, not rendering
LOW_GRAPHICS = {
    "TextureLODBias": "2", "DetailMode": "0", "DecalDetailMode": "0", "MaxAnisotropy": "1", "FXAAQuality": "0",
    "DynamicShadows": "False", "LightEnvironmentShadows": "False", "bAllowWholeSceneDominantShadows": "False",
    "MaxShadowResolution": "512", "MaxWholeSceneDominantShadowResolution": "512", "SSAO": "False",
    "AmbientOcclusion": "False", "ScreenSpaceReflections": "False", "DepthOfField": "False", "Bloom": "False",
    "MotionBlur": "False",
}

_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_k32.OpenProcess.restype = w.HANDLE
_k32.OpenProcess.argtypes = [w.DWORD, w.BOOL, w.DWORD]
_k32.DuplicateHandle.argtypes = [w.HANDLE, w.HANDLE, w.HANDLE, ctypes.POINTER(w.HANDLE), w.DWORD, w.BOOL, w.DWORD]
_k32.CloseHandle.argtypes = [w.HANDLE]
PROCESS_DUP_HANDLE, DUPLICATE_CLOSE_SOURCE = 0x40, 0x1


class ExitedAtStart(RuntimeError):
    """The game process ended before it took its single-instance mutex."""


def _handle_exe() -> str:
    return os.environ.get("SYSINTERNALS_HANDLE") or str(workspace() / "tools" / "sysinternals" / "handle" / "handle64.exe")


def _close_remote_handle(pid: int, handle: int) -> None:
    proc = _k32.OpenProcess(PROCESS_DUP_HANDLE, False, pid)
    if not proc:
        raise OSError(f"OpenProcess({pid}) failed: {ctypes.get_last_error()}")
    try:
        if not _k32.DuplicateHandle(proc, w.HANDLE(handle), None, None, 0, False, DUPLICATE_CLOSE_SOURCE):
            raise OSError(f"closing handle {handle:#x} in {pid} failed: {ctypes.get_last_error()}")
    finally:
        _k32.CloseHandle(proc)


def replace_file(path: Path, text: str) -> None:
    """Write a new file in place of `path`. Unlinking first keeps a write from going through a hard link."""
    path.unlink(missing_ok=True)
    path.write_bytes(text.replace("\r\n", "\n").replace("\n", "\r\n").encode("ascii"))


def set_ini_keys(path: Path, section: str, keys: dict[str, str]) -> None:
    """Set existing keys of one ini section; a key the section lacks is added at its end."""
    lines = path.read_text(encoding="ascii").splitlines()
    start = lines.index(f"[{section}]")
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))
    missing = dict(keys)
    for i in range(start + 1, end):
        name = lines[i].split("=", 1)[0]
        if name in missing:
            lines[i] = f"{name}={missing.pop(name)}"
    lines[end:end] = [f"{k}={v}" for k, v in missing.items()]
    replace_file(path, "\n".join(lines) + "\n")


EXTRA_MOD_PREFIX = "CoopDummy"


def prepare(copy: Copy, mod_package: Path, steps: list[str], cutscenes: bool, extra_mods: list[str] = ()) -> None:
    """Install the mod package, make it the only active mod besides extra_mods, and give the harness its steps.
    cutscenes: see write_steps. extra_mods: names starting with EXTRA_MOD_PREFIX of empty mods installed and active
    as well."""
    if copy.mod.exists():
        shutil.rmtree(copy.mod)
    shutil.copytree(mod_package, copy.mod)
    remove_extra_mods(copy)
    for name in extra_mods:
        if not name.startswith(EXTRA_MOD_PREFIX):
            raise ValueError(f"an extra mod's name starts with {EXTRA_MOD_PREFIX}: {name}")
        folder = copy.mod.parent / name
        folder.mkdir()
        replace_file(folder / f"{name}.XComMod",
                     f"[mod]\npublishedFileId=0\nTitle={name}\nDescription=Empty lab test mod.\nRequiresXPACK=true\n")
    # the game regenerates XComModOptions.ini from DefaultModOptions.ini
    active = "".join(f"ActiveMods={m}\n" for m in [MOD, *extra_mods])
    replace_file(copy.game / "Config" / "DefaultModOptions.ini", f"[Engine.XComModOptions]\n{active}")
    (copy.game / "Config" / "XComModOptions.ini").unlink(missing_ok=True)
    write_steps(copy, steps, cutscenes)
    set_ini_keys(copy.game / "Config" / "XComEngine.ini", "SystemSettings", LOW_GRAPHICS)


def remove_extra_mods(copy: Copy) -> None:
    for folder in copy.mod.parent.glob(f"{EXTRA_MOD_PREFIX}*"):
        shutil.rmtree(folder)


def write_steps(copy: Copy, steps: list[str], cutscenes: bool) -> None:
    """steps: "delay|command" lines; a command starting with '@' is a harness command, any other a console command.
    cutscenes: the copy plays the game's cutscenes; otherwise its harness skips them (CoopCutsceneSkip)."""
    lines = [f"[{MOD}.CoopHarness]", f'InstanceTag="{copy.tag}"', f"bSkipCutscenes={str(not cutscenes).lower()}"]
    for step in steps:
        delay, cmd = step.split("|", 1)
        float(delay)
        if '"' in cmd:
            raise ValueError(f"a harness step cannot hold a double quote: {step}")
        lines.append(f'.Steps=(Delay={delay},Cmd="{cmd}")')
    replace_file(copy.mod / "Config" / "XComCoopHarness.ini", "\n".join(lines) + "\n")
    (copy.game / "Config" / "XComCoopHarness.ini").unlink(missing_ok=True)
    copy.log.unlink(missing_ok=True)


def start(copy: Copy) -> subprocess.Popen:
    with lock("launch"):
        proc = subprocess.Popen([str(copy.bin / "XCom2.exe"), *ARGS, f"-coopTag={copy.tag}"], cwd=copy.bin)
        desktop.tame(proc.pid, copy.slot)
        try:
            deadline = time.monotonic() + 60
            while time.monotonic() < deadline:
                time.sleep(1)
                if proc.poll() is not None:
                    raise ExitedAtStart(f"{copy.tag} exited at start with code {proc.returncode}")
                out = subprocess.run(
                    [_handle_exe(), "-accepteula", "-nobanner", "-a", "-p", str(proc.pid), "UnrealEngine3_"],
                    capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW,
                ).stdout
                m = MUTEX.search(out)
                if m:
                    _close_remote_handle(proc.pid, int(m.group(1), 16))
                    return proc
            raise RuntimeError(f"{copy.tag}: no UnrealEngine3 mutex within 60 s")
        except BaseException:
            stop(proc)
            raise


def stop(proc: subprocess.Popen) -> None:
    if proc.poll() is None:
        proc.kill()
        proc.wait(30)


def read_log(copy: Copy) -> str:
    try:
        return copy.log.read_bytes().decode("utf-8", errors="replace")
    except FileNotFoundError:
        return ""
