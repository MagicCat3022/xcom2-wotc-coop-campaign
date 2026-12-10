"""Late-game missions: A hosts a cheat-start campaign, B joins as guest 1.

Each scenario fills a squad of four (two soldiers per player), launches one late-game mission and plays three
rounds (host group, guest group, aliens). The Chosen stronghold, the Chosen's attack on the Avenger and the
Avenger defense end with the host completing every objective (@winmission); the host clicks through the mission
end, the guest comes back to the Avenger, and a fingerprint barrier that survives the guest's reconnects
(@syncfp / @waitsynced) ends the run.

The final mission (the fortress lead-up, GP_FortressLeadup) ends the campaign: after the win, or the loss, both
copies are on the Avenger with the campaign over, then each plays the game's end sequence (@finale: the end-game
stats, the credits, the main menu). test_finaltransfer goes on from the lead-up to the showdown
(GP_FortressShowdown) by the lead-up's own kismet action, and wins there; test_doomloss loses the campaign on the
Geoscape (the doom timer's loss). Only test_transfer_during_save grows the campaign to 12 MB (its check needs a save
that takes seconds to write); the other runs play on a campaign of normal size, since test_bighistory_join,
test_fixture_join[grown12mb-m4] and test_lategame_soak cover the large history. The host's launch of each mission
leaves the Avenger after the world's pause, under the launch's loading movie or black screen (launch_paused).
"""
import re

import pytest

from coopkit.runner import RunResult, Scenario
from tests.test_soak import mission_turns
from tests.test_strategy import GUEST, HOST, PER_PLAYER, departure_paused, launch_paused, pause_cover_problems

HISTORY_KB = 12288
ROUNDS = 3
# the longest scenario takes about 9 min; a hang fails the test instead of stalling the run
TIMEOUT = 1500
GROWN_HOST = ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}", PER_PLAYER,
              "1|@waitconn", "1|@waitloaded 1"]
SQUAD = ["1|@hud", "1|@squad 4", "1|@tagsquad"]
HISTORY_SENT = re.compile(r"Wrote entire history to network queue: ([\d.]+) kb \((\d+) states\)")
WON = re.compile(r"winmission mission=(\S+) objectives=\d+ strategy=\d+ allDone=(\w+)")
TRANSFER = re.compile(r"history transfer done: .*")
# the credits' Back button leaves each copy's running Avenger for the main menu after the world's pause (CoopCredits):
# without it a sound callback read the unloaded world, and the guest of run
# 20261207-090321-test_finaltransfer[host]-0tsvzi9g crashed at XCom2.exe+0x6d0695. The pause runs under the game's
# loading movie, which starts at the press (CoopDeparture.Cover): before, the credits stood still for the pause.
CREDITS_DEPARTURE = r"the main menu \(the credits' Back button\)"
ENDS_PAUSED = {"A": departure_paused(CREDITS_DEPARTURE), "B": departure_paused(CREDITS_DEPARTURE)}


def mission_rounds(spawn: list[str], source: str, rounds: int = ROUNDS,
                   grown: bool = False, skip_ai: bool = False) -> tuple[list[str], list[str]]:
    """Host and guest steps up to the host's turn after `rounds` full rounds (the host's campaign grown to HISTORY_KB
    first when `grown`). The host waits until the guest
    watches the mission (a guest map load after @markloaded) before it ends its first turn. Each copy waits for its
    turn of each round by the XCom turn number (@waitturn): the game passes over a group none of whose soldiers can
    act (run 20261129-174706: the host's soldiers in stasis and unconscious in turn 3), and both copies count that
    turn too. The host's last wait is for a turn it can play. skip_ai: the aliens skip their actions from the host's
    first turn on (SkipAI on the host, which runs their turns)."""
    host = (GROWN_HOST if grown else HOST) + SQUAD + spawn + [
        "1|@missions", f"2|@launch {source}", "1|@waittactical", "1|@markloaded",
        "1|@missionstart", "1|@waitmyturn"] + (["1|SkipAI"] if skip_ai else []) + ["1|@waitloadedsince 1", "1|@groups"]
    host += [step for turn in range(2, rounds + 1) for step in ("2|@endturn", f"1|@waitturn {turn}")]
    host += ["2|@endturn", "1|@waitmyturn"]
    guest = GUEST + ["1|@waittactical"] + [step for turn in range(1, rounds + 1)
                                           for step in (f"1|@waitturn {turn}", "2|@endturn")]
    return host, guest


def report(result: RunResult) -> None:
    """Writes the host's whole-history sends and each copy's transfer lines."""
    lines = ["host whole-history sends: "
             + ", ".join(f"{kb} kb ({states} states)" for kb, states in HISTORY_SENT.findall(result.logs["A"]))]
    lines += [f"{key}: {line}" for key in ("A", "B") for line in TRANSFER.findall(result.logs[key])]
    (result.outdir / "history-sizes.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"\n{result.outdir}\n" + "\n".join(lines))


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
        match={"A": launch_paused(source)},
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


def after(text: str, line: str) -> str:
    return text[text.find(line):] if line in text else ""


# The guest's own way to the main menu (the credits' Back, the pause menu's exit) keeps its connection to the host until
# its main menu comes up, which closes every connection (UIShell.OnInit); a host that reaches its main menu first closes
# it instead. Either close comes after the guest left the campaign: GuestLostHost logs this line and the guest stays.
LEFT_NO_REJOIN = ("guest: lost the host with no co-op campaign and no join under way (this game left the campaign): "
                  "no rejoin")


def rejoin_problems(log: str) -> list[str]:
    """The guest's reactions to a lost host once its end screens opened: a rejoin's wait or a reconnect (both log "lost
    the host"), a connection attempt, a departure from the Avenger. The close after its own way out (LEFT_NO_REJOIN) is
    none."""
    end = after(log, "guest: the campaign is over").replace(LEFT_NO_REJOIN, "")
    return [f"guest after its end screens opened: {line}" for line in ("lost the host", "guest: connecting to",
                                                                        "guest: leaving the Avenger") if line in end]


def play_finale(play, won: bool, transfer: str = "") -> None:
    # After the mission the host returns to the Avenger with the campaign over and opens the end-game stats; the
    # guest rejoins, enters the Avenger with that campaign and opens the same screen. Once both have the same
    # campaign each plays the end sequence: stats pages, credits, their Back button, the main menu. The guest starts
    # when the host's connection closes (the host's main menu), so the host leaves while the guest is still on its stats.
    # transfer ("host" or "guest"): after the lead-up's rounds the player whose turn it is goes on to the showdown
    # (GP_FortressShowdown, the mission's second map) by the lead-up's own kismet action, where both play one more
    # round before the end. The transfer clears every soldier's effects, so no group is passed over in the showdown's
    # first round. The XCom turn count goes on across the transfer (run 20261129-184042: the host's first showdown
    # turn is XCom turn 5), so the guest waits for its showdown turn as turn ROUNDS + 2 or later, once it is on the
    # showdown map: @waitturn counts the turns after the map's start state.
    # The copy that waits for the other's transfer or win ends every further turn it gets (@passturns): the game
    # passes over a group none of whose soldiers can act, which gives the other copy its turn a round later.
    # The aliens skip their actions on both maps (SkipAI on the host, again on the showdown's new battle): the squad
    # stands idle, and where the lead-up starts near a Muton pod its grenades killed all four soldiers by the third
    # aliens' turn (run 20261207-091111-test_finaltransfer[guest]-tai1slf_; two of four in runs
    # 20261128-232922-test_finaltransfer[guest]-n0qafytv and 20261129-184042-test_finaltransfer[guest]-nf7pysla). A
    # player with no soldier left gets no turn, so the guest's transfer never came and the squad lost the mission.
    host, guest = mission_rounds([], "MissionSource_Final", skip_ai=True)
    showdown_round = ["1|@waittactical", "1|@waitmyturn", "1|SkipAI", "1|@waitloadedsince 1", "1|@objectives",
                      "1|@groups", "2|@endturn", "1|@waitmyturn"]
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
                           "0|@coverwatch 600", "2|@finale"]
    # a delay on @finale itself would run again on every map that step reruns on. The guest's connection closes at
    # the mission's build, at the transfer (with one), at the return to the Avenger (a won mission) and when the host
    # leaves (runs 20261203-005743, -010638, 20261129-182437 and 20261204-113641: 2 closes for a lost mission, 3 for a
    # won one, 4 with a transfer).
    guest += ["1|@passturns", "1|@waitstrategy", "1|@victory", "1|@waitsynced", "1|@histinfo",
              # the guest's main menu comes up some seconds after its last connection closes, before @victory reads it
              f"1|@waitclosed {2 + won + bool(transfer)}", "5|@victory", "0|@coverwatch 600", "1|@finale"]
    result = play(Scenario({"A": host, "B": guest}, timeout=TIMEOUT))
    report(result)
    shots = result.shots
    print(f"screenshots: {shots}")
    flags = "xcomVictory=true alienVictory=false" if won else "xcomVictory=false alienVictory=true"
    outcome = "true" if won else "false"
    end = [f"victory {flags}", f"finale: end-game stats won={outcome}", "finale: credits gameOver=true",
           "finale: credits Back", f"finale: on the main menu after the credits won={outcome}"]
    # the guest's end screens: once they are up, the host's departure leaves it there (no reconnect, no leave), and so
    # does the close after its own way to the main menu
    also = rejoin_problems(result.logs["B"])
    also += guest_turn_problems(result, ROUNDS + bool(transfer))
    # from the credits' Back button to the main menu's load, each copy's screen shows the loading movie (@coverwatch)
    also += pause_cover_problems("A", result.logs["A"], CREDITS_DEPARTURE)
    also += pause_cover_problems("B", result.logs["B"], CREDITS_DEPARTURE)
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
        match={"A": ENDS_PAUSED["A"] + launch_paused("MissionSource_Final"), "B": ENDS_PAUSED["B"]}, also=also)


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
    # Co-op also launches the mission while a save is written: the host fills its squad on the Geoscape, @hud's
    # switch to the Avenger starts the autosave of the 12 MB campaign, and the host launches 1 s later. The launch's
    # departure from the Avenger waits for that save once its 1 s pause is over (CoopDeparture.WaitsForSave). Without
    # that wait the host crashed with the same garbage collection assert in runs sm0rkssy and ifez6s8w, which launched
    # 4 s into the save. A solo launch leaves without a departure (CoopStrategy.HoldsLaunch), so solo keeps its steps
    # and stays the reference for the transfer's wait alone.
    expect = ["transfer to GP_FortressShowdown waits for the save being written",
              "transfer to GP_FortressShowdown frames=", "Plot_ALN_AvatarShowdown_01"]
    match = {}
    if players == "solo":
        host = ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hud", "1|@squad 4",
                "1|@missions", "2|@launch MissionSource_Final", "1|@waittactical", "1|@missionstart", "1|@waitmyturn",
                "1|@transfer", "1|@waittactical", "1|@histinfo"]
        copies = {"A": host}
    else:
        host, guest = mission_rounds([], "MissionSource_Final", rounds=1, grown=True)
        host.remove("1|@hud")
        launch = host.index("2|@launch MissionSource_Final")
        host[launch:launch + 1] = ["1|@hud", "1|@launch MissionSource_Final"]
        # the co-op save of this campaign is written 1.7-2.7 s after the turn starts
        host += ["0.1|@markloaded", "0.1|@quicksave", "0.1|@transfer", "1|@waittactical", "1|@waitloadedsince 1",
                 "1|@sendfp", "1|@histinfo"]
        guest += ["1|@passturns", "1|@waittactical", "1|@waitfp 600", "1|@histinfo"]
        copies = {"A": host, "B": guest}
        expect += ["quicksave: checkpoint serializing=true", "quicksave refused"]
        launched = r"the launch of [^(\r\n]+ \(MissionSource_Final, map \S+\)"
        match = {"A": launch_paused("MissionSource_Final")
                 + [rf"leaving the Avenger: {launched} waits for the save being written",
                    rf"leaving the Avenger: {launched} waited \d+\.\d s for the save; save written=true"]}
    result = play(Scenario(copies, timeout=TIMEOUT))
    print(f"\n{result.outdir}\nA: {save_timing(result.logs['A'])}")
    # without a wait line the save was written before the transfer or the launch, and the run did not test that wait
    result.check({"A": expect}, forbid={"A": ["save written=false"]}, match=match)


def test_doomloss(play):
    # the campaign lost on the Geoscape while the guest is on the Avenger with the host: the doom timer's loss
    # action on the host (@doomloss, campaign at its normal size). The host skips its 73 s loss movie
    # (test_mission.test_missionend keeps a movie the guest's connection outlasts); the lost campaign reaches the
    # guest's Avenger as a merged frame; both play the end sequence, the guest without reconnecting when its connection
    # closes after its credits' Back (its own main menu closes it, or the host's, whichever comes up first).
    host = HOST + ["1|@syncfp", "1|@doomloss", "1|@victory", "1|@sendfp", "1|@histinfo", "2|@finale"]
    # the guest's @finale waits for the end-game stats its Avenger opens once it has the lost campaign. The wide
    # fingerprint covers the alien HQ's victory, so the runner compares the one after the loss (@sendfp / @waitfp)
    guest = GUEST + ["1|@waitsynced", "1|@waitcampaignover 300", "1|@waitfp", "1|@histinfo", "1|@finale"]
    result = play(Scenario({"A": host, "B": guest}, timeout=1800))
    shots = result.shots
    end = ["finale: end-game stats won=false", "finale: credits gameOver=true", "finale: credits Back",
           "finale: on the main menu after the credits won=false"]
    also = rejoin_problems(result.logs["B"])
    if len(shots) < 4:
        also.append(f"screenshots {shots}, expected the stats and the credits of both copies")
    result.check({"A": ["doomloss before xcomVictory=false alienVictory=false",
                        "victory xcomVictory=false alienVictory=true"] + end,
                  "B": ["guest: the campaign is over (xcomVictory=false)"] + end},
                 forbid={"B": ["Accessed None 'PRES'"]}, match=ENDS_PAUSED, also=also)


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
    # handoff, and counts down one per round as in single player; the probe the guest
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
