"""`python -m coopkit.lab stats`: the daily figures from a small runs folder. Each test makes the run folders it needs,
with the files' creation times set as the lab leaves them (WOTCCoopNative.asi when the run queued, heap\\<tag> when its
first copy asked to start, Launch-*.log when it ended), and reads one line of the report. Expected figures are worked by
hand from the times in the test.

Every test names its break: the change to the code under test that turns it red.
"""
import ctypes
from ctypes import wintypes as w
from datetime import date, datetime, time, timedelta
from pathlib import Path

import pytest

from coopkit import lab

_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_k32.CreateFileW.restype = w.HANDLE
_k32.CreateFileW.argtypes = [w.LPCWSTR, w.DWORD, w.DWORD, w.LPVOID, w.DWORD, w.DWORD, w.HANDLE]
_k32.SetFileTime.argtypes = [w.HANDLE, ctypes.POINTER(w.FILETIME), ctypes.c_void_p, ctypes.c_void_p]
_k32.CloseHandle.argtypes = [w.HANDLE]


def set_born(path: Path, at: datetime) -> None:
    """Set a file's or folder's creation time, which the lab's own files take from the clock."""
    handle = _k32.CreateFileW(str(path), 0x100, 7, None, 3, 0x02000000, None)   # FILE_WRITE_ATTRIBUTES, OPEN_EXISTING
    assert handle != w.HANDLE(-1).value, ctypes.get_last_error()
    ticks = int((at.timestamp() + 11644473600) * 10_000_000)
    stamp = w.FILETIME(ticks & 0xFFFFFFFF, ticks >> 32)
    try:
        assert _k32.SetFileTime(handle, ctypes.byref(stamp), None, None)
    finally:
        _k32.CloseHandle(handle)


def make_run(runs: Path, day: date, name: str, queued: str, *, tags="AB", dirs=("test-install", "test-install-b"),
             started=None, process=None, ended=None, build="b1b1b1b1", steps=("@host", "@quit"), timeout=False,
             review=False) -> None:
    """A run folder named for its queue time. `started`, `process` and `ended` are clock times of the day; without
    `started` the run was cancelled in the queue and has no logs."""
    at = lambda hms: datetime.combine(day, time.fromisoformat(hms))
    folder = runs / f"{day:%Y%m%d}-{queued.replace(':', '')}-test_{name}-abcdefgh"
    folder.mkdir(parents=True)
    hook = folder / "WOTCCoopNative.asi"
    hook.write_bytes(b"")
    set_born(hook, at(queued))
    if started is None:
        set_born(folder, at(queued))
        return
    heap = folder / "heap" / tags[0]
    heap.mkdir(parents=True)
    set_born(heap, at(started))
    for tag in tags:
        lines = [f"Base directory: C:\\xcom-coop\\lab\\{dirs[tags.index(tag)]}\\XCom2-WarOfTheChosen\\Binaries\\",
                 f"Init: Command line: XCom2.exe {'-review' if review else ''} -coopTag={tag}",
                 f"[0020.00] Log: Bringing World TheWorld up for play (0) at {at(process) + timedelta(seconds=20):%Y.%m.%d-%H.%M.%S}"]
        if build:
            lines.append(f"[0021.00] ScriptLog: CoopModCheck: build {build}")
        lines += [f'[0030.00] CoopTest: {{"event":"step","tag":"{tag}","step":{n},"cmd":"{cmd}"}}'
                  for n, cmd in enumerate(steps)]
        lines.append(f'[0090.00] CoopTest: {{"event":"wait","tag":"{tag}","wait":"Token",'
                     f'"result":"{"timeout" if timeout else "met"}"}}')
        log = folder / f"Launch-{tag}.log"
        log.write_text("\n".join(lines) + "\n")
        set_born(log, at(ended))


@pytest.fixture
def runs(tmp_path, monkeypatch):
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path))
    return tmp_path / "runs"


def stats(capsys, days=1) -> list[str]:
    lab.main(["stats", "--days", str(days)])
    return capsys.readouterr().out.splitlines()


def figure(lines: list[str], label: str) -> str:
    return next(line.strip() for line in lines if line.strip().startswith(label))


TODAY = date.today()
ALL = ("test-install", "test-install-b", "test-install-c", "test-install-d")


def test_pairs_are_held_from_the_lease_to_the_end_and_a_four_copy_run_holds_both(runs, capsys):
    # r1 queues at 07:00 and plays on pair 0 from 08:00 to 09:00; r2 holds both pairs from 10:00 to 11:00.
    # break: a hold starts at the queue time (pair 0: 3.00 + 1.00), or a four-copy run counts on pair 0 only
    make_run(runs, TODAY, "alpha", "07:00:00", started="08:00:05", process="08:00:07", ended="09:00:00")
    make_run(runs, TODAY, "threeplayers", "09:50:00", tags="ABCD", dirs=ALL, started="10:00:05", process="10:00:07",
             ended="11:00:00")
    assert figure(stats(capsys), "pair-hours held") == "pair-hours held: pair 0 2.00, pair 1 1.00"


def test_a_pair_is_idle_while_a_run_that_could_take_it_waits(runs, capsys):
    # r1 holds pair 0 from 07:00 to 09:00. r2 queues at 08:00 and gets pair 0 at 09:00: pair 1 idled for 1 h meanwhile.
    # break: count the waiting time of a pair that is held (pair 0: 1.00 as well)
    make_run(runs, TODAY, "alpha", "07:00:00", started="07:00:05", process="07:00:07", ended="09:00:00")
    make_run(runs, TODAY, "beta", "08:00:00", tags="A", started="09:00:05", process="09:00:07", ended="09:30:00")
    assert (figure(stats(capsys), "idle pair-hours while a run waited")
            == "idle pair-hours while a run waited: pair 0 0.00, pair 1 1.00")


def test_a_run_that_needs_both_pairs_does_not_make_a_free_pair_idle(runs, capsys):
    # same times as above, but r2 plays with four copies: pair 1 could not take it alone.
    # break: count every waiting run
    make_run(runs, TODAY, "alpha", "07:00:00", started="07:00:05", process="07:00:07", ended="09:00:00")
    make_run(runs, TODAY, "threeplayers", "08:00:00", tags="ABCD", dirs=ALL, started="09:00:05", process="09:00:07",
             ended="09:30:00")
    assert (figure(stats(capsys), "idle pair-hours while a run waited")
            == "idle pair-hours while a run waited: pair 0 0.00, pair 1 0.00")


def test_a_player_menu_run_waits_for_pair_0_only(runs, capsys):
    # the guide and clip runs play on pair 0 (COOP_PAIR=0), so pair 1 is not idle for them.
    # break: ignore the -review pin
    make_run(runs, TODAY, "alpha", "07:00:00", started="07:00:05", process="07:00:07", ended="09:00:00")
    make_run(runs, TODAY, "guide", "08:00:00", started="09:00:05", process="09:00:07", ended="09:30:00", review=True)
    assert (figure(stats(capsys), "idle pair-hours while a run waited")
            == "idle pair-hours while a run waited: pair 0 0.00, pair 1 0.00")


def test_the_launch_lock_wait_runs_from_the_start_request_to_the_process_start(runs, capsys):
    # r1's first copy asked to start at 08:00:05 and its process began at 08:00:35 (30 s); r2's began 2 s after its
    # request; r3 has no heap folder (its start request time is unknown), so it counts for nothing.
    # break: count from the queue time (r1 35 s), or count a run with no heap folder from its process start
    make_run(runs, TODAY, "alpha", "08:00:00", started="08:00:05", process="08:00:35", ended="09:00:00")
    make_run(runs, TODAY, "beta", "08:30:00", started="08:30:05", process="08:30:07", ended="09:00:00")
    gamma = runs / f"{TODAY:%Y%m%d}-090000-test_gamma-abcdefgh"
    make_run(runs, TODAY, "gamma", "09:00:00", started="09:00:05", process="09:30:00", ended="09:40:00")
    for heap in (gamma / "heap").iterdir():
        heap.rmdir()
    assert (figure(stats(capsys), "game start wait") == "game start wait for the launch lock: 0.5 min in total, "
            "1 runs over 5 s")


def test_a_run_that_ended_at_a_wait_timeout_counts_with_its_lease_hours(runs, capsys):
    # break: count every run that logged a wait (r1 met its wait), or read the wait's result wrongly
    make_run(runs, TODAY, "alpha", "08:00:00", started="08:00:05", process="08:00:07", ended="09:00:00")
    make_run(runs, TODAY, "beta", "09:00:00", started="09:00:05", process="09:00:07", ended="09:30:00", timeout=True)
    assert (figure(stats(capsys), "runs that ended at a wait timeout")
            == "runs that ended at a wait timeout: 1 (0.50 lease-hours)")


def test_a_repeat_run_has_the_same_test_build_id_and_steps_as_an_earlier_run(runs, capsys):
    # alpha at 08:00 is the first; 09:00 repeats it. Not repeats: other steps (10:00), another build (11:00), and two
    # runs whose logs name no build id (12:00 and 13:00).
    # break: leave the steps out of the key, leave the build id out, or match an unknown build id to another
    def play(queued, ended, **kw):
        make_run(runs, TODAY, "alpha", queued, started=f"{queued[:5]}:05", process=f"{queued[:5]}:07", ended=ended, **kw)
    play("08:00:00", "08:30:00")
    play("09:00:00", "09:30:00")
    play("10:00:00", "10:30:00", steps=("@host", "@endturn"))
    play("11:00:00", "11:30:00", build="99999999")
    play("12:00:00", "12:30:00", build=None)
    play("13:00:00", "13:30:00", build=None)
    assert (figure(stats(capsys), "repeat runs")
            == "repeat runs (same test, build id and steps as an earlier run): 1 (0.50 pair-hours)")


def test_each_day_in_the_window_has_its_run_and_test_counts_and_older_runs_stay_out(runs, capsys):
    # three runs of two tests today, one cancelled in the queue; one run yesterday.
    # break: ignore --days (1 day lists yesterday too)
    make_run(runs, TODAY, "alpha", "08:00:00", started="08:00:05", process="08:00:07", ended="09:00:00")
    make_run(runs, TODAY, "alpha", "09:00:00", started="09:00:05", process="09:00:07", ended="09:30:00")
    make_run(runs, TODAY, "beta", "09:30:00")
    make_run(runs, TODAY - timedelta(days=1), "alpha", "08:00:00", started="08:00:05", process="08:00:07",
             ended="09:00:00")
    assert [line for line in stats(capsys, days=1) if not line.startswith(" ")] == [f"{TODAY}: 3 runs, 2 tests"]
    assert [line for line in stats(capsys, days=2) if not line.startswith(" ")] == [
        f"{TODAY - timedelta(days=1)}: 1 runs, 1 tests", f"{TODAY}: 3 runs, 2 tests"]
