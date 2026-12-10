"""Start, script and stop test copies of the game.

The first thing the game does is create the mutex "UnrealEngine3_8". When that mutex already exists, the game exits
with code 1 before it opens its log (XCom2.exe WinMain, RVA 0xac04d0). Two kinds of process create it: a copy of the
game and a run of the SDK's engine (XComGame.exe: the script compiler of a mod build, the script test commandlet and
editor). The lab closes the handle inside each of them right after it starts (release_mutex; same user, no admin).
A process starts only under the machine-wide lock "mutex" (start() here, tools\\sdk_mutex.ps1 for the compiler,
coopkit.scriptunit for the commandlet), held until its handle is closed. So the mutex exists only inside that lock, any
number of copies from any runner can start one after the other, and a game start never waits for a whole build.
Game starts also take the lock "launch" (one start at a time). Builds and script test runs serialize on the SDK lock
(tools\\build_mod.ps1), which game starts do not take.
"""
import ctypes
import os
import re
import shutil
import struct
import subprocess
import time
from contextlib import suppress
from ctypes import wintypes as w
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

import psutil

from coopkit import chl, desktop
from coopkit.lab import HARNESS, MOD, Copy, LabFailure, lock, workspace

# no -log: it opens a console window, and Launch.log is written without it. No -nosound: without an audio device
# UINarrativeMgr.FinishConversation0 hits a None AudioComponent, the conversation never ends, and the next
# X2Action_PlayNarrative stalls the visualizer (the host's turn never comes). The desktop helper mutes each copy.
ARGS = ["-allowconsole", "-nohomedir", "-windowed", "-nostartupmovies"]
# with Scenario.player_menu: started as Steam starts players' games, "-review -noRedScreens" (its launch options for app
# 268500, Steam\appcache\appinfo.vdf). -review makes the main menu UIFinalShell, not the developer menu (UIShell with its
# debug buttons: XComShellPresentationLayer.EnterMainMenu, XComEngine.bReviewFlagged). With red screens off the engine
# ends a visualization action at its time-out (X2Action.TimeoutSeconds) and logs no "detected a time out" line; the
# mod logs that end (CoopTacticalRuleset.OnActionCompleted, "visualization action ended at its time-out:"), and
# runner.HANG reads it (runs 20261209-115904-test_shared_show_stall-41l_m1_2 and
# 20261209-123700-test_shared_show_stall-sbnvk3ss). The other runs keep the red screens (unless Scenario.red_screens is
# False: NO_RED_SCREENS alone): the harness closes them, the runner reads their lines, and the mod's hang recovery
# (CoopTacticalRuleset.FinishTimedOutActions) runs only on an action left running past its time-out.
NO_RED_SCREENS = "-noRedScreens"
PLAYER_MENU_ARGS = ["-review", NO_RED_SCREENS]
# the window's size: small for the lab; larger with Scenario.normal_graphics, for screenshots a person reads
# (COOP_NORMAL_SIZE, such as "1920x1080", sets that larger size)
LAB_SIZE = (960, 540)
NORMAL_SIZE = tuple(int(n) for n in os.environ.get("COOP_NORMAL_SIZE", "1280x720").split("x"))
# the pause before a step that names the default "1|": COOP_STEP_PAUSE (seconds) replaces it, so another pause is a
# lab setting, not an edit of every scenario; a step with any other delay keeps it. A step that needs a state the steps
# before it bring about (a screen, a loaded map, an open chat row) waits for that state rather than on the pause.
STEP_PAUSE = float(os.environ.get("COOP_STEP_PAUSE", "0.3"))
MUTEX_NAME = "UnrealEngine3_8"
# handle64 with a name filter prints "XCom2.exe  pid: 123  type: <Unknown type>  2F4: \Sessions\1\...\UnrealEngine3_8"
MUTEX = re.compile(r"\s([0-9A-F]+):\s+\\\S*\\UnrealEngine3_\d+", re.I)
# the longest a handle64 look at one process takes before the start looks again
HANDLE_SECONDS = 30
# how long a start waits for a holder outside the lab's locks (a compile by hand, XCOM 2 started from Steam) to let go
# of the mutex
MUTEX_WAIT_SECONDS = 300
# how often a start looks for the mutex that its new game creates: the next copy starts once it is closed
MUTEX_POLL_SECONDS = 0.2
# the mod's native DLL in a copy (tools\native): with Ultimate ASI Loader in the copy as Binaries\Win64\dinput8.dll
# (tools\setup_lab.ps1 -NativeLoader), the game loads Binaries\Win64\scripts\WOTCCoopNative.asi at its start, as in a
# player's install. The DLL keeps its log, start marker and crash records in <copy>\XComGame\Logs\WOTCCoopNative.
UAL = "dinput8.dll"
NATIVE = "WOTCCoopNative"
# [SystemSettings] of each copy's XComEngine.ini: lowest textures, shadows and post effects, to cut the copy's memory;
# the tests check game logic, not rendering. Scenario.normal_graphics writes the game's Medium preset instead. A
# TextureLODBias above 0 lets the engine's texture array race crash a copy now and then (2 of 4,476 guest Avenger
# entries up to 2026-12-07; tools/minidump_info.py names it).
LOW_GRAPHICS = {
    "TextureLODBias": "2", "DetailMode": "0", "DecalDetailMode": "0", "MaxAnisotropy": "1", "FXAAQuality": "0",
    "DynamicShadows": "False", "LightEnvironmentShadows": "False", "bAllowWholeSceneDominantShadows": "False",
    "MaxShadowResolution": "512", "MaxWholeSceneDominantShadowResolution": "512", "SSAO": "False",
    "AmbientOcclusion": "False", "ScreenSpaceReflections": "False", "DepthOfField": "False", "Bloom": "False",
    "MotionBlur": "False",
}
# the game's Medium preset: the compat bucket the engine applies on a first start (XComGame/Config/DefaultCompat.ini)
MEDIUM_BUCKET = "AppCompatBucket3"

_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_k32.OpenProcess.restype = w.HANDLE
_k32.OpenProcess.argtypes = [w.DWORD, w.BOOL, w.DWORD]
_k32.DuplicateHandle.argtypes = [w.HANDLE, w.HANDLE, w.HANDLE, ctypes.POINTER(w.HANDLE), w.DWORD, w.BOOL, w.DWORD]
_k32.CloseHandle.argtypes = [w.HANDLE]
_k32.OpenMutexW.restype = w.HANDLE
_k32.OpenMutexW.argtypes = [w.DWORD, w.BOOL, w.LPCWSTR]
_k32.VirtualAllocEx.restype = w.LPVOID
_k32.VirtualAllocEx.argtypes = [w.HANDLE, w.LPVOID, ctypes.c_size_t, w.DWORD, w.DWORD]
_k32.WriteProcessMemory.argtypes = [w.HANDLE, w.LPVOID, w.LPCVOID, ctypes.c_size_t, ctypes.c_void_p]
_k32.GetModuleHandleW.restype = w.HMODULE
_k32.GetProcAddress.restype = ctypes.c_void_p
_k32.GetProcAddress.argtypes = [w.HMODULE, w.LPCSTR]
_k32.CreateRemoteThread.restype = w.HANDLE
_k32.CreateRemoteThread.argtypes = [w.HANDLE, w.LPVOID, ctypes.c_size_t, w.LPVOID, w.LPVOID, w.DWORD, w.LPVOID]
_k32.WaitForSingleObject.argtypes = [w.HANDLE, w.DWORD]
PROCESS_DUP_HANDLE, DUPLICATE_CLOSE_SOURCE, PROCESS_ALL_ACCESS = 0x40, 0x1, 0x1FFFFF
SYNCHRONIZE, ERROR_FILE_NOT_FOUND = 0x100000, 2
MEM_COMMIT_RESERVE, PAGE_READWRITE = 0x3000, 0x04


class ExitedAtStart(LabFailure):
    """The game process ended before start() closed its single-instance mutex."""


class MutexHeld(LabFailure):
    """The game's single-instance mutex existed for longer than a start waits for it."""


@dataclass(frozen=True)
class PacketSim:
    """The engine's own packet simulation of a copy's packets as they leave (FPacketSimulationSettings: each net driver
    reads it from the command line and logs "PktLag set to N" and so on; UNetConnection::FlushNet, XCom2.exe+0x936510,
    applies it). loss: percent of packets dropped. lag: milliseconds each packet waits before it leaves; lag_variance:
    plus or minus up to that many milliseconds more, uniform, so a packet overtakes the one before it when the variance
    is larger than the time between the two sends (FlushNet applies it only with lag). order: holds each packet back
    and, at every send, sends each held packet with a chance of one half, so packets leave out of order. dup: percent
    of packets sent twice. FlushNet takes order before lag and applies dup only without either, so a setting that names
    order and lag, or dup with one of them, gets something other than it asks for: it raises. The other copy's own
    setting delays its packets, so a round trip is the sum of both copies' lag."""
    loss: int = 0
    lag: int = 0
    lag_variance: int = 0
    order: int = 0
    dup: int = 0

    def __post_init__(self):
        if self.order and self.lag or self.dup and (self.order or self.lag) or self.lag_variance and not self.lag:
            raise ValueError(f"{self}: the engine applies only one of order, lag and dup, and lag_variance with lag")

    def args(self) -> list[str]:
        """The command line's settings."""
        return [f"{name}={value}" for name, value in (("PktLoss", self.loss), ("PktLag", self.lag),
                                                      ("PktLagVariance", self.lag_variance), ("PktOrder", self.order),
                                                      ("PktDup", self.dup)) if value]


def env_packet_sim() -> PacketSim | None:
    """COOP_PACKET_SIM in the runner's environment, as PacketSim's fields ("lag=60,lag_variance=40,loss=1"): the packet
    simulation of each copy a run gives none, to run any scenario over such a link."""
    text = os.environ.get("COOP_PACKET_SIM", "")
    return PacketSim(**{k.strip(): int(v) for k, v in (p.split("=", 1) for p in text.split(","))}) if text else None


def _mutex_exists() -> bool:
    """The game's single-instance mutex exists: a game started now exits with code 1."""
    handle = _k32.OpenMutexW(SYNCHRONIZE, False, MUTEX_NAME)
    if handle:
        _k32.CloseHandle(handle)
        return True
    # any other error (access denied, an object of another type under the name) fails the game's CreateMutexW too
    return ctypes.get_last_error() != ERROR_FILE_NOT_FOUND


def _mutex_holders() -> str:
    """The running processes that can hold the mutex: the SDK's compiler, and a game outside the lab's copies (a copy
    started here has its handle closed)."""
    lab = str(workspace()).lower() + os.sep
    found = [f"{p.info['name']} (pid {p.info['pid']}, {p.info['exe'] or 'path unknown'})"
             for p in psutil.process_iter(["pid", "name", "exe"])
             if (p.info["name"] or "").lower() == "xcomgame.exe"
             or (p.info["name"] or "").lower() == "xcom2.exe" and not (p.info["exe"] or "").lower().startswith(lab)]
    return ", ".join(found) or "no XComGame.exe, and no XCom2.exe outside the lab's copies"


def _wait_for_mutex() -> None:
    """Wait until the game's single-instance mutex does not exist. Under the mutex lock every process of the lab has
    closed its handle, so a holder is a process outside the lab's locks."""
    deadline = time.monotonic() + MUTEX_WAIT_SECONDS
    said = False
    while _mutex_exists():
        if time.monotonic() > deadline:
            raise MutexHeld(f"{MUTEX_NAME} still exists after {MUTEX_WAIT_SECONDS} s, so no copy can start; "
                            f"it can be held by: {_mutex_holders()}")
        if not said:
            print(f"lab: waiting: {MUTEX_NAME} exists, and a game started now exits with code 1; "
                  f"it can be held by: {_mutex_holders()}", flush=True)
            said = True
        time.sleep(1)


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


def _mutex_holder_pids(proc: subprocess.Popen) -> list[int]:
    """The processes that hold proc's mutex handle: its children when it is a launcher (XComGame.com starts XComGame.exe,
    behind a conhost.exe), else proc itself (XCom2.exe)."""
    try:
        children = [c.pid for c in psutil.Process(proc.pid).children(recursive=True) if c.name().lower() != "conhost.exe"]
    except psutil.Error:    # proc ended since the caller looked
        return []
    return children or [proc.pid]


def release_mutex(proc: subprocess.Popen) -> bool:
    """Close the single-instance mutex handle that proc (or a child of it: XComGame.com starts XComGame.exe) creates
    right after it starts. Returns False when proc ended first. Call it under lock("mutex") that was taken before proc
    started. handle64 looks at one process at a time (-p): without -p it asks every process for its handles' names, and
    one process whose query blocks holds it for minutes."""
    deadline = time.monotonic() + 60
    while time.monotonic() < deadline:
        time.sleep(MUTEX_POLL_SECONDS)
        if proc.poll() is not None:
            return False
        for pid in _mutex_holder_pids(proc):
            try:
                out = subprocess.run(
                    [_handle_exe(), "-accepteula", "-nobanner", "-a", "-p", str(pid), "UnrealEngine3_"],
                    capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW, timeout=HANDLE_SECONDS,
                ).stdout
            except subprocess.TimeoutExpired:
                continue
            m = MUTEX.search(out)
            if m:
                _close_remote_handle(pid, int(m.group(1), 16))
                return True
    raise LabFailure(f"no {MUTEX_NAME} mutex of pid {proc.pid} within 60 s")


def _load_dll(pid: int, dll: Path) -> None:
    """Load a DLL into a running game: LoadLibraryW on a remote thread (same user, no admin)."""
    proc = _k32.OpenProcess(PROCESS_ALL_ACCESS, False, pid)
    if not proc:
        raise OSError(f"OpenProcess({pid}) failed: {ctypes.get_last_error()}")
    try:
        path = ctypes.create_unicode_buffer(str(dll))
        remote = _k32.VirtualAllocEx(proc, None, ctypes.sizeof(path), MEM_COMMIT_RESERVE, PAGE_READWRITE)
        _k32.WriteProcessMemory(proc, remote, path, ctypes.sizeof(path), None)
        load = _k32.GetProcAddress(_k32.GetModuleHandleW("kernel32.dll"), b"LoadLibraryW")
        thread = _k32.CreateRemoteThread(proc, None, 0, load, remote, 0, None)
        if not thread:
            raise OSError(f"loading {dll} into {pid} failed: {ctypes.get_last_error()}")
        _k32.WaitForSingleObject(thread, 30000)
        _k32.CloseHandle(thread)
    finally:
        _k32.CloseHandle(proc)


def _attach_procdump(pid: int, tag: str) -> None:
    """COOP_DIAG_DUMPS (a folder): ProcDump (COOP_PROCDUMP) attaches to the copy and writes a full dump into
    <folder>\\<tag> at its first access violation, or at the first double free the heap check reports (exception
    E0C0DF01, tools\\native\\src\\lab\\heap.rs)."""
    dumps = os.environ.get("COOP_DIAG_DUMPS")
    if not dumps:
        return
    folder = Path(dumps) / tag
    folder.mkdir(parents=True, exist_ok=True)
    procdump = os.environ.get("COOP_PROCDUMP") or str(workspace().parent / "tools" / "sysinternals" / "procdump"
                                                      / "procdump64.exe")
    with (folder / f"procdump-{pid}.txt").open("w") as out:
        subprocess.Popen([procdump, "-accepteula", "-ma", "-e", "1", "-f", "C0000005,E0C0DF01", "-fx", "406D1388",
                          "-n", "2", str(pid), str(folder)], stdout=out, stderr=subprocess.STDOUT,
                         creationflags=subprocess.CREATE_NO_WINDOW)


def replace_file(path: Path, text: str) -> None:
    """Write a new file in place of `path`. Unlinking first keeps a write from going through a hard link."""
    path.unlink(missing_ok=True)
    path.write_bytes(text.replace("\r\n", "\n").replace("\n", "\r\n").encode("ascii"))


def _section(lines: list[str], section: str) -> tuple[int, int]:
    """The index of an ini section's header line, and of the line after its last key."""
    start = lines.index(f"[{section}]")
    return start, next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))


def _keys(path: Path, section: str) -> dict[str, str]:
    lines = path.read_text(encoding="ascii").splitlines()
    start, end = _section(lines, section)
    return {k.strip(): v.strip() for k, v in (line.split("=", 1) for line in lines[start + 1:end] if "=" in line)}


def set_ini_keys(path: Path, section: str, keys: dict[str, str]) -> None:
    """Set existing keys of one ini section; a key the section lacks is added at its end."""
    lines = path.read_text(encoding="ascii").splitlines()
    start, end = _section(lines, section)
    missing = dict(keys)
    for i in range(start + 1, end):
        name = lines[i].split("=", 1)[0]
        if name in missing:
            lines[i] = f"{name}={missing.pop(name)}"
    lines[end:end] = [f"{k}={v}" for k, v in missing.items()]
    replace_file(path, "\n".join(lines) + "\n")


EXTRA_MOD_PREFIX = "CoopDummy"


def native_logs(copy: Copy) -> Path:
    """The native DLL's folder in the copy's Logs: WOTCCoopNative.log, start.txt (its start marker), crash records."""
    return copy.game / "Logs" / NATIVE


# copy's Launch.log path -> the first line of the last game's Launch.log, which a restart keeps (keep_last_log)
_LAST_LOGS: dict[Path, bytes] = {}


def keep_last_log(copy: Copy) -> None:
    """A restart or a rejoin leaves the copy's Launch.log of the game before it where it is: at the next start the
    native DLL keeps that game in <copy>\\XComGame\\CoopLogs (tools\\native\\src\\archive.rs) before the engine copies
    the file to a Launch-backup-<time>.log and starts a new Launch.log in its place; with no file it keeps nothing.
    Until the new log is there read_log reads nothing, so the runner never takes the last game's lines (its "ready"
    and "done") for the new game's: the new log starts with another "Log: Log file open" time."""
    try:
        with copy.log.open("rb") as f:
            first = f.readline()
    except FileNotFoundError:
        first = b""
    if first:
        _LAST_LOGS[copy.log] = first
    else:
        _LAST_LOGS.pop(copy.log, None)


def kept_games(copy: Copy, since: float) -> list[Path]:
    """The games the native DLL kept in the copy at a later start (tools\\native\\src\\archive.rs: a folder in
    <copy>\\XComGame\\CoopLogs per co-op game, named yyyymmdd-hhmmss by the time that game opened its log) that opened
    it at `since` (epoch seconds) or later, oldest first. Each copy has its own XComGame folder (-nohomedir)."""
    root = copy.game / "CoopLogs"
    found = []
    for folder in sorted(root.iterdir()) if root.is_dir() else ():
        try:
            opened = datetime.strptime(folder.name, "%Y%m%d-%H%M%S").timestamp()
        except ValueError:
            continue
        if folder.is_dir() and opened >= int(since):
            found.append(folder)
    return found


def ual_loads(copy: Copy) -> bool:
    """Ultimate ASI Loader is in the copy, so the game loads the native DLL from Binaries\\Win64\\scripts itself."""
    return (copy.bin / UAL).exists()


def prepare(copy: Copy, mod_package: Path, harness_package: Path, steps: list[str], cutscenes: bool,
            extra_mods: list[str] = (), normal_graphics: bool = False, end_screens: bool = False,
            native: Path | None = None, chl_component: bool = True, normal_speed: bool = False) -> None:
    """Install the mod package, its lab harness package (the test bot, which only lab copies get) and the Community
    Highlander with its Alien Hunters component when the copy has that DLC (coopkit.chl), make them the only active
    mods besides extra_mods, and give the harness its steps.
    cutscenes, end_screens, normal_speed: see write_steps. extra_mods: names starting with EXTRA_MOD_PREFIX of empty
    mods installed and active as well. normal_graphics: the game's Medium preset (MEDIUM_BUCKET), and the engine's
    shipped values (BaseEngine.ini) for the keys of LOW_GRAPHICS the preset lacks; the copy's XComEngine.ini keeps the
    values the last run wrote otherwise. native: the run's WOTCCoopNative.asi (the lab build) with its .ini beside it:
    in a copy with Ultimate ASI Loader (ual_loads) they go into Binaries\\Win64\\scripts, where the loader finds them.
    chl_component: False leaves out the Alien Hunters component (chl.install)."""
    drop_cut_photobooth(copy)
    for folder, package in ((copy.mod, mod_package), (copy.harness, harness_package)):
        if folder.exists():
            shutil.rmtree(folder)
        shutil.copytree(package, folder)
    highlanders = chl.install(copy, chl_component)
    remove_extra_mods(copy)
    for name in extra_mods:
        if not name.startswith(EXTRA_MOD_PREFIX):
            raise ValueError(f"an extra mod's name starts with {EXTRA_MOD_PREFIX}: {name}")
        folder = copy.mod.parent / name
        folder.mkdir()
        replace_file(folder / f"{name}.XComMod",
                     f"[mod]\npublishedFileId=0\nTitle={name}\nDescription=Empty lab test mod.\nRequiresXPACK=true\n")
    # the game regenerates XComModOptions.ini from DefaultModOptions.ini
    active = "".join(f"ActiveMods={m}\n" for m in [*highlanders, MOD, HARNESS, *extra_mods])
    replace_file(copy.game / "Config" / "DefaultModOptions.ini", f"[Engine.XComModOptions]\n{active}")
    (copy.game / "Config" / "XComModOptions.ini").unlink(missing_ok=True)
    # the hosts and slots a guest remembers (CoopGuestMemory): each run starts with none, so a guest's first hello asks
    # for no slot unless a step remembers one (@remember), whichever runs used the copy before
    (copy.game / "Config" / "XComCoopGuest.ini").unlink(missing_ok=True)
    # the host's Mission turns choice (CoopHostSettings): each run starts with the mod's TurnMode
    (copy.game / "Config" / "XComCoopHost.ini").unlink(missing_ok=True)
    # a guest's kept log (CoopGuestLog): each run starts with no previous game's lines to send to its host
    shutil.rmtree(copy.game / "Logs" / "CoopGuestLog", ignore_errors=True)
    # the native DLL's log, start marker and crash records: each run starts with none
    shutil.rmtree(native_logs(copy), ignore_errors=True)
    # the last run's Launch.log: each run's first start begins with none, so the runner reads only this run's lines.
    # The native DLL then keeps no game at that start; a restart keeps the log (keep_last_log)
    copy.log.unlink(missing_ok=True)
    _LAST_LOGS.pop(copy.log, None)
    if native and ual_loads(copy):
        scripts = copy.bin / "scripts"
        scripts.mkdir(exist_ok=True)
        for src in (native, native.with_suffix(".ini")):
            # unlinked first: a copy's files are hard links to clean-reference's
            (scripts / f"{NATIVE}{src.suffix}").unlink(missing_ok=True)
            shutil.copyfile(src, scripts / f"{NATIVE}{src.suffix}")
    write_steps(copy, steps, cutscenes, end_screens, normal_speed)
    graphics = LOW_GRAPHICS
    if normal_graphics:
        base = _keys(copy.install / "Engine" / "Config" / "BaseEngine.ini", "SystemSettings")
        graphics = {k: base[k] for k in LOW_GRAPHICS} | _keys(copy.game / "Config" / "DefaultCompat.ini", MEDIUM_BUCKET)
    set_ini_keys(copy.game / "Config" / "XComEngine.ini", "SystemSettings", graphics)


# a headshot path in PhotoboothData.x2 names its campaign's folder
PHOTOBOOTH_CAMPAIGN = re.compile(rb"\\Photobooth\\Campaign_(\d+)\\")


def clear_saves(copy: Copy) -> None:
    """Delete the copy's saves (SaveData\\save_*), keeping its profile. Saves pile up over runs, and the Load screen
    reads them all: with 1,668 saves (3.7 GB) it blocked the game over 100 s, and the copy exited there with no error
    text, cause not confirmed (runs 20261202-104513-test_heartbeat_load_failed-x4gg5thi,
    20261202-104730-test_heartbeat_host_load-fh88v_or). A run needs only its own saves and its fixtures."""
    for save in (copy.game / "SaveData").glob("save_*"):
        save.unlink()


def keep_saves(copy: Copy, folder: Path, fixture: str | None) -> None:
    """Move the copy's saves (SaveData\\save_*) into folder, all but the file of the fixture installed for the run.
    The runner keeps a run's saves in its run folder before the lease ends: the next lease's start clears the copy's
    saves (clear_saves), and a test reads them after the run (fixtures.store; run
    20261207-112918-test_heartbeat_load_failed-6_3w4jug lost its save to the next run's start that way)."""
    for save in (copy.game / "SaveData").glob("save_*"):
        if save.name != fixture:
            folder.mkdir(exist_ok=True)
            shutil.move(save, folder / save.name)


def drop_cut_photobooth(copy: Copy) -> None:
    """Move the copy's PhotoboothData.x2 aside when its content names fewer campaigns than its header counts (the u32
    at byte 12). A game killed while it writes the file leaves it cut, and every later start of that copy hangs after
    the shell map or grows to tens of GB (run 20261130-093946-test_joinrefused_dialog cut it at 332 of 384 campaigns).
    The game writes a new file. A file cut inside its last campaign's entries passes."""
    data = copy.game / "Photobooth" / "PhotoboothData.x2"
    if not data.exists():
        return
    raw = data.read_bytes()
    counted = struct.unpack_from("<I", raw, 12)[0] if len(raw) >= 16 else None
    named = len(set(PHOTOBOOTH_CAMPAIGN.findall(raw)))
    if named == counted:
        return
    aside = data.with_name(data.name + ".cut")
    os.replace(data, aside)
    print(f"lab: {copy.tag}: {data} names {named} campaigns and its header counts {counted}: moved to {aside}",
          flush=True)


def remove_extra_mods(copy: Copy) -> None:
    for folder in copy.mod.parent.glob(f"{EXTRA_MOD_PREFIX}*"):
        shutil.rmtree(folder)


def write_steps(copy: Copy, steps: list[str], cutscenes: bool, end_screens: bool = False,
                normal_speed: bool = False) -> None:
    """steps: "delay|command" lines; a command starting with '@' is a harness command, any other a console command.
    A delay of 1 becomes STEP_PAUSE. cutscenes: the copy plays the game's cutscenes; otherwise its harness skips them
    (CoopCutsceneSkip). end_screens: a guest's post-mission screens wait for a step or a key; otherwise its harness
    continues each a second after it shows (CoopEndScreenSkip). normal_speed: the copy plays mission animations at the
    game's normal speed; otherwise its harness turns on the game's Zip Mode option (CoopHarness.SetZipMode)."""
    lines = [f"[{HARNESS}.CoopHarness]", f'InstanceTag="{copy.tag}"', f"bSkipCutscenes={str(not cutscenes).lower()}",
             f"bSkipEndScreens={str(not end_screens).lower()}", f"bZipMode={str(not normal_speed).lower()}"]
    for step in steps:
        delay, cmd = step.split("|", 1)
        if float(delay) == 1:
            delay = f"{STEP_PAUSE:g}"
        if '"' in cmd:
            raise ValueError(f"a harness step cannot hold a double quote: {step}")
        lines.append(f'.Steps=(Delay={delay},Cmd="{cmd}")')
    replace_file(copy.harness / "Config" / "XComCoopHarness.ini", "\n".join(lines) + "\n")
    (copy.game / "Config" / "XComCoopHarness.ini").unlink(missing_ok=True)


def start(copy: Copy, native: tuple[Path, Path], heap_check: bool = True, normal_graphics: bool = False,
          player_menu: bool = False, packet_sim: PacketSim | None = None, lose_handshake: bool = False,
          net_probe: bool = False, red_screens: bool = True) -> subprocess.Popen:
    """native: (the run's build of the mod's native DLL, a folder for the logs of its lab parts). The mod refuses to
    host or join without the DLL, so every game runs it: in a copy with Ultimate ASI Loader (ual_loads) the game loads
    it at its start, else start loads it into the game once it runs. heap_check: the DLL's heap check (COOPHOOK_HEAP).
    normal_graphics: a NORMAL_SIZE window, else LAB_SIZE. player_menu: PLAYER_MENU_ARGS as well. packet_sim: the
    engine's packet simulation of its packets as they leave (PacketSim, read by each net driver it makes), else
    COOP_PACKET_SIM's (env_packet_sim). lose_handshake: the DLL drops the packet with the game's first answer to a
    guest's hello (COOPHOOK_LOSE_HANDSHAKE). net_probe: the DLL also logs the link (COOPHOOK_NET, the net probe), as it
    does with a packet simulation, lose_handshake or COOP_NET_PROBE=1 in the runner's environment. red_screens: False
    adds NO_RED_SCREENS (player_menu adds it whatever red_screens says)."""
    width, height = NORMAL_SIZE if normal_graphics else LAB_SIZE
    packet_sim = packet_sim or env_packet_sim()
    probe = net_probe or bool(packet_sim) or lose_handshake or os.environ.get("COOP_NET_PROBE") == "1"
    native[1].mkdir(parents=True, exist_ok=True)
    # with ProcDump attached, the first double free also writes a dump
    env = {**os.environ, "COOPHOOK_DIR": str(native[1]),
           "COOPHOOK_HEAP": "1" if heap_check else "0",
           "COOPHOOK_RAISE": "1" if os.environ.get("COOP_DIAG_DUMPS") else "0",
           "COOPHOOK_NET": "1" if probe else "0",
           "COOPHOOK_LOSE_HANDSHAKE": "1" if lose_handshake else "0"}
    # the lab kills games on purpose (stop, a rejoin): each start begins as after a clean exit, so the DLL never starts
    # in its safe mode (two unclean exits in a row), in which the mod refuses to host or join
    (native_logs(copy) / "start.txt").unlink(missing_ok=True)
    # launch: one game start at a time. mutex: no compiler of a build or script test starts between this start's check
    # of the mutex and the close of its handle (the compiler's start takes the same lock; the SDK lock stays with the
    # build, which a game start does not wait for)
    with lock("launch"), lock("mutex"):
        _wait_for_mutex()
        proc = subprocess.Popen([str(copy.bin / "XCom2.exe"), *ARGS,
                                 *(PLAYER_MENU_ARGS if player_menu else [] if red_screens else [NO_RED_SCREENS]),
                                 *(packet_sim.args() if packet_sim else []),
                                 f"ResX={width}", f"ResY={height}", f"-coopTag={copy.tag}"], cwd=copy.bin, env=env)
        desktop.tame(proc.pid, copy.slot)
        try:
            if not release_mutex(proc):
                cause = (f" before it opened its log: {MUTEX_NAME} existed (it can be held by: {_mutex_holders()})"
                         if proc.returncode == 1 and not read_log(copy) else f"; log: {copy.log}")
                raise ExitedAtStart(f"{copy.tag} exited at start with code {proc.returncode}{cause}")
            if not ual_loads(copy):
                _load_dll(proc.pid, native[0])
            _attach_procdump(proc.pid, copy.tag)
            return proc
        except BaseException:
            stop(proc)
            raise


# how long end_games waits for the games it asked to exit
QUIT_SECONDS = 20


def shots_written(copy: Copy, taken: int) -> bool:
    """Whether the copy's screenshot folder holds `taken` whole console shots (its log's shot steps). The game writes a
    shot's BMP after the shot step has logged, and a BMP's header gives its full size: a game killed before the end
    leaves the file cut or missing (run 20261204-122352-test_guide_campaign: B1's last shot, killed for the rejoin 1 s
    after the step). A file the game still holds open without read sharing is not written yet."""
    folder = copy.game / "ScreenShots" / "PCConsole"
    whole = 0
    for shot in folder.glob("*.bmp") if folder.is_dir() else ():
        try:
            with shot.open("rb") as f:
                head = f.read(6)
            size = shot.stat().st_size
        except OSError:
            return False
        if len(head) < 6 or int.from_bytes(head[2:6], "little") != size:
            return False
        whole += 1
    return whole >= taken


def stop(proc: subprocess.Popen) -> None:
    """Kill the game at once, as a crash or a pulled cable ends it: the rejoin and drop tests need that."""
    if proc.poll() is None:
        proc.kill()
        proc.wait(30)


_ntdll = ctypes.WinDLL("ntdll")
_ntdll.NtSuspendProcess.argtypes = [w.HANDLE]
_ntdll.NtResumeProcess.argtypes = [w.HANDLE]


def suspend(proc: subprocess.Popen) -> None:
    """Stop every thread of a game this runner started, through its own handle of the process, as a game that hangs
    or a PC that sleeps: no frame, no packet, and its socket stays open."""
    _ntdll.NtSuspendProcess(int(proc._handle))


def resume(proc: subprocess.Popen) -> None:
    _ntdll.NtResumeProcess(int(proc._handle))


def end_games(procs: list[subprocess.Popen]) -> list[subprocess.Popen]:
    """Ask each running game to exit, as its window's close button does (taskkill without /F sends WM_CLOSE), and
    kill those still running QUIT_SECONDS later. A game killed while it writes a file leaves the file cut
    (drop_cut_photobooth). Returns the games it killed."""
    running = [p for p in procs if p.poll() is None]
    for p in running:
        subprocess.run(["taskkill", "/PID", str(p.pid)], capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
    deadline = time.monotonic() + QUIT_SECONDS
    for p in running:
        with suppress(subprocess.TimeoutExpired):
            p.wait(max(0.0, deadline - time.monotonic()))
    killed = [p for p in running if p.poll() is None]
    for p in killed:
        stop(p)
    return killed


def read_log(copy: Copy) -> str:
    """The copy's Launch.log of its current game: "" while there is none, or while it is still the last game's that
    a restart kept (keep_last_log)."""
    try:
        raw = copy.log.read_bytes()
    except FileNotFoundError:
        return ""
    last = _LAST_LOGS.get(copy.log)
    if last and raw.startswith(last):
        return ""
    return raw.decode("utf-8", errors="replace")
