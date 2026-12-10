"""The log readers of the runner and the lab tests, run on lines copied from real lab runs. Each file in data/ names
its run and its lines in its first line; the expected values below are read off those lines.

Every test names its break: the change to the code under test that turns it red.
"""
import re
from pathlib import Path

import pytest

from coopkit import runner
from coopkit.lab import Copy
from tests.test_clips import Films
from tests.test_endgame import CREDITS_DEPARTURE, ENDS_PAUSED, counts_down, kismet_counters, rejoin_problems
from tests.test_follow import control_problems, follow_problems, shot_problems
from tests.test_guestlog import kept_name, kept_problems
from tests.test_lategame import transfers
from tests.test_mission import cover_problems, panel_problems, trip_problems, vis_problems
from tests.test_restart import takeover_toast_problems, tower_problems, towers, wait_toast_problems
from tests.test_resync import ENTER_DEPARTURE, ENTER_PAUSED
from tests.test_shared import (AWAY_HOLD, MAX_FIRST_SHOW, STREAM_LEAD_SECONDS, alien_guest_problems, alien_lead_problems,
                               alien_stream_problems, banner_problems, beat_gap_problems, drop_problems, feed_problems,
                               first_turn_banner_problems, grenade_problems, kept_drawn_problems, look_problems,
                               lost_contact_problems, move_reveal_problems, pathmove_problems, picker_problems,
                               stacked_drop_problems, stream_problems, transfer_rate_problems)
from tests.test_soak import completed_sends, mission_turns
from tests.test_strategy import (SCAN_ATTEMPTS, alert_stopped_scan, box_problems, fp_parts, pause_cover_problems,
                                 play_scan, rows_problems, screen_lookup_warnings, split_parts, take_answer_problems)

DATA = Path(__file__).parent / "data"
# run 20261129-110046-test_desync_guestdoom, Launch-B.log line 1252
DESYNC_LINE = ("[0053.23] CoopCampaign: DESYNC remote=t2035-3-1h0.sup4010.int1000.all1000.ele1000.crew25#2134.fac19#2171"
               ".tech20#301.squad4.ahq:580E3044.ch:FB1EBBF3.res:AB5AB823.ca:E4AFFDE3.ms:22194830.obj:1E2E21B3"
               ".bm:7AF893A5.sol:6E847B20 local=t2035-3-1h0.sup4010.int1000.all1000.ele1000.crew25#2134.fac19#2171"
               ".tech20#301.squad4.ahq:6BAA442D.ch:FB1EBBF3.res:AB5AB823.ca:E4AFFDE3.ms:5E6E2EAE.obj:1E2E21B3"
               ".bm:7AF893A5.sol:6E847B20")
# run 20261129-100928-test_saveload, Launch-A1.log line 914
SAVED_FP = ("t2035-3-1h0.sup4000.int1000.all1000.ele1000.crew25#2137.fac19#2174.tech20#303.squad4.ahq:2AF8E412"
            ".ch:702FB02C.res:2A4DDEA4.ca:C799ED87.ms:A55D0230.obj:B815EAF2.bm:31D690F7.sol:3609DBB0")
# run 20261128-091924-test_doomloss, the last "hist" event of Launch-A.log
DOOMLOSS_FP = "t2035-3-1h0.sup4000.int1000.all1000.ele1000.crew25#2132.fac19#2169.tech20#302.squad4"


def excerpt(name: str) -> str:
    """The excerpt as the runner holds a log: CRLF lines, without the line naming its run."""
    lines = (DATA / name).read_text(encoding="utf-8").splitlines()
    return "".join(f"{line}\r\n" for line in lines if not line.startswith("# copied from"))


def result(final: list[str], **logs: str) -> runner.RunResult:
    return runner.RunResult("replay", Path("replay"), {key: excerpt(name) for key, name in logs.items()}, final=final)


class Proc:
    """A game process for the runner: running (returncode None) or exited with its code."""

    def __init__(self, returncode: int | None = None):
        self.returncode = returncode

    def poll(self) -> int | None:
        return self.returncode


def copy_with_log(tmp_path: Path, tag: str, name: str | None) -> Copy:
    """A lab copy whose game wrote this excerpt as its Launch.log (None: the game wrote no log)."""
    copy = Copy(tag, tmp_path / tag, 0)
    copy.log.parent.mkdir(parents=True)
    if name is not None:
        copy.log.write_bytes(excerpt(name).encode("utf-8"))
    return copy


# screen_lookup_warnings (test_strategy): "Accessed None 'Screens'" warnings the game logs on its own are ignored


def test_sitrep_lookup_warning_right_after_the_sitrep_alert_is_ignored():
    # break: drop the XComHQPresentationLayer:OnMissionSelected exception
    assert screen_lookup_warnings({"B": excerpt("georegions-sitrep-B.log")}) == []


def test_sitrep_lookup_warning_after_hud_lines_of_the_same_moment_is_ignored():
    # the co-op chat and player panel log their hiding under the mission screen between the sitrep alert and the
    # warning, at the same stamp. break: look only at the line right before the warning
    assert screen_lookup_warnings({"B": excerpt("georegions-sitrep-hud-B.log")}) == []


def test_sitrep_lookup_warning_without_the_alert_right_before_it_is_reported():
    # the same warning, with the sitrep alert line at the top of the log instead of right before it with the same
    # stamp. break: ignore the OnMissionSelected warning whenever the log holds the alert anywhere
    alert = "[0156.60] CoopCampaign: local frame without baton: CC Sitrep Intro alert seen total=16\r\n"
    text = excerpt("georegions-sitrep-B.log")
    found = screen_lookup_warnings({"B": alert + text.replace(alert, "")})
    assert len(found) == 1 and "XComGame.XComHQPresentationLayer:OnMissionSelected:0080" in found[0]


def test_lookup_warnings_while_the_avenger_loads_are_ignored():
    # break: drop the XComGame.UIStrategyScreenListener exception
    assert screen_lookup_warnings({"A": excerpt("georegions-avengerload-A.log")}) == []


def test_other_lookup_warnings_are_reported():
    # break: ignore every "Accessed None 'Screens'" warning (or one from any UIStrategy class)
    found = screen_lookup_warnings({"A": excerpt("missiontimer-updatevisuals-A.log")})
    assert len(found) == 1 and "XComGame.UIStrategyMapItem:UpdateVisuals:00BC" in found[0]


def test_fingerprint_splits_into_hq_summary_and_sections():
    # break: a section pattern that misses a name or a hash (FP_SECTION), or an HQ summary past ".squad4" (FP_HQ)
    remote = DESYNC_LINE.split("remote=")[1].split(" local=")[0]
    assert fp_parts(remote) == (
        "t2035-3-1h0.sup4010.int1000.all1000.ele1000.crew25#2134.fac19#2171.tech20#301.squad4",
        {"ahq": "580E3044", "ch": "FB1EBBF3", "res": "AB5AB823", "ca": "E4AFFDE3", "ms": "22194830",
         "obj": "1E2E21B3", "bm": "7AF893A5", "sol": "6E847B20"})


# box_problems (test_strategy): panel-box-B.log holds the guest's baton, Control box and "You have control" toast lines
# of a passing test_panel_replies run; panel-box-slow-B.log those of a test_edit_gate run whose box line came 0.01 s
# after its baton line, in the same call; panel-box-late-B.log those of a run whose CoopSession called no
# CoopBatonPanel.RefreshAll, so the box changed at its next poll, 0.12 s and 0.17 s after the baton and after the toast


def test_box_that_changes_with_the_baton_has_no_problems():
    # break: keep the baton's time after its box line (no "mine = None"), so the next toast is taken for a late box;
    # or compare the log times of the baton and the box (panel-box-slow-B.log: 0085.81 and 0085.82)
    assert box_problems("B", excerpt("panel-box-B.log")) + box_problems("B", excerpt("panel-box-slow-B.log")) == []


def test_box_that_changes_at_its_next_poll_is_reported():
    # break: accept a box line within half a second of the baton, or after the grant's toast
    assert box_problems("B", excerpt("panel-box-late-B.log")) == [
        "B: baton=mine at 0080.78, the toast at 0080.78 came before the Control box changed",
        "B: baton=mine at 0096.74, the toast at 0096.74 came before the Control box changed"]


# take_answer_problems (test_strategy): take-answer-first-A.log and take-answer-late-A.log hold the host's answer and
# grant lines of test_guest_control's part 2 in two runs: player 1's answer to the host's take came before player 2's
# grant in the first, which passed, and after it in the second, which failed on a check that wanted the first order


def test_take_answer_in_either_order_has_no_problems():
    # break: require player 1's answer before the grant (the late excerpt fails)
    assert take_answer_problems("A", excerpt("take-answer-first-A.log")) == []
    assert take_answer_problems("A", excerpt("take-answer-late-A.log")) == []


def test_take_answer_without_the_grant_is_reported():
    # break: accept the late answer line with no grant before it
    late = excerpt("take-answer-late-A.log")
    without_grant = late[late.index("\r\n") + 2:]
    assert take_answer_problems("A", without_grant) == [
        'A: no "baton request answered by player 1 without control; player 2 has it" before "baton grant received '
        'epoch=3", nor "baton request answered: partner does not hold it" after it']


# rows_problems (test_strategy): control-rows-A.log and -B.log hold the Control box and player panel lines of a passing
# test_clips_control run, where the rows change with the box; control-rows-red-A.log and -B.log those of a run whose
# CoopBatonPanel.RefreshAll left the rows to the panel's next poll, 0.46 s (A) and 0.40 s (B) after the box


def test_rows_that_change_with_the_control_box_have_no_problems():
    # break: count the box's first line as a change (the host's rows show its control 0.89 s after its box)
    assert rows_problems("A", excerpt("control-rows-A.log")) + rows_problems("B", excerpt("control-rows-B.log")) == []


def test_rows_that_change_at_the_panels_next_poll_are_reported():
    # break: accept a rows line within half a second of the box
    found = rows_problems("A", excerpt("control-rows-red-A.log")) + rows_problems("B", excerpt("control-rows-red-B.log"))
    assert found == ["A: the Control box named Bob at 0063.37, the player panel at 0063.83",
                     "B: the Control box named you at 0061.02, the player panel at 0061.42"]


# RunResult.problems / check


def test_finished_run_with_its_lines_and_equal_fingerprints_has_no_problems():
    # run 20261129-094651-test_join. break: look up expected lines as regular expressions ("(wanted 1)"), or compare
    # the first "hist" event of a log instead of its last
    found = result(["A", "B"], A="join-A.log", B="join-B.log").problems(
        expect={"A": ["partner joined: player slot 1 (wanted 1)", "peer says lists match=true"],
                "B": ["the host gave us player slot 1", "entering Avenger as mirror"]},
        match={"B": [r"chat Host: hello from \w+ host"]})
    assert found == []


def test_log_without_a_line_its_pattern_matches_is_a_problem():
    # the same run. break: skip the match patterns of a log
    found = runner.line_problems({"A": excerpt("join-A.log"), "B": excerpt("join-B.log")}, match={"B": [r"baton=\w+"]})
    assert found == [r"B: no line matches: baton=\w+"]


def test_parts_hold_the_lines_logged_between_their_part_lines():
    # run 20261129-113817-test_retaliation_projects: the guest's objectives came before its "mark next part" line,
    # the baton after it. break: cut at an earlier line, or leave a later part empty
    logs = {"A": excerpt("retaliation-projects-A.log"), "B": excerpt("retaliation-projects-B.log")}
    expiry, projects = split_parts(logs, 2)
    assert "objstate N_XPChosenLocated=in_progress" in expiry["B"] and "baton=mine" in projects["B"]
    assert "objstate N_XPChosenLocated" not in projects["B"] and "baton=mine" not in expiry["B"]


def test_missing_expected_line_is_a_problem():
    # break: skip the expected lines of a log
    found = result(["A", "B"], A="join-A.log", B="join-B.log").problems(expect={"B": ["baton=mine"]})
    assert found == ["B: missing: baton=mine"]


def test_forbidden_line_of_one_copy_is_a_problem_of_that_copy():
    # break: read forbid lines of another copy's log, or skip them
    found = result(["A", "B"], A="join-A.log", B="join-B.log").problems(forbid={"A": ["partner joined: player"]})
    assert found == ["A: forbidden: [0014.50] CoopJoin: partner joined: player slot 1 (wanted 1)"]


def test_harness_wait_timeout_is_a_problem():
    # run 20261127-195530-test_bighistory_join. break: ignore "wait" events whose result is not "met"
    assert result(["A"], A="bighistory-timeout-A.log").problems() == ["A: wait Loaded timeout"]


def test_desync_line_is_a_problem():
    # run 20261129-110046-test_desync_guestdoom: copy B stopped before its last step (@histinfo). break: drop DESYNC
    # from FORBIDDEN, or report something other than the whole line
    assert result(["B"], B="desync-B.log").problems() == [
        "B: did not finish", f"B: forbidden: {DESYNC_LINE}", "final fingerprints differ: B="]


def test_final_copy_without_a_fingerprint_is_a_problem():
    # run 20261128-091924-test_doomloss: its guest had no @histinfo step, and the run reported this line. break:
    # compare only the fingerprints the logs have
    found = result(["A", "B"], A="doomloss-A.log", B="doomloss-B.log").problems()
    assert found == [f"final fingerprints differ: A={DOOMLOSS_FP} B="]


# runner.script_warning_problems: the mod's script warnings fail a run (RunResult.problems)


def test_mod_script_warning_during_play_is_a_problem():
    # matinee-warning-A.log: the test probe CoopActionWatch read frames its history lacked, two "Accessed None" per
    # frame, before the copy's last step. break: skip the mod's warnings, or read only named ones ("Accessed None 'X'")
    assert runner.script_warning_problems("A", excerpt("matinee-warning-A.log")) == [
        "A: script warning in the mod: Accessed None in CoopActionWatch:LogMatinee"] * 3


def test_lab_harness_script_warning_is_a_problem():
    # the same probe's warnings as its own package logs them: the lab harness (WOTCCoopLabHarness). break: read only
    # "Function WOTCCoopCampaign." warnings
    text = excerpt("matinee-warning-A.log").replace("Function WOTCCoopCampaign.", "Function WOTCCoopLabHarness.")
    assert runner.script_warning_problems("A", text) == [
        "A: script warning in the mod: Accessed None in CoopActionWatch:LogMatinee"] * 3


def test_mod_script_warning_a_test_allows_is_no_problem():
    # break: ignore Scenario.allow_warnings
    assert runner.script_warning_problems("A", excerpt("matinee-warning-A.log"), ("CoopActionWatch:LogMatinee",)) == []


def test_game_and_known_exit_script_warnings_after_the_last_step_are_no_problem():
    # exitwarning-B.log: after B's "done" event the game's XGMissionControlUI and the mod's CoopBatonPanel and
    # CoopMissionLoading log "Accessed None" while the game exits. break: report the base game's warnings, or the
    # mod's known exit warnings after the last step
    assert runner.script_warning_problems("B", excerpt("exitwarning-B.log")) == []


def test_known_exit_script_warning_before_the_last_step_is_a_problem():
    # the same lines without the "done" event: the panels' warnings come while the copy still plays. break: allow
    # EXIT_SCRIPT_WARNINGS anywhere in the log
    text = excerpt("exitwarning-B.log").replace(runner.DONE_EVENT, "CoopTest: {")
    assert runner.script_warning_problems("B", text) == [
        "B: script warning in the mod: Accessed None 'Movie' in CoopBatonPanel:Refresh",
        "B: script warning in the mod: Accessed None in CoopBatonPanel:Refresh",
        "B: script warning in the mod: Accessed None 'Stack' in CoopMissionLoading:TopScreen"]


# RunResult.reload_problems


def test_reload_of_the_saved_campaign_has_no_problem():
    # run 20261129-100928-test_saveload: A1 saved slot 480, A loaded it. break: compare the last fingerprint after
    # the load instead of the first (A's last is after a mission)
    assert result(["A"], A1="saveload-A1.log", A="saveload-A.log").reload_problems("A") == []


def test_reload_of_another_campaign_is_a_problem():
    # A1 of the saveload run, with the log of another run's campaign as A. break: report only a missing save line
    found = result(["A"], A1="saveload-A1.log", A="doomloss-A.log").reload_problems("A")
    assert found == [f"A: the campaign loaded is not the one saved in slot 480 (229 frames, fp {SAVED_FP}); "
                     f"first fingerprint after the load: ['{DOOMLOSS_FP}']"]


# runner._failure: what stops a run before its timeout


def test_wait_timeout_stops_the_run_with_its_step(tmp_path):
    # break: ignore failed waits, or name the step that ran before it
    copies = [copy_with_log(tmp_path, "A", "bighistory-timeout-A.log")]
    assert runner._failure(copies, {"A": Proc()}) == ("A", "wait Loaded timeout (step @waitloaded 1)")


def test_desync_stops_the_run_with_its_line(tmp_path):
    # break: stop only on an exit or a failed wait
    copies = [copy_with_log(tmp_path, "B", "desync-B.log")]
    assert runner._failure(copies, {"B": Proc()}) == ("B", DESYNC_LINE)


def test_exit_before_the_last_step_stops_the_run(tmp_path):
    # run 20261129-074221-test_soak40: the game crashed (0xC0000005) during its step 333. break: take any exit for
    # the planned one at the end
    copies = [copy_with_log(tmp_path, "A", "soak40-crash-A.log")]
    assert runner._failure(copies, {"A": Proc(3221225477)}) == (
        "A", "the game exited with code 3221225477 before its last step")


def test_exit_after_the_last_step_and_a_running_partner_do_not_stop_the_run(tmp_path):
    # run 20261129-094651-test_join. break: take the planned exit after the "done" event for a crash
    copies = [copy_with_log(tmp_path, "A", "join-A.log"), copy_with_log(tmp_path, "B", "join-B.log")]
    assert runner._failure(copies, {"A": Proc(0), "B": Proc()}) is None


def test_ready_wait_returns_at_its_deadline_with_the_copies_that_got_ready(tmp_path, monkeypatch):
    # copy B's game wrote no log (it exited at start). break: wait past the deadline, or count B as ready
    now = [0.0]
    monkeypatch.setattr(runner.time, "monotonic", lambda: now[0])
    monkeypatch.setattr(runner.time, "sleep", lambda s: now.__setitem__(0, now[0] + s))
    copies = [copy_with_log(tmp_path, "A", "join-A.log"), copy_with_log(tmp_path, "B", None)]
    assert runner._wait_for(copies, "ready", deadline=60.0) == {"A"}
    assert 60.0 < now[0] <= 62.0


# log readers of the lab tests


def test_only_whole_sends_the_pacer_finished_count():
    # run 20261129-082019-test_bighistory_guestquits: four sends while @growhistory grows the campaign (no
    # connection), one dropped when the guest quit, one finished. break: count a send without its finished transfer
    assert completed_sends(excerpt("guestquits-A.log")) == [12632.58]


def test_transfer_dropped_by_a_closed_connection_is_a_drop_not_a_problem():
    # the same run. break: keep the dropped send pending, so the next send reports it as never finished
    assert transfers(excerpt("guestquits-A.log")) == (
        [(12632.58, 21276, 42, 28.0252)],
        ["[0030.72] CoopHandoff: history transfer dropped: a connection closed; 19228 pieces held, 0 of them queued "
         "again, 0 released pieces removed from the queue"],
        [])


def test_each_turn_a_waitturn_step_saw_is_a_played_turn():
    # run 20261129-193148-test_stronghold: the guest's three rounds, none passed over, and no soak mark (one list).
    # break: miss the harness's waitturn line, or read another number than the XCom turn
    assert mission_turns(excerpt("waitturn-B.log")) == [[(1, True), (2, True), (3, True)]]


def test_turn_the_game_passed_over_is_not_played():
    # the same run, with turn 2's line as the harness logs it when the game had ended the group's turn before the
    # wait saw it (CoopHarness's 'Turn' wait). break: ignore that ending
    text = excerpt("waitturn-B.log").replace(
        "XCom turn 2", "XCom turn 2; the game has ended it (none of its soldiers could act)")
    assert mission_turns(text) == [[(1, True), (2, False), (3, True)]]


def test_turns_split_into_missions_at_the_guests_back_marks():
    # the same run's turns as two soak missions: the guest's mark once back on the Avenger (@mark soak back 1) after
    # its turn 2. break: split at no mark
    text = excerpt("waitturn-B.log").replace(
        "step 6 cmd=@endturn\r\n", "step 6 cmd=@endturn\r\n[0188.00] CoopContent: mark soak back 1\r\n")
    assert mission_turns(text) == [[(1, True), (2, True)], [(3, True)]]


def test_kismet_counters_of_each_round():
    # run 20261129-091453-test_missiontimer_solo[hack]: four rounds of the Hack mission's turn timer. break: read the
    # values after the "|" (object variables), or miss the UI timer
    rounds = kismet_counters(excerpt("missiontimer-hack-A.log"), ["Timer.TurnsRemaining", "uitimer", "Local.DebugIndex"])
    assert rounds == [{"Timer.TurnsRemaining": str(n), "uitimer": str(n), "Local.DebugIndex": "0"} for n in (11, 10, 9, 8)]


def test_turn_timer_that_loses_one_per_round_counts_down():
    # the same run. break: require an equal timer each round
    assert counts_down(kismet_counters(excerpt("missiontimer-hack-A.log"), ["Timer.TurnsRemaining"]))


def test_credits_back_without_the_worlds_pause_is_reported():
    # run 20261207-090321-test_finaltransfer[host]-0tsvzi9g: the guest's credits Back loaded the main menu at once, and
    # the copy crashed 0.04 s later. break: a pattern that also matches the credits' own lines ("credits Back")
    found = runner.line_problems({"B": excerpt("credits-unpaused-B.log")}, match={"B": ENDS_PAUSED["B"]})
    assert found == [f"B: no line matches: {pattern}" for pattern in ENDS_PAUSED["B"]]


def test_credits_back_paused_over_the_credits_is_reported():
    # run 20261207-120446-test_finaltransfer[host]-pcmygfhb (build 429d92d8, CoopCredits): the guest paused 1 s before
    # the main menu's load with the credits standing still, and no loading movie started for the pause. break: leave
    # the start line out of ENDS_PAUSED
    found = runner.line_problems({"B": excerpt("credits-paused-B.log")}, match={"B": ENDS_PAUSED["B"]})
    assert found == [f"B: no line matches: {ENDS_PAUSED['B'][0]}"]


def test_credits_back_under_the_loading_movie_passes():
    # run 20261207-191848-test_finaltransfer[guest]-3mu61gxv (build a887fc4): the host's credits Back started the
    # game's loading movie at once, and the next frame showed it. break: a start pattern that differs from the mod's line
    log = excerpt("credits-covered-A.log")
    assert runner.line_problems({"A": log}, match={"A": ENDS_PAUSED["A"]}) == []
    assert pause_cover_problems("A", log, CREDITS_DEPARTURE) == []


def test_guest_rejoin_after_its_end_screens_is_reported():
    # run 20261208-170037-test_doomloss-ebsg44el (build b8e481e2): the guest's own main menu closed its connection after
    # the credits' Back, and the guest put up the "host left" screen and connected again. break: leave "lost the host"
    # out of the reactions, or accept every "lost the host" line
    assert rejoin_problems(excerpt("endscreens-rejoin-B.log")) == [
        "guest after its end screens opened: lost the host", "guest after its end screens opened: guest: connecting to"]


def test_guest_that_left_after_its_end_screens_passes():
    # run 20261208-220636-test_doomloss-8557q2fi (build 44c4e6f6): the host's main menu closed the connection after
    # the guest's credits' Back, and the guest logged that it left the campaign and stayed. break: the check of build
    # b05aaa1, which counts every "lost the host" line
    assert rejoin_problems(excerpt("endscreens-left-B.log")) == []


def test_guest_reload_over_the_paused_avenger_is_reported():
    # run 20261207-191252-test_resync_three-55pnp_dj (build a887fc4 with no movie started for the pause): the resync's
    # guest B showed its Avenger, standing still, for the whole pause. break: check only the frames logged after the
    # start
    log = excerpt("enter-uncovered-B.log")
    assert pause_cover_problems("B", log, ENTER_DEPARTURE) == [
        "B: during the pause of the departure at 0075.56 the screen showed: none, UIFacilityGrid on top on Avenger_Root"]
    assert runner.line_problems({"B": log}, match={"B": ENTER_PAUSED}) == [f"B: no line matches: {ENTER_PAUSED[0]}"]


def test_guest_reload_under_the_loading_movie_passes():
    # run 20261207-192302-test_resync_three-iu95ltu8 (build a887fc4): the resync's guest B started the game's loading
    # movie with its departure, in the same frame. break: count the frame logged before the start whatever comes
    # after it, or a start pattern that differs from the mod's line
    log = excerpt("enter-covered-B.log")
    assert pause_cover_problems("B", log, ENTER_DEPARTURE) == []
    assert runner.line_problems({"B": log}, match={"B": ENTER_PAUSED}) == []


def test_tower_copies_with_states_of_their_own_are_reported():
    # run 20261130-011451-test_towercopies (no binding): the guest's load put three towers on tile 31,27,5, where the
    # host has tower 2930; two copies made states 2935 and 2936. break: compare the guest's last line with the host's
    # last line, or accept any state ID a copy names
    assert tower_problems("B1", towers(excerpt("towercopies-red-B1.log")), towers(excerpt("towercopies-red-A.log"))) == [
        "B1: the towers name states [2932, 2930, 2935, 2936] (0 unbound, 0 stale), the tower states are [2930, 2932]",
        "B1: states [2930, 2932, 2935, 2936] on the towers' tiles, [2930, 2932] as built"]


def test_tower_copies_bound_to_the_hosts_state_pass():
    # run 20261130-011942-test_towercopies: the rejoined guest's three towers on tile 31,27,5 all name the host's tower
    # 2926. break: require one tower actor per state, or compare the ID lists as lists
    assert tower_problems("B", towers(excerpt("towercopies-green-B.log")), towers(excerpt("towercopies-green-A.log"))) == []


def test_takeover_toasts_behind_a_reconnecting_toast_are_reported():
    # run 20261201-112543-test_clips_mission: Ann pressed Take over now while Bob's "is reconnecting" toast waited
    # behind his drop toast; it showed 1.72 s after the press, before the toast that she plays his soldiers. Its first
    # showing, at 52.08, came before the press. break: read the toasts from before the press too, or accept the
    # take-over toast as any toast after the press
    assert takeover_toast_problems("A", excerpt("takeover-red-A.log"), "Bob") == [
        "A: the first toast after Take over now: 'Bob is reconnecting...' after 1.72 s; expected"
        " 'Bob is away: you play for them' within 1 s",
        "A: 'Bob is reconnecting...' shown 1.72 s after Take over now"]


def test_takeover_toast_that_comes_late_is_reported():
    # run 20261130-094058-test_dropwait_takeover: the toast that the host plays the guest's soldiers showed 3.39 s after
    # Take over now, behind the toast that the guest was back. break: accept the take-over toast at any delay
    assert takeover_toast_problems("A", excerpt("droploading-red-A.log"), "Meowster's Kitten :3") == [
        "A: the first toast after Take over now: \"Meowster's Kitten :3 is away: you play for them\" after"
        " 3.39 s; expected \"Meowster's Kitten :3 is away: you play for them\" within 1 s"]


def test_takeover_toast_shown_at_once_passes():
    # run 20261201-133812-test_dropwait_toasts: the take-over toast took the drop toast's place 0.13 s after the press,
    # and "Bob left the game" followed it. break: report any toast after the take-over toast
    assert takeover_toast_problems("A", excerpt("takeover-green-A.log"), "Bob") == []


def test_connection_toasts_shown_with_a_wait_line_are_reported():
    # run 20261130-094058-test_dropwait_takeover: at the mission's start "is reconnecting" showed 1.08 s before the line
    # that the host waits for the guest to load the mission, and "is back" with that line; after the drop "is
    # reconnecting" with the line that the host waits for it to reconnect, and "is back" in the refresh that wrote "is
    # loading the mission". break: read only the status line from before a toast, or only the line at its start
    assert wait_toast_problems("A", excerpt("droploading-red-A.log")) == [
        "A: \"Meowster's Kitten :3 is reconnecting...\" shown at 42.81 with the status line \"Waiting for Meowster's"
        " Kitten :3 to load the mission. You take over in 2:00.\"",
        "A: \"Meowster's Kitten :3 is back\" shown at 47.39 with the status line \"Waiting for Meowster's Kitten :3 to"
        " load the mission. You take over in 2:00.\"",
        "A: \"Meowster's Kitten :3 is reconnecting...\" shown at 74.89 with the status line \"Waiting for Meowster's"
        " Kitten :3 to reconnect. You take over in 9:59.\"",
        "A: \"Meowster's Kitten :3 is back\" shown at 108.89 with the status line \"Meowster's Kitten :3 is loading the"
        " mission. You take over in 9:20.\""]


def test_connection_toast_after_the_wait_line_ended_is_not_reported():
    # run 20261201-112543-test_clips_mission: "Bob is reconnecting..." at 92.25 showed after Take over now had ended the
    # wait and its line; the two toasts at the mission's start showed with the launch wait's line. break: report every
    # "is back" or "is reconnecting" toast
    assert wait_toast_problems("A", excerpt("takeover-red-A.log")) == [
        "A: 'Bob is reconnecting...' shown at 52.08 with the status line 'Waiting for Bob to load the mission. You take"
        " over in 2:00.'",
        "A: 'Bob is back' shown at 56.75 with the status line 'Waiting for Bob to load the mission. You take over in"
        " 2:00.'"]


def test_visibility_frames_from_before_the_last_history_read_are_reported():
    # run 20261130-195925-test_relay (no rebuild): at B's second turn of mission 2 the visibility manager still held
    # frame 1180, from B's load, though the history B received last came while it showed frame 1188; the first turns'
    # oldest frames are the frames shown when their histories came. break: take the frame shown at the first history
    # read of a mission
    assert vis_problems("B", excerpt("vischeck-red-B.log")) == [
        "B: @vischeck 3: the oldest visibility frame 1180 predates the history received while frame 1188 showed"]


def test_visibility_frame_naming_objects_without_a_state_is_reported():
    # the same run, with object 12724 (the object run 20261130-181553-test_relay crashed on) listed as missing at B's
    # first turn. break: drop the check of missing objects
    log = excerpt("vischeck-red-B.log").replace("objects=19 missing=", "objects=19 missing=12724,12725")
    assert vis_problems("B", log)[0] == (
        "B: @vischeck 1: visibility frame 971 names objects [12724, 12725] that have no state there")


def test_visibility_frames_rebuilt_at_each_history_read_pass():
    # run 20261130-202203-test_relay (rebuild after each read): at B's second turn of mission 2 the oldest frame is
    # 1195, the frame B showed when its last history came; its newest frame 1212 is not the last index 1324, since the
    # frames after it changed no visibility. break: require the newest frame at the history's last index
    assert vis_problems("B", excerpt("vischeck-green-B.log")) == []


def test_launch_screen_that_covers_every_frame_to_the_mission_passes():
    # run 20261208-060452-test_mission: the guest's drop-ship briefing is up when it leaves the Avenger, and a movie, the
    # briefing or the black map with the load animation covers each frame until the mission map shows. break: count a
    # frame of another kind as covered
    assert cover_problems("B", excerpt("cover-green-B.log")) == []


def test_main_menu_and_uncovered_map_between_launch_and_mission_are_reported():
    # the covered launch of run 20261208-060452-test_mission with the briefing's frame on the shell map and the black map's
    # frame replaced by a bare map. break: check the frames from the launch's begin instead of from the Avenger's last frame
    log = (excerpt("cover-green-B.log")
           .replace("cover: drop-ship briefing on XPACK_Shell_Intro", "cover: none, UIFinalShell on top on XPACK_Shell_Intro")
           .replace("cover: black map with the load animation on", "cover: black map on"))
    assert cover_problems("B", log) == [
        "B: between the launch and the mission, the screen showed: none, UIFinalShell on top on XPACK_Shell_Intro",
        "B: between the launch and the mission, the screen showed: black map on Plot_ABN_GOps_Skyranger"]


def test_avenger_left_without_the_launch_screen_is_reported():
    # the covered launch, with the Avenger's frames after the launch's begin showing the Avenger itself: the guest
    # left it without the briefing. break: drop the check of the Avenger's last frame
    log = excerpt("cover-green-B.log").replace("[0042.55] CoopCover: cover: drop-ship briefing on Avenger_Root",
                                               "[0042.55] CoopCover: cover: none, UIFacilityGrid on top on Avenger_Root")
    assert cover_problems("B", log) == ["B: the last frame on Avenger_Root showed: none, UIFacilityGrid on top"]


def test_watching_players_without_the_soldier_panel_pass():
    # run 20261201-153239-test_mission: the host watches Bob's turns and the guest Ann's from its entry; no frame while
    # watching shows the soldier panel, its weapon or its perks, the guest's first frame shows the objectives, and
    # each player's soldier panel shows again in its own turn. break: require the soldier panel in every frame the
    # copy does not watch (the aliens' turn on the host hides it)
    assert panel_problems("A", excerpt("panels-A.log")) == []
    assert panel_problems("B", excerpt("panels-B.log")) == []


def test_soldier_panel_while_watching_is_reported():
    # the guest's run, with its soldier panel and weapon shown in the first frame it watches. break: drop the check of
    # the watching frames
    log = excerpt("panels-B.log").replace("[0067.60] CoopPanels: panels: watching=true soldier=false weapon=false",
                                          "[0067.60] CoopPanels: panels: watching=true soldier=true weapon=true")
    assert panel_problems("B", log) == ["B: a frame while watching showed soldier=true weapon=true perks=false"]


def test_objectives_faded_out_at_the_guest_entry_are_reported():
    # the guest's run, with the objectives still before their intro fade in the first frame it watches. break: drop
    # the check of the first watching frame's objectives
    log = excerpt("panels-B.log").replace("[0067.60] CoopPanels: panels: watching=true soldier=false weapon=false "
                                          "perks=false objectives=true",
                                          "[0067.60] CoopPanels: panels: watching=true soldier=false weapon=false "
                                          "perks=false objectives=false")
    assert panel_problems("B", log) == ["B: the first frame while watching hid the objectives"]


def test_soldier_panel_missing_after_watching_is_reported():
    # the host's run up to its first watch: its soldier panel showed only in its turn before it watched. break: look
    # for the soldier panel in every frame instead of from the first one it watches
    log = excerpt("panels-A.log").split("[0100.22]")[0]
    assert panel_problems("A", log) == ["A: the soldier panel never showed again in its own turn"]


def test_failed_trip_shown_within_four_seconds_passes():
    # run 20261201-153237-test_mission_map_missing: the guest's loading screen says the mission map did not load
    # 2.89 s after the map command. break: invert the 4 s limit
    assert trip_problems(excerpt("trip-B.log")) == []


def test_failed_trip_shown_late_is_reported():
    # the same run, with the failure shown 120 s after the map command (STOP_SECONDS). break: drop the time limit
    log = excerpt("trip-B.log").replace("[0060.07]", "[0177.18]")
    assert trip_problems(log) == ["B: the failure showed 120.00 s after the map command"]


# follow_problems (test_follow): follow-A.log and follow-B.log hold the lines the checks read from a run that kept
# every rule. A holds control and walks every screen while B follows; B stops and follows again, then takes control,
# and A follows B through an equip. Each test below changes the lines of a few time stamps; a line the checks do not
# read (the follower's "wait Follow") makes room for a line a test adds.
FOLLOW = "CoopFollow: follow:"
MENU = "UIArmory_MainMenu{{obj={},sel=0,tpl=None,tab=-1,x=-1}}"
LOADOUT = MENU + " > UIArmory_Loadout{{obj={},sel=0,tpl=None,tab=1,x=0}}"


def follow_logs(name: str = "follow", **changes: dict[str, str | None]) -> dict[str, str]:
    """The excerpts <name>-A.log and <name>-B.log, with the first line of each stamp in changes (copy tag -> stamp ->
    line) replaced by the line given (None: dropped)."""
    logs = {"A": excerpt(f"{name}-A.log"), "B": excerpt(f"{name}-B.log")}
    for key, lines in changes.items():
        for stamp, line in lines.items():
            old = re.search(rf"^\[{re.escape(stamp)}\] [^\r\n]*\r\n", logs[key], re.M)[0]
            logs[key] = logs[key].replace(old, "" if line is None else f"[{stamp}] {line}\r\n")
    return logs


def test_follow_run_that_kept_every_rule_has_no_problems():
    # break: count a chain the holder sent again (with a new want or activity text) as a chain of its own
    assert follow_problems(follow_logs()) == []


def test_chain_the_holder_replaced_at_once_is_not_required():
    # A's research list shows row 0 for 0.23 s before it selects row 295, and B never shows row 0.
    # break: keep the chains the holder replaced within SETTLE
    found = follow_problems(follow_logs(A={"0054.19": f"{FOLLOW} sent want=238 UIFacility_Labs{{obj=2139,sel=0,tpl=None,"
                                                      "tab=-1,x=-1} > UIChooseResearch{obj=0,sel=0,tpl=None,tab=0,x=-1}"}))
    assert found == []


def test_chain_the_follower_did_not_show_is_reported():
    # B never showed research row 191. break: compare only the top screen classes of the chains
    found = follow_problems(follow_logs(B={"0049.15": None}))
    assert len(found) == 1 and found[0].startswith("B: did not show ") and "sel=191" in found[0]


def test_chains_shown_in_another_order_are_reported():
    # B showed soldier 2071's main menu before soldier 880's. break: look each chain up anywhere in the shown lines
    found = follow_problems(follow_logs(B={"0116.58": f"{FOLLOW} shown {MENU.format(2071)}",
                                           "0120.02": f"{FOLLOW} shown {MENU.format(880)}"}))
    assert len(found) == 1 and found[0].startswith("B: did not show ") and "obj=2071" in found[0]


def test_own_frames_that_change_while_following_are_reported():
    # B's history held one frame of its own more at a @followframes in the middle of its first follow. break: compare
    # only the frames lines at the start and the stop
    found = follow_problems(follow_logs(B={"0080.65": f"{FOLLOW} frames history=248 remote=18 local=230 dropped=1"}))
    assert len(found) == 1 and found[0].startswith("B: its own frames changed while it followed")


def test_frame_without_baton_while_following_is_reported():
    # break: read only the frames lines
    found = follow_problems(follow_logs(
        B={"0054.46": "CoopCampaign: local frame without baton: CC Open Choose Research Event total=2"}))
    assert len(found) == 1 and found[0].startswith("B: made a frame while it followed")


def test_click_that_changed_the_follower_is_reported():
    # the click on the loadout closed it on B. break: check only the click's frame count
    found = follow_problems(follow_logs(B={"0135.86": f"{FOLLOW} click test top=UIArmory_Loadout before="
                                                      f"{LOADOUT.format(2071, 2071)} after={MENU.format(2071)} frames=0"}))
    assert len(found) == 1 and found[0].startswith("B: the click on UIArmory_Loadout changed the follower")


def test_key_that_made_a_frame_is_reported():
    # the Enter, A and Escape on the loadout made a frame on B. break: compare only the chains before and after the key
    found = follow_problems(follow_logs(B={"0138.86": f"{FOLLOW} key test top=UIArmory_Loadout before="
                                                      f"{LOADOUT.format(2071, 2071)} after={LOADOUT.format(2071, 2071)}"
                                                      " frames=1"}))
    assert len(found) == 1 and found[0].startswith("B: the key on UIArmory_Loadout changed the follower")


def test_key_that_reopened_the_screen_is_reported():
    # run 20261130-145054 without the input lock: the Escape closed the research list on B and B opened it again within
    # the second, so the chains match and only the reopened mark shows it. break: compare the chains without the mark
    research = ("UIFacility_Labs{obj=2139,sel=0,tpl=None,tab=-1,x=-1} > "
                "UIChooseResearch{obj=0,sel=295,tpl=None,tab=0,x=-1}")
    found = follow_problems(follow_logs(B={"0056.71": f"{FOLLOW} key test top=UIChooseResearch before={research} "
                                                      f"after={research} (reopened) frames=0"}))
    assert len(found) == 1 and found[0].startswith("B: the key on UIChooseResearch changed the follower")


def test_equip_without_a_redraw_after_it_is_reported():
    # B's only redraw of soldier 2071 came before it showed the loadout A equipped in. break: accept a redraw of the
    # soldier anywhere in the follower's log
    found = follow_problems(follow_logs(B={"0130.59": None, "0125.30": f"{FOLLOW} redraw UIArmory_Loadout objects=2071"}))
    assert found == ["B: did not redraw the loadout of unit 2071 after A equipped it"]


def test_follower_the_holder_saw_editing_is_reported():
    # break: read the holder's own activity line ("activity: player 0") instead of the follower's
    logs = follow_logs()
    logs["A"] = logs["A"].replace("Kitten :3 editing=false", "Kitten :3 editing=true")
    found = follow_problems(logs)
    assert len(found) == 1 and found[0].startswith("A: saw player 1 editing while it followed")


def test_stop_step_without_a_stop_line_is_reported():
    # B's Stop following click logged no stop before B followed again. break: accept any later stop line of the copy
    logs = follow_logs()
    logs["B"] = logs["B"].replace(f"[0371.87] {FOLLOW} stopped: stop following\r\n", "")
    assert follow_problems(logs) == ["B: no stop after @followbar stop"]


def test_unmirrored_screen_without_its_activity_text_is_reported():
    # A's sent line after it opened customization holds the main menu but no unmirrored= text. break: accept the main
    # menu's chain without the text
    logs = follow_logs()
    logs["A"] = logs["A"].replace(" unmirrored=Customizing a soldier", "")
    found = follow_problems(logs)
    assert len(found) == 1 and found[0].startswith("A: its first sent line after it opened UICustomize ")


def test_failed_holder_step_is_reported():
    # break: read only the follower's "could not open" lines
    found = follow_problems(follow_logs(A={"0121.83": "CoopFollow: fdrive: fselect 13 failed: no soldier 13"}))
    assert found == ["A: CoopFollow: fdrive: fselect 13 failed: no soldier 13"]


# shot_problems (test_follow): follow-shots-A.log and follow-shots-B.log hold the "shot:" lines of the six shots both
# copies took in run 20261202-221247, whose images show the same screens, rows, soldier and room parts. B shows the
# follow bar with the host's long name cut, and none of the co-op tag's or panel's parts.
def test_follower_shots_that_match_the_holder_have_no_problems():
    # the research list, the Armory screens and the build list sit in the 3D movie. break: look for the screen in the
    # 2D movie only
    assert shot_problems(excerpt("follow-shots-A.log"), excerpt("follow-shots-B.log"), "A", "B") == []


def test_follower_shot_of_another_row_is_reported():
    # B's research list selects another row than A's. break: compare only the screen the shots show
    follower = excerpt("follow-shots-B.log").replace("on UIChooseResearch: Experimental Weapons",
                                                     "on UIChooseResearch: Elerium")
    assert shot_problems(excerpt("follow-shots-A.log"), follower, "A", "B") == [
        "B: its shot on UIChooseResearch draws ['drawn SelectedItem on UIChooseResearch: Elerium'], A's draws "
        "['drawn SelectedItem on UIChooseResearch: Experimental Weapons']"]


def test_follower_shot_without_stop_following_is_reported():
    # B's bar on the build list has no Stop following button. break: check only the bar's text
    follower = excerpt("follow-shots-B.log").replace(
        "[0297.74] CoopContent: shot: drawn CoopFollowStop on CoopHUDScreen: Stop following\r\n", "")
    assert shot_problems(excerpt("follow-shots-A.log"), follower, "A", "B") == [
        "B: its shot on UIInventory_BuildItems does not draw 'drawn CoopFollowStop on CoopHUDScreen: Stop following'"]


def test_follower_shot_with_room_parts_the_holder_hides_is_reported():
    # B's research list shows the Laboratory's header, staff slots and upgrade button behind it, as in run
    # 20261130-171505, and A's research list hides them. break: check only that the follower draws each part the
    # holder draws
    research = "[0068.45] CoopContent: shot: drawn SelectedItem on UIChooseResearch: Experimental Weapons\r\n"
    follower = excerpt("follow-shots-B.log").replace(research, research
        + "[0068.45] CoopContent: shot: drawn FacilityHeader on UIAvengerHUD: AVENGER / Laboratory\r\n"
        + "[0068.45] CoopContent: shot: drawn StaffSlots on UIFacility_Labs: STAFF / 2 slots\r\n"
        + "[0068.45] CoopContent: shot: drawn UpgradeButton on UIFacility_Labs: UPGRADE\r\n")
    assert shot_problems(excerpt("follow-shots-A.log"), follower, "A", "B") == [
        "B: its shot on UIChooseResearch draws ['drawn FacilityHeader on UIAvengerHUD: AVENGER / Laboratory'], "
        "A's draws []",
        "B: its shot on UIChooseResearch draws ['drawn StaffSlots on UIFacility_Labs: STAFF / 2 slots'], A's draws []",
        "B: its shot on UIChooseResearch draws ['drawn UpgradeButton on UIFacility_Labs: UPGRADE'], A's draws []"]


def test_follower_bar_that_sticks_out_of_its_box_is_reported():
    # B's bar wraps the long name and the activity text onto a second line, as in run 20261130-171505. break: check
    # only the bar's text and buttons
    follower = excerpt("follow-shots-B.log").replace(
        "[0208.28] CoopContent: shot: drawn CoopFollowBarFit on CoopHUDScreen: fits",
        "[0208.28] CoopContent: shot: drawn CoopFollowBarFit on CoopHUDScreen: the text is 47 high and ends below the "
        "box (44)")
    assert shot_problems(excerpt("follow-shots-A.log"), follower, "A", "B") == [
        "B: its shot on UIArmory_MainMenu does not draw 'drawn CoopFollowBarFit on CoopHUDScreen: fits'"]


def test_follower_shot_with_the_co_op_panel_is_reported():
    # B's co-op tag and open panel draw their text over the research list (the tag, the header, a player row and the
    # Follow action row; the tag and panel hide while their player follows). break: leave out the check of the
    # panel's parts
    taken = "[0068.44] CoopContent: shot taken\r\n"
    bar = ("CoopHUDScreen: Co-op (2) - Control: Meowster's Kitten Extraordinaire", "CoopHUDScreen: CO-OP PLAYERS",
           "CoopHUDScreen: HOST  Ann / Looking around", "CoopHUDScreen: Ann's screen / Follow Ann")
    names = ("CoopTag", "CoopHUDHeader", "CoopPlayerRow", "CoopPanelAction")
    lines = [f"[0068.44] CoopContent: shot: drawn {name} on {text}\r\n" for name, text in zip(names, bar)]
    follower = excerpt("follow-shots-B.log").replace(taken, taken + "".join(lines))
    assert shot_problems(excerpt("follow-shots-A.log"), follower, "A", "B") == [
        f"B: its shot on UIChooseResearch draws {line[len('[0068.44] CoopContent: shot: '):].rstrip()!r}" for line in lines]


# control_problems (test_follow): follow-control-A.log and follow-control-B.log hold the lines the checks read from run
# 20261202-221247. B chats from its follow bar, asks for control twice from the bar (A says no, then yes) and clicks
# the Laboratory once following has ended. Neither copy logged a script warning of UIArmory_Loadout in that run.
def test_follow_control_run_that_kept_every_rule_has_no_problems():
    # break: report the script warnings of every class, the base game's included
    assert control_problems(follow_logs("follow-control")) == []


def test_chat_that_opened_no_input_is_reported():
    # B's follow bar had no Chat button, as in run 20261130-171505. break: check only that the chat line reached both
    # copies
    found = control_problems(follow_logs("follow-control", B={
        "0141.67": "CoopFollow: follow: chat input failed: not open"}))
    assert found == ["B: its chat input while it followed: ['CoopFollow: follow: chat input failed: not open']"]


def test_chat_line_the_holder_did_not_get_is_reported():
    # break: look for the chat line in the follower's log only
    assert control_problems(follow_logs("follow-control", A={"0147.76": None})) == ["A: no chat line 'Watching along'"]


def test_follower_that_stopped_following_at_its_first_ask_is_reported():
    # B's control button ends following and then asks, as in run 20261130-171505: B does not follow when A says no,
    # and the grant finds no following to end. break: compare only the clicks and the holder's answer, without the
    # follow state
    logs = follow_logs("follow-control", B={"0412.38": "CoopFollow: followbar take clicked following=false",
                                            "0413.58": None})
    logs["B"] = logs["B"].replace("[0409.37] CoopFollow: followbar take clicked following=true\r\n",
                                  "[0409.37] CoopFollow: follow: stopped: taking control\r\n"
                                  "[0409.37] CoopFollow: followbar take clicked following=false\r\n")
    found = control_problems(logs)
    assert len(found) == 1 and found[0].startswith(
        "B: asked for control with ['CoopFollow: follow: stopped: taking control', 'CoopFollow: followbar take clicked "
        "following=false', 'CoopCampaign: baton request: the holder said no', 'CoopFollow: followbar take clicked "
        "following=false'], not ")


def test_room_click_that_opened_no_room_is_reported():
    # B's click on the Laboratory after following ended reached an Avenger view without the focus and the mouse, as in
    # run 20261130-171505. break: accept any top screen after the click
    found = control_problems(follow_logs("follow-control", B={
        "0415.39": "CoopFollow: roomclick Laboratory grid focused=false mouse=false locked=false mouseactive=true "
                   "alttab=false",
        "0415.40": "CoopFollow: roomclick Laboratory top=UIFacilityGrid"}))
    assert found == ["B: its clicks on the Laboratory left on top: ['UIFacilityGrid']"]


def test_script_warning_from_a_follow_class_is_reported():
    # follow-warning-A.log: CoopFollowArmory.Read on the Armory main menu, run 20261130-153153. break: match the class
    # CoopFollow only, not the classes whose names start with it
    logs = follow_logs("follow-control")
    logs["A"] += excerpt("follow-warning-A.log")
    assert control_problems(logs) == ["A: accessed None in CoopFollowArmory:Read"]


def test_guest_frames_that_came_0_69_s_before_the_return_pass_the_stream_check():
    # sharedturn-stream-A.log, run 20261202-231132: grant 8 was a 2-tile move; its frames reached the host 0.69 s before
    # the guest returned the token, the shortest lead of a streamed run. break: STREAM_LEAD_SECONDS back at 1.0
    assert STREAM_LEAD_SECONDS == 0.4
    assert stream_problems(excerpt("sharedturn-stream-A.log")) == []


def test_frames_sent_only_with_the_return_are_reported_by_the_stream_check():
    # sharedturn-prestream-A.log, run 20261202-140854, from before the frames were streamed: the host sent none while it
    # acted and each guest grant's frames came 0.02 s before its return. break: STREAM_LEAD_SECONDS above 0.69 passes
    # the streamed run, one below 0.02 passes this one
    found = stream_problems(excerpt("sharedturn-prestream-A.log"))
    assert [p for p in found if "the host streamed no frames" in p]
    assert [p for p in found if p.startswith("A: grant 2:") and "0.02 s before its return" in p]
    assert [p for p in found if p.startswith("A: grant 8:") and "0.02 s before its return" in p]


def test_moves_pressed_with_the_path_shown_pass_the_pathmove_check():
    # pathmove-A.log and pathmove-B.log, run 20261206-230141: each press had the active-unit input and a path, and each
    # move went out. Bob's second step began with no path (the cursor had not reached its tile yet). break: read the
    # step's first line instead of its press, or count the presses of both steps of a copy as one
    assert pathmove_problems("A", excerpt("pathmove-A.log"), 1) == []
    assert pathmove_problems("B", excerpt("pathmove-B.log"), 2) == []


def test_move_press_without_the_active_unit_input_is_reported_by_the_pathmove_check():
    # pathmove-red-A.log, run 20261206-230253 with the give-back reverted: after Bob's action the host pressed the move
    # with the input the watch left, no path cursor and no path, and nothing moved. break: read only confirmed=, or
    # only the input state
    assert pathmove_problems("A", excerpt("pathmove-red-A.log"), 1) == [
        "A: pathmove of unit 409: input Multiplayer_Inactive, path cursor hidden, path of 0 tiles, confirmed=false"]


def test_shot_sent_to_the_feed_twice_is_reported_by_the_feed_check():
    # feed-red-A.log, run 20261207-180704-test_shared_turn-_z7mrr5_: Ann's shot went to the feed at its interrupt step
    # and at its resume, both at 76.44, and Bob's shot showed two notices at 169.22. break: count distinct entries, or
    # accept one or more
    assert feed_problems("A", excerpt("feed-red-A.log"), 1) == [
        "A: feed entries sent at ['0076.44', '0076.44'], not 1", "A: notices shown at ['0169.22', '0169.22'], not 1"]


def test_banner_before_the_shared_turn_is_reported_by_the_banner_check():
    # banner-red-A.log, run 20261207-180704-test_shared_turn-_z7mrr5_: the SHARED TURN banner came at the XCom player's
    # entry, 7.94 s before the shared turn began. break: compare the last banner, or accept a banner up to 8 s early
    assert banner_problems("A", excerpt("banner-red-A.log")) == [
        "A: the banner at 0042.88 came before the shared turn at 0050.82"]


def test_guest_banner_shown_twice_in_the_first_turn_is_reported_by_the_first_turn_banner_check():
    # banner-twice-B.log, run 20261207-224045-test_clips_shared_turn-w2jfwfnb: the guest showed the SHARED TURN banner
    # at 73.42 while it loaded the mission (its sound at 76.60) and again at 78.77 with the turn in progress. break: count
    # only the banners after the map shows, or accept one or more
    assert first_turn_banner_problems("B", excerpt("banner-twice-B.log")) == [
        "B: SHARED TURN banners of the first turn at ['0073.42', '0078.77'], not one",
        "B: banner sounds of the first turn at ['0076.60', '0078.77'], not one"]


def test_holder_shown_acting_after_its_connection_closed_is_reported_by_the_lost_contact_check():
    # holderdrop-red-A.log, run 20261207-112724-test_shared_holder_drop-k6t2hkoq: Bob's connection closed at 72.99
    # while he held the token; the counter kept "Bob acts" from 70.14 until the host took the turn back at 78.35. break:
    # read the counter lines from before the close, or only after the take-back
    assert lost_contact_problems(excerpt("holderdrop-red-A.log"), "Bob") == [
        "A: no counter line 'Bob lost contact' between the close and the take-back: []"]


def test_grenade_whose_arc_reaches_the_far_tile_has_no_problems():
    assert grenade_problems(excerpt("grenade-A.log"), excerpt("grenade-B.log")) == []


def test_far_tile_out_of_the_grenades_arc_is_reported_on_both_copies():
    # grenade-arcshort-*.log, run 20261207-110538-test_shared_grenade-wwdrbcpi: the far tile sat a level above the
    # thrower, the cursor stood on it, the arc ended beside the thrower on both copies, and the guest's confirm raised
    # the friendly-fire warning: no throw. break: compare only the two copies' targets, or the target with the cursor
    assert grenade_problems(excerpt("grenade-arcshort-A.log"), excerpt("grenade-arcshort-B.log")) == [
        "A: the grenade's arc ends at 17,14,1, not at the far tile 11,19,2 the cursor stands on: aimgrenade aim unit=427 "
        "ability=ThrowGrenade aimed=11,19,2 target=17,14,1 cursor=11,19,2 at -912.00,-1393.00,80.50 chained=427 "
        "maxchain=10.0000 off=7.8102 ",
        "B: the grenade's arc ends at 17,14,1, not at the far tile 11,19,2 the cursor stands on: aimgrenade aim unit=427 "
        "ability=ThrowGrenade aimed=11,19,2 target=17,14,1 cursor=11,19,2 at -912.00,-1393.00,80.50 chained=427 "
        "maxchain=10.0000 off=7.8102 ",
        "B: the grenade went to none (no throw in the history), A aimed at 17,14,1"]


def test_kept_move_shot_with_ribbon_and_puck_passes_the_drawn_check():
    # keptshot-B.log, run 20261207-223044-test_shared_turn-h1jrdz6o. break: require a line that names the puck alone
    assert kept_drawn_problems(excerpt("keptshot-B.log")) == []


def test_kept_move_shot_without_its_puck_and_no_line_why_is_reported():
    # keptshot-red-B.log, run 20261208-004031-test_shared_turn-k6j_ude_: the shot 0.5 s after Bob's kept move drew the
    # ribbon only, before the build logged a mark shown but not drawn. break: take the ribbon alone for the move drawn
    assert kept_drawn_problems(excerpt("keptshot-red-B.log")) == [
        "B: the renderer drew the ribbon of Bob's kept move but not its puck (with no line why)"]


def test_kept_move_shot_with_its_puck_off_screen_passes_the_drawn_check():
    # keptshot-offscreen-B.log, run 20261208-011159-test_shared_turn-kafm0fz1: the shot showed Ann's soldier, and the
    # puck of Bob's kept move was off screen. break: read the line of another shot, or fail every puck not drawn
    assert kept_drawn_problems(excerpt("keptshot-offscreen-B.log")) == []


def alien_turn(streamed: str = "[0122.00] CoopShared: shared turn: streamed the aliens' frames up to 230 to 1 guests\n",
               length: float = 15.0, sent: int = 281, shown_after: int = 0, shown_before: int = 169) -> str:
    """A host log with one aliens' turn of the given length, the aliens' frames it streamed (a line, or none), the frames
    its XCOM turn's first send held, and the first show wait's seconds."""
    begin = 120.0 + length
    return (f"[0117.90] CoopShared: shared turn: every watching guest has shown frames up to {shown_before} after 0 s\n"
            "[0120.00] CoopShared: shared turn ends\n" + streamed
            + f"[{begin:07.2f}] CoopShared: shared turn begins: initiative 897 with 4 units\n"
            f"[{begin + 0.1:07.2f}] CoopShared: shared turn: frames up to {sent} sent to 1 guests\n"
            f"[{begin + 1:07.2f}] CoopShared: shared turn: every watching guest has shown frames up to {sent} after {shown_after} s\n")


def test_aliens_turn_the_host_did_not_stream_is_reported_by_the_alien_stream_check():
    # alienturn-prestream-A.log, the host log of a live game before the fix (host-20261206-loadcrash.log, 117 s to 150 s):
    # the aliens' turn lasted 14.9 s, no frame of it went out while it ran, and the guest took 14 s to replay it after the
    # XCOM turn began. break: alien_stream_problems returns no problem, or MAX_FIRST_SHOW above 14
    assert MAX_FIRST_SHOW == 3
    found = alien_stream_problems(excerpt("alienturn-prestream-A.log"))
    assert [p for p in found if "streamed no frames to the guests" in p and "14.9 s long" in p and "112 frames" in p]
    assert [p for p in found if "only 14 s after the XCOM turn began" in p]


def test_aliens_turn_the_host_streamed_has_no_alien_stream_problem_in_a_live_log():
    # alienturn-stream-A.log, the host log of test_shared_turn with the stream (run 20261206-233359-test_shared_turn): the
    # aliens' turn lasted 32 s, went out in 8 sends and the guest had shown it 3 s after the XCOM turn began.
    # break: ALIEN_STREAMED no longer the line the host logs, or MAX_FIRST_SHOW below 3
    assert alien_stream_problems(excerpt("alienturn-stream-A.log")) == []


def test_reveal_that_begins_after_the_next_step_line_is_in_the_move():
    # movereveal-A.log, run 20261210-020324-test_shared_camera-cf2hziz7: the reveal's matinee began 0.38 s after Ann's
    # move, 0.08 s after the next step's line (step pause 0.3 s), and the move's @waitshared ended 9 s later.
    # break: move_reveal_problems bounds the reveal by the next step line
    assert move_reveal_problems(excerpt("movereveal-A.log")) == []


def test_move_without_a_reveal_before_its_wait_ends_is_reported():
    # movereveal-A.log with the reveal after the move's @waitshared ended. break: no bound after the move
    lines = excerpt("movereveal-A.log").splitlines(keepends=True)
    reveal = next(line for line in lines if "X2Action_RevealAIBegin" in line)
    lines.remove(reveal)
    assert move_reveal_problems("".join(lines + [reveal]))


def test_hidden_aim_of_a_look_is_reported_for_its_own_soldier():
    # lookshot-canister-A.log and -B.log, run 20261210-072205-test_shared_link_stream-x40sf_rf: Ann's soldier 421 looked
    # at a gas canister (hit 100, the reticle's hidden aim -99). break: SHOWN skips "aim=-99", and the check pairs 421's
    # look with 440's shown aim ("unit 421 hit 100, but the HUD showed unit 440 aim 38")
    found = look_problems(excerpt("lookshot-canister-A.log"), excerpt("lookshot-canister-B.log"))
    assert "A: unit 421 hit 100, but the HUD showed unit 421 aim -99 raised=true" in found
    assert not [p for p in found if "looks," in p or "unit 440 aim" in p]


def test_third_trooper_on_the_second_troopers_tile_is_reported():
    # stackeddrop-A.log, run 20261210-083747-test_shared_turn-dgfzl0lf: troopers 2996 and 3021 both on tile 22,7,1.
    # break: stacked_drop_problems compares other drops, or none
    text = excerpt("stackeddrop-A.log")
    assert stacked_drop_problems(text) == ["A: trooper 3021 dropped on trooper 2996's tile 22,7,1"]
    assert stacked_drop_problems(text.replace("unit=3021 group=3040 scamper=false seen=true hidden=false noshadow=false "
                                              "tile=22,7,1", "unit=3021 group=3040 scamper=false seen=true hidden=false "
                                              "noshadow=false tile=22,8,1")) == []


def test_aliens_turn_that_streamed_and_was_shown_at_once_has_no_alien_stream_problem():
    assert alien_stream_problems(alien_turn()) == []


def test_aliens_turn_shown_after_the_limit_is_reported_even_when_it_streamed():
    # break: MAX_FIRST_SHOW raised to 4
    assert alien_stream_problems(alien_turn(shown_after=MAX_FIRST_SHOW)) == []
    assert alien_stream_problems(alien_turn(shown_after=MAX_FIRST_SHOW + 1))


def test_short_aliens_turn_with_no_frames_of_its_own_needs_no_stream():
    # break: the 5 s and the 40 frames of a round's own frames dropped from the check
    assert alien_stream_problems(alien_turn("", length=4.0, sent=200, shown_before=169)) == []
    assert alien_stream_problems(alien_turn("", length=6.0, sent=200, shown_before=169))
    assert alien_stream_problems(alien_turn("", length=4.0, sent=169 + 41, shown_before=169))


def test_stream_to_the_wrong_number_of_guests_is_reported():
    log = "[0122.00] CoopShared: shared turn: streamed the aliens' frames up to 230 to 1 guests\n"
    assert alien_guest_problems(log, 1) == []
    assert alien_guest_problems(log, 2) == ["A: the aliens' frames went to 1 guests, not 2"]


def test_guest_that_knew_the_aliens_turn_late_is_reported_by_the_alien_lead_check():
    # the host's aliens' turn lasts 15 s; B met its first frame (waitalien) 4 s or 2 s before its first show query
    host = alien_turn()
    guest = ("[0121.00] CoopShared: waitalien: the aliens' turn is here at frame 170\n"
             + "".join(f"[{t}] CoopContent: actionwatch instance {name} (X_1)\n" for t, name in [
                 ("0122.00", "X2Action_RevealAIBegin"), ("0123.00", "X2Action_Move"), ("0124.00", "X2Action_Fire"),
                 ("0125.00", "X2Action_Move")])
             + "[0125.00] CoopHarness: event RemoteCommand cmd=CoopShowQuery bytes=8\n")
    assert alien_lead_problems(host, guest) == []
    late = guest.replace("[0121.00] CoopShared: waitalien", "[0123.50] CoopShared: waitalien")
    assert [p for p in alien_lead_problems(host, late) if "below 3 s" in p]
    quiet = guest.replace("X2Action_RevealAIBegin", "X2Action_Other")
    assert [p for p in alien_lead_problems(host, quiet) if "a pod's reveal among them: False" in p]


def test_guest_that_saw_no_reveal_is_told_how_many_the_host_made_and_which_hidden_units_were_seen_as_they_landed():
    # run 20261208-183015-test_shared_alien_stream-igk37pnd: both hidden troopers revealed themselves at their drops in
    # XCOM's turn (A 138.79 and 156.79 s), so the host's aliens' turn revealed no pod and Bob's @actionwatch saw none.
    # break: count the reveals of the whole host log instead of its aliens' turn's
    landed = ("[0110.00] CoopContent: dropunit: the hidden unit 3094 was seen as it landed: sighted by unit 416 alert level 2\n"
              "[0110.20] CoopContent: actionwatch instance X2Action_RevealAIBegin (X2Action_RevealAIBegin_1)\n")
    guest = ("[0121.00] CoopShared: waitalien: the aliens' turn is here at frame 170\n"
             + "".join(f"[{t}] CoopContent: actionwatch instance X2Action_Move (X_1)\n" for t in ("0122.00", "0123.00",
                                                                                               "0124.00", "0124.50"))
             + "[0125.00] CoopHarness: event RemoteCommand cmd=CoopShowQuery bytes=8\n")
    assert alien_lead_problems(landed + alien_turn(), guest) == [
        "B: its @actionwatch saw 4 actions while the aliens acted, a pod's reveal among them: False (reveals in the host's "
        "aliens' turn: 0; hidden units seen as they landed: ['3094'])"]
    walked = landed + alien_turn("[0122.00] CoopContent: actionwatch instance X2Action_RevealAIBegin (X2Action_RevealAIBegin_2)\n")
    assert [p for p in alien_lead_problems(walked, guest) if "aliens' turn: 1; hidden units seen as they landed: ['3094'])" in p]


def test_picker_kept_through_a_move_that_revealed_nothing_names_the_move_s_frames():
    # run 20261209-021346-test_shared_picker-dfudzkh_: the trooper was seen as it landed, so Ann's last move revealed
    # nothing; Bob's picker stayed open through its plain frames, a script warning between the two lines.
    # break: name the first frames the picker was kept through instead of the last
    guest = ("[0160.00] CoopShared: picker kept: frames 520 to 523 (by a partial history) are plain moves; the open "
             "targeting of soldier 438 stays open while they show\n"
             "[0160.00] CoopShared: picker frames 520 to 523: 520: XComGameStateContext_Ability StandardMove\n"
             "[0184.17] CoopShared: picker kept: frames 538 to 541 (by a partial history) are plain moves; the open "
             "targeting of soldier 438 stays open while they show\n"
             "[0184.17] ScriptWarning: Accessed None\n"
             "[0184.17] CoopShared: picker frames 538 to 541: 538: XComGameStateContext_Ability StandardMove  ( [Michelle, "
             "XGUnit_2, 421]  ->  ); 539: XComGameStateContext_ChangeContainer CC UpdateAlertData [3104 eAC_SeesSpottedUnit 421]\n")
    assert [p for p in picker_problems("", guest) if p.startswith("B: closes")] == [
        "B: closes of the picker for frames that are not a plain move: [], wanted one naming a frame; the last frames it "
        "stayed open through: 538 to 541: 538: XComGameStateContext_Ability StandardMove  ( [Michelle, XGUnit_2, 421]  ->  "
        "); 539: XComGameStateContext_ChangeContainer CC UpdateAlertData [3104 eAC_SeesSpottedUnit 421]"]


# the host's part 2 of test_shared_alien_stream, after run 20261208-222759-test_shared_alien_stream-8tu6_shg
REJOIN_IN_ALIEN_TURN = (
    "[0336.17] CoopShared: shared turn ends\n"
    "[0347.22] CoopShared: shared turn: player 1 left\n"
    "[0360.00] CoopShared: shared turn: the aliens' frames wait until a guest that dropped is back: no guest is connected\n"
    "[0378.21] CoopLink: host: player 1 joined the running mission: sending the mission history\n"
    "[0380.46] CoopHarness: event RemoteCommand cmd=CoopMissionHistoryAck bytes=4\n"
    "[0386.27] CoopShared: shared turn: streamed the aliens' frames up to 790 to 1 guests\n"
    "[0470.11] CoopShared: shared turn begins: initiative 2340 with 6 units\n")


def test_aliens_frames_streamed_after_the_rejoined_guests_mission_ack_have_no_drop_problem():
    # break: drop_problems takes the first stream after the join for one before the ack
    assert drop_problems(REJOIN_IN_ALIEN_TURN) == []
    ack = "[0380.46] CoopHarness: event RemoteCommand cmd=CoopMissionHistoryAck bytes=4\n"
    early = REJOIN_IN_ALIEN_TURN.replace(ack, "").replace("[0470.11]", ack + "[0470.11]")
    assert [p for p in drop_problems(early) if "before he acknowledged the mission history" in p]


def test_rejoin_in_aliens_turn_with_no_frames_due_while_the_guest_was_away_is_reported():
    # run 20261208-222759-test_shared_alien_stream-8tu6_shg: no aliens' frames came between Bob's drop and his join, so
    # nothing waited for his mission. break: drop_problems no longer looks for AWAY_HOLD before the join
    idle = "".join(line + "\n" for line in REJOIN_IN_ALIEN_TURN.splitlines() if AWAY_HOLD not in line)
    assert drop_problems(idle) == ["A: no aliens' frames were due while Bob was away, before he joined"]


def test_alert_over_the_scan_before_the_second_request_is_found():
    # soldierrequest-alert-A.log, run 20261202-232458: the alert came 1 s after the signal, and the request after it
    # was handed over without a prompt. break: look for the alert anywhere in the log, or never
    assert alert_stopped_scan(excerpt("soldierrequest-alert-A.log"))


def test_second_request_that_got_its_prompt_is_not_an_alert_stop():
    # soldierrequest-prompt-A.log, run 20261202-132416: the prompt came, and the handover without one is part 2's.
    # break: end the window at the last "nothing here needs control" instead of the first
    assert not alert_stopped_scan(excerpt("soldierrequest-prompt-A.log"))


def stopped_by(tmp_path: Path, data: str | None, name: str = "Launch-A.log") -> runner.RunStopped:
    log = tmp_path / name
    if data is not None:
        log.write_bytes(excerpt(data).encode("utf-8"))
    return runner.RunStopped(f"test_soldier_request: stopped at the first failure: A: a wait timed out\n  log: {log}")


def test_run_stopped_by_an_alert_on_the_scan_is_played_again(tmp_path):
    # break: play_scan raises the first stop, so the prompt goes unchecked on that run
    runs = []

    def play(scenario):
        runs.append(scenario)
        if len(runs) == 1:
            raise stopped_by(tmp_path, "soldierrequest-alert-A.log")
        return "played"

    assert play_scan(play, "scenario") == "played"
    assert runs == ["scenario", "scenario"]


def test_run_stopped_for_another_reason_is_raised_at_once(tmp_path):
    # the same stop, with a log that shows the prompt. break: play again after every stop
    runs = []

    def play(scenario):
        runs.append(scenario)
        raise stopped_by(tmp_path, "soldierrequest-prompt-A.log")

    with pytest.raises(runner.RunStopped):
        play_scan(play, "scenario")
    assert len(runs) == 1


def test_run_stopped_without_a_readable_log_is_raised_at_once(tmp_path):
    runs = []

    def play(scenario):
        runs.append(scenario)
        raise stopped_by(tmp_path, None)

    with pytest.raises(runner.RunStopped):
        play_scan(play, "scenario")
    assert len(runs) == 1


def test_alerts_on_every_attempt_end_in_the_last_stop(tmp_path):
    # break: no bound on the attempts, or the last stop is swallowed
    runs = []

    def play(scenario):
        runs.append(scenario)
        raise stopped_by(tmp_path, "soldierrequest-alert-A.log")

    with pytest.raises(runner.RunStopped):
        play_scan(play, "scenario")
    assert len(runs) == SCAN_ATTEMPTS


# Films.films (test_clips): run 20261207-225437-test_clips_mission, Launch-A.log lines 1588 and 1704-1706. The shot
# of 89.13 (A-ScreenShot00088.bmp) shows the red screen "SeqAct_IsUnitAGivenTemplate: No unit or invalid unit passed
# to kismet action", which the game posted after the film's tick. The film of that run logged no red screen line; the
# one below is the line CoopFilm.Tick now logs when it closes that screen in its next tick.
FILM_RED_LOG = """\
[0082.31] CoopFilm: film 1 begins: 45.0000 s at 10.0000 shots a second
[0089.01] CoopFilm: film 1 shot 68
[0089.13] CoopFilm: film 1 shot 69
[0089.14] CoopFilm: film 1: red screen on shot 69
[0089.22] CoopFilm: film 1 shot 70
"""


def test_film_shot_that_shows_a_red_screen_is_not_a_frame():
    # break: keep the red shot, drop the shot after it, or give the shots after it the files of the shots before them
    films = Films()
    films("A", "mission-host", 45)
    shots = ["A-ScreenShot00087.bmp", "A-ScreenShot00088.bmp", "A-ScreenShot00089.bmp"]
    found, problems = films.films(runner.RunResult("replay", Path("replay"), {"A": FILM_RED_LOG}, final=[], shots=shots))
    assert problems == []
    assert found["mission-host"].frames == [(89.01, Path("replay", shots[0])), (89.22, Path("replay", shots[2]))]


# beat_gap_problems (test_shared_link_stream): a copy heard its partners' beats less than MAX_BEAT_GAP seconds apart


def test_beat_gaps_of_paced_streams_have_no_problems():
    # run 20261208-131614-test_shared_link_stream-afm8djlz (paced in batches of 48), Launch-A.log and Launch-B.log
    # break: a limit of 6 s or less
    logs = {"A": "[0099.02] CoopHeartbeat: heartbeat: player 1 beat again after 6 s\r\n"
                 "[0272.27] CoopHeartbeat: heartbeat: player 1 beat again after 6 s\r\n",
            "B": "[0085.54] CoopHeartbeat: heartbeat: player 0 beat again after 6 s\r\n"}
    assert beat_gap_problems(logs) == []


def test_beat_gap_of_an_unpaced_stream_is_reported():
    # run 20261208-141210-test_shared_link_stream-zgzvwp_b (BATCH_PIECES at 512), Launch-A.log: the host heard nothing
    # from Bob while his stream of 593 pieces went out
    # break: beat_gap_problems reads no gap, or a limit above 18 s
    logs = {"A": "[0259.01] CoopHeartbeat: heartbeat: player 1 beat again after 7 s\r\n"
                 "[0295.23] CoopHeartbeat: heartbeat: player 1 beat again after 18 s\r\n"}
    assert beat_gap_problems(logs) == ["A: player 1's beat came 18 s after the one before (limit 9 s)"]


# the start of a Launch.log the native DLL keeps (archive.rs opened_stamp reads this line) and the line its next start
# logs about it (archive.rs keep)
KEPT_OPEN = "Log: Log file open, 12/06/26 22:52:58\r\n"
KEPT_NOTE = ("2026-12-06 23:10:04.512 co-op logs: kept the last game in C:\\xcom-coop\\lab\\test-install\\XCom2-WarOfTheChosen"
             "\\XComGame\\CoopLogs\\20261206-225258: 4 file(s), {} guest log(s), 0 crash record(s); 0 older session(s) "
             "deleted, the newest 10 stay\r\n")


def test_kept_logs_check_reads_each_copys_own_folder(tmp_path):
    # test_kept_logs reads the folders the runner copied out of the copies (CoopLogs-<tag>). break: kept_name reads the
    # date as day/month, kept_problems takes another copy's Launch.log or a DLL log that is not the start of the run's
    logs = {"A1": KEPT_OPEN + "[0001.00] CoopLink: host: server opened on port 7778\r\n",
            "B1": KEPT_OPEN + "[0001.20] CoopLink: guest: playing as player 1\r\n"}
    assert kept_name(logs["A1"]) == "20261206-225258"
    for tag, guests in (("A", 1), ("B", 0)):
        kept = tmp_path / f"CoopLogs-{tag}" / "20261206-225258"
        kept.mkdir(parents=True)
        (kept / "Launch.log").write_bytes(logs[f"{tag}1"].encode())
        first = f"2026-12-06 22:52:58.100 WOTCCoopNative pid {tag}\r\n".encode()
        (kept / "WOTCCoopNative.log").write_bytes(first)
        (tmp_path / f"Native-{tag}.log").write_bytes(first + KEPT_NOTE.format(guests).encode())
    result = runner.RunResult("replay", tmp_path, logs, final=[])
    assert kept_problems(result, "A", 1) == [] and kept_problems(result, "B", 0) == []
    assert kept_problems(result, "B", 1)[0].startswith("B: the second start's DLL log does not say it kept")
    (tmp_path / "CoopLogs-A" / "20261206-225258" / "Launch.log").write_bytes(logs["B1"].encode())
    (tmp_path / "Native-A.log").write_bytes(KEPT_NOTE.format(1).encode())
    found = kept_problems(result, "A", 1)
    assert len(found) == 2 and found[0].endswith("Launch.log is not the Launch.log of A's first game")
    assert found[1].endswith("WOTCCoopNative.log is not the start of Native-A.log")


# transfer_rate_problems (test_shared_link_stream): the median history transfer of 300 pieces or more carried
# MIN_STREAM_RATE pieces a second or more


def transfer_lines(*transfers: tuple[int, float]) -> str:
    return "".join(f"[0044.58] CoopHandoff: history transfer done: {n} pieces in {n // 48 + 1} batches, {s} s; 0 pieces "
                   "queued meanwhile went after it; 2 batches went out with another one in flight\r\n"
                   for n, s in transfers)


def test_transfer_rate_with_the_engines_own_naks_is_reported():
    # run 20261208-141204-test_shared_link_stream-m3pacv3c (60 ms lag, 40 ms variance, 1% loss, no link part),
    # Launch-A.log and Launch-B.log; the transfers of 93 and 135 pieces do not count
    # break: transfer_rate_problems reads no transfer, takes the fastest one, or a limit of 35 or less
    logs = {"A": transfer_lines((629, 18.2872), (738, 22.4591), (325, 10.0173), (328, 8.5032), (93, 0.7139),
                                (135, 3.3005), (479, 17.62), (518, 13.5984)),
            "B": transfer_lines((417, 11.8052), (389, 10.4197))}
    assert transfer_rate_problems(logs) == [
        "the median history transfer of 300 pieces or more carried 35 pieces a second (limit 70)"]


def test_transfer_rate_without_out_of_order_acks_has_no_problems():
    # run 20261208-140705-test_shared_link_stream-aj94pz9v (a fixed 60 ms lag), Launch-A.log and Launch-B.log
    # break: a limit above 150, or a rate read from the wrong numbers
    logs = {"A": transfer_lines((629, 4.4326), (685, 3.3125), (65, 0.5841), (311, 2.0674), (415, 2.6337),
                                (474, 1.815), (347, 2.1841), (402, 3.1077)),
            "B": transfer_lines((355, 2.5214), (369, 2.6365))}
    assert transfer_rate_problems(logs) == []
    assert transfer_rate_problems({"A": "", "B": transfer_lines((65, 0.5841))}) == [
        "no history transfer of 300 pieces or more"]
