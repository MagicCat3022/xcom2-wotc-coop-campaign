"""A copy that crashed with an access violation: the runner copies the dump Windows wrote of it into the run's folder and
reads its fault (runner.take_crash_dump, tools/minidump_info.py), naming the known race. Run on excerpts of real dumps
from %LOCALAPPDATA%\\CrashDumps (a few KB each: the module list, the exception and its thread context, GWorld's 8 bytes
and 512 bytes of the faulting thread's stack, copied out of the 14-20 MB file):
- crash-avenger-race-5188.dmp: XCom2.exe.5188.dmp, 2026-12-06 01:09, a guest that left the Avenger with no pause
  first. The Wwise callback crashed at XCom2.exe+0x6d0695 with GWorld null (the same fault as 185412, 181544, 2828).
- crash-other-46540.dmp: XCom2.exe.46540.dmp, 2026-12-05 23:37: XCom2.exe+0xcac2fc, GWorld set.
- crash-null-world-151368.dmp: XCom2.exe.151368.dmp, 2026-12-04 10:23: XCom2.exe+0xa952f3 during a map load, GWorld
  null too, at another address.

Every test names its break: the change to the code under test that turns it red.
"""
import os
import shutil
from pathlib import Path

import pytest

from coopkit import runner
from tests.offline.test_log_replay import DATA, Proc
from tools import minidump_info

RACE = DATA / "crash-avenger-race-5188.dmp"


class Exited(Proc):
    """A game process that ended with this exit code."""

    def __init__(self, pid: int, returncode: int):
        super().__init__(returncode)
        self.pid = pid


def test_avenger_race_dump_names_the_race():
    # break: read GWorld at another address (GWORLD_RVA), or name the race on the address alone
    fault = minidump_info.read_fault(RACE)
    assert (fault.code, fault.where, fault.params, fault.gworld) == (0xC0000005, "XCom2.exe+0x6d0695", [0, 0x90], 0)
    assert minidump_info.known(fault).startswith("known race: a matinee sound's Wwise callback")
    # the Wwise callback's handler that called it, on the faulting thread's stack
    assert "rsp+0xf0: XCom2.exe+0xa7d5b0" in fault.stack


@pytest.mark.parametrize("name, where, gworld", [
    ("crash-other-46540.dmp", "XCom2.exe+0xcac2fc", 0x7FF495370400),
    ("crash-null-world-151368.dmp", "XCom2.exe+0xa952f3", 0),
], ids=["world-set", "other-address"])
def test_other_crash_is_not_taken_for_the_race(name, where, gworld):
    # break: name the race on a null GWorld alone, or on any XCom2.exe fault
    fault = minidump_info.read_fault(DATA / name)
    assert (fault.where, fault.gworld, minidump_info.known(fault)) == (where, gworld, None)


def test_crashed_copy_gets_its_dump_copied_and_its_fault_read(tmp_path):
    # WER writes "XCom2.exe(1).<pid>.dmp" next to an older file of the same name; another pid's dump and the older file
    # (written before the run's lease) are not this crash's. break: take any XCom2.exe dump, ignore `since`, or match
    # the pid without the dot before it (15188)
    dumps, outdir = tmp_path / "CrashDumps", tmp_path / "run"
    dumps.mkdir()
    outdir.mkdir()
    old = dumps / "XCom2.exe.5188.dmp"
    shutil.copyfile(DATA / "crash-other-46540.dmp", old)
    os.utime(old, (1_000_000, 1_000_000))
    shutil.copyfile(DATA / "crash-other-46540.dmp", dumps / "XCom2.exe.15188.dmp")
    shutil.copyfile(RACE, dumps / "XCom2.exe(1).5188.dmp")
    lines = runner.take_crash_dump("B", Exited(5188, 3221225477), outdir, since=2_000_000, folder=dumps, wait=0)
    kept = outdir / "B-XCom2.exe(1).5188.dmp"
    assert lines[0] == f"B: the game crashed (exit code 0xC0000005, an access violation; pid 5188); dump {kept}"
    assert kept.read_bytes() == RACE.read_bytes()
    assert "B:   thread 51872 code 0xc0000005 at 0x7ff673b50695 = XCom2.exe+0x6d0695" in lines
    assert any(line.startswith("B:   known race: ") for line in lines)


def test_crash_without_a_dump_says_so(tmp_path):
    # LocalDumps off: the crash is still reported. break: report nothing without a dump
    lines = runner.take_crash_dump("A1", Exited(77, 0xC0000005), tmp_path, since=0, folder=tmp_path, wait=0)
    assert lines == [f"A1: the game crashed (exit code 0xC0000005, an access violation; pid 77); no dump of it in "
                     f"{tmp_path} within 0 s (Windows' LocalDumps setting off?)"]


@pytest.mark.parametrize("code", [0, 1, 0xE0C0DF01], ids=["quit", "killed", "heap-check"])
def test_exit_without_an_access_violation_takes_no_dump(tmp_path, code):
    # a quit, the runner's kill, the heap check's exit (tools/coophook). break: take a dump at every exit
    shutil.copyfile(RACE, tmp_path / "XCom2.exe.5188.dmp")
    outdir = tmp_path / "run"
    outdir.mkdir()
    assert runner.take_crash_dump("A", Exited(5188, code), outdir, since=0, folder=tmp_path, wait=0) == []
    assert list(outdir.iterdir()) == []
