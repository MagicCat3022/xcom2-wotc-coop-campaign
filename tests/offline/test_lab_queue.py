"""The lease queue's order (coopkit.lab): which waiting ticket may take a free pair."""
import os
import time

import psutil
import pytest

from coopkit import lab


REAL_MEMORY_WAIT = lab._memory_wait


@pytest.fixture
def queue(tmp_path, monkeypatch):
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path))
    monkeypatch.setattr(lab, "_memory_wait", lambda ticket, pairs: "")
    monkeypatch.setattr(lab, "MAX_COPIES", 4)
    (tmp_path / "locks" / "queue").mkdir(parents=True)

    def enqueue(count: int, queued_seconds_ago: float) -> lab.Ticket:
        ns = time.time_ns() - int(queued_seconds_ago * 1e9)
        pairs = (0, 1)
        t = lab.Ticket(f"{ns:020d}-{os.getpid()}", pairs, count, f"run-{count}", os.getpid(),
                       psutil.Process().create_time())
        lab._write(tmp_path / "locks" / "queue" / f"{t.id}.json", t)
        return t

    return enqueue


def take(ticket: lab.Ticket) -> list[int]:
    held, pairs, _ = lab._take(ticket, [[0], [1]] if ticket.count <= 2 else [[0, 1]])
    for lk in held:
        lk.release()
    return pairs


def lease_pair(pair: int) -> None:
    """A live run holds `pair`: its record, as a running lease writes it."""
    t = lab.Ticket(f"{time.time_ns():020d}-{os.getpid()}", (0, 1), 2, "running", os.getpid(),
                   psutil.Process().create_time())
    lab._write(lab._locks() / f"pair-{pair}.json", t)


def test_a_two_copy_run_takes_the_free_pair_while_a_three_copy_run_waits_for_the_leased_one(queue):
    lease_pair(1)
    queue(3, queued_seconds_ago=9 * 60)
    assert take(queue(2, queued_seconds_ago=0)) == [0]


def test_a_three_copy_run_queued_over_ten_minutes_ago_keeps_two_copy_runs_behind_it(queue):
    lease_pair(1)
    queue(3, queued_seconds_ago=11 * 60)
    assert take(queue(2, queued_seconds_ago=0)) == []


def test_a_three_copy_run_that_could_start_now_keeps_its_turn(queue):
    queue(3, queued_seconds_ago=60)
    assert take(queue(2, queued_seconds_ago=0)) == []


def test_a_two_copy_run_starts_while_a_three_copy_run_waits_for_memory_with_both_pairs_free(queue, monkeypatch):
    # 34.8 GB free: three copies need 3 x 10 + 8 = 38 GB, two need 28 GB (run of ClockAudit, 2026-12-02 10:18)
    monkeypatch.setattr(lab, "_memory_wait", REAL_MEMORY_WAIT)
    monkeypatch.setattr(lab, "_free_commit_gb", lambda: 34.8)
    monkeypatch.setattr(lab, "COPY_COMMIT_GB", 10.0)
    monkeypatch.setattr(lab, "SPARE_COMMIT_GB", 8.0)
    queue(3, queued_seconds_ago=11 * 60)
    assert take(queue(2, queued_seconds_ago=0)) == [0]


def test_an_older_two_copy_run_keeps_a_younger_two_copy_run_behind_it(queue):
    queue(2, queued_seconds_ago=60)
    assert take(queue(2, queued_seconds_ago=0)) == []
