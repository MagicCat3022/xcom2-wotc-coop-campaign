"""A guest's game sends its log to the host (CoopGuestLogLink): on the host's request from the Co-op screen, at the end
of a mission, and at its next join after a game that ended before it sent its last lines, once the map that join brings
has loaded. A hosts, B joins as guest 1. The host writes each chunk as a base64 line of its own log and one line per
complete log; tools/extract_guest_log.py rebuilds the guest's log from it, and at the host's next start the native DLL
keeps it decoded beside that game's own logs (tools/native/src/archive.rs).
"""
import re

from coopkit.runner import Scenario
from tests.test_mission import LAUNCH, SQUAD
from tests.test_strategy import GUEST, HOST
from tools.extract_guest_log import rebuild

# a line of the mod in a Launch.log: "[12.34] CoopLink: guest: playing as player 1"
MOD_LINE = re.compile(r"^\[\d+\.\d+\] (Coop\w+: .*?)\r?$", re.M)
GET_LOGS = ["1|@debugtools", "2|@pausemenu", "1|@pausepick Co-op", "1|@coopaction logs", "1|@closescreen UIPauseMenu"]
# a Launch.log's first line, month/day/year: "Log: Log file open, 12/09/26 01:02:03"
OPENED = re.compile(r"Log: Log file open, (\d\d)/(\d\d)/(\d\d) (\d\d):(\d\d):(\d\d)")


def kept_name(launch_log: str) -> str:
    """The CoopLogs folder the native DLL keeps the game of this Launch.log in: yyyymmdd-hhmmss of its first line
    (archive.rs opened_stamp); "" for a log with no such line."""
    m = OPENED.search(launch_log)
    return f"20{m[3]}{m[1]}{m[2]}-{m[4]}{m[5]}{m[6]}" if m else ""


def kept_problems(result, tag: str, guests: int) -> list[str]:
    """The folder the second start of copy `tag` kept its first game in (copied into the run folder as
    CoopLogs-<tag>\\<yyyymmdd-hhmmss>) holds that game's Launch.log as the runner read it at the game's exit, and the
    DLL's log as it was then, the start of the run's DLL log; the second start's DLL log names the folder and `guests`
    guest logs. Each copy has its own XComGame folder (-nohomedir) and the Launch.log differs per copy, so another
    copy's folder fails."""
    first = result.logs.get(f"{tag}1", "")
    name = kept_name(first)
    kept = result.outdir / f"CoopLogs-{tag}" / name
    if not name or not (kept / "Launch.log").is_file():
        return [f"{tag}: no kept folder of its first game ({kept})"]
    found = []
    if (kept / "Launch.log").read_bytes().decode("utf-8", errors="replace") != first:
        found.append(f"{tag}: {kept}\\Launch.log is not the Launch.log of {tag}'s first game")
    native, run = kept / "WOTCCoopNative.log", result.outdir / f"Native-{tag}.log"
    run_log = run.read_bytes() if run.is_file() else b""
    if not native.is_file() or not native.stat().st_size:
        found.append(f"{tag}: no DLL log in {kept}")
    elif not run_log.startswith(native.read_bytes()):
        found.append(f"{tag}: {kept}\\WOTCCoopNative.log is not the start of {run.name}")
    note = re.search(rf"co-op logs: kept the last game in .*\\CoopLogs\\{name}: \d+ file\(s\), (\d+) guest log",
                     run_log.decode("utf-8", errors="replace"))
    if not note or int(note[1]) != guests:
        found.append(f"{tag}: the second start's DLL log does not say it kept {name} with {guests} guest log(s): "
                     f"{note[0] if note else 'no line'}")
    return found


def test_guestlog(play):
    # The host asks for the guests' logs once B is on the Avenger. B's first game is killed (like a crash) 45 s later,
    # after two more marks; its second game joins again and sends what the first one had not sent, from disk. Only the
    # log the host asked for shows a toast; the one B's second game sends by itself is only logged.
    result = play(Scenario({
        # the rejoined B sends its unsent log within these 30 s, before the host's fingerprint ends the run
        "A": HOST + GET_LOGS + ["1|@waitguests 0", "1|@waitguests 1", "30|@sendfp", "1|@histinfo"],
        # the runner kills B's first game 45 s after the host's request, at its last mark's "done"
        "B": GUEST + ["1|@mark guestlog before the request", "45|@mark guestlog after the request",
                      "3|@mark guestlog end"],
    }, rejoin={
        "B": ["1|@connect 127.0.0.1 {port}", "1|@waitstrategy", "1|@mark guestlog second game", "1|@waitfp",
              "1|@histinfo"],
    }, timeout=900))
    host, first = result.logs["A"], result.logs["B1"]
    guests = rebuild([host])
    sessions = [g for g in guests if g.player == 1]
    print("guest sessions: " + "; ".join(f"{g.session} {g.text.count(chr(10))} lines, {g.chunks} chunks, gaps {g.gaps}"
                                         for g in sessions))
    also = []
    if not sessions:
        also.append("A: no chunk of player 1's log")
    else:
        # the first game's session: every mod line it logged up to the mark 3 s before its kill, no hole in it
        got = next((g for g in sessions if "mark guestlog before the request" in g.text), None)
        sent = first[:first.find("mark guestlog after the request")]
        lines = MOD_LINE.findall(sent) + ["CoopContent: mark guestlog after the request"]
        missing = [line for line in lines if line[:200] not in got.text] if got else lines
        if missing:
            also.append(f"A: {len(missing)} of B1's {len(lines)} mod lines not in its rebuilt log, first: {missing[0]!r}")
        if got and got.gaps:
            also.append(f"A: holes in B1's rebuilt log: {got.gaps}")
    # no line of the guest reads as a line of the host's own game
    if "mark guestlog before the request" in host:
        also.append("A: a guest line in plain text in the host's log")
    # one toast per log the host asked for, none for a log the guest sent by itself
    asked, toasts = len(re.findall(r"got its log \(asked\)", host)), len(re.findall(r"toast: .+'s log arrived:", host))
    if toasts != asked:
        also.append(f"A: {toasts} toast(s) that a log arrived for {asked} log(s) the host asked for")
    result.check({
        "A": ["host: asked 1 guest(s) for their logs"],
        "B1": ["guest: the host asked for this game's log"],
        "B": ["lines on disk, the host has"],
    }, forbid={"A": ["chunks missing", "the last send stopped"], "B1": ["could not save"], "B": ["could not save"]},
       match={"A": [r"got its log \(asked\): \d+ chunk.*; a toast says so",
                    r"got its log \(unsent\): \d+ chunk.*; no toast: the guest's game sent it by itself"],
              "B1": [r"guest: sent log \S+ \(asked\)"],
              "B": [r"guest: the log send \(unsent\) waits: ", r"guest: the log send \(unsent\) goes on; it waited:",
                    r"guest: sent log \S+ \(unsent\)"]}, also=also)


def test_kept_logs(play):
    # A real session leaves its logs behind. B wins a mission on its turn; back on the Avenger with its map loaded, its
    # game sends its log by itself ("mission end"). A waits for that log, both quit and the runner starts both again,
    # with the first game's Launch.log left in place (game.keep_last_log): at each second start the native DLL keeps
    # the first game in that copy's XComGame\CoopLogs, and the runner copies the folders of the run into the run folder
    # (game.kept_games). Each folder holds its game's Launch.log and the DLL's log (no start.txt: the runner removes it
    # before each start); A's also holds B's log, decoded: B's mod lines up to the send's start, the text
    # tools/extract_guest_log.py rebuilds from A's log. B's send starts only after B told A that the Avenger loaded.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "2|@endturn", "1|@passturns",
                                     "1|@waitpostmission", "1|@waitloaded 3", "1|@waitguestlogs 1", "1|@sendfp",
                                     "1|@quit"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@winmission", "1|@waitstrategy", "1|@waitfp 600",
                      "1|@quit"],
    }, restart={
        # A's second game makes the campaign of the run's final fingerprint; B's second game only starts
        "A": ["2|@newcampaign", "1|@waitstrategy", "1|@histinfo"],
        "B": ["2|@mark kept logs second game"],
    }, apart=("B",), timeout=1200))
    host, guest = result.logs.get("A1", ""), result.logs.get("B1", "")
    also = kept_problems(result, "A", 1) + kept_problems(result, "B", 0)
    sent = re.search(r"guest: sent log (\S+) \(mission end\)", guest)
    start = guest.find("guest: the log send (mission end) goes on")
    kept = result.outdir / "CoopLogs-A" / kept_name(host)
    logs = sorted(p.name for p in kept.glob("guest-*.log"))
    if not sent:
        also.append("B1: no line that its mission end log went out whole")
    elif logs != [f"guest-1-{sent[1]}.log"]:
        also.append(f"A: guest logs kept: {logs}; B1 sent session {sent[1]}")
    else:
        text = (kept / logs[0]).read_bytes().decode("utf-8", errors="replace")
        lines = MOD_LINE.findall(guest[:start]) if start >= 0 else []
        missing = [line for line in lines if line[:200] not in text]
        if not lines or missing:
            also.append(f"A: {len(missing)} of B1's {len(lines)} mod lines before its send not in the kept guest log"
                        + (f", first: {missing[0]!r}" if missing else ""))
        rebuilt = [g.text for g in rebuild([host]) if g.player == 1 and g.session == sent[1]]
        if rebuilt != [text]:
            also.append("A: the kept guest log is not what tools/extract_guest_log.py rebuilds from A1")
    # the send waited for the map: B told A that the Avenger loaded after its last map load began, before the send
    loading = guest.rfind("told the host: loading a map", 0, max(start, 0))
    if start < 0 or loading < 0 or guest.find("told the host: map loaded", loading, start) < 0:
        also.append("B1: the mission end send did not wait for the Avenger's map loaded")
    result.check({
        "A1": ["guests have the campaign: telling them to enter the Avenger"],
        "B1": ["mission ended on this machine's turn: frames sent to the host", "guest: reconnected, given player 1"],
    }, forbid={"A1": ["chunks missing", "the last send stopped"], "B1": ["could not save"]},
       match={"A1": [r"got its log \(mission end\): \d+ chunk.*; no toast: the guest's game sent it by itself"],
              "B1": [r"guest: the log send \(mission end\) waits: ",
                     r"guest: the log send \(mission end\) goes on; it waited:",
                     r"guest: sent log \S+ \(mission end\)"]}, also=also)
