"""The lab's pytest plugin (coopkit.labplugin) in a real pytest session: the rerun guard and the end lines. The game is
the platform and is faked: a run makes its folder and a log that names the build id; the tests' lab workspace is in
tmp_path. A session runs the test file below with `play(steps)`; its outcome, steps and current build id come from
the environment, so each test sets up its history by running sessions, as an agent would.

Every test names its break: the change to the code under test that turns it red.
"""
import os
from contextlib import nullcontext
from pathlib import Path
from types import SimpleNamespace

import pytest

pytest_plugins = ["pytester"]

CONFTEST = """
import os
from pathlib import Path

import pytest

from coopkit.labplugin import (lab_code_hash, play, pytest_addoption, pytest_configure, pytest_report_teststatus,
                               pytest_runtest_makereport)


@pytest.fixture(scope="session")
def mod_package():
    return None


@pytest.fixture(scope="session")
def lab_build_id():
    return os.environ["LAB_BUILD"]


@pytest.fixture(scope="session")
def lab_sources():
    return [Path(__file__).parent]
"""

TESTS = """
import os

from helper import steps


def test_lab(play):
    play(steps())
    assert os.environ["LAB_OUTCOME"] == "pass"


def test_no_game():
    pass
"""

HELPER = """
import os


def steps():
    return os.environ["LAB_STEPS"]
"""


class Lab:
    def __init__(self, pytester, monkeypatch, tmp_path):
        self.pytester, self.monkeypatch = pytester, monkeypatch
        self.runs: list[Path] = []
        self.logged = "abcd1234"   # the build id the next run's log names, or None
        monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path / "lab"))
        monkeypatch.delenv("COOP_RERUN", raising=False)
        monkeypatch.delenv("COOP_NATIVE", raising=False)
        monkeypatch.setattr("coopkit.labplugin.keep_awake", nullcontext)
        monkeypatch.setattr("coopkit.labplugin.run", self.run)
        pytester.makeconftest(CONFTEST)
        pytester.makepyfile(test_lab=TESTS, helper=HELPER)
        self.helper = pytester.path / "helper.py"

    def run(self, name, package, scenario, on_start=None):
        folder = Path(os.environ["COOP_WORKSPACE"]) / "runs" / f"20261204-10{len(self.runs):04d}-{name}-abcdefgh"
        folder.mkdir(parents=True)
        on_start(folder)
        log = f"[1.0] ScriptLog: CoopModCheck: build {self.logged}\n" if self.logged else "[1.0] ScriptLog: started\n"
        (folder / "Launch-A.log").write_text(log)
        self.runs.append(folder)
        return SimpleNamespace(outdir=folder)

    def session(self, outcome="pass", steps="A: 1|@host", build="abcd1234", args=()):
        self.monkeypatch.setenv("LAB_OUTCOME", outcome)
        self.monkeypatch.setenv("LAB_STEPS", steps)
        self.monkeypatch.setenv("LAB_BUILD", build)
        return self.pytester.runpytest("-p", "no:cacheprovider", "-rs", *args)

    def end_lines(self, result):
        return [line for line in result.outlines if line.startswith("LAB ")]


@pytest.fixture
def lab(pytester, monkeypatch, tmp_path):
    return Lab(pytester, monkeypatch, tmp_path)


def test_a_test_that_passed_on_the_same_build_and_steps_is_skipped_naming_its_run_folder(lab):
    # break: no guard in play, or a skip reason without the passing run's folder
    lab.session()
    second = lab.session()
    first = lab.runs[0]
    assert len(lab.runs) == 1
    assert second.parseoutcomes() == {"skipped": 1, "passed": 1}
    reason = next(line for line in second.outlines if "already passed on build abcd1234 at " in line)
    assert str(first) in reason
    assert lab.end_lines(second) == [f"LAB SKIPPED test_lab.py::test_lab {first}"]


@pytest.mark.parametrize("how", ["option", "environment"])
def test_rerun_runs_a_test_that_already_passed(lab, how):
    # break: the guard ignores --rerun (option), or COOP_RERUN (environment)
    lab.session()
    if how == "environment":
        lab.monkeypatch.setenv("COOP_RERUN", "1")
    lab.session(args=["--rerun"] if how == "option" else [])
    assert len(lab.runs) == 2


def test_a_new_build_id_runs_the_test_again(lab):
    # break: the key leaves out the build id
    lab.session()
    lab.session(build="99999999")
    assert len(lab.runs) == 2


def test_the_player_build_of_the_native_dll_runs_the_test_again(lab):
    # break: the key leaves out the build of the native DLL (COOP_NATIVE)
    lab.session()
    lab.monkeypatch.setenv("COOP_NATIVE", "player")
    lab.session()
    assert len(lab.runs) == 2


def test_other_steps_run_the_test_again(lab):
    # break: the key leaves out the scenario
    lab.session()
    lab.session(steps="A: 1|@host, 1|@quit")
    assert len(lab.runs) == 2


def test_an_edited_helper_module_runs_the_test_again(lab):
    # break: the key hashes the test's own module only
    lab.session()
    lab.helper.write_text(lab.helper.read_text() + "\nCHECKS = ['one more check']\n")
    lab.session()
    assert len(lab.runs) == 2


def test_a_run_whose_log_names_no_build_id_never_skips_the_test(lab):
    # break: the ledger records the build id the session computed instead of the one the run's log names
    lab.logged = None
    lab.session()
    lab.session()
    assert len(lab.runs) == 2


def test_a_past_failure_prints_its_run_folder_and_the_test_runs_again(lab):
    # break: skip on a failed entry too, or run without naming the failed run
    lab.session(outcome="fail")
    failed = lab.runs[0]
    second = lab.session(args=["-s"])
    assert len(lab.runs) == 2
    assert f"lab: test_lab.py::test_lab failed on build abcd1234 with these steps: {failed}" in second.stdout.str()
    third = lab.session()
    assert lab.end_lines(third) == [f"LAB SKIPPED test_lab.py::test_lab {lab.runs[1]}"]


def test_each_session_ends_with_one_line_per_lab_test(lab):
    # break: a line for a test that made no game run, a missing run folder, or PASSED for a failed test
    failed = lab.session(outcome="fail")
    assert lab.end_lines(failed) == [f"LAB FAILED test_lab.py::test_lab {lab.runs[0]}"]
    passed = lab.session(steps="other steps")
    assert lab.end_lines(passed) == [f"LAB PASSED test_lab.py::test_lab {lab.runs[1]}"]
