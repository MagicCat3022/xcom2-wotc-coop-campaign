"""Rebuild each guest's log from a host's Launch.log.

A guest's game sends the lines the mod logged to the host when the host asks (the Co-op screen's Get guests' logs), at
the next join after its connection closed, and at its first join after a game of it ended before it sent them
(CoopGuestLogLink). The host writes each chunk of a guest's log as one line of its own log:

    [12.34] CoopGuestLog: player 1 (Bob) session 20261206-225421 chunk 3/9 at 720 (360 characters): <base64>

The offset counts characters from the first line the guest's game kept, so chunks sent twice or out of order land in
their place. This tool puts each guest session's chunks back together and writes it as "guest-<player>-<session>.log",
with a "[... N characters missing ...]" line where chunks never arrived.

    uv run python tools/extract_guest_log.py Launch.log [Launch-backup-*.log ...] [--out DIR]
"""
import argparse
import base64
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

CHUNK = re.compile(r"CoopGuestLog: player (\d+) \((.*)\) session (\S+) chunk (\d+)/(\d+) at (\d+) \((\d+) characters\): "
                   r"([A-Za-z0-9+/=]*)\s*$")


@dataclass
class GuestLog:
    """One guest session: who sent it, its text, and the (offset, characters) of each hole in it."""
    player: int
    name: str
    session: str
    chunks: int = 0
    pieces: dict[int, str] = field(default_factory=dict)
    text: str = ""
    gaps: list[tuple[int, int]] = field(default_factory=list)


def chunks(log_text: str) -> list[tuple[int, str, str, int, str]]:
    """The chunk lines of a host log, in order: (player, name, session, offset, text)."""
    found = []
    for line in log_text.splitlines():
        m = CHUNK.search(line)
        if m:
            player, name, session, _n, _m, offset, _count, encoded = m.groups()
            text = base64.b64decode(encoded).decode("utf-8", errors="replace")
            found.append((int(player), name, session, int(offset), text))
    return found


def rebuild(log_texts: list[str]) -> list[GuestLog]:
    """Each guest session of the host logs (by player too: two games started in the same second share a session name),
    its chunks put together by offset (the later of two copies wins)."""
    sessions: dict[tuple[int, str], GuestLog] = {}
    for log_text in log_texts:
        for player, name, session, offset, text in chunks(log_text):
            guest = sessions.setdefault((player, session), GuestLog(player, name, session))
            guest.name = name
            guest.chunks += 1
            guest.pieces[offset] = text
    for guest in sessions.values():
        out = []
        pos = min(guest.pieces)
        for offset in sorted(guest.pieces):
            text = guest.pieces[offset]
            if offset > pos:
                guest.gaps.append((pos, offset - pos))
                out.append(("" if not out or out[-1].endswith("\n") else "\n") + f"[... {offset - pos} characters missing ...]\n")
            elif offset < pos:
                text = text[pos - offset:]
            out.append(text)
            pos = max(pos, offset + len(guest.pieces[offset]))
        guest.text = "".join(out)
    return sorted(sessions.values(), key=lambda g: (g.player, g.session))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("logs", nargs="+", type=Path, help="the host's Launch.log (and Launch-backup-*.log files)")
    parser.add_argument("--out", type=Path, help="folder for the guest logs (default: beside the first log)")
    args = parser.parse_args(argv)
    guests = rebuild([p.read_bytes().decode("utf-8", errors="replace") for p in args.logs])
    if not guests:
        print("no guest log in these files")
        return 1
    out = args.out or args.logs[0].parent
    out.mkdir(parents=True, exist_ok=True)
    for g in guests:
        path = out / f"guest-{g.player}-{g.session}.log"
        path.write_text(g.text, encoding="utf-8", newline="\n")
        gaps = f", {len(g.gaps)} gap(s): " + ", ".join(f"{n} at {at}" for at, n in g.gaps) if g.gaps else ""
        print(f"player {g.player} ({g.name}) session {g.session}: {g.text.count(chr(10))} lines from {g.chunks} chunk(s)"
              f"{gaps} -> {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
