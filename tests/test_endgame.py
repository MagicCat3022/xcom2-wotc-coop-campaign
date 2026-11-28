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
from tests.test_strategy import GUEST, HOST

HISTORY_KB = 12288
ROUNDS = 3
TIMEOUT = 3600
GROWN_HOST = ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {HISTORY_KB}", "1|@hostcoop {port}",
              "1|@waitconn", "1|@waitloaded 1"]
SQUAD = ["1|@hud", "1|@squad 4", "1|@tagsquad"]
GROWN = re.compile(r"growhistory: history (\d+) KB")
HISTORY_SENT = re.compile(r"Wrote entire history to network queue: ([\d.]+) kb \((\d+) states\)")
WON = re.compile(r"winmission mission=(\S+) objectives=\d+ strategy=\d+ allDone=(\w+)")
TRANSFER = re.compile(r"history transfer done: .*")


def mission_rounds(spawn: list[str], source: str) -> tuple[list[str], list[str]]:
    """Host and guest steps up to the host's turn after ROUNDS full rounds. The host waits until the guest watches
    the mission (a guest map load after @markloaded) before it ends its first turn."""
    host = GROWN_HOST + SQUAD + spawn + ["1|@missions", f"2|@launch {source}", "1|@waittactical", "1|@markloaded",
                                         "1|@missionstart", "1|@waitmyturn", "1|@waitloadedsince 1", "1|@groups"]
    host += ["2|@endturn", "1|@waitmyturn"] * ROUNDS
    guest = GUEST + ["1|@waittactical"] + ["1|@waitmyturn", "2|@endturn"] * ROUNDS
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


def guest_turns(result: RunResult) -> int:
    return len([e for e in result.events("B", "step") if e["cmd"] == "@endturn"])


def turn_problems(result: RunResult, won: list[tuple[str, str]], mission_type: str) -> list[str]:
    """The host won the expected mission with its objectives done, and the guest played all its turns."""
    found = []
    if won != [(mission_type, "true")]:
        found.append(f"won {won}, expected [('{mission_type}', 'true')]")
    if guest_turns(result) != ROUNDS:
        found.append(f"guest ended {guest_turns(result)} turns, expected {ROUNDS}")
    return found


def play_mission(play, spawn: list[str], source: str, mission_type: str) -> None:
    host, guest = mission_rounds(spawn, source)
    host += ["1|@markloaded", "1|@winmission", "1|@waitpostmission", "1|@waitloadedsince 1", "2|@dismiss",
             "1|@syncfp", "1|@histinfo"]
    guest += ["1|@waitstrategy", "1|@waitsynced", "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=TIMEOUT))
    report(result)
    result.check({
        "A": ["guests at launch: [1] single=true", "split moved=2", "host: guests back [1] of [1] : sending the campaign"],
        "B": ["loading the host's mission as a watcher:", "guest: reconnected, given player 1"],
    }, forbid={"A": ["launch: no available mission", "winmission failed"], "B": ["Accessed None 'PRES'"]},
        also=turn_problems(result, WON.findall(result.logs["A"]), mission_type))


def test_stronghold(play):
    play_mission(play, ["1|@stronghold"], "MissionSource_ChosenStronghold", "ChosenStrongholdShort")


def test_chosenassault(play):
    play_mission(play, ["1|@chosenassault"], "MissionSource_ChosenAvengerAssault", "ChosenAvengerDefense")


def test_avengerdefense(play):
    play_mission(play, ["1|@avengerdefense"], "MissionSource_AvengerDefense", "AvengerDefense")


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
    # round before the end.
    host, guest = mission_rounds([], "MissionSource_Final")
    showdown_round = ["1|@waittactical", "1|@waitmyturn", "1|@waitloadedsince 1", "1|@objectives", "1|@groups",
                      "2|@endturn", "1|@waitmyturn"]
    if transfer == "host":
        # 10 s into the host's turn, as a player completes the lead-up: the turn's autosave is written by then. A
        # transfer 2 s into the turn, while that save was written, once crashed the showdown's load (UnGame.cpp:3107,
        # "World CIN_Viper.TheWorld not cleaned up by garbage collection!")
        host += ["1|@markloaded", "10|@transfer"] + showdown_round
        guest += ["1|@waitmyturn", "2|@endturn"]
    elif transfer == "guest":
        # the host hands its turn to the guest and waits on the lead-up until the guest's transfer moves it on; the
        # guest's last action of the turn completes the lead-up (its soldiers have no action left)
        host += ["1|@markloaded", "2|@endturn", "1|@waitmapchange"] + showdown_round
        guest += ["1|@waitmyturn", "1|@transfer spent", "1|@waittactical", "1|@waitmyturn", "2|@endturn"]
    end_mission = ["1|@markloaded", "1|@winmission"] if won else ["1|@markloaded", "1|EndBattle false"]
    host += end_mission + ["1|@waitstrategy", "1|@victory", "1|@waitloadedsince 1", "1|@syncfp", "1|@histinfo",
                           "2|@finale"]
    # a delay on @finale itself would run again on every map that step reruns on
    guest += ["1|@waitstrategy", "1|@victory", "1|@waitsynced", "1|@histinfo", "60|@victory", "1|@finale"]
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
    if guest_turns(result) != ROUNDS + bool(transfer):
        also.append(f"guest ended {guest_turns(result)} turns, expected {ROUNDS + bool(transfer)}")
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


def test_doomloss(play):
    # the campaign lost on the Geoscape while the guest is on the Avenger with the host: the doom timer's loss
    # action on the host (@doomloss, campaign at its normal size). The host's loss movie blocks its game for more
    # than the 60 s connection timeout (as the first mission's movie in test_mission.test_missionend), so the
    # guest rejoins and enters the Avenger with the lost campaign; both play the end sequence, the guest without
    # reconnecting after the host has left.
    host = HOST + ["1|@syncfp", "1|@doomloss", "1|@victory", "1|@histinfo", "2|@finale"]
    # the guest's @finale waits for the end-game stats its Avenger opens once it has the lost campaign
    guest = GUEST + ["1|@waitsynced", "1|@finale"]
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
                  "B": ["finale on the Avenger: xcomVictory=false alienVictory=true",
                        "guest: the campaign is over (xcomVictory=false)"] + end},
                 forbid={"B": ["Accessed None 'PRES'"]}, also=also)
