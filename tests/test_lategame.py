"""A late campaign: the host's history is grown to the size of a long campaign before the guest joins.

test_lategame_busyjoin: A grows its campaign to 20 MB and hosts it; while B joins, A keeps changing the campaign
(one supply every 2 s for 2 minutes). The join takes longer than a minute; no merge may go out while the history
transfer runs or before B has loaded the Avenger with it.

test_lategame_soak: A grows its campaign to 12 MB, hosts it, B joins, and they play four soak missions
(tests/test_soak.py). Then A saves, quits and starts again: it loads the save and hosts again by itself
(bAutoHostOnLoad), B rejoins from the main menu, and they play a fifth mission. Every whole-history send of that
size goes out through CoopHistoryPacer and takes tens of seconds.

test_lategame_size: one guest join at a large history size (64 MB). A grows the campaign, makes it a co-op one, saves and quits;
started again it loads the save and hosts again, and B joins only then, so the first send is the whole history.
Each run writes its row (transfer time, save size, load time, memory of both copies) to sweep.txt in its folder.

test_lategame_soak and test_lategame_size run long; they are deselected by default (pyproject: -m "not long"); run
them with -m long.
"""
import re

import pytest

from coopkit import fixtures
from coopkit.runner import RunResult, Scenario
from tests.test_soak import MISSION_SECONDS, check_missions, completed_sends, mission_steps, report_sizes
from tests.test_strategy import GUEST, PER_PLAYER

SOAK_KB = 12288
SOAK_MISSIONS = 4
BUSY_KB = 20480
BUSY_CHANGES = 60

TIME = r"^\[(\d+\.\d+)\] "
WHOLE_SEND = re.compile(r"Wrote entire history to network queue: ([\d.]+) kb")
TRANSFER_START = re.compile(r"CoopHandoff: history transfer: (\d+) pieces")
TRANSFER_DONE = re.compile(r"CoopHandoff: history transfer done: (\d+) pieces in (\d+) batches, ([\d.]+) s")
TRANSFER_DROPPED = "CoopHandoff: history transfer dropped"
MERGE_SENT = "CoopCampaign: sent batch of"
# the host opens its server: from here on a whole send goes to a guest (growhistory's own sends come before it)
HOSTING = ('"cmd":"@hostcoop', "hosting again")


def grown_host(kb: int) -> list[str]:
    # the guest keeps trying to join while the host grows its campaign
    return ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {kb}", "1|@hostcoop {port}", PER_PLAYER, "1|@markloaded",
            "1|@waitloadedsince 1"]


def stamp(line: str) -> float:
    m = re.match(TIME, line)
    return float(m.group(1)) if m else -1.0


def first_stamp(log: str, text: str) -> float:
    for line in log.splitlines():
        if text in line:
            return stamp(line)
    return -1.0


def transfers(log: str) -> tuple[list[tuple[float, int, int, float]], list[str], list[str]]:
    """The whole sends to guests in one process's log: those the pacer finished as (kb, pieces, batches, seconds),
    the transfers it dropped because a connection closed (the guest joins again and gets a new whole send), and the
    problems: a whole send that neither finished nor was dropped before the next one, or a merge sent while a
    transfer ran."""
    sends: list[tuple[float, int, int, float]] = []
    drops: list[str] = []
    problems: list[str] = []
    hosting = False
    pending_kb: float | None = None
    running_since = ""
    for line in log.splitlines():
        if any(h in line for h in HOSTING):
            hosting = True
        elif hosting and (m := WHOLE_SEND.search(line)):
            if pending_kb is not None:
                problems.append(f"whole send of {pending_kb} kb not done before the next one: {line.strip()}")
            pending_kb = float(m.group(1))
        elif TRANSFER_START.search(line):
            running_since = line.strip()
        elif m := TRANSFER_DONE.search(line):
            running_since = ""
            if pending_kb is not None:
                sends.append((pending_kb, int(m.group(1)), int(m.group(2)), float(m.group(3))))
                pending_kb = None
        elif TRANSFER_DROPPED in line:
            running_since = ""
            pending_kb = None
            drops.append(line.strip())
        elif MERGE_SENT in line and running_since:
            problems.append(f"merge sent while a transfer ran ({running_since}): {line.strip()}")
    if pending_kb is not None:
        problems.append(f"whole send of {pending_kb} kb never logged a finished transfer")
    return sends, drops, problems


def memory(result: RunResult) -> str:
    return ", ".join(f"{key} {rss}/{private} MB" for key, (rss, private) in result.peak_mb.items())


def test_lategame_busyjoin(play):
    # the host gives itself one supply every 2 s from the guest's connection on (the cheat-start campaign has 4000)
    host = (["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {BUSY_KB}", "1|@hostcoop {port}", PER_PLAYER, "1|@markloaded",
             "1|@waitconn"] + ["2|GiveResource Supplies 1"] * BUSY_CHANGES
            + ["1|@waitloadedsince 1", "1|@syncfp", "1|@histinfo"])
    result = play(Scenario({"A": host, "B": GUEST + ["1|@waitsynced", "1|@histinfo"]}, timeout=900))

    log = result.logs["A"]
    sends, drops, also = transfers(log)
    also += [f"A: transfer dropped: {d}" for d in drops]
    # from the campaign send until the guest has loaded the Avenger with it, merges wait
    lines = log.splitlines()
    hosted = next((i for i, line in enumerate(lines) if HOSTING[0] in line), len(lines))
    sent = next((i for i in range(hosted, len(lines)) if WHOLE_SEND.search(lines[i])), len(lines))
    loaded = next((i for i in range(sent, len(lines)) if "CoopRoster: player 1 finished loading" in lines[i]),
                  len(lines))
    also += [f"A: merge sent before the guest loaded the Avenger: {line.strip()}"
             for line in lines[sent:loaded] if MERGE_SENT in line]
    fps = [e["fp"] for e in result.events("A", "hist")]
    supplies = f".sup{4000 + BUSY_CHANGES}."
    if not fps or supplies not in fps[-1]:
        also.append(f"A: final fingerprint without {supplies}: {fps}")
    grown = re.findall(r"growhistory: history (\d+) KB", log)
    if not grown or int(grown[-1]) < BUSY_KB:
        also.append(f"A: generator: history grown to {grown} KB, short of {BUSY_KB} KB")
    joined = first_stamp(log, "CoopRoster: player 1 finished loading") - first_stamp(log, "accepted: merges wait")
    print(f"\n{result.outdir}\nsends {sends}; guest connected to loaded {joined:.1f} s; peak memory {memory(result)}")
    result.check({"A": ["mods match: sending the campaign history"], "B": ["entering Avenger as mirror"]},
                 also=also)


@pytest.mark.long
def test_lategame_soak(play):
    host, guest = grown_host(SOAK_KB), list(GUEST)
    for n in range(1, SOAK_MISSIONS + 1):
        host_steps, guest_steps = mission_steps(n)
        host += host_steps
        guest += guest_steps
    host += ["1|@save", "1|@quit"]
    # the host quits: the guest goes back to the main menu, keeps reconnecting and enters the Avenger again
    guest += ["1|@waitmapchange", "1|@waitstrategy", "1|@waitsynced", "1|@mark soak rejoined", "1|@histinfo"]
    restart = ["1|@port {port}", PER_PLAYER, "2|@loadfile {saved}", "1|@waitstrategy", "1|@markloaded",
               "1|@waitloadedsince 1", "1|@syncfp", "1|@histinfo"]
    last_host, last_guest = mission_steps(SOAK_MISSIONS + 1)
    result = play(Scenario({"A": host, "B": guest + last_guest}, restart={"A": restart + last_host},
                           timeout=1200 + (SOAK_MISSIONS + 1) * MISSION_SECONDS))

    host_log = result.logs.get("A1", "") + result.logs["A"]
    report_sizes(result, host_log)
    sends, drops, also = [], [], []
    for key in ("A1", "A"):
        key_sends, key_drops, problems = transfers(result.logs.get(key, ""))
        sends += key_sends
        drops += [f"{key}: {d}" for d in key_drops]
        also += [f"{key}: {p}" for p in problems]
    summary = "\n".join(f"{kb} kb: {pieces} pieces in {batches} batches, {seconds} s"
                        for kb, pieces, batches, seconds in sends)
    summary += "".join(f"\ndropped: {d}" for d in drops)
    summary += f"\npeak memory (working set/private): {memory(result)}\n"
    (result.outdir / "lategame.txt").write_text(summary, encoding="utf-8")
    print(f"whole sends to the guest:\n{summary}")
    largest = max((kb for key in ("A1", "A") for kb in completed_sends(result.logs.get(key, ""))), default=0.0)
    if largest < SOAK_KB:
        also.append(f"largest completed whole send {largest} kb, below {SOAK_KB} kb")
    grown = re.findall(r"growhistory: history (\d+) KB", host_log)
    if not grown or int(grown[-1]) < SOAK_KB:
        also.append(f"A1: generator: history grown to {grown} KB, short of {SOAK_KB} KB")
    also += result.reload_problems("A")

    result.check({
        "A1": ["growhistory: history", "host: guests back [1] of [1] : sending the campaign"],
        "A": ["host: co-op campaign loaded on the Avenger: hosting again",
              "host: guests back [1] of [1] : sending the campaign"],
        "B": ["guest: reconnected, given player 1", "guest: lost the host"],
    }, forbid={key: ["launch: no available mission", "winmission failed"] for key in ("A1", "A")}
       | {"B": ["Accessed None 'PRES'"]},
       match={"A1": [r"save done slot=\d+ ok=true"]}, also=also)
    # one fingerprint barrier per mission and one after the rejoin
    check_missions(result, host_log, SOAK_MISSIONS + 1, SOAK_MISSIONS + 2)


@pytest.mark.long
@pytest.mark.parametrize("mb", [64])
def test_lategame_size(play, mb):
    result = play(Scenario({
        "A": ["2|@newcampaign", "1|@waitstrategy", f"1|@growhistory {mb * 1024}", "1|@hostcoop {port}", PER_PLAYER, "1|@save",
              "1|@quit"],
        "B": GUEST + ["1|@waitfp 900", "1|@histinfo"],
    }, restart={
        "A": ["1|@port {port}", "2|@loadfile {saved}", "1|@waitstrategy", "1|@markloaded", "1|@waitloadedsince 1",
              "3|@sendfp", "1|@histinfo"],
    }, start_after={"B": ("A", "host: co-op campaign loaded on the Avenger: hosting again")},
       timeout=1800))

    first, second, guest = result.logs.get("A1", ""), result.logs["A"], result.logs["B"]
    # the generator first: a history short of the size, or a host that never got past growing it, makes the join
    # below say nothing about the network
    grown = re.findall(r"growhistory: history (\d+) KB", first)
    grow_s = first_stamp(first, '"cmd":"@hostcoop') - first_stamp(first, '"cmd":"@growhistory')
    generator = []
    if not grown:
        generator.append("A1: no growhistory result line (the host stopped while growing or measuring)")
    elif int(grown[-1]) < mb * 1024:
        generator.append(f"A1: history grown to {grown[-1]} KB, short of {mb * 1024} KB")
    saved = re.search(r"save slot=(\d+)", first)
    save_s = first_stamp(first, "save done slot=") - first_stamp(first, "CoopHarness: save slot=")
    save_file = fixtures.run_saves(result.outdir, "A") / f"save_Save {saved.group(1)}" if saved else None
    save_mb = save_file.stat().st_size / 2**20 if save_file and save_file.exists() else -1.0
    load_s = first_stamp(second, "hosting again") - first_stamp(second, "CoopHarness: load slot=")
    sends, drops, join = transfers(second)
    join += result.reload_problems("A") + [f"A: transfer dropped: {d}" for d in drops]
    apply_s = first_stamp(guest, "entering Avenger as mirror") - first_stamp(guest, "history received outside a mission")
    join = result.problems({
        "A1": ["growhistory: history"],
        "A": ["host: co-op campaign loaded on the Avenger: hosting again", "mods match: sending the campaign history"],
        "B": ["entering Avenger as mirror"],
    }, match={"A1": [r"save done slot=\d+ ok=true"]}) + join
    if not sends:
        join.append("A: no whole send finished")
    send = sends[0] if sends else (0.0, 0, 0, -1.0)
    verdict = ("FAIL generator: " + "; ".join(generator) if generator
               else "FAIL save, load or join: " + "; ".join(join) if join else "pass")
    row = (f"{mb} MB: history {grown[-1] if grown else '?'} KB (grown in {grow_s:.0f} s), sent {send[0]} kb in "
           f"{send[1]} pieces, {send[2]} batches, {send[3]:.1f} s; guest applied it in {apply_s:.1f} s; "
           f"save {save_mb:.1f} MB in {save_s:.1f} s; load {load_s:.1f} s; peak memory (working set/private) "
           f"{memory(result)}; {verdict}")
    (result.outdir / "sweep.txt").write_text(row + "\n", encoding="utf-8")
    print(f"\n{result.outdir}\n{row}")
    assert verdict == "pass", f"{result.name}: logs in {result.outdir}\n  {verdict}"
