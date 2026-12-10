"""How coopkit.game.start starts a copy, and coopkit.scriptunit starts the SDK's engine, around the game's
single-instance mutex and the locks "mutex" and "launch", against a fake platform: a clock, the named mutex
"UnrealEngine3_8", game processes that exit with code 1 when it exists (as XCom2.exe's WinMain does), handle64's output,
the process list. The lock files are real, in tmp_path; a mod build holds locks\\sdk.lock for its whole run and
locks\\mutex.lock while a compiler starts, as tools\\build_mod.ps1 does, by opening the file shared with no one.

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

from coopkit import game, lab, scriptunit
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
        self.children = {}      # pid -> (pid, name) of its child processes
        self.looked = []        # the pids handle64 looked at
        self.handle64_hangs = 0  # the next looks that raise TimeoutExpired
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

    def popen(self, args, cwd, env=None, **popen):
        self.on_popen()
        g = FakeGame(self, 4242 + len(self.games))
        g.args = args
        self.games.append((self.now, g))
        return g

    def handle64(self, args, timeout=None, **kwargs):
        pid = int(args[args.index("-p") + 1])    # one process: handle64 without -p can block for minutes
        self.looked.append(pid)
        if self.handle64_hangs:
            self.handle64_hangs -= 1
            assert timeout, "handle64 without a timeout would block"
            raise subprocess.TimeoutExpired(args, timeout)
        line = (f"XCom2.exe          pid: {pid}   type: <Unknown type>    "
                "2F4: \\Sessions\\1\\BaseNamedObjects\\UnrealEngine3_8")
        return SimpleNamespace(stdout=line if self.holder == pid else "No matching handles found.\n")

    def close_remote_handle(self, pid, handle):
        assert self.holder == pid and handle == 0x2F4
        self.holder = None

    def process_iter(self, attrs):
        return [SimpleNamespace(info={"pid": pid, "name": name, "exe": exe}) for pid, name, exe in self.processes]

    def process(self, pid):
        return SimpleNamespace(children=lambda recursive: [SimpleNamespace(pid=c, name=lambda n=n: n)
                                                           for c, n in self.children.get(pid, [])])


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
                                                            CREATE_NO_WINDOW=subprocess.CREATE_NO_WINDOW,
                                                            TimeoutExpired=subprocess.TimeoutExpired))
    monkeypatch.setattr(game, "psutil", SimpleNamespace(process_iter=world.process_iter, Process=world.process,
                                                        Error=Exception))
    monkeypatch.setattr(game, "desktop", SimpleNamespace(tame=lambda pid, slot: None))
    monkeypatch.setattr(game, "_close_remote_handle", lambda pid, handle: world.close_remote_handle(pid, handle))
    monkeypatch.setattr(game, "_mutex_exists", lambda: world.holder is not None)
    world.loaded = []    # (pid, DLL) per load of the native DLL into a running game
    monkeypatch.setattr(game, "_load_dll", lambda pid, dll: world.loaded.append((pid, dll)))
    return world


@pytest.fixture
def copy(tmp_path):
    c = Copy("A", tmp_path / "test-install" / "XCom2-WarOfTheChosen", 0)
    (c.game / "Logs").mkdir(parents=True)
    c.bin.mkdir(parents=True)
    return c


def start(copy: Copy, **options):
    """game.start with the run's native DLL (runner.run copies it into the run's folder)."""
    run = copy.install.parent.parent / "run"
    return game.start(copy, (run / "WOTCCoopNative.asi", run / "heap" / copy.tag), **options)


def test_start_loads_the_native_dll_into_each_game_after_a_clean_marker(world, copy):
    # the mod refuses to host or join without the DLL, and the lab kills games on purpose: each start begins with no
    # start marker, so the DLL never starts in safe mode. break: load the DLL only with the heap check, or keep start.txt
    marker = game.native_logs(copy) / "start.txt"
    marker.parent.mkdir(parents=True)
    marker.write_text("state=running\r\nunclean=1\r\n")
    proc = start(copy, heap_check=False)
    assert world.loaded == [(proc.pid, copy.install.parent.parent / "run" / "WOTCCoopNative.asi")]
    assert not marker.exists()


def test_start_leaves_the_dll_to_ultimate_asi_loader_in_the_copy(world, copy, tmp_path):
    # with UAL as dinput8.dll the game loads Binaries\Win64\scripts\WOTCCoopNative.asi itself, as a player's game
    # does: prepare puts the run's DLL and ini there (new files, not writes through clean-reference's hard links), and
    # start loads nothing. break: inject the DLL anyway (it would load twice), or write into the hard-linked file
    run = tmp_path / "run"
    run.mkdir()
    (run / "WOTCCoopNative.asi").write_bytes(b"MZ lab build")
    (run / "WOTCCoopNative.ini").write_text("[WOTCCoopNative]\nEnabled=1\n")
    (copy.bin / game.UAL).write_bytes(b"MZ ual")
    scripts = copy.bin / "scripts"
    scripts.mkdir()
    reference = tmp_path / "clean-reference.asi"
    reference.write_bytes(b"MZ old")
    os.link(reference, scripts / "WOTCCoopNative.asi")
    package = tmp_path / "package"
    package.joinpath("Config").mkdir(parents=True)
    copy.game.joinpath("Config").mkdir()
    copy.game.joinpath("Config", "XComEngine.ini").write_text("[SystemSettings]\n")
    game.prepare(copy, package, package, ["1|@histinfo"], cutscenes=False, native=run / "WOTCCoopNative.asi")
    assert (scripts / "WOTCCoopNative.asi").read_bytes() == b"MZ lab build"
    assert (scripts / "WOTCCoopNative.ini").read_text() == "[WOTCCoopNative]\nEnabled=1\n"
    assert reference.read_bytes() == b"MZ old"
    start(copy)
    assert world.loaded == []


def test_start_waits_until_no_process_holds_the_mutex(world, copy):
    # a process outside the lab (a compile by hand) holds the mutex for 30 s. break: start without _wait_for_mutex (the
    # game exits with code 1)
    world.holder = SDK_COMPILER[0]
    world.at.append((30.0, lambda: setattr(world, "holder", None)))
    proc = start(copy)
    assert proc.poll() is None
    assert [when for when, _ in world.games] == [30.0]


def test_start_closes_the_new_games_mutex_within_a_poll_of_its_creation(world, copy):
    # the game creates its mutex 0.5 s after the process starts; the next copy starts once start() has closed it.
    # break: sleep 1 s between the checks (the mutex closes at 1.0 s)
    closed = []
    close = world.close_remote_handle
    world.close_remote_handle = lambda pid, handle: (closed.append(world.now), close(pid, handle))
    world.mutex_delay = 0.5
    start(copy)
    assert len(closed) == 1 and closed[0] <= 0.61


def test_a_player_menu_start_passes_steams_launch_options(world, copy):
    # Steam starts players' games with "-review -noRedScreens": the players' main menu (UIFinalShell) and no red
    # screens, so a stuck action ends at its time-out as on a player's machine. Scenario.red_screens=False turns the
    # red screens off alone. break: drop either option from PLAYER_MENU_ARGS, drop PLAYER_MENU_ARGS from the command
    # line, pass them on every start, or ignore red_screens
    start(copy, player_menu=True)
    start(copy)
    start(copy, red_screens=False)
    assert [("-review" in g.args, "-noRedScreens" in g.args) for _, g in world.games] == [(True, True), (False, False),
                                                                                         (False, True)]


def test_start_does_not_wait_for_a_mod_build_that_holds_the_sdk_lock(world, copy, tmp_path):
    # the build's compiler has closed its mutex, so a game start has no reason to wait for the build.
    # break: start under lock("sdk") (it waits 600 s and fails)
    (tmp_path / "locks").mkdir()
    build = open_unshared(tmp_path / "locks" / "sdk.lock")
    assert build is not None
    try:
        start(copy)
    finally:
        _k32.CloseHandle(build)
    assert [when for when, _ in world.games] == [0.0]


def test_start_waits_for_another_runners_start_that_holds_the_launch_lock(world, copy, tmp_path):
    # a runner of an older coopkit (launch lock, then SDK lock) holds locks\launch.lock while its new game's mutex is
    # open; two starts never overlap. break: start without lock("launch")
    (tmp_path / "locks").mkdir()
    other = open_unshared(tmp_path / "locks" / "launch.lock")
    assert other is not None
    world.at.append((20.0, lambda: _k32.CloseHandle(other)))
    start(copy)
    assert [when for when, _ in world.games] == [20.0]


def test_start_waits_for_a_compiler_that_is_starting(world, copy, tmp_path):
    # a build holds locks\mutex.lock from its compiler's start until the compiler closed its mutex (20 s).
    # break: start without lock("mutex"), or a FileLock that fails on the build's unshared open (PermissionError)
    (tmp_path / "locks").mkdir()
    compiler = open_unshared(tmp_path / "locks" / "mutex.lock")
    assert compiler is not None
    world.at.append((20.0, lambda: _k32.CloseHandle(compiler)))
    start(copy)
    assert [when for when, _ in world.games] == [20.0]


def test_a_compiler_start_that_keeps_the_mutex_lock_fails_the_start_as_a_lab_failure(world, copy, tmp_path):
    # break: a lock timeout that is not a LabFailure (TimeoutError)
    (tmp_path / "locks").mkdir()
    compiler = open_unshared(tmp_path / "locks" / "mutex.lock")
    try:
        with pytest.raises(LabFailure, match=r"mutex\.lock still held after 600 s"):
            start(copy)
    finally:
        _k32.CloseHandle(compiler)
    assert world.games == []


def test_a_compiler_start_cannot_take_the_mutex_lock_until_the_copy_closed_its_mutex(world, copy, tmp_path):
    # break: release the mutex lock before the game starts or before its mutex is closed
    mutex_lock = tmp_path / "locks" / "mutex.lock"
    compilers = []
    world.on_popen = lambda: compilers.append(open_unshared(mutex_lock))
    close = world.close_remote_handle
    world.close_remote_handle = lambda pid, handle: (compilers.append(open_unshared(mutex_lock)), close(pid, handle))
    start(copy)
    assert compilers == [None, None]
    after = open_unshared(mutex_lock)
    assert after is not None
    _k32.CloseHandle(after)


def test_release_mutex_closes_the_handle_of_the_child_that_the_engine_launcher_starts(world):
    # XComGame.com (the process started) starts XComGame.exe, which creates the mutex, and a conhost.exe. handle64 looks
    # at one process at a time and takes seconds for each: only the child that can hold the mutex.
    # break: look at the started process only (LabFailure after 60 s), or at every process of the tree
    launcher = SimpleNamespace(pid=5000, poll=lambda: None)
    world.children[5000] = [(5002, "conhost.exe"), (5001, "XComGame.exe")]
    world.holder = 5001
    assert game.release_mutex(launcher) is True
    assert world.holder is None
    assert world.looked == [5001]


def test_release_mutex_looks_again_after_a_handle64_that_does_not_end(world):
    # handle64 blocked for minutes on one process's handle names (run 20261204 build: 187 s).
    # break: run handle64 without a timeout (the fake raises TimeoutExpired, which ends the start)
    world.handle64_hangs = 1
    world.holder = 5000
    assert game.release_mutex(SimpleNamespace(pid=5000, poll=lambda: None)) is True
    assert world.holder is None
    assert world.looked == [5000, 5000]


def test_release_mutex_leaves_the_mutex_of_a_process_it_did_not_start(world):
    # a game from Steam (pid 99) holds the mutex while the engine starts and exits at once.
    # break: close the first UnrealEngine3_ handle found, whoever holds it
    world.holder = STEAM_GAME[0]
    with pytest.raises(LabFailure, match=r"no UnrealEngine3_8 mutex of pid 5000 within 60 s"):
        game.release_mutex(SimpleNamespace(pid=5000, poll=lambda: None))
    assert world.holder == STEAM_GAME[0]


def test_release_mutex_reports_a_process_that_ended_first(world):
    # break: raise the 60 s LabFailure, or return True
    assert game.release_mutex(SimpleNamespace(pid=5000, poll=lambda: 1)) is False


def test_the_script_test_engine_starts_under_the_mutex_lock_until_its_mutex_is_closed(world, tmp_path, monkeypatch):
    # coopkit.scriptunit starts the commandlet and the editor this way; the engine creates the same mutex as a game.
    # break: release the mutex lock before the mutex is closed, or never take it
    monkeypatch.setattr(scriptunit, "subprocess", SimpleNamespace(Popen=world.popen))
    mutex_lock = tmp_path / "locks" / "mutex.lock"
    seen = []
    world.on_popen = lambda: seen.append(open_unshared(mutex_lock))
    close = world.close_remote_handle
    world.close_remote_handle = lambda pid, handle: (seen.append(open_unshared(mutex_lock)), close(pid, handle))
    engine = scriptunit._start_engine(["XComGame.com", "run"], tmp_path)
    assert engine.poll() is None and world.holder is None
    assert seen == [None, None]
    after = open_unshared(mutex_lock)
    assert after is not None
    _k32.CloseHandle(after)


def test_a_mutex_held_past_the_wait_fails_the_start_as_a_lab_failure_naming_the_holders(world, copy):
    # break: start the game anyway after the wait, or name the lab's own copies (pid 88) as holders
    world.holder = STEAM_GAME[0]
    with pytest.raises(LabFailure) as failure:
        start(copy)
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
        start(copy)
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


def test_a_failed_lab_test_writes_its_failure_text_into_its_run_folder(tmp_path):
    # break: drop the write (pytest prints the text only at the session's end), or write it for a skipped test too (its
    # folder is the run that passed on this build)
    (tmp_path / "conftest.py").write_text(textwrap.dedent("""
        from pathlib import Path

        import pytest

        from coopkit.labplugin import RUN_FOLDER, pytest_runtest_makereport

        @pytest.fixture
        def play(request):
            def _play():
                folder = Path(request.config.rootpath) / request.node.name
                folder.mkdir()
                request.node.stash[RUN_FOLDER] = folder
            return _play
    """))
    (tmp_path / "test_lab.py").write_text(textwrap.dedent("""
        import pytest

        def test_fingerprints_differ(play):
            play()
            raise AssertionError("final fingerprints differ: A 1f2e B 3c4d")

        def test_already_passed(play):
            play()
            pytest.skip("already passed on build efc851ca")

        def test_passes(play):
            play()
    """))
    subprocess.run([sys.executable, "-m", "pytest", "-p", "no:cacheprovider", "-p", "no:xdist", str(tmp_path)],
                   cwd=tmp_path, capture_output=True, text=True, env={**os.environ, "PYTHONPATH": str(REPO)})
    text = (tmp_path / "test_fingerprints_differ" / "failure.txt").read_text(encoding="utf-8")
    assert text.startswith("test_lab.py::test_fingerprints_differ\n"
                           "AssertionError: final fingerprints differ: A 1f2e B 3c4d\n")
    assert 'raise AssertionError("final fingerprints differ: A 1f2e B 3c4d")' in text
    for name in ("test_already_passed", "test_passes"):
        assert (tmp_path / name).is_dir() and not (tmp_path / name / "failure.txt").exists()


def test_a_shot_the_game_has_not_finished_or_started_writing_is_not_written(tmp_path):
    # break: return True without reading the header, or without counting the log's shot steps, so the runner kills a
    # rejoin copy before its last shot is on disk
    copy = Copy("B", tmp_path / "XCom2-WarOfTheChosen", 1)
    folder = copy.game / "ScreenShots" / "PCConsole"
    folder.mkdir(parents=True)
    whole = b"BM" + (64).to_bytes(4, "little") + bytes(58)
    (folder / "ScreenShot00001.bmp").write_bytes(whole)
    assert game.shots_written(copy, 1)
    assert not game.shots_written(copy, 2)
    (folder / "ScreenShot00002.bmp").write_bytes(whole[:40])
    assert not game.shots_written(copy, 2)
