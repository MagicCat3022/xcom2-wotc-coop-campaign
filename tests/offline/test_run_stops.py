"""What else stops a lab run before its timeout (runner._failure; a failed wait, a desync and an exit are in
test_log_replay): an engine line that comes before a hang, a report of the heap check (tools/native lab/heap.rs), and a
copy past the private-bytes limit, but not the engine's double free at exit the hook lets through (RunResult.notes). Run on
lines copied from real lab runs; each file in data/ names its run and its lines in its first line, and the expected
values below are read off those lines.

Every test names its break: the change to the code under test that turns it red.
"""
import time
from pathlib import Path
from types import SimpleNamespace

import psutil
import pytest

from coopkit import runner
from tests.offline.test_log_replay import DATA, Proc, copy_with_log, result

# the exit code the heap check (tools/native lab/heap.rs) ends the game with after its report
HOOK_EXIT = 0xE0C0DF01
# data/heap-doublefree-A.log: the first line and the last stack frame of its report
REPORT_FIRST = "double free #1 t=530821937 tid=77320 p=0x7ff4609f5840 n=0 frees=63657398"
REPORT_LAST = "  ntdll.dll+0xc9c5c"
MATINEE_LINE = ("[0047.87] Error: Redscreen: Action X2Action_PlayMatinee "
                "Plot_SLM_Guerilla_MdObj_Overpass.TheWorld:PersistentLevel.X2Action_PlayMatinee_0 detected a time out, "
                "which will likely result in a hang! Use X2DebugVisualizers to inspect the visualization tree and locate "
                "the timed-out action.")
NARRATIVE_LINE = ("[0131.36] Error: Redscreen: Action X2Action_PlayNarrative "
                  "Plot_WLD_ChosenDef_Stream_02.TheWorld:PersistentLevel.X2Action_PlayNarrative_4 detected a time out, "
                  "which will likely result in a hang! Use X2DebugVisualizers to inspect the visualization tree and "
                  "locate the timed-out action.")
# the mod's line with red screens off (data/hang-ended-matinee-A.log): the engine ended the matinee at its time-out
ENDED_MATINEE_LINE = ("[0064.09] CoopTactical: visualization action ended at its time-out: X2Action_PlayMatinee "
                      "X2Action_PlayMatinee_0 on frame 471 after 19 s state=TurnPhase_UnitActions matinees=1 "
                      "SeqAct_Interp_0:playing=true; its cameras come off the stack")


def heap_text(name: str) -> str:
    """The excerpt of a heap check's log as the hook wrote it: LF lines, without the line naming its run."""
    lines = (DATA / name).read_bytes().decode("utf-8").splitlines(keepends=True)
    return "".join(line for line in lines if not line.startswith("# copied from"))


def heap_folder(tmp_path: Path, tag: str, name: str) -> Path:
    """A run's heap folder in which this copy's game process wrote the excerpt as its log."""
    folder = tmp_path / "heap"
    (folder / tag).mkdir(parents=True)
    (folder / tag / "60136.log").write_bytes(heap_text(name).encode("utf-8"))
    return folder


@pytest.mark.parametrize("name, line", [("hang-matinee-A.log", MATINEE_LINE), ("hang-narrative-A.log", NARRATIVE_LINE),
                                        ("hang-ended-matinee-A.log", ENDED_MATINEE_LINE)],
                         ids=["matinee", "narrative", "matinee-red-screens-off"])
def test_hang_line_stops_the_run_with_its_copy_and_line(tmp_path, name, line):
    # runs 20261129-150611-test_parkmatinee_solo and 20261128-204813-test_chosenassault: the host's turn never came,
    # and its wait ran out 9.5 minutes after this line. Run 20261209-141153-test_parkmatinee-59dbg2b1, red screens off
    # as on a player's machine: the engine ended the same matinee after 19 s, and the mod logged it. break: drop the
    # hang check, or drop this action or this form from HANG
    copies = [copy_with_log(tmp_path, "A", name)]
    assert runner._failure(copies, {"A": Proc()}) == ("A", f"hang: {line}")


@pytest.mark.parametrize("name", ["mindscorch-A.log", "hang-ended-coophang-B.log"], ids=["red-screens", "red-screens-off"])
def test_time_out_of_an_action_the_turn_survives_does_not_stop_the_run(tmp_path, name):
    # run 20261129-111336-test_effects_guest passed with this time-out of X2Action_Fire_MindScorch in its host's log;
    # in run 20261209-135704-test_shared_show_stall-uxy924_s, red screens off, the turn went on after the engine ended
    # the test's CoopHangAction. break: stop at every "detected a time out" or "ended at its time-out" line
    copies = [copy_with_log(tmp_path, "A", name)]
    assert runner._failure(copies, {"A": Proc()}) is None


def test_scenario_that_allows_a_hang_goes_on_past_its_line(tmp_path):
    # Scenario.allow_hang. break: stop at a hang line whatever allow_hang says
    copies = [copy_with_log(tmp_path, "A", "hang-matinee-A.log")]
    assert runner._failure(copies, {"A": Proc()}, allow_hang=True) is None


def test_heap_report_stops_the_run_with_the_report_not_the_exit(tmp_path):
    # The hook ends the game right after its report. The copy's log is that of run 20261129-074221-test_soak40, whose
    # game ended in the middle of a step. break: skip the heap folder, check the exit first, or cut the report at its
    # first line, or run it on into the "stats" line after it
    copies = [copy_with_log(tmp_path, "A", "soak40-crash-A.log")]
    tag, how = runner._failure(copies, {"A": Proc(HOOK_EXIT)}, heap=heap_folder(tmp_path, "A", "heap-doublefree-A.log"))
    lines = how.splitlines()
    assert (tag, lines[0], lines[-1], len(lines)) == ("A", f"heap check: {REPORT_FIRST}", REPORT_LAST, 19)


def test_heap_log_without_a_report_does_not_stop_the_run(tmp_path):
    # run 20261129-160517-test_soak2_heap: the hook loaded and counted frees, and no block was freed twice. break: take
    # the "coophook loaded" or a "stats" line for a report
    copies = [copy_with_log(tmp_path, "A", "join-A.log")]
    assert runner._failure(copies, {"A": Proc()}, heap=heap_folder(tmp_path, "A", "heap-clean-A.log")) is None


def test_heap_report_is_a_problem_of_its_copy():
    # a report the runner did not stop at, e.g. one after the copy's last step. break: leave RunResult.heap out of
    # problems()
    run = result(["A", "B"], A="join-A.log", B="join-B.log")
    run.heap = {"A": heap_text("heap-doublefree-A.log"), "B": heap_text("heap-clean-A.log")}
    assert [problem.splitlines()[0] for problem in run.problems()] == [f"A: heap check: {REPORT_FIRST}"]


def test_engine_exit_double_free_fails_nothing(tmp_path):
    # run 20261129-212455-test_midsave[hostturn]: the host's game exited after its @quit, and the hook logged the
    # engine's two frees of the event managers' shared critical section and let them through (tools/native
    # lab/heap.rs, engine_exit_free). break: take an "engine exit double free" line for a report (HEAP_REPORT without
    # its "^")
    copies = [copy_with_log(tmp_path, "A", "join-A.log")]
    stopped = runner._failure(copies, {"A": Proc()}, heap=heap_folder(tmp_path, "A", "heap-exitfree-A.log"))
    run = result(["A", "B"], A="join-A.log", B="join-B.log")
    run.heap = {"A": heap_text("heap-exitfree-A.log"), "B": heap_text("heap-clean-A.log")}
    assert (stopped, run.problems()) == (None, [])


def test_engine_exit_double_frees_are_counted_per_copy():
    # the same run: two frees in the host's log. break: leave RunResult.heap out of notes()
    run = result(["A", "B"], A="join-A.log", B="join-B.log")
    run.heap = {"A": heap_text("heap-exitfree-A.log"), "B": heap_text("heap-clean-A.log")}
    assert [note.split(" engine")[0] for note in run.notes()] == ["A: heap check: 2"]


# the guest's line as it left the host of run 20261207-225505-test_shared_grenade-prpciwxd (data/deaf-B.log)
DEAF_LINE = ("[0100.79] CoopHeartbeat: heartbeat: the host has not heard this game for 10 s while its beats arrive "
             "(last heard beat 24, this game's 30): leaving the connection")


def test_one_way_link_loss_stops_the_run_with_the_guests_line(tmp_path):
    # run 20261207-225505-test_shared_grenade-prpciwxd: the host heard nothing of Bob's game from [0091.23] on, Bob
    # left after 10 s, and the run went on 10 minutes more to the time-out of a signal the host never got. break: drop
    # the DEAF check from _failure or from problems()
    copies = [copy_with_log(tmp_path, "A", "join-A.log"), copy_with_log(tmp_path, "B", "deaf-B.log")]
    run = result(["A", "B"], A="join-A.log", B="deaf-B.log")
    assert (runner._failure(copies, {"A": Proc(), "B": Proc()}),
            [p for p in run.problems() if "link lost" in p]) == (("B", f"link lost one way: {DEAF_LINE}"),
                                                                [f"B: link lost one way: {DEAF_LINE}"])


def test_one_way_loss_made_by_ignorebeats_fails_nothing(tmp_path):
    # run 20261207-210019-test_heartbeat_guest_unheard-oqlpgtmf passed: the host ignored the guest's beats
    # (@ignorebeats), and the guest left it. break: look for the host's @ignorebeats line in the guest's own log only,
    # or not at all
    copies = [copy_with_log(tmp_path, "A", "ignorebeats-A.log"), copy_with_log(tmp_path, "B", "ignorebeats-B.log")]
    run = result(["A", "B"], A="ignorebeats-A.log", B="ignorebeats-B.log")
    assert (runner._failure(copies, {"A": Proc(), "B": Proc()}),
            [p for p in run.problems() if "link lost" in p]) == (None, [])


class Running(Proc):
    """A game process the runner started, still running."""
    pid = 4242


def test_a_copy_past_the_private_bytes_limit_before_ready_is_killed_and_stops_the_run(tmp_path, monkeypatch):
    # run 20261130-094938-test_recenthosts: copy A read a cut PhotoboothData.x2 and grew to 49299 MB of private bytes
    # 59 s after its start, before its harness logged "ready", and copy C died in the same second when the machine's
    # commit ran out. The sample below is A's then. break: sample without the limit, or wait for "ready" without the
    # check
    game_proc = Running()
    killed = []

    def kill():
        killed.append(game_proc.pid)
        game_proc.returncode = 1

    sample = SimpleNamespace(memory_info=lambda: SimpleNamespace(rss=646 * 2**20, private=49299 * 2**20),
                             create_time=lambda: time.time() - 59, num_handles=lambda: 1576, kill=kill)
    monkeypatch.setattr(runner, "psutil", SimpleNamespace(Process=lambda pid: sample, Error=psutil.Error))
    monkeypatch.setattr(runner.game, "start", lambda copy, *options: game_proc)
    monkeypatch.setattr(runner, "LAUNCH_TRIES", 1)
    monkeypatch.setattr(runner, "READY_SECONDS", 10)
    copy = copy_with_log(tmp_path, "A", None)
    procs = {}
    peaks = runner._MemoryPeaks(procs, tmp_path)
    peaks.start()
    try:
        with pytest.raises(runner.RunStopped, match="A reached 49299 MB of private bytes, past the 16384 MB limit"):
            runner._launch([copy], procs, tmp_path, lambda c: c.tag, None, False, False, lambda: peaks.raise_over("t"))
    finally:
        peaks.stop()
    assert killed == [game_proc.pid]


def test_a_start_retry_past_the_run_deadline_stops_the_run(tmp_path, monkeypatch):
    # Scenario.whole_lab: the lab is held scenario.timeout from admission, starts included. Here no copy logs
    # "ready": the first start waits READY_SECONDS (60), the second only until the deadline (100), and no third start
    # comes. The waits look every 2 s and end at the first look past their limit. break: wait the full 60 s past the
    # deadline, or retry without looking at the deadline
    clock = [0.0]
    monkeypatch.setattr(runner, "time", SimpleNamespace(monotonic=lambda: clock[0],
                                                        sleep=lambda s: clock.__setitem__(0, clock[0] + s)))
    starts = []
    monkeypatch.setattr(runner.game, "start", lambda copy, *options: starts.append(clock[0]) or Running())
    monkeypatch.setattr(runner.game, "stop", lambda proc: None)
    copy = copy_with_log(tmp_path, "A", None)
    with pytest.raises(runner.RunStopped, match='the run\'s time ran out at start 2 of 3: A logged no "ready"'):
        runner._launch([copy], {}, tmp_path, lambda c: c.tag, None, False, False, deadline=100)
    assert (starts, clock[0]) == ([0, 62], 102)
