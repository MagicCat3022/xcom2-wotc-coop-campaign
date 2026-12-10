"""Run a harness scenario on leased copies and collect what every copy logged.

The harness logs one "CoopTest: {json}" line per event (ready, step, wait, hist, done); the runner reads
those. Expected lines are the mod's own log messages, and forbidden lines are the game's and the mod's
error messages (desync, crash, broken version chain), so both stay plain text matches.
"""
import json
import math
import os
import re
import shutil
import socket
import struct
import tempfile
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass, field, replace
from datetime import datetime, timedelta
from pathlib import Path

import psutil

from coopkit import build, desktop, fixtures, game
from coopkit.lab import TAGS, lease, workspace
from tools import minidump_info

READY_SECONDS = 60
LAUNCH_TRIES = 3
# private bytes past which the runner kills a copy: lab copies peaked at 8.3 GB in 306 runs (normal graphics), and a
# copy that read a cut PhotoboothData.x2 grew about 1 GB/s to 49 GB, until the machine's commit ran out and another
# copy died with it (run 20261130-094938-test_recenthosts)
PRIVATE_LIMIT_MB = 16 * 1024
# matched case-sensitively: the engine logs e.g. "MaxStaleCacheSize" at start
FORBIDDEN = re.compile(r"verchain .*bad=[1-9]|DESYNC|Crash Detected|duplicateIDs=[1-9]|STALE loaded=|appError|WARNING resume")
EVENT = re.compile(r"CoopTest: (\{.*\})")
# Engine lines that came before a hang every time: the visualizer timed out on one of these actions, never went on,
# and the next harness wait ran into its timeout minutes later. X2Action_PlayMatinee: runs
# 20261127-202905-test_soak4 (Launch-A-hung.log), 20261129-124911-test_soak40_solo, 20261129-132513-test_relay,
# 20261129-150611-test_parkmatinee_solo. X2Action_PlayNarrative: runs 20261128-204813-test_chosenassault,
# 20261128-210000-test_avengerdefense, 20261128-222337-test_missiontimer_coop[avengerdefense]. The same time-out of
# another action is no hang: the turn went on after X2Action_Fire_MindScorch (test_effects_guest, both copies of three
# runs, 20261129-111336 among them, which passed) and X2Action_MarkerInterruptEnd (20261129-134154-test_soak40_solo).
# With red screens off (Scenario.player_menu: game.PLAYER_MENU_ARGS, as Steam starts players' games) the engine logs no
# time-out and ends the action itself, and the mod logs that end (CoopTacticalRuleset.OnActionCompleted): the second
# form, for the same actions.
HANG = re.compile(r"Action X2Action_(?:PlayMatinee|PlayNarrative) \S+ detected a time out"
                  r"|visualization action ended at its time-out: X2Action_(?:PlayMatinee|PlayNarrative) ")
# A guest leaving a host that stopped hearing it while the host's sends still arrived (CoopHeartbeat.CheckDeaf): the
# link lost the guest's sends one way, and what the guest sent after the loss began never reached the host. In run
# 20261207-225505-test_shared_grenade-prpciwxd it cost Bob's grenade, and the run waited 10 minutes more for a signal
# the host never got. A test makes the loss on purpose with @ignorebeats, whose line (IGNORED_BEATS) the host logs.
DEAF = "heartbeat: the host has not heard this game for"
IGNORED_BEATS = "heartbeat: beats of player"
# a report of the heap check (native lab\heap.rs): its first line, then the indented lines of its bytes and stack
HEAP_REPORT = re.compile(r"^(?:double free|realloc of a freed block) .*(?:\n  .*)*", re.M)
# the heap check's report of the engine's own double free at exit (heap.rs: engine_exit_free): no failure
HEAP_EXIT = re.compile(r"^engine exit double free ", re.M)
# A game process that ended with this exit code crashed (an access violation), mostly with no crash report of the game's
# own. Windows' LocalDumps setting then writes its dump into CRASH_DUMPS: XCom2.exe.<pid>.dmp, or XCom2.exe(1).<pid>.dmp
# next to an older file of that name. take_crash_dump copies it into the run's folder and reads its fault.
ACCESS_VIOLATION = 0xC0000005
CRASH_DUMPS = Path(os.environ.get("LOCALAPPDATA", "")) / "CrashDumps"
DUMP_WAIT_SECONDS = 15
# The start of a STUN binding request (RFC 5389: type, length, magic cookie; 12 random bytes follow). Most internet
# hosts that the host's game port accepted as connections sent from STUN's port 3478 (runs 20261127-195541-
# test_guestrestart, 20261129-200533-test_lategame_soak).
STUN_BINDING = bytes.fromhex("000100002112a442")
# A script warning ("Accessed None 'X'", "Attempt to assign variable through None", ...) raised in a function of the
# mod's own package or of its lab harness: the warning, the object's line, then "Function WOTCCoopCampaign.<Class>:
# <Function>:<offset>" (WOTCCoopLabHarness.<Class>... for the harness). The base game's own warnings name its packages
# (Function XComGame....) and fail no run. The shipped game logs no script warning, so a player's log never shows
# these: a lab run is where they are seen.
MOD_SCRIPT_WARNING = re.compile(r"ScriptWarning: (?P<what>[^\r\n]*)\s*\n\t[^\r\n]*\s*\n\t"
                                r"Function (?:WOTCCoopCampaign|WOTCCoopLabHarness)\.(?P<at>\w+:\w+):[0-9A-F]+")
# The mod's script warnings of a game that exits after its harness's last step ("done" event): its panels refresh while
# the engine takes the screens down. In the 1582 run folders of 2026-12-01 to 2026-12-06 they came only after "done"
# (22 of 373 passing runs); every mod warning before "done" came from the test probe CoopActionWatch.LogMatinee, which
# reads no missing frame since.
EXIT_SCRIPT_WARNINGS = ("CoopMissionLoading:TopScreen", "CoopPlayersPanel:ShowPlayers", "CoopHUDScreen:ShowPlayers",
                        "CoopBatonPanel:Refresh", "CoopPlayersPanel:AddActions", "CoopLoadingScreen:Refresh")
DONE_EVENT = 'CoopTest: {"event":"done"'
# How often the runner reads the log of a rejoin copy's first process for its "done", which makes its kill due. A test
# that kills a guest during an action needs the kill within a second of it: a 6-tile move gave the token back 1.9 s
# after the guest's "done", and the 2 s look at the logs killed it after that (run
# 20261206-010137-test_shared_holder_drop-oymz3k0l).
KILL_POLL_SECONDS = 0.2


def script_warning_problems(key: str, text: str, allow: tuple[str, ...] = ()) -> list[str]:
    """The mod's script warnings in one log (the first 3), but those the test allows (Scenario.allow_warnings:
    "Class:Function") and those of EXIT_SCRIPT_WARNINGS after the process's last step."""
    done = text.find(DONE_EVENT)
    found = [f"{key}: script warning in the mod: {m.group('what').strip()} in {m.group('at')}"
             for m in MOD_SCRIPT_WARNING.finditer(text)
             if m.group("at") not in allow and not (0 <= done < m.start() and m.group("at") in EXIT_SCRIPT_WARNINGS)]
    return found[:3]


def events(text: str) -> list[dict]:
    """The harness events in a log, in order."""
    return [json.loads(m.group(1)) for m in EVENT.finditer(text)]


@dataclass
class Scenario:
    """steps: copy tag -> "delay|command" lines ("{port}" becomes the lease's host port).
    rejoin: copy tag -> steps for a second process of that copy. Once the first process logs "done" it is
    killed without a clean disconnect (like a crash) within about KILL_POLL_SECONDS, and the second one starts with
    these steps (once the copy's start_after line is there, if it has one: the line holds back the start, not the kill).
    restart: copy tag -> steps for a second process of that copy, started once the first one has exited by
    itself (its last step is "@quit"). "{saved}" in them becomes the file of the save the first process made last
    ("@loadfile {saved}"): the Load screen's time order (@loadnewest) has minutes only, and a save made in the same
    minute as an autosave can come after it.
    start_after: copy tag -> (other copy tag, line): that copy's last process (its second one, if it has one, else
    its first) starts only once the other copy's last process has logged this line too. It orders starts.
    extra_mods: copy tag -> names of empty mods ("CoopDummy...") active in that copy for this run only.
    fixtures: copy tag -> name of a saved campaign (coopkit.fixtures) put in that copy's SaveData before the launch;
    "{fixture}" in that copy's steps becomes its file name there ("@loadfile {fixture}").
    apart: copies left out of the final fingerprint comparison (a refused guest ends without the campaign).
    cutscenes: True keeps the game's cutscenes (movies, mission matinees) in every copy, for a test of what a cutscene
    does to the run; by default each copy skips them as soon as they start (CoopCutsceneSkip).
    end_screens: True keeps a guest's post-mission screens (the mission summary on the mission map, the line-up, loot
    and rewards recap on the Avenger) until a step or a key continues them, for a test of those screens; by default
    each copy continues each one a second after it shows (CoopEndScreenSkip).
    normal_speed: True plays mission animations at the game's normal speed in every copy, for shots and films of an
    animation and for a test whose checks depend on animation or stream timing; by default each copy's harness turns on
    the game's Zip Mode option (faster unit animations, shorter action delays: CoopHarness.SetZipMode) and logs
    "zip mode on" on each map.
    end_on: (copy tag, line): the run ends once that copy logs the line, for a test whose later steps cannot run
    after an expected outcome (a lost mission); failures before it still stop the run.
    desync: copies whose "DESYNC" lines the test expects (a test of the resync that heals them, CoopResync): the run
    does not stop on them and problems() does not report them. Every other copy, and every other forbidden line,
    still fails the run.
    allow_hang: True lets the run go on past a line that comes before a hang (HANG), for a test of what follows one;
    by default the runner stops the run at the first one.
    heap_check: turns on the double-free detector of the lab's native DLL (tools\\native, its heap check) in every
    process of every copy (the default): at the first block freed twice it logs a report and ends the game, and the
    runner stops the run with the report. Its logs are RunResult.heap. One double free is the engine's at every exit
    after a network connection: the hook logs it as "engine exit double free" and lets the exit go on, and
    RunResult.notes() counts it. False runs the game's allocator as it ships (test_soak40). Every copy runs the native
    DLL either way (the mod refuses to host or join without it); its log is Native-<tag>.log in the run's folder.
    COOP_NATIVE=player runs the DLL players get instead of the lab's (build.native_build, Pin.kind). It has no heap
    check and no net probe, so heap_check and net_probe are off then, and a scenario with lost_handshake refuses to run.
    strangers: (copy tag, line, line) per stranger: a UDP socket of the runner's, not a game. Once that copy's first
    process logs the first line, the stranger sends a STUN binding request to the lease's host port, and the host's
    engine accepts its address as a connection that never logs in. Once the copy logs the second line after the
    first, the socket closes: the host's next packet to it comes back as port unreachable, and the engine closes the
    connection. Each stranger writes what it did to Stranger-<n>.log in the run's folder.
    normal_graphics: every copy runs the game's Medium graphics preset (game.MEDIUM_BUCKET) in a game.NORMAL_SIZE
    window, for screenshots a person reads (tests/test_guide.py); by default it runs game.LOW_GRAPHICS in a
    game.LAB_SIZE window. Run at most two such copies at once: they take more memory than the lab's copies.
    player_menu: every copy starts as Steam starts players' games (game.PLAYER_MENU_ARGS): the main menu players see,
    for the guide's screenshots, and no red screens; by default a copy shows the game's developer main menu and red
    screens.
    red_screens: False starts every copy with red screens off (game.NO_RED_SCREENS), as players' games run, with the
    developer main menu: a stuck visualization action ends at its time-out. player_menu turns them off too.
    whole_lab: the run leases both pairs (coopkit.lab.lease), so no other run plays meanwhile. A run that may open
    Steam's overlay needs it: every game of the Steam account pauses while the overlay is open (run
    20261130-092714-steamprobe_invite paused the other pair's two copies for 51 s). Its timeout counts from the lease,
    not from the launch, so it bounds how long the run holds the lab.
    freezes: (copy tag, other copy tag, line, seconds) per freeze. Once the other copy's process logs the line, the
    runner suspends the copy's game process for that many seconds, through the handle it started it with
    (game.suspend: a game that hangs, with its socket open), then resumes it. Each freeze writes what it did to
    Freeze-<n>.log in the run's folder (freeze_times reads it).
    keys: (copy tag, line, seconds, key) per key press. Once that copy's process logs the line, the runner waits that
    many seconds and posts a press of the key (a name of desktop.KEYS) to the copy's windows in the background
    (desktop.post_key: a player's key in that game, with no focus change). Each writes what it did to Key-<n>.log.
    allow_warnings: "Class:Function" of the mod's script warnings the test expects (MOD_SCRIPT_WARNING): problems()
    does not report them. Every other script warning in a function of the mod fails the run, but those of
    EXIT_SCRIPT_WARNINGS after a process's last step.
    packet_sim: copy tag -> the engine's own packet simulation of that copy's packets as they leave (game.PacketSim:
    loss, lag and its variance, reordering, duplicates; "PktLoss=N" and so on on its command line), for a test of the
    link under network conditions. The engine sends lost reliable data again, but for the host's first answer to a
    guest's hello (lost_handshake).
    lost_handshake: tags of the copies whose game loses the packet with its first answer to a guest's hello (the
    native DLL drops it, COOPHOOK_LOSE_HANDSHAKE). Each later packet of the host starts with the connection's key,
    which the guest has only from that answer, so it drops them all: the attempt gets no answer.
    net_probe: every copy's native DLL also logs the link (the net probe, <run>\\heap\\<tag>\\<pid>.net). A copy
    with packet_sim or lost_handshake logs it anyway, and COOP_NET_PROBE=1 turns it on for every run.
    no_chl_component: tags of the copies that run without CHL's Alien Hunters component, which every other copy with
    that DLC runs (coopkit.chl), as a player who did not install it."""

    steps: dict[str, list[str]]
    rejoin: dict[str, list[str]] = field(default_factory=dict)
    restart: dict[str, list[str]] = field(default_factory=dict)
    start_after: dict[str, tuple[str, str]] = field(default_factory=dict)
    extra_mods: dict[str, list[str]] = field(default_factory=dict)
    fixtures: dict[str, str] = field(default_factory=dict)
    apart: tuple[str, ...] = ()
    timeout: float = 300
    cutscenes: bool = False
    end_screens: bool = False
    end_on: tuple[str, str] | None = None
    desync: tuple[str, ...] = ()
    allow_hang: bool = False
    heap_check: bool = True
    strangers: list[tuple[str, str, str]] = field(default_factory=list)
    normal_graphics: bool = False
    player_menu: bool = False
    red_screens: bool = True
    whole_lab: bool = False
    freezes: list[tuple[str, str, str, float]] = field(default_factory=list)
    keys: list[tuple[str, str, float, str]] = field(default_factory=list)
    allow_warnings: tuple[str, ...] = ()
    packet_sim: dict[str, game.PacketSim] = field(default_factory=dict)
    lost_handshake: tuple[str, ...] = ()
    net_probe: bool = False
    no_chl_component: tuple[str, ...] = ()
    normal_speed: bool = False


@dataclass
class RunResult:
    name: str
    outdir: Path
    logs: dict[str, str]  # "A", "B", ...; a restarted or rejoined copy's first process is "B1"
    final: list[str]      # the logs of the processes still running at the end
    games: dict[str, Path] = field(default_factory=dict)  # copy tag -> its XComGame folder (Config, Photobooth)
    peak_mb: dict[str, tuple[float, float]] = field(default_factory=dict)  # log key -> peak (working set, private) MB
    desync: tuple[str, ...] = ()  # Scenario.desync
    allow_warnings: tuple[str, ...] = ()  # Scenario.allow_warnings
    heap: dict[str, str] = field(default_factory=dict)  # copy tag -> the heap check's log of all its processes
    # the screenshots the copies took during the run (console "shot", @shot, @film), moved into outdir as
    # "<tag>-ScreenShot<n>.bmp", in the order each copy took them
    shots: list[str] = field(default_factory=list)
    # copies that did not exit within game.QUIT_SECONDS of the runner's request at the end of the run: it killed them
    killed: tuple[str, ...] = ()
    # the copies whose game crashed with an access violation, their dump and its fault (take_crash_dump), in lines
    crashes: list[str] = field(default_factory=list)

    def events(self, key: str, kind: str | None = None) -> list[dict]:
        return [e for e in events(self.logs[key]) if kind is None or e["event"] == kind]

    def net(self, tag: str) -> str:
        """The net probe's lines of each of a copy's processes (<outdir>\\heap\\<tag>\\<pid>.net, by file name)."""
        return "".join(p.read_text(encoding="utf-8", errors="replace")
                       for p in sorted((self.outdir / "heap" / tag).glob("*.net")))

    def reload_problems(self, tag: str) -> list[str]:
        """A copy's second process (tag) loaded the campaign its first process saved last: its first fingerprint
        ("hist" event, logged after the load) is the one the first process logged with its "@save"."""
        saved = re.findall(r"CoopHarness: save slot=(\d+) frames=(\d+) fp=(\S+)", self.logs.get(f"{tag}1", ""))
        if not saved:
            return [f"{tag}1: no save line"]
        slot, frames, fp = saved[-1]
        loaded = [e["fp"] for e in self.events(tag, "hist")]
        if loaded[:1] != [fp]:
            return [f"{tag}: the campaign loaded is not the one saved in slot {slot} ({frames} frames, fp {fp}); "
                    f"first fingerprint after the load: {loaded[:1]}"]
        return []

    def problems(self, expect: dict[str, list[str]] | None = None, forbid: dict[str, list[str]] | None = None,
                 match: dict[str, list[str]] | None = None) -> list[str]:
        """Every log finished with no wait timeout or forbidden line and passes line_problems; the final campaign
        fingerprints agree."""
        found = []
        ignored = any(IGNORED_BEATS in text for text in self.logs.values())
        for key, text in self.logs.items():
            if not text:
                found.append(f"{key}: no log")
                continue
            if not self.events(key, "done"):
                found.append(f"{key}: did not finish")
            for e in self.events(key, "wait"):
                if e["result"] != "met":
                    found.append(f"{key}: wait {e['wait']} {e['result']}")
            forbidden = [m for m in FORBIDDEN.finditer(text) if not (m.group(0) == "DESYNC" and key[0] in self.desync)]
            for m in forbidden[:3]:
                found.append(f"{key}: forbidden: {_line_at(text, m.start())}")
            found += script_warning_problems(key, text, self.allow_warnings)
            if not ignored and (pos := text.find(DEAF)) >= 0:
                found.append(f"{key}: link lost one way: {_line_at(text, pos)}")
        for tag, text in self.heap.items():
            if report := HEAP_REPORT.search(text):
                found.append(f"{tag}: heap check: {report.group(0)}")
        found += line_problems(self.logs, expect, forbid, match)
        fps = {k: ([e["fp"] for e in self.events(k, "hist")] or [""])[-1] for k in self.final}
        if not all(fps.values()) or len(set(fps.values())) != 1:
            found.append("final fingerprints differ: " + " ".join(f"{k}={v}" for k, v in fps.items()))
        return found

    def notes(self) -> list[str]:
        """What the run shows that is no failure by itself: the engine's double frees at exit (HEAP_EXIT) per copy,
        the copies the runner killed at the end, and the crashes and their dumps (a crash before the last step also
        fails the run)."""
        return [f"{tag}: heap check: {n} engine exit double free(s): UObject::StaticExit destroys every X2EventManager, "
                f"and each one built from the class default object frees the default's critical section again "
                f"(an engine defect)"
                for tag, text in self.heap.items() if (n := len(HEAP_EXIT.findall(text)))] + [
            f"{tag}: did not exit within {game.QUIT_SECONDS} s of the runner's request: killed"
            for tag in self.killed] + self.crashes

    def check(self, expect: dict[str, list[str]] | None = None, forbid: dict[str, list[str]] | None = None,
              match: dict[str, list[str]] | None = None, also: list[str] | None = None) -> None:
        """also: problems the test found itself (e.g. comparing two logs). The notes() are printed, and listed after
        the problems of a failed check."""
        found = self.problems(expect, forbid, match) + (also or [])
        notes = self.notes()
        for note in notes:
            print(f"{self.name}: {note}")
        assert not found, f"{self.name}: logs in {self.outdir}\n  " + "\n  ".join(
            found + (["information:", *notes] if notes else []))


def line_problems(logs: dict[str, str], expect: dict[str, list[str]] | None = None,
                  forbid: dict[str, list[str]] | None = None, match: dict[str, list[str]] | None = None) -> list[str]:
    """Each log (key -> text) holds its expected lines, matches its regular expressions (match) and holds none of its
    forbidden lines (forbid: error lines of one copy)."""
    found = []
    for key, text in logs.items():
        for line in (expect or {}).get(key, []):
            if line not in text:
                found.append(f"{key}: missing: {line}")
        for pattern in (match or {}).get(key, []):
            if not re.search(pattern, text):
                found.append(f"{key}: no line matches: {pattern}")
        for line in (forbid or {}).get(key, []):
            if line in text:
                found.append(f"{key}: forbidden: {_line_at(text, text.index(line))}")
    return found


def _line_at(text: str, pos: int) -> str:
    end = text.find("\n", pos)
    return text[text.rfind("\n", 0, pos) + 1:end if end >= 0 else None].strip()


class RunStopped(AssertionError):
    """A copy failed in a way no later step undoes, so the runner stopped the run before the scenario's timeout."""


def heap_log(folder: Path) -> str:
    """The heap check's logs of one copy (one file per process), in one text."""
    return "".join(p.read_text(encoding="utf-8", errors="replace") for p in sorted(folder.glob("*.log")))


def _failure(copies, procs: dict, desync: tuple[str, ...] = (), allow_hang: bool = False,
             heap: Path | None = None) -> tuple[str, str] | None:
    """The first copy whose current process failed for good, and how: the heap check reported a block freed twice
    (heap: the run's folder of its logs, a folder per copy), a harness wait timed out, the campaign desynced, the
    game logged a line that comes before a hang (HANG), a guest left a host that stopped hearing it (DEAF) with no
    log of @ignorebeats, or the game exited before its last step (a crash). problems() fails a run on each of these
    but the hang line. A copy in desync (Scenario.desync) may log DESYNC; allow_hang (Scenario.allow_hang) lets every
    copy log a hang line."""
    for c in copies:
        p = procs.get(c.tag)
        exited = p is not None and p.poll() is not None  # polled before the read: the log read is then complete
        text = game.read_log(c)
        # before the exit: the heap check ends the game right after its report
        if heap is not None and (report := HEAP_REPORT.search(heap_log(heap / c.tag))):
            return c.tag, f"heap check: {report.group(0)}"
        step, done = "", False
        for e in events(text):
            if e["event"] == "step":
                step = e["cmd"]
            elif e["event"] == "wait" and e["result"] != "met":
                return c.tag, f"wait {e['wait']} {e['result']} (step {step})"
            elif e["event"] == "done":
                done = True
        if c.tag not in desync and (pos := text.find("DESYNC")) >= 0:
            return c.tag, _line_at(text, pos)
        if not allow_hang and (m := HANG.search(text)):
            return c.tag, f"hang: {_line_at(text, m.start())}"
        if (pos := text.find(DEAF)) >= 0 and not any(IGNORED_BEATS in game.read_log(o) for o in copies):
            return c.tag, f"link lost one way: {_line_at(text, pos)}"
        if exited and not done:
            return c.tag, f"the game exited with code {p.returncode} before its last step"
    return None


def take_crash_dump(key: str, proc, outdir: Path, since: float, folder: Path = CRASH_DUMPS,
                    wait: float = DUMP_WAIT_SECONDS) -> list[str]:
    """A game process (key: its log's name, "A", or "B1" for a copy's first process) that ended with an access
    violation: copies the dump Windows wrote of it since `since` (time.time()) from `folder` into outdir as
    "<key>-<file>", and reads its fault (tools/minidump_info.py), the known race named. Waits up to `wait` s for the
    file to appear and stop growing. Returns the lines for the run's notes: none for a process running or ended
    another way."""
    if proc.poll() is None or proc.returncode & 0xFFFFFFFF != ACCESS_VIOLATION:
        return []
    head = f"{key}: the game crashed (exit code 0x{ACCESS_VIOLATION:08X}, an access violation; pid {proc.pid})"
    deadline = time.monotonic() + wait
    dump, size = None, -1
    while True:
        found = sorted((p for p in folder.glob(f"XCom2.exe*.{proc.pid}.dmp") if p.stat().st_mtime >= since),
                       key=lambda p: p.stat().st_mtime)
        now = found[-1].stat().st_size if found else -1
        if now > 0 and now == size:
            dump = found[-1]
            break
        if time.monotonic() > deadline:
            dump = found[-1] if found else None
            break
        size = now
        time.sleep(0.5)
    if dump is None:
        return [f"{head}; no dump of it in {folder} within {wait:g} s (Windows' LocalDumps setting off?)"]
    kept = outdir / f"{key}-{dump.name}"
    shutil.copyfile(dump, kept)
    try:
        fault = minidump_info.read_fault(kept)
    except (ValueError, KeyError, struct.error) as e:
        return [f"{head}; dump {kept}: unreadable ({e!r})"]
    return [f"{head}; dump {kept}", *(f"{key}:   {line}" for line in minidump_info.describe(fault))]


def _wait_for(copies, kind: str, deadline: float, check=lambda: None, ended=lambda: False) -> set[str]:
    """Wait until every copy's log holds a harness event of this kind, or ended() is true; returns the tags that
    hold it. check() runs before every look at the logs; it raises to stop the wait."""
    met: set[str] = set()
    while True:
        check()
        for c in copies:
            if c.tag not in met and any(e["event"] == kind for e in events(game.read_log(c))):
                met.add(c.tag)
        if len(met) == len(copies) or ended() or time.monotonic() > deadline:
            return met
        time.sleep(2)


def _sleep_until_done(copies, seconds: float) -> None:
    """Sleep `seconds`, or less once one of these copies' logs holds its "done" event (read every KILL_POLL_SECONDS)."""
    end = time.monotonic() + seconds
    while copies and time.monotonic() < end:
        if any(DONE_EVENT in game.read_log(c) for c in copies):
            return
        time.sleep(KILL_POLL_SECONDS)
    time.sleep(max(0.0, end - time.monotonic()))


def _launch(copies, procs: dict, outdir: Path, key, native: Path, normal_graphics: bool, player_menu: bool,
            check=lambda: None, deadline: float = math.inf, packet_sim: dict[str, game.PacketSim] | None = None,
            lost_handshake: tuple[str, ...] = (), net_probe: bool = False, heap_check: bool = True,
            red_screens: bool = True) -> None:
    """Start these copies. A copy sometimes hangs at engine start (log stops before any mod code): then all of
    them start again, so their steps keep their relative timing. key(copy): the name of its log. native: the run's
    copy of the native DLL (Pin.dll). check(): runs during the wait for the copies' harness; it raises to
    stop the run. No wait goes past deadline (time.monotonic()), and no start comes after it. packet_sim,
    lost_handshake, net_probe, heap_check, red_screens: the Scenario's."""
    for attempt in range(1, LAUNCH_TRIES + 1):
        for c in copies:
            procs[c.tag] = game.start(c, (native, outdir / "heap" / c.tag), heap_check, normal_graphics,
                                      player_menu, (packet_sim or {}).get(c.tag), c.tag in lost_handshake,
                                      net_probe, red_screens)
        ready = _wait_for(copies, "ready", min(time.monotonic() + READY_SECONDS, deadline), check)
        if len(ready) == len(copies) or attempt == LAUNCH_TRIES:
            return
        if time.monotonic() >= deadline:
            raise RunStopped(f"the run's time ran out at start {attempt} of {LAUNCH_TRIES}: "
                             f"{', '.join(c.tag for c in copies if c.tag not in ready)} logged no \"ready\"")
        for c in copies:
            game.stop(procs[c.tag])
        for c in copies:
            (outdir / f"Launch-{key(c)}-start{attempt}.log").write_text(game.read_log(c), encoding="utf-8")
            c.log.unlink(missing_ok=True)


class _MemoryPeaks(threading.Thread):
    """The peak working set and private bytes of every running game process, sampled every 2 s, by log key. Every
    fifth sample also goes to memory.csv in the run's folder: key, seconds since the process started (the clock of
    its log's "[secs]" stamps, to a few seconds), working set MB, private MB, handle count. A process whose private
    bytes pass limit_mb is killed at that sample, and over holds its key and MB."""

    def __init__(self, procs: dict, outdir: Path, limit_mb: float = PRIVATE_LIMIT_MB):
        super().__init__(daemon=True)
        self.procs = procs
        self.outdir = outdir
        self.limit_mb = limit_mb
        self.over: dict[str, int] = {}
        self.mb: dict[str, tuple[float, float]] = {}
        self.series: list[list] = []
        self._lock = threading.Lock()
        self._done = threading.Event()

    def run(self) -> None:
        count = 0
        while not self._done.wait(2):
            count += 1
            for tag, p in list(self.procs.items()):
                if p.poll() is not None:
                    continue
                try:
                    proc = psutil.Process(p.pid)
                    m = proc.memory_info()
                    row = [tag, round(time.time() - proc.create_time()), round(m.rss / 2**20),
                           round(m.private / 2**20), proc.num_handles()] if count % 5 == 0 else None
                    if m.private / 2**20 > self.limit_mb:
                        proc.kill()
                        self.over.setdefault(tag, round(m.private / 2**20))
                except psutil.Error:
                    continue
                with self._lock:
                    rss, private = self.mb.get(tag, (0.0, 0.0))
                    self.mb[tag] = (max(rss, m.rss / 2**20), max(private, m.private / 2**20))
                    if row:
                        self.series.append(row)

    def raise_over(self, name: str) -> None:
        """Stop the run `name` once a copy passed the limit."""
        if self.over:
            tag, mb = next(iter(self.over.items()))
            raise RunStopped(f"{name}: stopped: {tag} reached {mb} MB of private bytes, past the {self.limit_mb:.0f} MB "
                             f"limit, and the runner killed it\n  log: {self.outdir / f'Launch-{tag}.log'}")

    def rename(self, tag: str, key: str) -> None:
        """The copy's process so far is logged as `key` (its first process, before a restart or rejoin)."""
        with self._lock:
            if tag in self.mb:
                self.mb[key] = self.mb.pop(tag)
            for row in self.series:
                if row[0] == tag:
                    row[0] = key

    def stop(self) -> dict[str, tuple[float, float]]:
        self._done.set()
        self.join()
        (self.outdir / "memory.csv").write_text("key,seconds,ws_mb,private_mb,handles\n"
                                                + "".join(",".join(map(str, row)) + "\n" for row in self.series),
                                                encoding="utf-8")
        return {k: (round(rss), round(private)) for k, (rss, private) in sorted(self.mb.items())}


class _Stranger(threading.Thread):
    """One of Scenario.strangers. It reads the copy's log as it grows, every 50 ms: a handoff's history transfer can
    end within 2 s, and the close has to come while it runs."""

    def __init__(self, copy, port: int, opened: str, closed: str, record: Path):
        super().__init__(daemon=True)
        self.copy = copy
        self.port = port
        self.lines = [opened.encode("utf-8"), closed.encode("utf-8")]
        self.record = record
        self.sock: socket.socket | None = None
        self._done = threading.Event()

    def note(self, what: str) -> None:
        with self.record.open("a", encoding="utf-8") as f:
            f.write(f"{datetime.now():%H:%M:%S.%f} {what}\n")

    def run(self) -> None:
        offset, carry, step = 0, b"", 0
        while step < 2 and not self._done.wait(0.05):
            try:
                with self.copy.log.open("rb") as f:
                    if f.seek(0, os.SEEK_END) < offset:
                        offset, carry = 0, b""    # a launch retry wrote a new log
                    f.seek(offset)
                    chunk = f.read()
            except FileNotFoundError:
                continue
            offset += len(chunk)
            data = carry + chunk
            while step < 2 and (at := data.find(self.lines[step])) >= 0:
                data = data[at + len(self.lines[step]):]
                if step == 0:
                    self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                    self.sock.bind(("127.0.0.1", 0))
                    self.sock.sendto(STUN_BINDING + os.urandom(12), ("127.0.0.1", self.port))
                    self.note(f"sent a STUN binding request from port {self.sock.getsockname()[1]} to {self.port}")
                else:
                    self.sock.close()
                    self.note("closed the socket")
                step += 1
            carry = data[-max(len(line) for line in self.lines):]

    def stop(self) -> None:
        self._done.set()
        if self.ident is not None:    # a run that failed before its launch never started it
            self.join()
        if self.sock is not None:
            self.sock.close()


class _OnLine(threading.Thread):
    """Acts once a copy's log has a line (act). It reads the log as it grows, every 50 ms; stop ends it early."""

    def __init__(self, watched, line: str, record: Path):
        super().__init__(daemon=True)
        self.watched = watched
        self.line = line.encode("utf-8")
        self.record = record
        self._done = threading.Event()

    def note(self, what: str) -> None:
        with self.record.open("a", encoding="utf-8") as f:
            f.write(f"{datetime.now().isoformat()} {what}\n")

    def run(self) -> None:
        offset, carry = 0, b""
        while not self._done.wait(0.05):
            try:
                with self.watched.log.open("rb") as f:
                    if f.seek(0, os.SEEK_END) < offset:
                        offset, carry = 0, b""    # a launch retry wrote a new log
                    f.seek(offset)
                    chunk = f.read()
            except FileNotFoundError:
                continue
            offset += len(chunk)
            data = carry + chunk
            if self.line in data:
                break
            carry = data[-len(self.line):]
        else:
            return
        self.act()

    def act(self) -> None:
        raise NotImplementedError

    def stop(self) -> None:
        self._done.set()
        if self.ident is not None:
            self.join()


class _Freeze(_OnLine):
    """One of Scenario.freezes."""

    def __init__(self, tag: str, watched, procs: dict, line: str, seconds: float, record: Path):
        super().__init__(watched, line, record)
        self.tag = tag
        self.procs = procs
        self.seconds = seconds

    def act(self) -> None:
        proc = self.procs[self.tag]
        game.suspend(proc)
        self.note(f"suspended {self.tag} (pid {proc.pid}) for {self.seconds:g} s")
        # the run's end (stop) resumes it early: a suspended game cannot exit
        self._done.wait(self.seconds)
        game.resume(proc)
        self.note(f"resumed {self.tag}")


class _Key(_OnLine):
    """One of Scenario.keys."""

    def __init__(self, tag: str, watched, procs: dict, line: str, delay: float, key: str, record: Path):
        super().__init__(watched, line, record)
        self.tag = tag
        self.procs = procs
        self.delay = delay
        self.key = key

    def act(self) -> None:
        if self._done.wait(self.delay):
            return
        proc = self.procs[self.tag]
        windows = desktop.post_key(proc.pid, self.key)
        self.note(f"posted {self.key} to {self.tag} (pid {proc.pid}, {windows} windows)")


FREEZE_LINE = re.compile(r"^(\S+) (suspended|resumed) ", re.M)


def freeze_times(outdir: Path, n: int = 1) -> tuple[datetime | None, datetime | None]:
    """When freeze n of a run suspended its game, and when it resumed it (None: it did not)."""
    path = outdir / f"Freeze-{n}.log"
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    found = {what: datetime.fromisoformat(at) for at, what in FREEZE_LINE.findall(text)}
    return found.get("suspended"), found.get("resumed")


WORLD_AT = re.compile(r"^\[(\d+\.\d+)\] Log: Bringing World \S+ up for play \(\d+\) at (\d{4}\.\d\d\.\d\d-\d\d\.\d\d\.\d\d)",
                      re.M)


def wall_time(text: str, needle: str) -> datetime | None:
    """When a log's first line holding needle was written, to the second: the engine logs the wall clock with each
    map it brings up, and every line the seconds since its start."""
    at = text.find(needle)
    if at < 0:
        return None
    stamp = re.search(r"\[(\d+\.\d+)\]", text[text.rfind("\n", 0, at) + 1:at + len(needle)])
    anchors = [(float(o), datetime.strptime(w, "%Y.%m.%d-%H.%M.%S")) for o, w in WORLD_AT.findall(text)]
    if stamp is None or not anchors:
        return None
    offset, clock = anchors[0]
    return clock + timedelta(seconds=float(stamp.group(1)) - offset)


def run(name: str, pin: build.Pin, scenario: Scenario,
        on_start: Callable[[Path], None] | None = None) -> RunResult:
    """Runs the scenario with the pin's mod package and native DLL. on_start gets the run's folder once it exists,
    before the run waits for its lease."""
    tags = sorted(scenario.steps)
    if tags != list(TAGS[: len(tags)]):
        raise ValueError(f"steps must be for copies A, B, ... in order, not {tags}")
    if pin.kind == "player":
        # the player's DLL has no lab part: no heap check, no net probe, and nothing that loses a packet
        if scenario.lost_handshake:
            raise ValueError(f"{name}: lost_handshake needs the lab build of the native DLL, and COOP_NATIVE is player")
        scenario = replace(scenario, heap_check=False, net_probe=False)
    runs = workspace() / "runs"
    runs.mkdir(parents=True, exist_ok=True)
    # unique even when two worktrees run the same test in the same second
    outdir = Path(tempfile.mkdtemp(prefix=f"{datetime.now():%Y%m%d-%H%M%S}-{name}-", dir=runs))
    if on_start:
        on_start(outdir)
    # the run's folder keeps the DLL its copies loaded
    native = outdir / pin.dll.name
    shutil.copyfile(pin.dll, native)
    shutil.copyfile(pin.dll.with_suffix(".ini"), native.with_suffix(".ini"))
    with lease(len(tags), outdir.name, whole_lab=scenario.whole_lab) as held:
        # a shot newer than the lease is this run's: the lease holds the copies from here until the shots are moved out
        leased_at = time.time()
        admitted = time.monotonic()
        # a whole-lab run holds the lab scenario.timeout from its admission, its starts included
        cap = admitted + scenario.timeout if scenario.whole_lab else math.inf
        copies = {c.tag: c for c in held.copies}
        procs = {}
        logs: dict[str, str] = {}
        shots: list[str] = []
        installed: dict[str, str] = {}   # copy tag -> its fixture's file name
        saved: dict[str, str] = {}       # copy tag -> the file of its first process's last save
        fmt = lambda tag, steps: [s.replace("{port}", str(held.port)).replace("{fixture}", installed.get(tag, "{fixture}"))
                                  .replace("{saved}", saved.get(tag, "{saved}")) for s in steps]
        crashes: list[str] = []
        dumped: set[int] = set()    # the processes take_crash_dump has looked at

        def note_crash(key: str, proc) -> list[str]:
            """A process that crashed: its dump into the run's folder, its fault printed and kept for the notes."""
            if proc is None or proc.pid in dumped or proc.poll() is None:
                return []
            dumped.add(proc.pid)
            lines = take_crash_dump(key, proc, outdir, leased_at)
            for line in lines:
                print(f"{name}: {line}")
            crashes.extend(lines)
            return lines

        def stop_on_failure():
            peaks.raise_over(name)
            failed = _failure(list(copies.values()), procs, scenario.desync, scenario.allow_hang,
                              outdir / "heap" if scenario.heap_check else None)
            if failed:
                tag, how = failed
                crash = note_crash(tag, procs.get(tag))
                raise RunStopped(f"{name}: stopped at the first failure: {tag}: {how}\n"
                                 f"  log: {outdir / f'Launch-{tag}.log'}" + "".join(f"\n  {line}" for line in crash))

        peaks = _MemoryPeaks(procs, outdir)
        peaks.start()
        strangers = [_Stranger(copies[tag], held.port, opened, closed, outdir / f"Stranger-{n}.log")
                     for n, (tag, opened, closed) in enumerate(scenario.strangers, 1)]
        freezes = [_Freeze(tag, copies[other], procs, line, seconds, outdir / f"Freeze-{n}.log")
                   for n, (tag, other, line, seconds) in enumerate(scenario.freezes, 1)]
        keys = [_Key(tag, copies[tag], procs, line, delay, key, outdir / f"Key-{n}.log")
                for n, (tag, line, delay, key) in enumerate(scenario.keys, 1)]
        try:
            # before the fixtures go in: clearing after them would delete the saves the scenario loads
            for c in copies.values():
                game.clear_saves(c)
            for tag, fixture in scenario.fixtures.items():
                installed[tag] = fixtures.install(copies[tag].game, fixture)
            for tag, c in copies.items():
                game.prepare(c, pin.package, pin.harness_package, fmt(tag, scenario.steps[tag]), scenario.cutscenes,
                             scenario.extra_mods.get(tag, []), scenario.normal_graphics, scenario.end_screens, native,
                             tag not in scenario.no_chl_component, scenario.normal_speed)
            for watcher in strangers + freezes + keys:    # after prepare has removed the last run's logs
                watcher.start()
            # copy tag -> (steps of its next process or None for its first, how it starts: "rejoin" kills the
            # running process once it is done, "restart" waits for it to exit, "first" starts the copy)
            second = {tag: (steps, "rejoin") for tag, steps in scenario.rejoin.items()}
            killed: set[str] = set()    # rejoin copies whose first process the runner has killed
            second.update({tag: (steps, "restart") for tag, steps in scenario.restart.items()})
            second.update({tag: (None, "first") for tag in scenario.start_after if tag not in second})
            _launch([c for tag, c in copies.items() if second.get(tag, (None, ""))[1] != "first"], procs, outdir,
                    lambda c: c.tag, native, scenario.normal_graphics, scenario.player_menu,
                    lambda: peaks.raise_over(name), cap, scenario.packet_sim, scenario.lost_handshake,
                    scenario.net_probe, scenario.heap_check, scenario.red_screens)
            deadline = min(cap, time.monotonic() + scenario.timeout)
            while second and time.monotonic() < deadline:
                stop_on_failure()
                for tag, (steps, how) in list(second.items()):
                    c = copies[tag]
                    if how == "rejoin" and tag not in killed and any(e["event"] == "done" for e in events(game.read_log(c))):
                        written_by = time.monotonic() + 15
                        taken = len(re.findall(r"cmd=@?shot\b", game.read_log(c)))
                        while not game.shots_written(c, taken) and time.monotonic() < written_by:
                            time.sleep(0.2)
                        game.stop(procs[tag])
                        killed.add(tag)
                    if how == "rejoin":
                        due = tag in killed
                    elif how == "restart":
                        due = procs[tag].poll() is not None
                    else:
                        due = True
                    other, line = scenario.start_after.get(tag, (None, ""))
                    if other is not None:
                        due = due and other not in second and line in game.read_log(copies[other])
                    if not due:
                        continue
                    del second[tag]
                    if how == "first":
                        _launch([c], procs, outdir, lambda c: c.tag, native, scenario.normal_graphics,
                                scenario.player_menu, lambda: peaks.raise_over(name), deadline, scenario.packet_sim,
                                scenario.lost_handshake, scenario.net_probe, scenario.heap_check, scenario.red_screens)
                        continue
                    game.stop(procs[tag])
                    note_crash(f"{tag}1", procs[tag])    # a restart's first process crashed at its exit
                    logs[f"{tag}1"] = game.read_log(c)
                    game.keep_last_log(c)    # the next start's native DLL keeps that game (archive.rs)
                    peaks.rename(tag, f"{tag}1")
                    slots = fixtures.SAVE_LINE.findall(logs[f"{tag}1"])
                    if slots and any("{saved}" in s for s in steps):
                        saved[tag] = fixtures.saved_file(c.game / "SaveData", int(slots[-1][0]), outdir.stat().st_ctime).name
                    game.write_steps(c, fmt(tag, steps), scenario.cutscenes, scenario.end_screens, scenario.normal_speed)
                    _launch([c], procs, outdir, lambda c: f"{c.tag}2", native, scenario.normal_graphics,
                            scenario.player_menu, lambda: peaks.raise_over(name), deadline, scenario.packet_sim,
                            scenario.lost_handshake, scenario.net_probe, scenario.heap_check, scenario.red_screens)
                if second:
                    _sleep_until_done([copies[tag] for tag, (_, how) in second.items()
                                       if how == "rejoin" and tag not in killed], 2)
            end_tag, end_line = scenario.end_on or (None, "")
            _wait_for(list(copies.values()), "done", deadline, stop_on_failure,
                      lambda: end_tag is not None and end_line in game.read_log(copies[end_tag]))
        finally:
            # the logs are kept whatever happened, an exception at start included. They end where the run ended: a
            # game's exit can log more (a guest's disconnect in its host's log).
            for tag, c in copies.items():
                logs[tag] = game.read_log(c)
            for watcher in freezes + keys:    # first: a suspended game cannot exit
                watcher.stop()
            ended = game.end_games(list(procs.values()))
            killed_at_end = tuple(tag for tag, p in procs.items() if p in ended)
            for tag, p in procs.items():
                note_crash(tag, p)
            peak_mb = peaks.stop()
            for stranger in strangers:
                stranger.stop()
            for tag, c in copies.items():
                if tag in scenario.extra_mods:
                    game.remove_extra_mods(c)
            for key, text in logs.items():
                (outdir / f"Launch-{key}.log").write_text(text, encoding="utf-8")
            for tag, c in copies.items():
                if (native_log := game.native_logs(c) / f"{game.NATIVE}.log").exists():
                    shutil.copyfile(native_log, outdir / f"Native-{tag}.log")
            for tag, c in copies.items():
                folder = c.game / "ScreenShots" / "PCConsole"
                taken = [p for p in folder.glob("*") if p.stat().st_mtime >= leased_at] if folder.is_dir() else []
                # moved, not copied: a film (@film) leaves hundreds of 2.7 MB shots in the copy
                for shot in sorted(taken, key=lambda p: p.stat().st_mtime):
                    shutil.move(shot, outdir / f"{tag}-{shot.name}")
                    shots.append(f"{tag}-{shot.name}")
            # the games of this lease that a later start kept (game.kept_games), copied: later leases' starts add
            # folders there and prune the oldest
            for tag, c in copies.items():
                for kept in game.kept_games(c, leased_at):
                    shutil.copytree(kept, outdir / f"CoopLogs-{tag}" / kept.name)
            # after the games' exit, before the lease ends: the next lease's start clears the copies' saves
            for tag, c in copies.items():
                game.keep_saves(c, fixtures.run_saves(outdir, tag), installed.get(tag))
    heap = {tag: heap_log(outdir / "heap" / tag) for tag in tags} if scenario.heap_check else {}
    return RunResult(name, outdir, dict(sorted(logs.items())), final=[t for t in tags if t not in scenario.apart],
                     games={tag: c.game for tag, c in copies.items()}, peak_mb=peak_mb, desync=scenario.desync,
                     allow_warnings=scenario.allow_warnings,
                     heap=heap, shots=shots, killed=killed_at_end, crashes=crashes)
