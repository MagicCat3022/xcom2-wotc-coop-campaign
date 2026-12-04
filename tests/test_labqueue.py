"""The lab's lease queue, without the game: leases go first come, first served across processes, the ticket of a
process that ended blocks nothing, a hold stops new leases, and a lease waits until the machine has the commit
memory for its copies."""
import queue
import subprocess
import sys
import threading
from pathlib import Path

import pytest

from coopkit import lab

REPO = Path(__file__).resolve().parent.parent
# another test process: it leases copies, says so, and keeps them until it is killed
CHILD = """import sys, time
from coopkit import lab
with lab.lease(int(sys.argv[1]), sys.argv[2], timeout=60):
    print("leased", flush=True)
    time.sleep(120)
"""


@pytest.fixture(autouse=True)
def workspace(tmp_path, monkeypatch):
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path))
    monkeypatch.delenv("COOP_PAIR", raising=False)
    # these leases start no game: the machine's free memory must not hold them up (children read the variable)
    monkeypatch.setenv("COOP_COPY_COMMIT_GB", "0")
    monkeypatch.setenv("COOP_SPARE_COMMIT_GB", "0")
    monkeypatch.setattr(lab, "COPY_COMMIT_GB", 0.0)
    monkeypatch.setattr(lab, "SPARE_COMMIT_GB", 0.0)
    monkeypatch.setenv("COOP_MAX_COPIES", "4")
    monkeypatch.setattr(lab, "MAX_COPIES", 4)


class Child:
    def __init__(self, count: int, name: str):
        self.proc = subprocess.Popen([sys.executable, "-c", CHILD, str(count), name], cwd=REPO,
                                     stdout=subprocess.PIPE, text=True)
        self.lines: queue.Queue[str] = queue.Queue()
        threading.Thread(target=lambda: [self.lines.put(line) for line in self.proc.stdout], daemon=True).start()

    def says(self, start: str) -> None:
        while not self.lines.get(timeout=30).startswith(start):
            pass

    def kill(self) -> None:
        self.proc.kill()
        self.proc.wait()


def test_two_copies_wait_behind_an_older_four_copy_ticket(capsys):
    running = lab.lock("pair-1")
    assert running.try_acquire()
    four = Child(4, "four")
    try:
        four.says("lab: waiting for pair-1")
        with pytest.raises(TimeoutError), lab.lease(2, "two", timeout=3):
            pass
        waits = [line for line in capsys.readouterr().out.splitlines() if "(four, " in line]
        assert waits and waits[0].startswith("lab: waiting for pair-0 behind ")
        running.release()
        four.says("leased")
    finally:
        four.kill()


def test_the_ticket_of_a_killed_process_blocks_nothing():
    running = lab.lock("pair-1")
    assert running.try_acquire()
    four = Child(4, "four")
    four.says("lab: waiting for pair-1")
    four.kill()
    running.release()
    with lab.lease(2, "two", timeout=5):
        pass


def test_a_hold_stops_new_leases_until_released(capsys):
    lab.main(["hold", "LabQueue: rebuilding the copies"])
    with pytest.raises(TimeoutError), lab.lease(1, "one", timeout=3):
        pass
    assert "lab: waiting: the lab is on hold: LabQueue: rebuilding the copies" in capsys.readouterr().out
    lab.main(["release"])
    with lab.lease(1, "one", timeout=3):
        pass


def test_a_lease_waits_until_its_copies_fit_in_free_commit(capsys, monkeypatch):
    monkeypatch.setattr(lab, "COPY_COMMIT_GB", 8.0)
    monkeypatch.setattr(lab, "SPARE_COMMIT_GB", 2.0)
    monkeypatch.setattr(lab, "_free_commit_gb", lambda: 17.0)
    with pytest.raises(TimeoutError), lab.lease(2, "two", timeout=3):
        pass
    assert "lab: waiting for memory: 17 GB of commit free (another lease's loading copies counted), 18 GB needed " \
           "for 2 copies" in capsys.readouterr().out
    monkeypatch.setattr(lab, "_free_commit_gb", lambda: 18.0)
    with lab.lease(2, "two", timeout=3):
        pass


def test_a_lease_short_of_memory_gives_up_when_no_lab_copy_runs(monkeypatch):
    monkeypatch.setattr(lab, "STARVED_SECONDS", 1)
    monkeypatch.setattr(lab, "COPY_COMMIT_GB", 8.0)
    monkeypatch.setattr(lab, "_free_commit_gb", lambda: 10.0)
    with pytest.raises(lab.LabFailure, match="gave up waiting for memory: 10 GB of commit free .* 16 GB needed for "
                                             "2 copies, with no lab copy running"), lab.lease(2, "two", timeout=10):
        pass


def test_a_lease_short_of_memory_keeps_waiting_while_a_lab_copy_runs(monkeypatch):
    monkeypatch.setattr(lab, "STARVED_SECONDS", 1)
    one = Child(1, "one")
    try:
        one.says("leased")
        monkeypatch.setattr(lab, "COPY_COMMIT_GB", 8.0)
        monkeypatch.setattr(lab, "_free_commit_gb", lambda: 10.0)
        with pytest.raises(TimeoutError), lab.lease(2, "two", timeout=4):
            pass
    finally:
        one.kill()


def test_the_lab_runs_at_most_max_copies_at_once(capsys, monkeypatch):
    monkeypatch.setattr(lab, "MAX_COPIES", 2)
    two = Child(2, "two")
    try:
        two.says("leased")
        with pytest.raises(TimeoutError), lab.lease(1, "one", timeout=3):
            pass
        assert "lab: waiting: 2 copies run and the lab allows 2 at once" in capsys.readouterr().out
        with pytest.raises(RuntimeError, match="3 copies, and the lab allows 2 at once"):
            with lab.lease(3, "three", timeout=3):
                pass
    finally:
        two.kill()
    with lab.lease(2, "two", timeout=5):
        pass


def test_a_whole_lab_lease_holds_both_pairs(capsys):
    # a Steam probe plays on two copies, and the other pair stays free of runs while Steam's overlay may pause them
    with lab.lease(2, "steam", whole_lab=True):
        with pytest.raises(TimeoutError), lab.lease(1, "one", timeout=3):
            pass
    assert "waiting for pair-1, leased by steam" in capsys.readouterr().out
    with lab.lease(1, "one", timeout=3):
        pass


class Exiting:
    """A game process that Windows is already ending: TerminateProcess is refused, then it goes."""

    def __init__(self, exe):
        self.info = {"name": "XCom2.exe", "exe": exe}
        self.pid, self.gone = 4112, False

    def kill(self):
        raise lab.psutil.AccessDenied(self.pid)

    def is_running(self):
        return not self.gone

    def wait(self, timeout):
        self.gone = True


def test_a_copy_that_is_already_exiting_does_not_fail_the_kill(monkeypatch, tmp_path):
    # break: let kill_copies raise psutil.AccessDenied (runs 20261204 of the presence slice stopped on it)
    copy = lab.Copy("A", tmp_path / "pair-0" / "XCom2-WarOfTheChosen", 0)
    proc = Exiting(str(copy.install / "Binaries" / "Win64" / "XCom2.exe"))
    monkeypatch.setattr(lab.psutil, "process_iter", lambda attrs: [proc])
    assert lab.kill_copies([copy]) == 0
    assert proc.gone
