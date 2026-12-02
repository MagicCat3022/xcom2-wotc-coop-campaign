"""Game copies a killed runner left behind (coopkit.lab): a lease short of memory ends them, never a held pair's."""
import shutil
import subprocess
import time
from pathlib import Path

import pytest

from coopkit import lab


@pytest.fixture
def workspace(tmp_path, monkeypatch):
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path))
    monkeypatch.setattr(lab, "_free_commit_gb", lambda: 20.0)
    monkeypatch.setattr(lab, "COPY_COMMIT_GB", 10.0)
    monkeypatch.setattr(lab, "SPARE_COMMIT_GB", 8.0)
    started = []

    def game(copy_dir: str) -> subprocess.Popen:
        """A stand-in game process: a program named XCom2.exe in the copy's Binaries\\Win64 that runs for a minute."""
        exe = tmp_path / copy_dir / "XCom2-WarOfTheChosen" / "Binaries" / "Win64" / "XCom2.exe"
        exe.parent.mkdir(parents=True)
        shutil.copy(Path(r"C:\Windows\System32\PING.EXE"), exe)
        p = subprocess.Popen([str(exe), "-n", "60", "127.0.0.1"], stdout=subprocess.DEVNULL)
        started.append(p)
        time.sleep(0.5)
        return p

    yield game
    for p in started:
        p.kill()


def two_copy_ticket() -> lab.Ticket:
    return lab.Ticket("1-1", (0, 1), 2, "run", 1, 0.0)


def test_a_lease_short_of_memory_ends_the_copies_of_a_pair_nobody_holds(workspace):
    orphan = workspace("test-install-c")
    lab._memory_wait(two_copy_ticket(), [0])
    assert orphan.wait(10) is not None


def test_a_lease_short_of_memory_leaves_the_copies_of_a_held_pair_running(workspace):
    running = workspace("test-install")
    with lab.lock("pair-0"):
        lab._memory_wait(two_copy_ticket(), [1])
    assert running.poll() is None
