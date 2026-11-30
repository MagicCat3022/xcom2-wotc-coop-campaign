"""Steam-socket probe on one Steam account: copy A grows its campaign, hosts over Steam sockets (@hoststeam) and logs
its lobby and its Steam game server id; copy B starts once A has them.
Mode "invite": B starts with "+connect_lobby <lobby>" (what Steam passes a game it starts for an accepted invite) and
bSteamInvites on, then sets the lobby's game server (@steamkickoff), as the host's lobby does when a second account
joins; its invite handler (CoopSteamJoin) connects to steam.<game server>. Mode "direct": B connects to
steam.<game server> only (@connectsteam).
Once B has the campaign (A's @waitguests 1, then the @sendfp/@waitfp barrier) and logs "done", the probe kills B
and times how long A takes to notice (A's @waitguests 0 <seconds>).
Usage, from the repo root, with the lab environment variables set:
    uv run --with pillow python tools/steam_probe.py <invite|direct> <history KB>"""
import ctypes
import re
import shutil
import sys
import tempfile
import threading
import time
from ctypes import wintypes as w
from pathlib import Path

import psutil
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from coopkit import game, runner  # noqa: E402
from coopkit.awake import keep_awake  # noqa: E402
from coopkit.build import build_mod  # noqa: E402

MODE = sys.argv[1]
HISTORY_KB = int(sys.argv[2]) if len(sys.argv) > 2 else 0
SHOTS = Path(tempfile.gettempdir()) / "steamprobe" / f"shots-{time.strftime('%H%M%S')}"
IDS = re.compile(r"CoopSteam: state [^:]*: interface=\S+ user=(\d*) session=\S+ lobby=(\d*)")
GAME_SERVER = re.compile(r"Steam game server UID: (\d+) \(0x([0-9A-Fa-f]+)\)")
PORT = re.compile(r"CoopLink: host: server opened on port (\d+) \(steam\)")
DONE = '"event":"done"'
# the host's waits: the history over Steam (rate unknown), then the drop (InitialConnectTimeout, 180 s, XComEngine.ini)
JOIN_WAIT = 900
DROP_WAIT = 600

A = ["0|unsuppress DevNet", "0|unsuppress DevOnline", "2|@newcampaign", "1|@waitstrategy"]
if HISTORY_KB:
    A.append(f"1|@growhistory {HISTORY_KB}")
A += ["1|@hoststeam {port}", "10|@steaminfo", "1|@waitconn 300", "1|@steaminfo", f"1|@waitguests 1 {JOIN_WAIT}",
      "3|@sendfp", "1|@histinfo", f"1|@waitguests 0 {DROP_WAIT}", "1|@steaminfo"]
B = ["0|unsuppress DevNet", "0|unsuppress DevOnline", "5|@steaminfo"]
B.append("1|@steamkickoff {serverhex}" if MODE == "invite" else "1|@connectsteam steam.{server} {port}")
B += ["5|@steaminfo", "1|@waitstrategy", "1|@steaminfo", "1|@waitfp 600", "1|@histinfo"]

copies = {}
procs = {}
original_start = game.start


def start(copy, heap_check=None, normal_graphics=False):
    copies[copy.tag] = copy
    if copy.tag != "B":
        procs[copy.tag] = original_start(copy, heap_check, normal_graphics)
        return procs[copy.tag]
    log = game.read_log(copies["A"])
    user, lobby = IDS.findall(log)[-1]
    server, serverhex = GAME_SERVER.findall(log)[-1]
    port = PORT.findall(log)[-1]
    print(f"probe: A user={user} lobby={lobby} gameserver={server} ({serverhex}) port={port}", flush=True)
    harness = copy.mod / "Config" / "XComCoopHarness.ini"
    text = harness.read_text(encoding="ascii").replace("{serverhex}", serverhex).replace("{server}", server)
    game.replace_file(harness, text)
    args = game.ARGS[:]
    if MODE == "invite":
        ini = copy.mod / "Config" / "XComCoopCampaign.ini"
        text = ini.read_text(encoding="ascii").replace("bSteamInvites=false", "bSteamInvites=true")
        game.replace_file(ini, text.replace("SteamPort=7779", f"SteamPort={port}"))
        (copy.game / "Config" / "XComCoopCampaign.ini").unlink(missing_ok=True)
        game.ARGS[:] = args + ["+connect_lobby", lobby]
    try:
        procs[copy.tag] = original_start(copy, heap_check, normal_graphics)
        return procs[copy.tag]
    finally:
        game.ARGS[:] = args


game.start = start

_u32 = ctypes.WinDLL("user32", use_last_error=True)
_g32 = ctypes.WinDLL("gdi32", use_last_error=True)
_ENUM = ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
for f in (_u32.GetWindowDC, _g32.CreateCompatibleDC, _g32.CreateCompatibleBitmap, _g32.SelectObject):
    f.restype = ctypes.c_void_p
_u32.GetWindowDC.argtypes = [w.HWND]
_u32.ReleaseDC.argtypes = [w.HWND, ctypes.c_void_p]
_u32.PrintWindow.argtypes = [w.HWND, ctypes.c_void_p, w.UINT]
_g32.CreateCompatibleDC.argtypes = [ctypes.c_void_p]
_g32.CreateCompatibleBitmap.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int]
_g32.SelectObject.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
_g32.GetBitmapBits.argtypes = [ctypes.c_void_p, ctypes.c_long, ctypes.c_void_p]
_g32.DeleteObject.argtypes = [ctypes.c_void_p]
_g32.DeleteDC.argtypes = [ctypes.c_void_p]
PW_RENDERFULLCONTENT = 2


def main_window(pid):
    best = []

    def check(hwnd, _):
        owner = w.DWORD()
        _u32.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and _u32.IsWindowVisible(hwnd):
            r = w.RECT()
            _u32.GetWindowRect(hwnd, ctypes.byref(r))
            best.append(((r.right - r.left) * (r.bottom - r.top), hwnd, r.right - r.left, r.bottom - r.top))
        return True

    _u32.EnumWindows(_ENUM(check), 0)
    return max(best)[1:] if best else None


def capture(hwnd, width, height):
    """The window's own content (PrintWindow), also when other windows cover it."""
    wdc = _u32.GetWindowDC(hwnd)
    mdc = _g32.CreateCompatibleDC(wdc)
    bmp = _g32.CreateCompatibleBitmap(wdc, width, height)
    _g32.SelectObject(mdc, bmp)
    _u32.PrintWindow(hwnd, mdc, PW_RENDERFULLCONTENT)
    buf = ctypes.create_string_buffer(width * height * 4)
    _g32.GetBitmapBits(bmp, len(buf), buf)
    _g32.DeleteObject(bmp)
    _g32.DeleteDC(mdc)
    _u32.ReleaseDC(hwnd, wdc)
    return Image.frombuffer("RGB", (width, height), buf, "raw", "BGRX", 0, 1)


def shoot(tag, name):
    copy = copies.get(tag)
    if copy is None:
        return
    for p in psutil.process_iter(["pid", "exe"]):
        if (p.info["exe"] or "").lower() == str(copy.bin / "XCom2.exe").lower():
            found = main_window(p.info["pid"])
            if found:
                SHOTS.mkdir(parents=True, exist_ok=True)
                capture(*found).save(SHOTS / f"{tag}-{name}.png")
                print(f"probe: screenshot {SHOTS / f'{tag}-{name}.png'}", flush=True)


def watch(stop):
    """Screenshots at marked lines; kills B once it is done and times A's notice of the drop."""
    done = set()
    marks = {"A": [("CoopSteam: host: invite overlay opened", "overlay"), ("CoopJoin: mods match", "joined")],
             "B": [("CoopSteam: guest:", "invite"), ("entering Avenger as mirror", "avenger")]}
    killed_at = None
    met = 0    # A's "wait Guests met" lines at the kill
    while not stop.is_set():
        for tag, items in marks.items():
            if tag not in copies:
                continue
            text = game.read_log(copies[tag])
            for line, name in items:
                if (tag, name) not in done and line in text:
                    done.add((tag, name))
                    time.sleep(3)
                    shoot(tag, name)
        if killed_at is None and "B" in procs and DONE in game.read_log(copies["B"]):
            procs["B"].kill()
            killed_at = time.monotonic()
            text = game.read_log(copies["A"])
            met = text.count("wait Guests met")
            stamps = re.findall(r"^\[(\d+\.\d+)\]", text, re.M)
            print(f"probe: killed B; A's log clock then: {stamps[-1] if stamps else '?'} s", flush=True)
        if killed_at is not None and game.read_log(copies["A"]).count("wait Guests met") > met:
            print(f"probe: A noticed the drop {time.monotonic() - killed_at:.1f} s after the kill", flush=True)
            return
        time.sleep(0.5)


def main():
    scenario = runner.Scenario({"A": A, "B": B}, start_after={"B": ("A", "CoopSteam: state probe:")}, timeout=1800)
    stop = threading.Event()
    threading.Thread(target=watch, args=(stop,), daemon=True).start()
    try:
        with keep_awake():
            result = runner.run(f"steamprobe_{MODE}", build_mod(), scenario)
        print("probe: problems:", result.problems(), flush=True)
        outdir = result.outdir
    except runner.RunStopped as e:
        print("probe: stopped:", e, flush=True)
        outdir = Path(str(e).split("log: ")[-1].strip()).parent
    finally:
        stop.set()
    if SHOTS.exists():
        shutil.copytree(SHOTS, outdir / "shots", dirs_exist_ok=True)
    print("probe: run folder", outdir, flush=True)
    for log in sorted(outdir.glob("Launch-*.log")):
        print(f"===== {log.name}")
        for line in log.read_text(encoding="utf-8", errors="replace").splitlines():
            if re.search(r"CoopSteam|CoopLink|CoopExp: (connectsteam|steamkickoff)|DevNet|DevOnline|XCom_Online|steam|Steam"
                         r"|P2P|Blocked|history transfer|Wrote entire history|CoopHistory|entering Avenger|mods match"
                         r"|ConnectionClosed|timed out|Out of Order|CoopHarness: (step|wait)", line):
                print(line[:400])


main()
