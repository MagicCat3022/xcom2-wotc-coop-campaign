"""Daily figures of the lab from its run folders (<workspace>\\runs), for `python -m coopkit.lab stats [--days N]`.

A run folder gives these times, none of which the lab records on purpose:
  queued    the creation time of WOTCCoopNative.asi (coophook.dll in runs before 2026-12-08), copied in just before the
            run takes its place in the lease queue (the creation time of the folder without one)
  started   the creation time of the first heap\\<tag> folder, made when the first copy's start asks for the launch lock
            (the first copy's process start, from its log, without one)
  ended     the creation time of the last Launch-*.log, written after the games ended
  process   the time of a copy's start: the clock of its first "Bringing World" line minus that line's engine seconds
A run holds its pair or pairs from LEASE_LEAD_SECONDS before `started` (the lease's preparation) to `ended`. It waits
from `queued` to the start of that hold. A run that never started a game (cancelled in the queue) counts as a run and
holds nothing.
"""
import json
import re
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from pathlib import Path

from coopkit.lab import PAIRS, workspace

LEASE_LEAD_SECONDS = 5
# a launch lock wait that counts as a wait
LOCK_WAIT_SECONDS = 5

FOLDER = re.compile(r"^(\d{8}-\d{6})-(.+)-[a-z0-9_]{8}$")
LOG = re.compile(r"^Launch-([A-D]\d?)\.log$")
WORLD = re.compile(r"^\[(\d+\.\d+)\].*Bringing World \S+ up for play \(\d+\) at (\d{4}\.\d\d\.\d\d-\d\d\.\d\d\.\d\d)", re.M)
EVENT = re.compile(r"CoopTest: (\{.*\})")
BUILD = re.compile(r"CoopModCheck: build ([0-9a-f]{8})")
BASE = re.compile(r"Base directory: .*\\(" + "|".join(re.escape(d) for pair in PAIRS for d in pair) + r")\\")
COMMAND_LINE = re.compile(r"Init: Command line: (.*)")


def born(path: Path) -> datetime:
    return datetime.fromtimestamp(path.stat().st_birthtime)


@dataclass
class Run:
    name: str
    test: str
    queued: datetime
    started: datetime | None = None
    ended: datetime | None = None
    pairs: tuple[int, ...] = ()
    copies: int = 0
    review: bool = False      # a player-menu run (guide, clips): the lab pins it to pair 0
    build: str | None = None
    steps: tuple = ()
    lock_wait: float | None = None   # seconds from the first copy's start request to its process start
    timed_out: bool = False

    def held(self) -> tuple[datetime, datetime] | None:
        if self.started is None or self.ended is None:
            return None
        return max(self.queued, self.started - timedelta(seconds=LEASE_LEAD_SECONDS)), self.ended

    def waited(self) -> tuple[datetime, datetime] | None:
        held = self.held()
        return None if held is None else (self.queued, held[0])


def read_run(folder: Path) -> Run:
    m = FOLDER.match(folder.name)
    hook = next((p for p in (folder / "WOTCCoopNative.asi", folder / "coophook.dll") if p.exists()), None)
    run = Run(folder.name, m.group(2), born(hook) if hook else born(folder))
    logs = sorted((p, LOG.match(p.name).group(1)) for p in folder.glob("Launch-*.log") if LOG.match(p.name))
    if not logs:
        return run
    starts, tags, pairs, steps = [], set(), set(), []
    for path, key in logs:
        text = path.read_bytes().decode("utf-8", "replace")
        tags.add(key[0])
        if world := WORLD.search(text):
            clock = datetime.strptime(world.group(2), "%Y.%m.%d-%H.%M.%S")
            starts.append(clock - timedelta(seconds=float(world.group(1))))
        if base := BASE.search(text):
            pairs.add(next(i for i, pair in enumerate(PAIRS) if base.group(1) in pair))
        command = COMMAND_LINE.search(text)
        run.review = run.review or bool(command and "-review" in command.group(1))
        build = BUILD.search(text)
        run.build = run.build or (build.group(1) if build else None)
        for e in EVENT.finditer(text):
            event = json.loads(e.group(1))
            if event["event"] == "step":
                steps.append((key, event["cmd"]))
            elif event["event"] == "wait" and event["result"] == "timeout":
                run.timed_out = True
    run.copies, run.pairs, run.steps = len(tags), tuple(sorted(pairs)), tuple(steps)
    heaps = [born(d) for d in (folder / "heap").glob("*") if d.is_dir()]
    run.started = min(heaps) if heaps else min(starts, default=None)
    run.ended = max(born(p) for p, _ in logs)
    if heaps and starts:
        run.lock_wait = max(0.0, (min(starts) - min(heaps)).total_seconds())
    return run


def _merge(intervals: list[tuple[datetime, datetime]]) -> list[tuple[datetime, datetime]]:
    merged: list[list[datetime]] = []
    for a, b in sorted(i for i in intervals if i[0] < i[1]):
        if merged and a <= merged[-1][1]:
            merged[-1][1] = max(merged[-1][1], b)
        else:
            merged.append([a, b])
    return [(a, b) for a, b in merged]


def _seconds_on(intervals: list[tuple[datetime, datetime]], day: date) -> float:
    start = datetime.combine(day, datetime.min.time())
    end = start + timedelta(days=1)
    return sum(max(0.0, (min(b, end) - max(a, start)).total_seconds()) for a, b in intervals)


def _minus(intervals: list[tuple[datetime, datetime]], cut: list[tuple[datetime, datetime]]):
    """The parts of the merged intervals that no merged cut interval covers."""
    out = []
    for a, b in intervals:
        for c, d in cut:
            if d <= a or c >= b:
                continue
            if c > a:
                out.append((a, c))
            a = max(a, d)
        if a < b:
            out.append((a, b))
    return out


def report(days: int, today: date | None = None) -> str:
    today = today or date.today()
    first = today - timedelta(days=days - 1)
    folders = sorted(p for p in (workspace() / "runs").iterdir()
                     if FOLDER.match(p.name) and p.is_dir() and datetime.strptime(p.name[:8], "%Y%m%d").date() >= first)
    runs = sorted((read_run(p) for p in folders), key=lambda r: r.queued)
    seen: set[tuple] = set()
    repeats: set[str] = set()
    for r in runs:
        key = (r.test, r.build, r.steps)
        if r.build is not None and key in seen:
            repeats.add(r.name)
        seen.add(key)
    holds = {i: _merge([h for r in runs if i in r.pairs and (h := r.held())]) for i in range(len(PAIRS))}
    lines = []
    for day in sorted({datetime.strptime(r.name[:8], "%Y%m%d").date() for r in runs}):
        todays = [r for r in runs if r.name.startswith(f"{day:%Y%m%d}")]
        busy = [_seconds_on(holds[i], day) / 3600 for i in range(len(PAIRS))]
        idle = []
        for i in range(len(PAIRS)):
            # a waiting run that this pair could take alone: one or two copies, and not a pair 0 pin
            waiting = _merge([w for r in runs if r.copies <= 2 and not (r.review and i != 0) and (w := r.waited())])
            idle.append(_seconds_on(_minus(waiting, holds[i]), day) / 3600)
        lock_waits = [r.lock_wait for r in todays if r.lock_wait is not None]
        timeouts = [r for r in todays if r.timed_out and r.held()]
        again = [r for r in todays if r.name in repeats and r.held()]
        lines += [
            f"{day}: {len(todays)} runs, {len({r.test for r in todays})} tests",
            "  pair-hours held: " + ", ".join(f"pair {i} {h:.2f}" for i, h in enumerate(busy)),
            "  idle pair-hours while a run waited: " + ", ".join(f"pair {i} {h:.2f}" for i, h in enumerate(idle)),
            f"  game start wait for the launch lock: {sum(lock_waits) / 60:.1f} min in total, "
            f"{sum(w > LOCK_WAIT_SECONDS for w in lock_waits)} runs over {LOCK_WAIT_SECONDS} s",
            f"  runs that ended at a wait timeout: {len(timeouts)} "
            f"({sum((r.held()[1] - r.held()[0]).total_seconds() for r in timeouts) / 3600:.2f} lease-hours)",
            f"  repeat runs (same test, build id and steps as an earlier run): {len(again)} "
            f"({sum((r.held()[1] - r.held()[0]).total_seconds() * len(r.pairs) for r in again) / 3600:.2f} pair-hours)",
        ]
    return "\n".join(lines) if lines else f"no runs in the last {days} days"
