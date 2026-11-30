"""What else stops a lab run before its timeout (runner._failure; a failed wait, a desync and an exit are in
test_log_replay): an engine line that comes before a hang, and a report of the heap check (tools/coophook), but not
the engine's double free at exit the hook lets through (RunResult.notes). Run on lines copied from real lab runs; each
file in data/ names its run and its lines in its first line, and the expected values below are read off those lines.

Every test names its break: the change to the code under test that turns it red.
"""
from pathlib import Path

import pytest

from coopkit import runner
from tests.offline.test_log_replay import DATA, Proc, copy_with_log, result

# the exit code tools/coophook ends the game with after its report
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


@pytest.mark.parametrize("name, line", [("hang-matinee-A.log", MATINEE_LINE), ("hang-narrative-A.log", NARRATIVE_LINE)],
                         ids=["matinee", "narrative"])
def test_hang_line_stops_the_run_with_its_copy_and_line(tmp_path, name, line):
    # runs 20261129-150611-test_parkmatinee_solo and 20261128-204813-test_chosenassault: the host's turn never came,
    # and its wait ran out 9.5 minutes after this line. break: drop the hang check, or drop this action from HANG
    copies = [copy_with_log(tmp_path, "A", name)]
    assert runner._failure(copies, {"A": Proc()}) == ("A", f"hang: {line}")


def test_time_out_of_an_action_the_turn_survives_does_not_stop_the_run(tmp_path):
    # run 20261129-111336-test_effects_guest passed with this time-out of X2Action_Fire_MindScorch in its host's log.
    # break: stop at every "detected a time out" line
    copies = [copy_with_log(tmp_path, "A", "mindscorch-A.log")]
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
    # engine's two frees of the event managers' shared critical section and let them through (tools/coophook,
    # engine_exit_free). break: take an "engine exit double free" line for a report (HEAP_REPORT without its "^")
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
