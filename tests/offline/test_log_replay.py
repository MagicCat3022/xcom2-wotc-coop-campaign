"""The log readers of the runner and the lab tests, run on lines copied from real lab runs. Each file in data/ names
its run and its lines in its first line; the expected values below are read off those lines.

Every test names its break: the change to the code under test that turns it red.
"""
from pathlib import Path

from coopkit import runner
from coopkit.lab import Copy
from tests.test_endgame import counts_down, kismet_counters
from tests.test_lategame import transfers
from tests.test_restart import tower_problems, towers
from tests.test_soak import completed_sends, mission_turns
from tests.test_strategy import fp_parts, screen_lookup_warnings, split_parts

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
