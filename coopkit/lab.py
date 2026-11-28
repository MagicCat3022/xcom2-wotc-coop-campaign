"""Test copies of the game under COOP_WORKSPACE, leased across processes.

The copies come in pairs: (test-install, test-install-b) and (test-install-c, test-install-d). A run of one or
two copies leases one pair; a run of three or four leases both. Each pair has its own host port, so two
two-copy runs can play at once.
"""
import msvcrt
import os
import time
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path

import psutil

MOD = "WOTCCoopCampaign"
PAIRS = (("test-install", "test-install-b"), ("test-install-c", "test-install-d"))
BASE_PORT = 7778
PORT_STEP = 100
TAGS = "ABCD"


def workspace() -> Path:
    root = os.environ.get("COOP_WORKSPACE")
    if not root:
        raise RuntimeError("set COOP_WORKSPACE (see tools/setup_lab.ps1)")
    return Path(root)


class FileLock:
    """Exclusive lock on a file; Windows drops it when the holding process exits, so a crash never leaves it held."""

    def __init__(self, path: Path):
        self.path = path
        self._fd: int | None = None

    def try_acquire(self) -> bool:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(self.path, os.O_RDWR | os.O_CREAT)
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
                raise TimeoutError(f"{self.path} still held after {timeout:.0f} s")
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


@dataclass(frozen=True)
class Lease:
    copies: tuple[Copy, ...]
    port: int


def kill_copies(copies) -> None:
    """Kill every game process running from these copies (a runner that died can leave them behind)."""
    roots = [str(c.install).lower() + os.sep for c in copies]
    for p in psutil.process_iter(["name", "exe"]):
        exe = (p.info["exe"] or "").lower()
        if p.info["name"] and p.info["name"].lower() == "xcom2.exe" and any(exe.startswith(r) for r in roots):
            p.kill()
            p.wait(10)


@contextmanager
def lease(count: int, timeout: float = 3600):
    """Lease `count` copies (1-4), tagged A, B, C, D in order. Waits until they are free.
    COOP_PAIR=0 or 1 waits for that pair only (a 1-2 copy run whose saves or settings live on it)."""
    if not 1 <= count <= 4:
        raise ValueError(f"1 to 4 copies, not {count}")
    pinned = os.environ.get("COOP_PAIR")
    if pinned is not None and count > 2:
        raise ValueError(f"COOP_PAIR={pinned} pins a pair; {count} copies need both")
    options = [[int(pinned)]] if pinned is not None else [[0], [1]] if count <= 2 else [[0, 1]]
    deadline = time.monotonic() + timeout
    held: list[FileLock] = []
    while not held:
        for pairs in options:
            locks = [lock(f"pair-{i}") for i in pairs]
            got = []
            for lk in locks:
                if not lk.try_acquire():
                    break
                got.append(lk)
            if len(got) == len(locks):
                held, chosen = got, pairs
                break
            for lk in got:
                lk.release()
        else:
            if time.monotonic() > deadline:
                raise TimeoutError(f"no free copies for {count} after {timeout:.0f} s")
            time.sleep(2)
    try:
        dirs = [d for i in chosen for d in PAIRS[i]][:count]
        order = [d for pair in PAIRS for d in pair]
        copies = tuple(Copy(TAGS[n], workspace() / d / "XCom2-WarOfTheChosen", order.index(d))
                       for n, d in enumerate(dirs))
        kill_copies(copies)
        yield Lease(copies, BASE_PORT + PORT_STEP * chosen[0])
    finally:
        for lk in held:
            lk.release()
