"""A guest's game sends its log to the host (CoopGuestLogLink): on the host's request from the Co-op screen, and at its
next join after a game that ended before it sent its last lines, once the map that join brings has loaded. A hosts, B
joins as guest 1. The host writes each chunk as a base64 line of its own log and one line per complete log;
tools/extract_guest_log.py rebuilds the guest's log from it.
"""
import re

from coopkit.runner import Scenario
from tests.test_strategy import GUEST, HOST
from tools.extract_guest_log import rebuild

# a line of the mod in a Launch.log: "[12.34] CoopLink: guest: playing as player 1"
MOD_LINE = re.compile(r"^\[\d+\.\d+\] (Coop\w+: .*?)\r?$", re.M)
GET_LOGS = ["1|@debugtools", "2|@pausemenu", "1|@pausepick Co-op", "1|@coopaction logs", "1|@closescreen UIPauseMenu"]


def test_guestlog(play):
    # The host asks for the guests' logs once B is on the Avenger. B's first game is killed (like a crash) 45 s later,
    # after two more marks; its second game joins again and sends what the first one had not sent, from disk. Only the
    # log the host asked for shows a toast; the one B's second game sends by itself is only logged.
    result = play(Scenario({
        "A": HOST + GET_LOGS + ["1|@waitguests 0", "1|@waitguests 1", "30|@sendfp", "1|@histinfo"],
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
