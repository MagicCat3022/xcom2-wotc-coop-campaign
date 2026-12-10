"""Test copies of the game under COOP_WORKSPACE, leased across processes.

The copies come in pairs: (test-install, test-install-b) and (test-install-c, test-install-d). A run of one or
two copies leases one pair; a run of three or four leases both. Each pair has its own host port, so two
two-copy runs can play at once. A whole-lab run leases both pairs whatever its count: a run that may open Steam's
overlay pauses every game of the Steam account (Steam sends each one GameOverlayActivated, and the game pauses
itself), so no other run may play meanwhile.

Leases go first come, first served: a waiting lease keeps a ticket in <workspace>\\locks\\queue and takes a pair
only when no older ticket that could use that pair waits, and only when the machine has the commit memory for its
copies. Two exceptions fill a pair that would stand idle. While an older lease of 3-4 copies waits for a leased
pair, a one-pair lease may take the free pair before it, up to BACKFILL_SECONDS after that older lease queued;
after that, the older lease blocks every younger one until both pairs are free. While both pairs are free but the
older lease waits for memory, a one-pair lease that fits may start: no run ends to give it the memory, so blocking
would only stall the lab until the user's own programs free some. While <workspace>\\locks\\HOLD exists, no
lease starts; the leases already running go on. A hold whose
reason starts with "legacy:" stops only clients without the memory check (coopkit before 975d532).

  uv run python -m coopkit.lab status            # leased pairs and their runs, waiting tickets, the hold
  uv run python -m coopkit.lab hold <reason>     # no new lease starts; say who holds the lab and why
  uv run python -m coopkit.lab release           # remove the hold
  uv run python -m coopkit.lab stats [--days N]  # per day: pair-hours held, idle while a run waited, lock waits,
                                                 # wait-timeout runs, repeat runs (default 3 days; coopkit.labstats)
"""
import argparse
import ctypes
import getpass
import json
import msvcrt
import os
import sys
import time
from contextlib import contextmanager, suppress
from dataclasses import asdict, dataclass
from datetime import datetime
from pathlib import Path

import psutil

MOD = "WOTCCoopCampaign"
# the lab's test bot (CoopHarness and its steps): a mod of its own, compiled against MOD, which only lab copies install
HARNESS = "WOTCCoopLabHarness"
PAIRS = (("test-install", "test-install-b"), ("test-install-c", "test-install-d"))
BASE_PORT = 7778
PORT_STEP = 100
TAGS = "ABCD"


def workspace() -> Path:
    root = os.environ.get("COOP_WORKSPACE")
    if not root:
        raise RuntimeError("set COOP_WORKSPACE (see tools/setup_lab.ps1)")
    return Path(root)


class LabFailure(RuntimeError):
    """The lab could not run the scenario (a lock stayed held, a copy did not start): the run is no result for the
    test or the mod."""


class FileLock:
    """Exclusive lock on a file; Windows drops it when the holding process exits, so a crash never leaves it held.
    A process that opens the file shared with no one holds it too (tools\\build_mod.ps1 on locks\\sdk.lock)."""

    def __init__(self, path: Path):
        self.path = path
        self._fd: int | None = None

    def try_acquire(self) -> bool:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        try:
            fd = os.open(self.path, os.O_RDWR | os.O_CREAT)
        except PermissionError:  # sharing violation: an exclusive opener holds it
            return False
        try:
            msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
        except OSError:
            os.close(fd)
            return False
        self._fd = fd
        return True

    def acquire(self, timeout: float) -> None:
        deadline = time.monotonic() + timeout
        while not self.try_acquire():
            if time.monotonic() > deadline:
                raise LabFailure(f"{self.path} still held after {timeout:.0f} s")
            time.sleep(0.5)

    def release(self) -> None:
        assert self._fd is not None
        os.lseek(self._fd, 0, os.SEEK_SET)
        msvcrt.locking(self._fd, msvcrt.LK_UNLCK, 1)
        os.close(self._fd)
        self._fd = None

    def __enter__(self):
        self.acquire(timeout=600)
        return self

    def __exit__(self, *exc):
        self.release()


def lock(name: str) -> FileLock:
    return FileLock(workspace() / "locks" / f"{name}.lock")


@dataclass(frozen=True)
class Copy:
    tag: str
    install: Path  # ...\test-install-x\XCom2-WarOfTheChosen
    slot: int      # 0-3: test-install, -b, -c, -d (the window's quadrant)

    @property
    def bin(self) -> Path:
        return self.install / "Binaries" / "Win64"

    @property
    def game(self) -> Path:
        return self.install / "XComGame"

    @property
    def log(self) -> Path:
        return self.game / "Logs" / "Launch.log"

    @property
    def mod(self) -> Path:
        return self.game / "Mods" / MOD

    @property
    def harness(self) -> Path:
        return self.game / "Mods" / HARNESS


@dataclass(frozen=True)
class Lease:
    copies: tuple[Copy, ...]
    port: int


def kill_copies(copies) -> int:
    """Kill every game process running from these copies (a runner that died can leave them behind). Returns how
    many it killed."""
    roots = [str(c.install).lower() + os.sep for c in copies]
    killed = 0
    for p in psutil.process_iter(["name", "exe"]):
        exe = (p.info["exe"] or "").lower()
        if p.info["name"] and p.info["name"].lower() == "xcom2.exe" and any(exe.startswith(r) for r in roots):
            try:
                p.kill()
            except psutil.NoSuchProcess:
                continue
            except psutil.AccessDenied:
                # Windows refuses TerminateProcess on a process that is already exiting: wait for it to go
                if p.is_running():
                    try:
                        p.wait(10)
                    except psutil.TimeoutExpired:
                        raise LabFailure(f"cannot kill XCom2.exe pid {p.pid}: access denied and still running") from None
                continue
            p.wait(10)
            killed += 1
    return killed


def _kill_orphans() -> int:
    """Kill the game copies of every pair no process holds: a runner killed mid-run leaves its copies running, and
    their commit keeps every lease waiting for memory (run 20261202-093059-test_threeplayers, cancelled: its copy C
    held 4.8 GB until 10:30). Returns how many it killed."""
    killed = 0
    for i, dirs in enumerate(PAIRS):
        lk = lock(f"pair-{i}")
        if not lk.try_acquire():
            continue
        try:
            killed += kill_copies([Copy("", workspace() / d / "XCom2-WarOfTheChosen", 0) for d in dirs])
        finally:
            lk.release()
    return killed


POLL_SECONDS = 2
# commit charge of a copy: peak private memory per copy measured 4.6-5.1 GB in 3-player runs and up to 8.4 GB in the
# guide and capture runs (each run's memory.csv); SPARE_COMMIT_GB covers a copy over this. COOP_COPY_COMMIT_GB
# overrides
COPY_COMMIT_GB = float(os.environ.get("COOP_COPY_COMMIT_GB", "6.5"))
# copies running at once across every lease: both pairs. COOP_MAX_COPIES raises or lowers it.
MAX_COPIES = int(os.environ.get("COOP_MAX_COPIES", "4"))
# commit left for the user's own programs once the copies have theirs: a copy that takes the last of it crashes
# other programs on the machine, not only itself
SPARE_COMMIT_GB = float(os.environ.get("COOP_SPARE_COMMIT_GB", "8"))
# how long a lease that needs both pairs lets younger one-pair leases take a free pair before it; the bound keeps
# a stream of one-pair runs from holding it back forever
BACKFILL_SECONDS = 600
# how long a lease waits for memory while no lab copy runs: nothing in the lab will free any, so it gives up
STARVED_SECONDS = 60
LEGACY_HOLD = "legacy:"


class _MemoryStatus(ctypes.Structure):
    _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]


def _free_commit_gb() -> float:
    """Commit charge the machine can still give out (GlobalMemoryStatusEx: the commit limit less the charge)."""
    status = _MemoryStatus(dwLength=ctypes.sizeof(_MemoryStatus))
    ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status))
    return status.ullAvailPageFile / 2**30


def _memory_wait(ticket: "Ticket", pairs: list[int]) -> str:
    """Why `ticket` must wait for memory before it starts its copies on `pairs`, or "". Copies of another lease
    that are still loading have not reached their charge yet: what they will still take counts as used. A copy
    that runs out of commit stops with "Ran out of virtual memory" (FMallocTBB.h), which fails its run."""
    starting = 0.0
    for i in range(len(PAIRS)):
        holder = _read(_locks() / f"pair-{i}.json")
        if i in pairs or holder is None or not holder.alive():
            continue
        roots = [str(workspace() / d).lower() + os.sep for d in PAIRS[i]]
        charged = 0
        for p in psutil.process_iter(["name", "exe"]):
            exe = (p.info["exe"] or "").lower()
            if p.info["name"] and p.info["name"].lower() == "xcom2.exe" and any(exe.startswith(r) for r in roots):
                with suppress(psutil.Error):
                    charged += p.memory_info().private
        starting += max(0.0, min(holder.count, 2) * COPY_COMMIT_GB - charged / 2**30)
    need = ticket.count * COPY_COMMIT_GB + SPARE_COMMIT_GB
    free = _free_commit_gb() - starting
    if free < need and _kill_orphans():
        free = _free_commit_gb() - starting
    if free >= need:
        return ""
    return (f"waiting for memory: {free:.0f} GB of commit free (another lease's loading copies counted), "
            f"{need:.0f} GB needed for {ticket.count} copies")


def _locks() -> Path:
    return workspace() / "locks"


@dataclass(frozen=True)
class Ticket:
    """A lease's place in the queue (locks\\queue\\<id>.json) and, once it holds its pairs, their record of who
    leased them (locks\\pair-<n>.json)."""

    id: str                 # "<time in ns>-<pid>": older tickets sort first
    pairs: tuple[int, ...]  # every pair the lease could take
    count: int
    name: str               # the run
    pid: int
    started: float          # the process's create time: Windows gives the pid of a process that ended to new ones

    def alive(self) -> bool:
        try:
            return psutil.Process(self.pid).create_time() == self.started
        except psutil.Error:
            return False

    def __str__(self) -> str:
        return f"{self.id} ({self.name}, pid {self.pid}, {self.count} copies)"


def _read(path: Path) -> Ticket | None:
    try:
        d = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):  # gone, or a pair record still being written
        return None
    return Ticket(**{**d, "pairs": tuple(d["pairs"])})


def _write(path: Path, ticket: Ticket) -> None:
    path.write_text(json.dumps(asdict(ticket)), encoding="utf-8")


def _unlink(path: Path) -> None:
    """Remove a file another process may be reading this instant: Windows refuses the delete until it closes it."""
    for _ in range(50):
        try:
            path.unlink(missing_ok=True)
            return
        except PermissionError:
            time.sleep(0.1)
    path.unlink(missing_ok=True)


def waiting() -> list[Ticket]:
    """The tickets in the queue, oldest first. The ticket of a process that ended while it waited is removed."""
    found = []
    for path in sorted((_locks() / "queue").glob("*.json")):
        t = _read(path)
        if t is None:
            continue
        if t.alive():
            found.append(t)
        else:
            with suppress(OSError):
                path.unlink()
    return found


def hold_text() -> str | None:
    """What locks\\HOLD says (who holds the lab and why), or None when the lab is not on hold."""
    try:
        return (_locks() / "HOLD").read_text(encoding="utf-8").strip()
    except FileNotFoundError:
        return None


def _holder(pair: int) -> str:
    t = _read(_locks() / f"pair-{pair}.json")
    if t is not None and t.alive():
        return f"{t.name} (pid {t.pid}, {t.count} copies)"
    return "a process with no lease record (lock() or an older coopkit)"


def _take(ticket: Ticket, options: list[list[int]]) -> tuple[list[FileLock], list[int], str]:
    """The locks of the first option (a list of pairs) this ticket may take now, and its pairs; else no locks and
    why it waits."""
    hold = hold_text()
    if hold is not None and not hold.startswith(LEGACY_HOLD):
        return [], [], f"waiting: the lab is on hold: {hold}"
    # A ticket of 3-4 copies needs both pairs. While a pair is leased it cannot start, so a one-pair ticket may take
    # the free pair before it; with both pairs free it starts now and keeps its turn, unless the machine lacks the
    # memory for it. A whole-lab ticket of 1-2 copies reads as a one-pair one and keeps blocking, since older
    # clients read the ticket files and refuse a field they do not know.
    leased = any(t is not None and t.alive() for t in (_read(_locks() / f"pair-{i}.json") for i in range(len(PAIRS))))

    def passable(t: Ticket) -> bool:
        if len(options[0]) != 1 or t.count <= 2:
            return False
        if leased:
            return time.time() - int(t.id.split("-")[0]) / 1e9 < BACKFILL_SECONDS
        return _memory_wait(t, [0, 1]) != ""

    older = [t for t in waiting() if t.id < ticket.id and not passable(t)]
    why = []
    for pairs in options:
        behind = [(i, t) for i in pairs for t in older if i in t.pairs]
        if behind:
            why.append(f"waiting for pair-{behind[0][0]} behind {behind[0][1]}")
            continue
        running = sum(t.count for t in {_read(_locks() / f"pair-{i}.json") for i in range(len(PAIRS))}
                      if t is not None and t.alive())
        if running + ticket.count > MAX_COPIES:
            why.append(f"waiting: {running} copies run and the lab allows {MAX_COPIES} at once")
            continue
        short = _memory_wait(ticket, pairs)
        if short:
            why.append(short)
            continue
        got = []
        for i in pairs:
            lk = lock(f"pair-{i}")
            if not lk.try_acquire():
                why.append(f"waiting for pair-{i}, leased by {_holder(i)}")
                break
            got.append(lk)
        else:
            return got, pairs, ""
        for lk in got:
            lk.release()
    return [], [], "; ".join(why)


@contextmanager
def lease(count: int, name: str, timeout: float | None = None, whole_lab: bool = False):
    """Lease `count` copies (1-4), tagged A, B, C, D in order, for the run `name`. Waits its turn in the queue,
    then until the copies are free: without a timeout as long as that takes, since an older lease may run for hours.
    A lease short of memory while no lab copy runs gives up after STARVED_SECONDS with LabFailure.
    COOP_PAIR=0 or 1 waits for that pair only (a 1-2 copy run whose saves or settings live on it). whole_lab leases
    both pairs and plays on the first copies."""
    if not 1 <= count <= 4:
        raise ValueError(f"1 to 4 copies, not {count}")
    pinned = os.environ.get("COOP_PAIR")
    if pinned is not None and (count > 2 or whole_lab):
        raise ValueError(f"COOP_PAIR={pinned} pins a pair; "
                         f"{'a whole-lab run needs' if whole_lab else f'{count} copies need'} both")
    if count > MAX_COPIES:
        raise RuntimeError(f"{count} copies, and the lab allows {MAX_COPIES} at once (COOP_MAX_COPIES)")
    options = [[0, 1]] if count > 2 or whole_lab else [[int(pinned)]] if pinned is not None else [[0], [1]]
    ticket = Ticket(f"{time.time_ns():020d}-{os.getpid()}", tuple(sorted({i for o in options for i in o})), count,
                    name, os.getpid(), psutil.Process().create_time())
    queued = _locks() / "queue" / f"{ticket.id}.json"
    queued.parent.mkdir(parents=True, exist_ok=True)
    # renamed into place, so a lease reading the queue never sees half a ticket
    _write(queued.with_suffix(".tmp"), ticket)
    os.replace(queued.with_suffix(".tmp"), queued)
    start = time.monotonic()
    said = ""
    starved_since = None
    try:
        while True:
            # one lease at a time checks the memory and publishes its pair records, so two leases never count the
            # same free commit
            with lock("admit"):
                held, chosen, why = _take(ticket, options)
                records = [_locks() / f"pair-{i}.json" for i in chosen]
                for r in records:
                    _write(r, ticket)
            if held:
                break
            if why != said:
                print(f"lab: {why}", flush=True)
                said = why
            idle = not any(t is not None and t.alive()
                           for t in (_read(_locks() / f"pair-{i}.json") for i in range(len(PAIRS))))
            if idle and all(w.startswith("waiting for memory") for w in why.split("; ")):
                if starved_since is None:
                    starved_since = time.monotonic()
                if time.monotonic() - starved_since > STARVED_SECONDS:
                    raise LabFailure(f"gave up {why}, with no lab copy running to free any: close programs, "
                                     f"or lower COOP_COPY_COMMIT_GB")
            else:
                starved_since = None
            if timeout is not None and time.monotonic() - start > timeout:
                raise TimeoutError(f"no free copies for {count} after {timeout:.0f} s: {why}")
            time.sleep(POLL_SECONDS)
    finally:
        _unlink(queued)
    if said:
        print(f"lab: {name} leased {' and '.join(f'pair-{i}' for i in chosen)} after {time.monotonic() - start:.0f} s",
              flush=True)
    try:
        dirs = [d for i in chosen for d in PAIRS[i]][:count]
        order = [d for pair in PAIRS for d in pair]
        copies = tuple(Copy(TAGS[n], workspace() / d / "XCom2-WarOfTheChosen", order.index(d))
                       for n, d in enumerate(dirs))
        kill_copies(copies)
        yield Lease(copies, BASE_PORT + PORT_STEP * chosen[0])
    finally:
        for r in records:
            _unlink(r)
        for lk in held:
            lk.release()


def status() -> str:
    """The pairs and the runs that lease them, the waiting tickets, and the hold."""
    lines = []
    for i, dirs in enumerate(PAIRS):
        lk = lock(f"pair-{i}")
        free = lk.try_acquire()
        if free:
            lk.release()
        lines.append(f"pair-{i} ({' + '.join(dirs)}, port {BASE_PORT + PORT_STEP * i}): "
                     + ("free" if free else f"leased by {_holder(i)}"))
    queue = waiting()
    lines.append(f"queue: {len(queue)} waiting")
    for t in queue:
        since = datetime.fromtimestamp(int(t.id.split("-")[0]) / 1e9)
        lines.append(f"  {t}, pairs {'+'.join(map(str, t.pairs))}, since {since:%H:%M:%S}")
    hold = hold_text()
    lines.append(f"HOLD: {hold}" if hold is not None else "HOLD: none")
    return "\n".join(lines)


def main(argv: list[str]) -> None:
    hold = _locks() / "HOLD"
    if argv[:1] == ["hold"] and len(argv) > 1:
        if hold_text() is not None:
            raise SystemExit(f"the lab is already on hold: {hold_text()}")
        hold.parent.mkdir(parents=True, exist_ok=True)
        hold.write_text(f"{' '.join(argv[1:])} ({getpass.getuser()}, {datetime.now():%Y-%m-%d %H:%M})\n",
                        encoding="utf-8")
        print("on hold: no new lease starts until `uv run python -m coopkit.lab release`")
    elif argv == ["release"]:
        print("released" if hold.exists() else "the lab was not on hold")
        _unlink(hold)
    elif argv == ["status"]:
        print(status())
    elif argv[:1] == ["stats"]:
        parser = argparse.ArgumentParser(prog="coopkit.lab stats")
        parser.add_argument("--days", type=int, default=3)
        from coopkit import labstats
        print(labstats.report(parser.parse_args(argv[1:]).days))
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
