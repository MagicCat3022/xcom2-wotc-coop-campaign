"""Late-game missions on a large campaign: A hosts a cheat-start campaign grown to 12 MB, B joins as guest 1.

Each scenario fills a squad of four (two soldiers per player), launches one late-game mission and plays three
rounds (host group, guest group, aliens). The Chosen stronghold, the Chosen's attack on the Avenger and the
Avenger defense end with the host completing every objective (@winmission); the host clicks through the mission
end, the guest comes back to the Avenger, and a fingerprint barrier that survives the guest's reconnects
(@syncfp / @waitsynced) ends the run.

The final mission (the fortress lead-up, GP_FortressLeadup) ends the campaign: after the win, or the loss, both
copies are on the Avenger with the campaign over, then each plays the game's end sequence (@finale: the end-game
stats, the credits, the main menu). test_finaltransfer goes on from the lead-up to the showdown
(GP_FortressShowdown) by the lead-up's own kismet action, and wins there; test_doomloss loses the campaign on the
Geoscape (the doom timer's loss).
"""
import re
import shutil

import pytest

from coopkit.lab import PAIRS, workspace
from coopkit.runner import RunResult, Scenario
from tests.test_soak import mission_turns
from tests.test_strategy import GUEST, HOST

HISTORY_KB = 12288
ROUNDS = 3
# the longest scenario takes about 9 min; a hang fails the test instead of stalling the run
TIMEOUT = 1500
GROWN_HOST = ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}",
              "1|@waitconn", "1|@waitloaded 1"]
SQUAD = ["1|@hud", "1|@squad 4", "1|@tagsquad"]
GROWN = re.compile(r"growhistory: history (\d+) KB")
HISTORY_SENT = re.compile(r"Wrote entire history to network queue: ([\d.]+) kb \((\d+) states\)")
WON = re.compile(r"winmission mission=(\S+) objectives=\d+ strategy=\d+ allDone=(\w+)")
TRANSFER = re.compile(r"history transfer done: .*")


def mission_rounds(spawn: list[str], source: str, rounds: int = ROUNDS) -> tuple[list[str], list[str]]:
    """Host and guest steps up to the host's turn after `rounds` full rounds. The host waits until the guest
    watches the mission (a guest map load after @markloaded) before it ends its first turn. Each copy waits for its
    turn of each round by the XCom turn number (@waitturn): the game passes over a group none of whose soldiers can
    act (run 20261129-174706: the host's soldiers in stasis and unconscious in turn 3), and both copies count that
    turn too. The host's last wait is for a turn it can play."""
    host = GROWN_HOST + SQUAD + spawn + ["1|@missions", f"2|@launch {source}", "1|@waittactical", "1|@markloaded",
                                         "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 1", "1|@groups"]
    host += [step for turn in range(2, rounds + 1) for step in ("2|@endturn", f"1|@waitturn {turn}")]
    host += ["2|@endturn", "1|@waitmyturn"]
    guest = GUEST + ["1|@waittactical"] + [step for turn in range(1, rounds + 1)
                                           for step in (f"1|@waitturn {turn}", "2|@endturn")]
    return host, guest


def report(result: RunResult) -> None:
    """Writes the grown size and the host's whole sends after it (growhistory measures with sends of its own)."""
    host = result.logs["A"]
    grown = GROWN.findall(host)
    after = host[host.rfind("growhistory: history"):]
    lines = [f"grown to {grown[-1] if grown else '?'} KB", "host whole-history sends: "
             + ", ".join(f"{kb} kb ({states} states)" for kb, states in HISTORY_SENT.findall(after))]
    lines += [f"{key}: {line}" for key in ("A", "B") for line in TRANSFER.findall(result.logs[key])]
    (result.outdir / "history-sizes.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"\n{result.outdir}\n" + "\n".join(lines))
    assert grown and int(grown[-1]) >= HISTORY_KB, f"{result.outdir}: history not grown to {HISTORY_KB} KB: {grown}"


def guest_turn_problems(result: RunResult, turns: int) -> list[str]:
    """The guest's @waitturn steps saw `turns` turns of its group, and it played at least one of them."""
    seen = mission_turns(result.logs["B"])[0]
    if len(seen) == turns and any(played for _, played in seen):
        return []
    return [f"guest turns (XCom turn, played) {seen}, expected {turns} with at least one played"]


def turn_problems(result: RunResult, won: list[tuple[str, str]], mission_type: str, rounds: int) -> list[str]:
    """The host won the expected mission with its objectives done, and the guest got its turn of every round."""
    found = []
    if won != [(mission_type, "true")]:
        found.append(f"won {won}, expected [('{mission_type}', 'true')]")
    return found + guest_turn_problems(result, rounds)


def play_mission(play, spawn: list[str], source: str, mission_type: str, rounds: int = ROUNDS) -> None:
    host, guest = mission_rounds(spawn, source, rounds)
    host += ["1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1", "2|@dismiss",
             "1|@syncfp", "1|@histinfo"]
    guest += ["1|@passturns", "1|@waitstrategy", "1|@waitsynced", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=TIMEOUT))
    report(result)
    result.check({
        "A": ["guests at launch: [1] single=true", "split moved=2", "host: guests back [1] of [1] : sending the campaign"],
        "B": ["loading the host's mission as a watcher:", "guest: reconnected, given player 1"],
    }, forbid={"A": ["launch: no available mission", "winmission failed"], "B": ["Accessed None 'PRES'"]},
        also=turn_problems(result, WON.findall(result.logs["A"]), mission_type, rounds))


def test_stronghold(play):
    play_mission(play, ["1|@stronghold"], "MissionSource_ChosenStronghold", "ChosenStrongholdShort")


def test_chosenassault(play):
    play_mission(play, ["1|@chosenassault"], "MissionSource_ChosenAvengerAssault", "ChosenAvengerDefense")


def test_avengerdefense(play):
    # two rounds: a passive squad loses the Avenger defense at the end of the first XCom turn that starts with an
    # alien threatening the Avenger, as early as turn 3 in single player (run 20261128-100414;
    # test_avengerdefense_hqassault)
    play_mission(play, ["1|@avengerdefense"], "MissionSource_AvengerDefense", "AvengerDefense", rounds=2)


def collect_shots(result: RunResult) -> list[str]:
    """Copies the screenshots the copies took during the run (console "shot") into the run folder."""
    started = result.outdir.stat().st_ctime
    shots = []
    for pair in PAIRS:
        for copy in pair:
            folder = workspace() / copy / "XCom2-WarOfTheChosen" / "XComGame" / "ScreenShots" / "PCConsole"
            for shot in folder.glob("*") if folder.is_dir() else []:
                if shot.stat().st_mtime >= started:
                    shutil.copy2(shot, result.outdir / f"{copy}-{shot.name}")
                    shots.append(f"{copy}-{shot.name}")
    return shots


def after(text: str, line: str) -> str:
    return text[text.find(line):] if line in text else ""


def play_finale(play, won: bool, transfer: str = "") -> None:
    # After the mission the host returns to the Avenger with the campaign over and opens the end-game stats; the
    # guest rejoins, enters the Avenger with that campaign and opens the same screen. Once both have the same
    # campaign each plays the end sequence: stats pages, credits, their Back button, the main menu. The guest
    # starts 60 s later, so the host leaves while the guest is still on its stats.
    # transfer ("host" or "guest"): after the lead-up's rounds the player whose turn it is goes on to the showdown
    # (GP_FortressShowdown, the mission's second map) by the lead-up's own kismet action, where both play one more
    # round before the end. The transfer clears every soldier's effects, so no group is passed over in the showdown's
    # first round. The XCom turn count goes on across the transfer (run 20261129-184042: the host's first showdown
    # turn is XCom turn 5), so the guest waits for its showdown turn as turn ROUNDS + 2 or later, once it is on the
    # showdown map: @waitturn counts the turns after the map's start state.
    # The copy that waits for the other's transfer or win ends every further turn it gets (@passturns): the game
    # passes over a group none of whose soldiers can act, which gives the other copy its turn a round later.
    host, guest = mission_rounds([], "MissionSource_Final")
    showdown_round = ["1|@waittactical", "1|@waitmyturn", "1|@waitloadedsince 1", "1|@objectives", "1|@groups",
                      "2|@endturn", "1|@waitmyturn"]
    if transfer == "host":
        # 10 s into the host's turn, as a player completes the lead-up: the turn's autosave is written by then
        # (test_transfer_during_save transfers while it is written)
        host += ["1|@markloaded", "10|@transfer"] + showdown_round
        guest += ["1|@passturns", "1|@waittactical", f"1|@waitturn {ROUNDS + 2}", "2|@endturn"]
    elif transfer == "guest":
        # the host hands its turn to the guest and waits on the lead-up until the guest's transfer moves it on; the
        # guest's last action of the turn completes the lead-up (its soldiers have no action left). The host only
        # ends its turn of that round, so it waits for it by number.
        host = host[:-1] + [f"1|@waitturn {ROUNDS + 1}", "1|@markloaded", "2|@endturn", "1|@passturns"] \
            + showdown_round
        guest += ["1|@waitmyturn", "1|@transfer spent", "1|@waitmapchange", "1|@waittactical",
                  f"1|@waitturn {ROUNDS + 2}", "2|@endturn"]
    end_mission = ["1|@markloaded", "1|@winmission"] if won else ["1|@markloaded", "1|EndBattle false"]
    host += end_mission + ["1|@waitstrategy", "1|@victory", "1|@waitloadedsince 1", "1|@syncfp", "1|@histinfo",
                           "2|@finale"]
    # a delay on @finale itself would run again on every map that step reruns on
    guest += ["1|@passturns", "1|@waitstrategy", "1|@victory", "1|@waitsynced", "1|@histinfo", "60|@victory",
              "1|@finale"]
    result = play(Scenario({"A": host, "B": guest}, timeout=TIMEOUT))
    report(result)
    shots = collect_shots(result)
    print(f"screenshots: {shots}")
    flags = "xcomVictory=true alienVictory=false" if won else "xcomVictory=false alienVictory=true"
    outcome = "true" if won else "false"
    end = [f"victory {flags}", f"finale: end-game stats won={outcome}", "finale: credits gameOver=true",
           "finale: credits Back", f"finale: on the main menu after the credits won={outcome}"]
    # the guest's end screens: once they are up, the host's departure leaves it there (no reconnect, no leave)
    guest_end = after(result.logs["B"], "guest: the campaign is over")
    also = [f"guest after its end screens opened: {line}" for line in ("lost the host", "guest: connecting to",
                                                                        "guest: leaving the Avenger")
            if line in guest_end]
    also += guest_turn_problems(result, ROUNDS + bool(transfer))
    won_type = "GP_FortressShowdown" if transfer else "GP_FortressLeadup"
    if won and WON.findall(result.logs["A"]) != [(won_type, "true")]:
        also.append(f"won {WON.findall(result.logs['A'])}, expected [('{won_type}', 'true')]")
    if len(shots) < 4:
        also.append(f"screenshots {shots}, expected the stats and the credits of both copies")
    # the guest's turn stops with its transfer: no turn end and no handoff before it loads the showdown
    guest_sent = after(result.logs["B"], "on this machine's turn: sent to the host")
    guest_left = guest_sent[:guest_sent.find("loading the host's mission as a watcher")]
    if "handing over" in guest_left:
        also.append("guest handed its turn over after its transfer")
    # the lead-up's kismet action names the showdown; a guest that fires it hands it to the host, which builds the
    # showdown, and the guest follows the host there (the showdown's only plot)
    host_transfer = {"": [], "host": ["transfer to GP_FortressShowdown frames="],
                     "guest": ["transfer to GP_FortressShowdown from player 1's turn: its frames are in",
                               "transfer to GP_FortressShowdown frames="]}[transfer]
    guest_transfer = ["transfer to GP_FortressShowdown on this machine's turn: sent to the host"] \
        if transfer == "guest" else []
    showdown = ["loading the host's mission as a watcher: open Plot_ALN_AvatarShowdown_01"] if transfer else []
    result.check({
        "A": ["launch: fortress made available", "guests at launch: [1] single=true", "split moved=2"]
             + host_transfer + end,
        "B": ["loading the host's mission as a watcher:", "guest: reconnected, given player 1",
              "guest: the campaign is over"] + guest_transfer + showdown + end,
    }, forbid={"A": ["launch: no available mission", "winmission failed"], "B": ["Accessed None 'PRES'"]},
        also=also)


def test_finalmission(play):
    play_finale(play, won=True)


def test_finalmission_lost(play):
    # the squad loses the final mission (the EndBattle cheat for the aliens): the campaign ends lost on both copies
    play_finale(play, won=False)


@pytest.mark.parametrize("by", ["host", "guest"])
def test_finaltransfer(play, by):
    # the lead-up's own way on: the kismet's Transfer To New Mission, fired on the turn of the player who completes
    # the lead-up (the host's or the guest's)
    play_finale(play, won=True, transfer=by)


SAVE_WAIT = re.compile(r"\[(\d+\.\d+)\] Log: ###### OnlineEventMgr waited ([\d.]+) seconds for saves to complete")
STAMP = re.compile(r"\[(\d+\.\d+)\]")


def save_timing(log: str) -> str:
    """The host's last autosave before its transfer, its F5 quicksave, the transfer, the showdown's map load and its
    wait for saves, and the save's end, in seconds after the save started."""
    transfer = log.find("cmd=@transfer")
    if transfer < 0:
        return "no transfer"
    save = log.rfind("autosave requested", 0, transfer)
    start = float(STAMP.findall(log[:save])[-1]) if save >= 0 else 0.0
    parts = []
    if (quick := log.find("cmd=@quicksave", save)) >= 0:
        parts.append(f"quicksave +{float(STAMP.findall(log[:quick])[-1]) - start:.2f} s")
    parts.append(f"transfer +{float(STAMP.findall(log[:transfer])[-1]) - start:.2f} s")
    if waited := SAVE_WAIT.search(log, transfer):
        parts.append(f"map load +{float(waited.group(1)) - start:.2f} s waited {waited.group(2)} s")
    if (written := log.find("save finished ok=true", save)) >= 0:
        parts.append(f"save written +{float(STAMP.findall(log[:written])[-1]) - start:.2f} s")
    return ", ".join(parts)


@pytest.mark.parametrize("players", ["solo", "coop"])
def test_transfer_during_save(play, players):
    # The lead-up's transfer about 1.5 s into an XCom turn, while the turn's autosave of the 12 MB campaign is still
    # being written (4-7 s). A map load before the save completes cannot collect the old world ("World
    # CIN_Viper.TheWorld not cleaned up by garbage collection!", UnGame.cpp:3107); the transfer waits for the save.
    # Solo: one copy, on its first turn. Co-op: the host's turn after one round; the host presses F5 while the
    # autosave is written, right before the transfer, and the game refuses that second save (AllowSaving is false
    # during a save); a fingerprint barrier on the showdown map ends the run.
    expect = ["transfer to GP_FortressShowdown waits for the save being written",
              "transfer to GP_FortressShowdown frames=", "Plot_ALN_AvatarShowdown_01"]
    if players == "solo":
        host = ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hud", "1|@squad 4",
                "1|@missions", "2|@launch MissionSource_Final", "1|@waittactical", "1|@missionstart", "1|@waitmyturn",
                "1|@transfer", "1|@waittactical", "1|@histinfo"]
        copies = {"A": host}
    else:
        host, guest = mission_rounds([], "MissionSource_Final", rounds=1)
        # the co-op save of this campaign is written 1.7-2.7 s after the turn starts
        host += ["0.1|@markloaded", "0.1|@quicksave", "0.1|@transfer", "1|@waittactical", "1|@waitloadedsince 1",
                 "1|@sendfp", "1|@histinfo"]
        guest += ["1|@passturns", "1|@waittactical", "1|@waitfp 600", "1|@histinfo"]
        copies = {"A": host, "B": guest}
        expect += ["quicksave: checkpoint serializing=true", "quicksave refused"]
    result = play(Scenario(copies, timeout=TIMEOUT))
    print(f"\n{result.outdir}\nA: {save_timing(result.logs['A'])}")
    # without the wait line the save was written before the transfer, and the run did not test the wait
    result.check({"A": expect}, forbid={"A": ["save written=false"]})


def test_doomloss(play):
    # the campaign lost on the Geoscape while the guest is on the Avenger with the host: the doom timer's loss
    # action on the host (@doomloss, campaign at its normal size). The host skips its 73 s loss movie
    # (test_mission.test_missionend keeps a movie the guest's connection outlasts); the lost campaign reaches the
    # guest's Avenger as a merged frame; both play the end sequence, the guest without reconnecting after the host
    # has left.
    host = HOST + ["1|@syncfp", "1|@doomloss", "1|@victory", "1|@sendfp", "1|@histinfo", "2|@finale"]
    # the guest's @finale waits for the end-game stats its Avenger opens once it has the lost campaign. The wide
    # fingerprint covers the alien HQ's victory, so the runner compares the one after the loss (@sendfp / @waitfp)
    guest = GUEST + ["1|@waitsynced", "1|@waitcampaignover 300", "1|@waitfp", "1|@histinfo", "1|@finale"]
    result = play(Scenario({"A": host, "B": guest}, timeout=1800))
    shots = collect_shots(result)
    end = ["finale: end-game stats won=false", "finale: credits gameOver=true", "finale: credits Back",
           "finale: on the main menu after the credits won=false"]
    guest_end = after(result.logs["B"], "guest: the campaign is over")
    also = [f"guest after its end screens opened: {line}" for line in ("lost the host", "guest: connecting to",
                                                                        "guest: leaving the Avenger")
            if line in guest_end]
    if len(shots) < 4:
        also.append(f"screenshots {shots}, expected the stats and the credits of both copies")
    result.check({"A": ["doomloss before xcomVictory=false alienVictory=false",
                        "victory xcomVictory=false alienVictory=true"] + end,
                  "B": ["guest: the campaign is over (xcomVictory=false)"] + end},
                 forbid={"B": ["Accessed None 'PRES'"]}, also=also)


def test_avengerdefense_guestends(play):
    # the Avenger defense on the 12 MB campaign, won on the guest's first turn (@winmission on the guest: its
    # objectives complete, then the battle ends, as when its soldiers destroy the disruptor): the guest hands its
    # frames, the end among them, to the host, which runs the mission end and the return. The bare EndBattle
    # cheat is no win: with no strategy objective done, XComGameState_BattleData.SetVictoriousPlayer records
    # the mission as failed (WasMissionSuccessfulFn), and a failed Avenger defense loses the campaign.
    host, guest = mission_rounds(["1|@avengerdefense"], "MissionSource_AvengerDefense")
    host = host[:-2 * ROUNDS] + ["2|@endturn", "1|@markloaded", "1|@passturns", "1|@waitpostmission",
                                 "1|@waitloadedsince 1", "2|@dismiss", "1|@syncfp", "1|@histinfo"]
    guest = guest[:-2 * ROUNDS] + ["1|@waitmyturn", "2|@winmission", "1|@waitstrategy", "1|@waitsynced",
                                   "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=1200))
    report(result)
    result.check({
        "A": ["guests at launch: [1] single=true", "split moved=2",
              "mission ended on player 1's turn: running its end here",
              "host: mission over: connection closed for the return to the Avenger; guests in the mission: [1]",
              "host: guests back [1] of [1] : sending the campaign"],
        "B": ["loading the host's mission as a watcher:",
              "winmission mission=AvengerDefense objectives=1 strategy=1 allDone=true",
              "mission ended on this machine's turn: frames sent to the host"],
    }, forbid={"A": ["UIEndGameStats"], "B": ["Accessed None 'PRES'", "UICombatLose_0",
                                              "EndTacticalGame: Start of Begin Block"]})


KISMETVARS = re.compile(r"kismetvars turn=(\d+):(.*)")
UITIMER = re.compile(r"uitimer \d+=(-?\d+)")
# per mission: the steps from the Avenger to its map, and the counters its kismet keeps. The Avenger defense's
# are set at mission start and changed by its turn rules (reinforcement timers) and the aliens near the Avenger.
# A Hack Guerrilla Op (forced through the strategy's mission decks) has the turn timer the player sees
# (Timer.TurnsRemaining, shown by an XComGameState_UITimer). Local.DebugIndex, on every Guerrilla Op map, feeds
# only debug output, so a test step may set it as a probe.
TIMED_MISSIONS = {
    "avengerdefense": (["1|@avengerdefense", "1|@missions", "2|@launch MissionSource_AvengerDefense"],
                       ["Mission.Objective", "XCom.Squad.UnitsDeployed", "RNF.OnslaughtMaxWaves", "RNF.OnslaughtTimer",
                        "XCOM.RNFTimer", "Mission.NumAliensThreateningAvenger"]),
    "hack": (["1|@forcemission Hack", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies",
              "2|@launch MissionSource_GuerillaOp"],
             ["Timer.TurnsRemaining", "uitimer", "Local.DebugIndex"]),
}
PROBE = "Local.DebugIndex"
STOP_AI = {"avengerdefense": ["1|SkipAI"], "hack": []}


def kismet_counters(log: str, names: list[str]) -> list[dict[str, str | None]]:
    found = []
    for _, values in KISMETVARS.findall(log):
        pairs = dict(item.split("=", 1) for item in values.split("|")[0].split() if "=" in item)
        pairs["uitimer"] = ",".join(UITIMER.findall(values))
        found.append({name: pairs.get(name) for name in names})
    return found


def counts_down(rounds: list[dict[str, str | None]]) -> bool:
    """A turn timer loses one per round, as in single player (one XCom turn per round)."""
    timers = [int(values["Timer.TurnsRemaining"]) for values in rounds]
    return timers[0] > 0 and all(b == a - 1 for a, b in zip(timers, timers[1:]))


@pytest.mark.parametrize("mission", TIMED_MISSIONS)
def test_missiontimer_coop(play, mission):
    # The map's kismet runs on the machine that plays the turn, so its state travels with the turn
    # (CoopTacticalKismet). Three rounds (campaign at its normal size): the guest's counters at the start of its
    # turn equal the host's at the start of the host's turn in the same round (the host only ends its turn in
    # between). On the Hack the timer ticks on the host's machine and reaches the guest with the host's
    # handoff, and counts down one per round as in single player (test_missiontimer_solo); the probe the guest
    # sets in its first turn reaches the host with the guest's handoff. On the Avenger defense the aliens skip their
    # actions (SkipAI): with the squad idle, aliens reaching the Avenger lose it on turn 3 on some maps.
    launch, names = TIMED_MISSIONS[mission]
    host = HOST + ["1|@hud", "1|@squad 4", "1|@tagsquad"] + launch + [
        "1|@waittactical", "1|@markloaded", "1|@missionstart", "1|@waitmyturn"] + STOP_AI[mission] + [
        "1|@waitloadedsince 1", "1|@groups"]
    host += ["1|@kismetvars", "2|@endturn", "1|@waitmyturn"] * 3 + ["1|@kismetvars"]
    probe = [f"1|@kismetset {PROBE} 7"] if mission == "hack" else []
    guest = GUEST + ["1|@waittactical", "1|@waitmyturn", "1|@kismetvars"] + probe + ["2|@endturn"]
    guest += ["1|@waitmyturn", "1|@kismetvars", "2|@endturn"] * 2
    result = play(Scenario({"A": host, "B": guest}, timeout=1500))
    host_rounds, guest_rounds = kismet_counters(result.logs["A"], names), kismet_counters(result.logs["B"], names)
    print(f"{result.outdir}\nA: {host_rounds}\nB: {guest_rounds}")
    assert len(host_rounds) == 4 and len(guest_rounds) == 3, result.outdir
    assert guest_rounds == host_rounds[:3], result.outdir
    if mission == "hack":
        assert counts_down(host_rounds), result.outdir
        assert [values[PROBE] for values in host_rounds] == ["0", "7", "7", "7"], result.outdir
    for key in ("A", "B"):
        log = result.logs[key]
        assert "kismet state sent:" in log and "kismet state applied:" in log, f"{result.outdir}: {key}"
        assert "WARNING kismet state not applied" not in log, f"{result.outdir}: {key}"


@pytest.mark.reference
@pytest.mark.parametrize("mission", TIMED_MISSIONS)
def test_missiontimer_solo(play, mission):
    # the same mission and turns with no guest: the single-player reference for test_missiontimer_coop (the
    # Avenger defense, run 20261128-100414: OnslaughtTimer 1, 2, 3 and RNFTimer 0, 2, 1 on turns 1-3, as the
    # co-op host's in run 20261128-102321)
    launch, names = TIMED_MISSIONS[mission]
    host = ["2|@newcampaign", "1|@waitstrategy", "1|@hud", "1|@squad 4"] + launch + [
        "1|@waittactical", "1|@missionstart", "1|@waitmyturn"] + STOP_AI[mission]
    host += ["1|@kismetvars", "2|@endturn", "1|@waitmyturn"] * 3 + ["1|@kismetvars"]
    result = play(Scenario({"A": host}, timeout=1200))
    rounds = kismet_counters(result.logs["A"], names)
    print(f"{result.outdir}\nA: {rounds}")
    assert len(rounds) == 4, result.outdir
    if mission == "hack":
        assert counts_down(rounds), result.outdir


def test_kismetrelay(play):
    # Three players, one soldier each, on a Hack-family Guerrilla Op. Player 1 sets the probe in its turn and
    # hands over to player 2 through the host (CoopTacticalNet forwards the switch): the host sends the kismet
    # state it applied from player 1 ahead of the forwarded switch, so player 2's turn starts with the probe.
    launch, names = TIMED_MISSIONS["hack"]
    host = ["2|@newcampaign", "1|@waitstrategy", "1|@hostcoop {port}", "0.01|@players 3", "1|@waitguests 2",
            "1|@waitloaded 2", "1|@hud", "1|@squad 3", "1|@tagowners 0 1 2"] + launch + [
        "1|@waittactical", "1|@markloaded", "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 2", "1|@groups",
        "1|@kismetvars", "2|@endturn", "1|@waitmyturn", "1|@kismetvars"]

    def guest(slot: int, turn: list[str]) -> list[str]:
        return [f"1|@remember 127.0.0.1 {{port}} {slot}", "1|@connect 127.0.0.1 {port}", "1|@waitstrategy",
                "1|@waittactical", "1|@waitmyturn", "1|@kismetvars"] + turn + ["2|@endturn"]

    result = play(Scenario({"A": host, "B": guest(1, [f"1|@kismetset {PROBE} 7"]), "C": guest(2, [])},
                           timeout=1500))
    rounds = {key: kismet_counters(result.logs[key], names) for key in ("A", "B", "C")}
    print(f"{result.outdir}\n{rounds}")
    assert [values[PROBE] for values in rounds["A"]] == ["0", "7"], result.outdir
    assert [values[PROBE] for values in rounds["B"]] == ["0"], result.outdir
    assert [values[PROBE] for values in rounds["C"]] == ["7"], result.outdir
    for key in ("A", "B", "C"):
        assert "WARNING kismet state not applied" not in result.logs[key], f"{result.outdir}: {key}"


@pytest.mark.parametrize("players", ["coop", pytest.param("solo", marks=pytest.mark.reference)])
def test_avengerdefense_hqassault(play, players):
    # Up to five passive rounds of the Avenger defense (campaign at its normal size). The game's rule, single
    # player included: the XCom turn that starts with an alien threatening the Avenger
    # (Mission.NumAliensThreateningAvenger, the host's turn start) ends in the HQ-assault loss, and no earlier
    # turn does. Run 20261128-121945 (solo) lost at the end of turn 5, runs 20261128-123506 and -130029 (co-op)
    # at the end of round 4, each the first turn with a threatening alien. The run ends at the loss screen.
    launch, names = TIMED_MISSIONS["avengerdefense"]
    rounds = 5
    if players == "coop":
        host = HOST + ["1|@hud", "1|@squad 4", "1|@tagsquad"] + launch + [
            "1|@waittactical", "1|@markloaded", "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 1",
            "1|@groups"]
        guest = GUEST + ["1|@waittactical"] + ["1|@waitmyturn", "2|@endturn"] * rounds
    else:
        host = ["2|@newcampaign", "1|@waitstrategy", "1|@hud", "1|@squad 4"] + launch + [
            "1|@waittactical", "1|@missionstart", "1|@waitmyturn"]
    host += ["1|@kismetvars", "2|@endturn", "1|@waitmyturn"] * rounds + ["1|@kismetvars"]
    copies = {"A": host, "B": guest} if players == "coop" else {"A": host}
    result = play(Scenario(copies, timeout=2400, end_on=("A", "UICombatLose_0")))
    log = result.logs["A"]
    lost = log.find("UICombatLose_0")
    threats = [int(values["Mission.NumAliensThreateningAvenger"])
               for values in kismet_counters(log[:lost] if lost >= 0 else log, names)]
    print(f"{result.outdir}\nA: threats at the turn starts {threats}, lost={lost >= 0}")
    if lost >= 0:
        assert threats[-1] > 0 and not any(threats[:-1]), result.outdir
    else:
        assert len(threats) == rounds + 1 and not any(threats[:-1]), result.outdir
