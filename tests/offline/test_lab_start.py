"""How coopkit.game.start starts a copy around the game's single-instance mutex and the SDK lock, against a fake
platform: a clock, the named mutex "UnrealEngine3_8", game processes that exit with code 1 when it exists (as
XCom2.exe's WinMain does), handle64's output, the process list. The lock files are real, in tmp_path; a mod build
holds locks\\sdk.lock as tools\\build_mod.ps1 does, by opening it shared with no one.

Every test names its break: the change to the code under test that turns it red.
"""
import ctypes
import os
import subprocess
import sys
import textwrap
from ctypes import wintypes as w
from pathlib import Path
from types import SimpleNamespace

import pytest

from coopkit import game, lab
from coopkit.lab import Copy, LabFailure

REPO = Path(__file__).resolve().parents[2]
SDK_COMPILER = (77, "XComGame.exe", r"C:\SDK\Binaries\Win64\XComGame.exe")
STEAM_GAME = (99, "XCom2.exe", r"C:\Steam\steamapps\common\XCOM 2\XCom2-WarOfTheChosen\Binaries\Win64\XCom2.exe")

_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_k32.CreateFileW.restype = w.HANDLE
_k32.CreateFileW.argtypes = [w.LPCWSTR, w.DWORD, w.DWORD, w.LPVOID, w.DWORD, w.DWORD, w.HANDLE]
_k32.CloseHandle.argtypes = [w.HANDLE]
INVALID_HANDLE = w.HANDLE(-1).value


def open_unshared(path: Path):
    """Open the file as tools\\build_mod.ps1 opens sdk.lock ([IO.File]::Open, FileShare None): the handle, or None
    when another handle has the file open."""
    handle = _k32.CreateFileW(str(path), 0xC0000000, 0, None, 4, 0, None)  # read+write, no sharing, OPEN_ALWAYS
    return None if handle == INVALID_HANDLE else handle


class World:
    """The platform start() talks to. `holder` is the pid of the process that holds the mutex, or None."""

    def __init__(self, lab_root: Path):
        self.now = 0.0
        self.holder = None
        self.at = []            # (time, action): runs once the clock reaches the time
        self.games = []         # (start time, FakeGame)
        self.on_popen = lambda: None
        self.mutex_delay = 0.0  # seconds from a game's start to its creating the mutex
        self.processes = [SDK_COMPILER, STEAM_GAME,
                          (88, "XCom2.exe", str(lab_root / "test-install-b" / "XCom2-WarOfTheChosen" / "Binaries"
                                                / "Win64" / "XCom2.exe"))]

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds
        for when, action in sorted(e for e in self.at if e[0] <= self.now):
            self.at.remove((when, action))
            action()

    def popen(self, args, cwd, env=None):
        self.on_popen()
        g = FakeGame(self, 4242 + len(self.games))
        g.args = args
        self.games.append((self.now, g))
        return g

    def handle64(self, args, **kwargs):
        pid = int(args[args.index("-p") + 1])
        line = (f"XCom2.exe          pid: {pid}   type: <Unknown type>    "
                "2F4: \\Sessions\\1\\BaseNamedObjects\\UnrealEngine3_8")
        return SimpleNamespace(stdout=line if self.holder == pid else "No matching handles found.\n")

    def close_remote_handle(self, pid, handle):
        assert self.holder == pid and handle == 0x2F4
        self.holder = None

    def process_iter(self, attrs):
        return [SimpleNamespace(info={"pid": pid, "name": name, "exe": exe}) for pid, name, exe in self.processes]


class FakeGame:
    """XCom2.exe: exits with code 1 when the mutex exists, else creates it."""

    def __init__(self, world: World, pid: int):
        self.pid = pid
        self.returncode = 1 if world.holder is not None else None
        if self.returncode is None:
            if world.mutex_delay:
                world.at.append((world.now + world.mutex_delay, lambda: setattr(world, "holder", pid)))
            else:
                world.holder = pid

    def poll(self):
        return self.returncode

    def kill(self):
        self.returncode = 1

    def wait(self, timeout=None):
        return self.returncode


@pytest.fixture
def world(tmp_path, monkeypatch):
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path))
    world = World(tmp_path)
    clock = SimpleNamespace(monotonic=world.monotonic, sleep=world.sleep)
    monkeypatch.setattr(game, "time", clock)
    monkeypatch.setattr(lab, "time", clock)
    monkeypatch.setattr(game, "subprocess", SimpleNamespace(Popen=world.popen, run=world.handle64,
                                                            CREATE_NO_WINDOW=subprocess.CREATE_NO_WINDOW))
    monkeypatch.setattr(game, "psutil", SimpleNamespace(process_iter=world.process_iter))
    monkeypatch.setattr(game, "desktop", SimpleNamespace(tame=lambda pid, slot: None))
    monkeypatch.setattr(game, "_close_remote_handle", lambda pid, handle: world.close_remote_handle(pid, handle))
    monkeypatch.setattr(game, "_mutex_exists", lambda: world.holder is not None)
    return world


@pytest.fixture
def copy(tmp_path):
    c = Copy("A", tmp_path / "test-install" / "XCom2-WarOfTheChosen", 0)
    (c.game / "Logs").mkdir(parents=True)
    c.bin.mkdir(parents=True)
    return c


def test_start_waits_until_no_process_holds_the_mutex(world, copy):
    # an SDK compile holds the mutex for 30 s. break: start without _wait_for_mutex (the game exits with code 1)
    world.holder = SDK_COMPILER[0]
    world.at.append((30.0, lambda: setattr(world, "holder", None)))
    proc = game.start(copy)
    assert proc.poll() is None
    assert [when for when, _ in world.games] == [30.0]


def test_start_closes_the_new_games_mutex_within_a_poll_of_its_creation(world, copy):
    # the game creates its mutex 0.5 s after the process starts; the next copy starts once start() has closed it.
    # break: sleep 1 s between the checks (the mutex closes at 1.0 s)
    closed = []
    close = world.close_remote_handle
    world.close_remote_handle = lambda pid, handle: (closed.append(world.now), close(pid, handle))
    world.mutex_delay = 0.5
    game.start(copy)
    assert len(closed) == 1 and closed[0] <= 0.61


def test_a_player_menu_start_passes_review_as_steam_does(world, copy):
    # the guide's copies show the players' main menu (UIFinalShell). break: drop PLAYER_MENU_ARGS from the command
    # line, or pass them on every start
    game.start(copy, player_menu=True)
    game.start(copy)
    assert ["-review" in g.args for _, g in world.games] == [True, False]


def test_start_waits_for_a_mod_build_that_holds_the_sdk_lock(world, copy, tmp_path):
    # break: start without lock("sdk"), or a FileLock that fails on the build's unshared open (PermissionError)
    (tmp_path / "locks").mkdir()
    build = open_unshared(tmp_path / "locks" / "sdk.lock")
    assert build is not None
    world.at.append((20.0, lambda: _k32.CloseHandle(build)))
    game.start(copy)
    assert [when for when, _ in world.games] == [20.0]


def test_a_mod_build_that_keeps_the_sdk_lock_fails_the_start_as_a_lab_failure(world, copy, tmp_path):
    # break: a lock timeout that is not a LabFailure (TimeoutError)
    (tmp_path / "locks").mkdir()
    build = open_unshared(tmp_path / "locks" / "sdk.lock")
    try:
        with pytest.raises(LabFailure, match=r"sdk\.lock still held after 600 s"):
            game.start(copy)
    finally:
        _k32.CloseHandle(build)
    assert world.games == []


def test_a_mod_build_cannot_take_the_sdk_lock_until_the_copy_closed_its_mutex(world, copy, tmp_path):
    # break: release the SDK lock before the game starts or before its mutex is closed
    sdk_lock = tmp_path / "locks" / "sdk.lock"
    builds = []
    world.on_popen = lambda: builds.append(open_unshared(sdk_lock))
    close = world.close_remote_handle
    world.close_remote_handle = lambda pid, handle: (builds.append(open_unshared(sdk_lock)), close(pid, handle))
    game.start(copy)
    assert builds == [None, None]
    after = open_unshared(sdk_lock)
    assert after is not None
    _k32.CloseHandle(after)


def test_a_mutex_held_past_the_wait_fails_the_start_as_a_lab_failure_naming_the_holders(world, copy):
    # break: start the game anyway after the wait, or name the lab's own copies (pid 88) as holders
    world.holder = STEAM_GAME[0]
    with pytest.raises(LabFailure) as failure:
        game.start(copy)
    assert world.games == []
    assert world.now >= game.MUTEX_WAIT_SECONDS
    message = str(failure.value)
    assert "UnrealEngine3_8" in message
    assert f"XComGame.exe (pid 77, {SDK_COMPILER[2]})" in message
    assert f"XCom2.exe (pid 99, {STEAM_GAME[2]})" in message
    assert "pid 88" not in message


def test_a_game_that_exits_at_start_is_a_lab_failure_that_names_the_mutex(world, copy):
    # a compile outside the lab's locks takes the mutex between the check and the game's start.
    # break: raise the exit without its cause, or as an error that is not a LabFailure
    world.on_popen = lambda: setattr(world, "holder", SDK_COMPILER[0])
    with pytest.raises(LabFailure) as failure:
        game.start(copy)
    message = str(failure.value)
    assert message.startswith("A exited at start with code 1 before it opened its log: UnrealEngine3_8 existed")
    assert f"XComGame.exe (pid 77, {SDK_COMPILER[2]})" in message


def test_pytest_reports_a_lab_failure_as_an_error_not_a_failed_test(tmp_path):
    # break: drop the conftest hooks (the lab failure counts as a failed test)
    (tmp_path / "conftest.py").write_text(
        "from coopkit.labplugin import pytest_report_teststatus, pytest_runtest_makereport\n")
    (tmp_path / "test_lab.py").write_text(textwrap.dedent("""
        from coopkit.lab import LabFailure

        def test_copy_did_not_start():
            raise LabFailure("A exited at start with code 1")

        def test_mod_is_wrong():
            assert 1 == 2
    """))
    out = subprocess.run([sys.executable, "-m", "pytest", "-p", "no:cacheprovider", "-p", "no:xdist", "-rA",
                          str(tmp_path)], cwd=tmp_path, capture_output=True, text=True,
                         env={**os.environ, "PYTHONPATH": str(REPO), "COLUMNS": "200"}).stdout
    assert ("LAB FAILURE test_lab.py::test_copy_did_not_start - coopkit.lab.LabFailure: A exited at start with code 1"
            in out)
    assert "FAILED test_lab.py::test_mod_is_wrong" in out
    assert "1 failed, 1 error" in out.splitlines()[-1]
