"""The lint's turn-count rule (scenario_lint.turn_count_problems): a mission played to its end on counted turns, the
script of run 20261129-174706-test_stronghold, whose host waited for a turn the guest never ended.

Every test names its break: the change that turns it red.
"""
from coopkit.runner import Scenario
from tests import test_endgame
from tests.offline import dryrun, scenario_lint
from tests.offline.test_scenario_lint import RECORDS
from tests.test_strategy import GUEST, HOST


def lint_of(lab_test, tmp_path, **args) -> list[str]:
    """The lint findings of a lab test function, recorded as dryrun records every lab test."""
    return scenario_lint.lint(dryrun.record_test(lab_test, args, tmp_path))


def three_rounds(host_end: list[str], guest_end: list[str]):
    """A lab test with test_stronghold's turns in run 20261129-174706: the host's first turn and three rounds of
    counted turns, then each copy's steps at the mission's end."""
    def lab_test(play):
        host = HOST + ["1|@waittactical", "1|@missionstart", "1|@waitmyturn"] + ["2|@endturn", "1|@waitmyturn"] * 3
        guest = GUEST + ["1|@waittactical"] + ["1|@waitmyturn", "2|@endturn"] * 3
        play(Scenario({"A": host + host_end, "B": guest + guest_end})).check()

    return lab_test


def test_lint_finds_a_mission_played_to_its_end_on_counted_turns(tmp_path):
    # the guest ends three turns and waits for the Geoscape; the host wins after its fourth turn wait. break: leave
    # the rule out of lint()
    found = lint_of(three_rounds(["1|@winmission", "1|@waitpostmission", "1|@histinfo"],
                                 ["1|@waitstrategy", "1|@histinfo"]), tmp_path)
    assert len(found) == 1 and found[0].startswith(
        "scenario: steps[B] waits for the mission's end (@waitstrategy) after 3 @endturn steps, and steps[A] ends "
        "the mission (@winmission) after 4 turn waits")


def test_lint_finds_counted_turns_when_the_guest_ends_the_mission(tmp_path):
    # test_mission_guestends' turns: the host ends its first turn and waits for the mission end the guest brings on
    # its turn. break: look for the mission's end only on the host, or leave @waitpostmission out of the waits for it
    def lab_test(play):
        play(Scenario({
            "A": HOST + ["1|@waittactical", "1|@missionstart", "1|@waitmyturn", "2|@endturn", "1|@waitpostmission",
                         "1|@histinfo"],
            "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@winmission", "1|@waitstrategy", "1|@histinfo"],
        })).check()

    found = lint_of(lab_test, tmp_path)
    assert len(found) == 1 and found[0].startswith(
        "scenario: steps[A] waits for the mission's end (@waitpostmission) after 1 @endturn steps, and steps[B] ends "
        "the mission (@winmission) after 1 turn waits")


def test_turn_probe_without_a_mission_end_passes_the_lint(tmp_path):
    # test_missiontimer_coop waits for four host turns and three guest turns on purpose, and ends no mission. break:
    # flag copies whose turn counts differ, or counted turns without a mission end
    assert lint_of(test_endgame.test_missiontimer_coop, tmp_path, mission="hack") == []


def test_copy_that_passes_its_further_turns_passes_the_lint(tmp_path):
    # the guest ends every turn the game gives it until the mission ends (@passturns) before its wait, as
    # test_stronghold's guest does. break: ignore @passturns
    lab_test = three_rounds(["1|@winmission", "1|@waitpostmission", "1|@histinfo"],
                            ["1|@passturns", "1|@waitstrategy", "1|@histinfo"])
    assert lint_of(lab_test, tmp_path) == []


def test_every_pending_test_is_still_found():
    # lint() leaves the rule out for TURN_COUNT_PENDING. break: an entry for a test whose script no longer counts
    # turns (drop it from the set), or for a test that does not exist
    found = {rec["id"] for rec in RECORDS
             if any(scenario_lint.turn_count_problems(n, sc) for n, sc in enumerate(rec["scenarios"]))}
    assert scenario_lint.TURN_COUNT_PENDING - found == set()
