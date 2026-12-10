"""The lab's pytest plugin (coopkit.labplugin) in a real pytest session: the session's build pin, the rerun guard and
the end lines. The builds and the game are faked: the checkout is a folder whose build.txt names the mod's build id,
whose harness.txt names the lab harness's id and whose native.txt holds the DLL's bytes; a run makes its folder, a log
that names the build id of the package it was given, and loaded.txt (that build id and the DLL's bytes). The tests' lab
workspace is in tmp_path. A session runs the test file below with `play(steps)`; its outcome and steps come from the
environment, so each test sets up its history by running sessions, as an agent would.

Every test names its break: the change to the code under test that turns it red.
"""
import os
from pathlib import Path

import pytest

pytest_plugins = ["pytester"]

REPO = Path(__file__).resolve().parents[2]

CONFTEST = """
import hashlib
import os
import tempfile
import time
from contextlib import nullcontext
from pathlib import Path
from types import SimpleNamespace

import pytest

from coopkit import build, labplugin
from coopkit.labplugin import (lab_pin, play, pytest_addoption, pytest_configure, pytest_configure_node,
                               pytest_report_teststatus, pytest_runtest_makereport, pytest_unconfigure)

SOURCE = Path(os.environ["LAB_SOURCE"])
INFO = Path("Src", "WOTCCoopCampaign", "Classes", "CoopBuildInfo.uc")


def note(what):
    with (SOURCE / "builds.log").open("a") as f:
        f.write(what + "\\n")


def build_mod(into):
    note("mod")
    package = into / "WOTCCoopCampaign"
    (package / INFO).parent.mkdir(parents=True)
    (package / INFO).write_text('const BUILD_ID = "%s";' % (SOURCE / "build.txt").read_text())
    return package


def build_native(into):
    note("native")
    data = (SOURCE / "native.txt").read_text()
    if data == "broken":
        raise RuntimeError("native DLL build failed (101):\\nerror[E0425]: cannot find value `x` in this scope")
    (into / "WOTCCoopNative.asi").write_text(data)
    (into / "WOTCCoopNative.ini").write_text("[Native]\\n")
    return hashlib.sha256(data.encode()).hexdigest()


def build_harness(into):
    note("harness")
    (into / "WOTCCoopLabHarness").mkdir()
    return (SOURCE / "harness.txt").read_text()


def run(name, pin, scenario, on_start=None):
    runs = Path(os.environ["COOP_WORKSPACE"]) / "runs"
    runs.mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix=f"{time.time_ns()}-{name}-", dir=runs))
    on_start(folder)
    build_id = build.BUILD_INFO.search((pin.package / INFO).read_text()).group(1)
    logged = os.environ.get("LAB_LOGGED", "1") == "1"
    (folder / "Launch-A.log").write_text(f"[1.0] ScriptLog: CoopModCheck: build {build_id}\\n" if logged
                                         else "[1.0] ScriptLog: started\\n")
    (folder / "loaded.txt").write_text(f"{build_id} {pin.dll.read_text()} {os.getpid()}")
    return SimpleNamespace(outdir=folder)


@pytest.fixture(scope="session", autouse=True)
def fakes():
    with pytest.MonkeyPatch.context() as mp:
        mp.setattr(build, "build_mod", build_mod)
        mp.setattr(build, "build_harness", build_harness)
        mp.setattr(build, "build_native", build_native)
        mp.setattr(labplugin, "run", run)
        mp.setattr(labplugin, "keep_awake", nullcontext)
        yield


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

# a session whose checkout gets a merge and a build after its first run
MERGE = """
import os
from pathlib import Path


def test_first(play):
    play("A: 1|@host")
    source = Path(os.environ["LAB_SOURCE"])
    (source / "build.txt").write_text("ffff0000")
    (source / "native.txt").write_text("dll v2")


def test_second(play):
    play("A: 1|@join")
"""

TWO = """
def test_one(play):
    play("A: 1|@host")


def test_two(play):
    play("A: 1|@join")
"""


class Lab:
    def __init__(self, pytester, monkeypatch, tmp_path):
        self.pytester, self.monkeypatch = pytester, monkeypatch
        self.workspace = tmp_path / "lab"
        self.source = tmp_path / "checkout"
        self.source.mkdir()
        (self.source / "native.txt").write_text("dll v1")
        (self.source / "harness.txt").write_text("1a2b3c4d")
        monkeypatch.setenv("COOP_WORKSPACE", str(self.workspace))
        monkeypatch.setenv("LAB_SOURCE", str(self.source))
        monkeypatch.delenv("COOP_RERUN", raising=False)
        monkeypatch.delenv("COOP_NATIVE", raising=False)
        pytester.makeconftest(CONFTEST)
        pytester.makepyfile(test_lab=TESTS, helper=HELPER)
        self.helper = pytester.path / "helper.py"

    @property
    def runs(self) -> list[Path]:
        folder = self.workspace / "runs"
        return sorted(folder.iterdir()) if folder.exists() else []

    def loaded(self) -> list[str]:
        """Per run: the build id and the DLL it loaded."""
        return [" ".join((run / "loaded.txt").read_text().split()[:-1]) for run in self.runs]

    def builds(self) -> list[str]:
        log = self.source / "builds.log"
        return log.read_text().split() if log.exists() else []

    def session(self, outcome="pass", steps="A: 1|@host", build="abcd1234", args=("test_lab.py",)):
        self.monkeypatch.setenv("LAB_OUTCOME", outcome)
        self.monkeypatch.setenv("LAB_STEPS", steps)
        (self.source / "build.txt").write_text(build)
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
    lab.session(args=["--rerun", "test_lab.py"] if how == "option" else ["test_lab.py"])
    assert len(lab.runs) == 2


def test_a_new_build_id_runs_the_test_again(lab):
    # break: the key leaves out the build id
    lab.session()
    lab.session(build="99999999")
    assert len(lab.runs) == 2


def test_a_new_lab_harness_runs_the_test_again(lab):
    # The harness is a package of its own: its change keeps the mod's build id. break: the key leaves out the harness
    lab.session()
    (lab.source / "harness.txt").write_text("5e6f7a8b")
    lab.session()
    assert len(lab.runs) == 2


def test_the_player_build_of_the_native_dll_runs_the_test_again(lab):
    # break: the key leaves out the build of the native DLL (COOP_NATIVE)
    lab.session()
    lab.monkeypatch.setenv("COOP_NATIVE", "player")
    lab.session()
    assert len(lab.runs) == 2


def test_a_new_native_dll_runs_the_test_again(lab):
    # break: the key leaves out the source of the pinned DLL
    lab.session()
    (lab.source / "native.txt").write_text("dll v2")
    lab.session()
    assert lab.loaded() == ["abcd1234 dll v1", "abcd1234 dll v2"]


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
    # break: the ledger records the build id the session pinned instead of the one the run's log names
    lab.monkeypatch.setenv("LAB_LOGGED", "0")
    lab.session()
    lab.session()
    assert len(lab.runs) == 2


def test_a_past_failure_prints_its_run_folder_and_the_test_runs_again(lab):
    # break: skip on a failed entry too, or run without naming the failed run
    lab.session(outcome="fail")
    failed = lab.runs[0]
    second = lab.session(args=["-s", "test_lab.py"])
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


def test_every_run_of_a_session_loads_the_build_the_session_pinned(lab):
    # A merge and a build in the checkout between two runs of a session (2026-12-09: a release tier tested two DLL
    # builds) change nothing its later runs load; the next session pins the new build.
    # break: build or copy the mod or the DLL from the checkout at each run, or pin once per test
    lab.pytester.makepyfile(test_merge=MERGE)
    first = lab.session(args=["test_merge.py"])
    assert first.parseoutcomes() == {"passed": 2}
    assert lab.loaded() == ["abcd1234 dll v1"] * 2
    assert lab.builds() == ["mod", "harness", "native"]
    assert any(line.startswith("lab: pinned mod build abcd1234, lab harness 1a2b3c4d, native lab:")
               for line in first.outlines)
    lab.pytester.runpytest("-p", "no:cacheprovider", "test_merge.py::test_second")
    assert lab.loaded()[-1] == "ffff0000 dll v2"
    assert list((lab.workspace / "pins").iterdir()) == []


def test_xdist_workers_share_one_pin(lab):
    # Every worker of a session loads the one build the session made, and the pin goes with the session.
    # break: a pin per worker (each worker names its own session), or no lock around the pin's build
    lab.pytester.makepyfile(test_two=TWO)
    lab.monkeypatch.setenv("PYTHONPATH", str(REPO))
    (lab.source / "build.txt").write_text("abcd1234")
    result = lab.pytester.runpytest_subprocess("-p", "no:cacheprovider", "-n", "2", "--dist", "each", "--rerun",
                                                 "test_two.py")
    assert result.parseoutcomes() == {"passed": 4}
    assert lab.builds() == ["mod", "harness", "native"]
    assert lab.loaded() == ["abcd1234 dll v1"] * 4
    assert len({(run / "loaded.txt").read_text().split()[-1] for run in lab.runs}) == 2    # both workers ran
    assert list((lab.workspace / "pins").iterdir()) == []


def test_a_failed_build_fails_the_session_at_its_first_lab_test_with_the_error(lab):
    # break: build again for each test, or run the scenario without the build
    (lab.source / "native.txt").write_text("broken")
    lab.pytester.makepyfile(test_two=TWO)
    result = lab.session(args=["test_two.py"])
    assert result.parseoutcomes() == {"errors": 1}
    assert "error[E0425]: cannot find value `x` in this scope" in result.stdout.str()
    assert "Interrupted: the session's build failed" in result.stdout.str()
    assert lab.builds() == ["mod", "harness", "native"]
    assert lab.runs == []
