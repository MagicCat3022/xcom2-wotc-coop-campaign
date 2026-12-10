"""Every lab test's scenarios and checks hold up against the mod's sources (scenario_lint), the harness dispatch has
no shadowed or unreachable step, and the lint finds the mistakes past lab runs paid for.

Every test names its break: the change that turns it red.
"""
import importlib
import inspect

import pytest

from coopkit.runner import Scenario
from tests.offline import dryrun, scenario_lint, ucsource
from tests.test_strategy import GUEST, HOST

RECORDS = scenario_lint.record()


@pytest.mark.parametrize("rec", RECORDS, ids=[rec["id"] for rec in RECORDS])
def test_lab_test_scenarios(rec):
    # break: a step the harness does not have, a line the mod does not log, a copy whose fingerprint the runner
    # compares without an @histinfo step, ... (scenario_lint's docstring)
    assert scenario_lint.lint(rec, ucsource.sdk_root()) == []


def test_every_lab_test_is_recorded():
    # break: dryrun skips a lab test (one with a parameter it does not fill), whose scenarios then go unchecked
    lab_tests = {f"{name.split('.')[-1]}.py::{fname}" for name in dryrun.lab_modules()
                 for fname, func in inspect.getmembers(importlib.import_module(name), inspect.isfunction)
                 if fname.startswith("test_") and "play" in inspect.signature(func).parameters}
    assert lab_tests == {rec["id"].split("[")[0] for rec in RECORDS}


def test_no_harness_step_is_shadowed_by_an_earlier_branch():
    # commit ee565c8: the soak step @waitguests never ran, CoopHarness's own @waitguests took it first. break: a
    # branch that takes a command an earlier branch (of this class or of one dispatched before it) already takes
    assert ucsource.overlapping_handlers() == []


def test_left_lengths_match_their_text():
    # break: Left(Cmd, 11) ~= "waitloaded " (11 is the length of another text), a branch that never runs
    assert ucsource.left_length_mismatches() == []


def test_every_step_class_is_dispatched():
    # break: a step class whose Run no dispatch chain calls
    assert ucsource.unreached_dispatchers() == []


def lint_of(lab_test, tmp_path) -> list[str]:
    """The lint findings of a lab test function, recorded as dryrun records every lab test."""
    return scenario_lint.lint(dryrun.record_test(lab_test, {}, tmp_path))


def test_lint_finds_a_step_the_harness_does_not_have(tmp_path):
    # run 20261127-195530-test_bighistory_join ran "@watchqueue 120", which no commit's harness has. break: skip the
    # lookup of "@" steps
    def lab_test(play):
        play(Scenario({"A": ["1|@newcampaign", "1|@watchqueue 120", "1|@histinfo"]})).check()

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "@watchqueue" in found[0]


def test_lint_finds_an_expected_line_the_mod_no_longer_logs(tmp_path):
    # commit 05c7b75 dropped the log line "handoff: partial history sent, waiting for ack". break: skip the lookup
    # of expected lines
    def lab_test(play):
        play(Scenario({"A": HOST + ["1|@histinfo"], "B": GUEST + ["1|@histinfo"]})).check(
            {"A": ["handoff: partial history sent, waiting for ack"]})

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "handoff: partial history sent" in found[0]


def test_lint_finds_expected_lines_of_a_log_the_run_does_not_have(tmp_path):
    # "B1" is the first process of a copy that restarts or rejoins; this scenario has neither. break: skip the key
    # check
    def lab_test(play):
        play(Scenario({"A": HOST + ["1|@histinfo"], "B": GUEST + ["1|@histinfo"]})).check(
            {"B1": ["Movie Started Event: CIN_Loss"]})

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "B1" in found[0]


def test_lint_finds_a_placeholder_the_runner_does_not_fill(tmp_path):
    # a step written without its f-string's f, or a misspelt placeholder. break: skip the placeholder check
    def lab_test(play):
        play(Scenario({"A": ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {prot}", "1|@histinfo"]})).check()

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "{prot}" in found[0]


def test_lint_finds_a_compared_copy_without_a_fingerprint(tmp_path):
    # commit ac4dc12's test_doomloss: its guest had no @histinfo, and run 20261128-091924 failed after 7 minutes
    # with "final fingerprints differ: A=... B=". break: drop the @histinfo rule
    def lab_test(play):
        host = HOST + ["1|@syncfp", "1|@doomloss", "1|@victory", "1|@histinfo", "2|@finale"]
        guest = GUEST + ["1|@waitsynced", "1|@finale"]
        play(Scenario({"A": host, "B": guest}, timeout=1800)).check()

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "steps[B]" in found[0] and "@histinfo" in found[0]


def test_lint_finds_a_fingerprint_wait_no_copy_sends(tmp_path):
    # @waitfp waits for the partner's @sendfp until its timeout. break: drop the barrier rule
    def lab_test(play):
        play(Scenario({"A": HOST + ["1|@histinfo"], "B": GUEST + ["1|@waitfp", "1|@histinfo"]})).check()

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "@waitfp" in found[0]


def mission_barrier(host_end: list[str], guest_end: list[str]):
    """A lab test with test_mission's turns: the host's turn, the guest's, the aliens' on the host, then each copy's
    steps of the fingerprint barrier."""
    def lab_test(play):
        play(Scenario({
            "A": HOST + ["1|@waittactical", "1|@missionstart", "1|@waitmyturn", "2|@endturn", "1|@waitmyturn"]
            + host_end,
            "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@endturn"] + guest_end,
        })).check()

    return lab_test


def test_lint_finds_a_fingerprint_wait_while_the_copy_watches(tmp_path):
    # run 20261130-021608-test_guestdies_launch[wait]: the guest ended its turn and waited for the fingerprint the
    # host sent in its next turn, after an aliens' turn whose will rolls the guest had no frames of. break: leave the
    # rule out of lint()
    found = lint_of(mission_barrier(["1|@sendfp", "1|@histinfo"], ["1|@waitfp 600", "1|@histinfo"]), tmp_path)
    assert len(found) == 1 and found[0].startswith("scenario: steps[B] waits for a fingerprint (@waitfp) after its "
                                                   "@endturn and before its next turn")


def test_fingerprint_wait_in_the_copys_next_turn_passes_the_lint(tmp_path):
    # the host sends after its hand-over and the guest compares in the turn that hand-over gives it. break: flag
    # every @waitfp that follows an @endturn, or every final @histinfo that follows one
    lab_test = mission_barrier(["2|@endturn", "1|@sendfp", "1|@histinfo"],
                               ["1|@waitmyturn", "1|@waitfp 600", "1|@histinfo"])
    assert lint_of(lab_test, tmp_path) == []


def test_lint_finds_final_fingerprints_of_two_moments(tmp_path):
    # run 20261209-062818-test_restart_mission-jirvciad: the guest took its final fingerprint right after its @endturn
    # and the host after the aliens' turn, whose will rolls the guest had no frames of. break: leave the rule out of
    # lint()
    found = lint_of(mission_barrier(["1|@sendfp", "1|@histinfo"], ["1|@sendfp", "1|@histinfo"]), tmp_path)
    assert len(found) == 1 and found[0].startswith("scenario: steps[B] takes its final fingerprint (@histinfo) after "
                                                   "its @endturn, and steps[A] after its @waitmyturn")


def counter_test(wait: str, expect: str):
    """A lab test whose guest, Bob, waits for a turn counter text and expects a counter line under SHARED TURN."""
    def lab_test(play):
        play(Scenario({"A": ["1|@playername Ann"] + HOST + ["1|@histinfo"],
                       "B": ["1|@playername Bob"] + GUEST + [f"1|@waitcounter {wait}", "1|@histinfo"]})).check(
            {"B": [f"turn counter: SHARED TURN / {expect} / "]})

    return lab_test


def test_lint_finds_a_counter_wait_for_words_the_mod_no_longer_has(tmp_path):
    # commit 741a7bb changed the counter lines of the shared turn ("Ann acts" became "Ann is acting"), and
    # test_shared_threeplayers still waited for "@waitcounter Ann acts" until its timeout. break: skip the
    # @waitcounter lookup
    found = lint_of(counter_test("Ann acts", "Ann is acting"), tmp_path)
    assert len(found) == 1 and "'Ann acts'" in found[0]


def test_lint_finds_an_expected_counter_line_the_mod_no_longer_has(tmp_path):
    # commit 741a7bb: "Ann acts, you're next" became "You're next after Ann"; the expected line still passed the
    # format lookup, since the counter's text is a value of its log line. break: skip counter_problem
    found = lint_of(counter_test("Ann is acting", "Ann acts, you're next"), tmp_path)
    assert len(found) == 1 and "Ann acts, you're next" in found[0]


def test_counter_texts_of_the_mod_pass_the_lint(tmp_path):
    # the localized line with the player's name, waited for in another case. break: a counter text without the
    # names for %NAME, or a case-sensitive @waitcounter lookup
    assert lint_of(counter_test("next after ann", "You're next after Ann"), tmp_path) == []


def test_lint_finds_a_pause_at_the_limit_without_a_reason(tmp_path):
    # run 20261209-132603-test_guest_control-ofka8znp: "25|@batonreq" sat 12 s past the state it waited for, which no
    # comment named. break: compare the delay with > instead of >=, or leave pause_problems out of lint()
    def lab_test(play):
        play(Scenario({"A": ["1|@newcampaign", "5|@screens", "1|@histinfo"]})).check()

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "'5|@screens' pauses 5 s" in found[0]


def test_pause_under_the_limit_passes_the_lint(tmp_path):
    # break: a PAUSE_LIMIT below 5 s
    def lab_test(play):
        play(Scenario({"A": ["1|@newcampaign", "4.9|@screens", "1|@histinfo"]})).check()

    assert lint_of(lab_test, tmp_path) == []


def test_long_pause_with_a_comment_above_passes_the_lint(tmp_path):
    # break: step_literals reads no comment line above the step
    def lab_test(play):
        play(Scenario({"A": ["1|@newcampaign",
                             # the delay itself is what this step checks
                             "30|@screens", "1|@histinfo"]})).check()

    assert lint_of(lab_test, tmp_path) == []


def test_lint_finds_a_slowed_copy_in_zip_mode(tmp_path):
    # run 20261210-021330-test_shared_hack-gdhyfd27: Zip Mode shortened the animations Bob's @slomo 0.05 stretched, and
    # his replay outlasted the host's turn by 5.2 s, not 10. break: drop the @slomo rule, or apply it to @slomo 1
    def lab_test(play):
        play(Scenario({"A": ["1|@newcampaign", "1|@slomo 0.05", "1|@slomo 1", "1|@histinfo"]})).check()

    def normal(play):
        play(Scenario({"A": ["1|@newcampaign", "1|@slomo 0.05", "1|@histinfo"]}, normal_speed=True)).check()

    def restored(play):
        play(Scenario({"A": ["1|@newcampaign", "1|@slomo 1", "1|@histinfo"]})).check()

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and "@slomo" in found[0] and "normal_speed" in found[0]
    assert lint_of(normal, tmp_path) == [] and lint_of(restored, tmp_path) == []
