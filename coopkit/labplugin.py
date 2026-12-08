"""The pytest side of the lab: the `play` fixture, the rerun guard, and the end lines.

A lab test that already passed on the same mod build with the same scenario, the same test, coopkit and native DLL code
and the same build of that DLL (COOP_NATIVE) is skipped, naming the run that passed (`--rerun`, or COOP_RERUN=1, runs
it anyway). Every finished run is one line in <workspace>\\ledger.jsonl: the test, the build id the run's logs name, a
hash of the scenario, of the DLL build and of every file under coopkit/, tests/ and tools/native/, the outcome and the
run folder. A run whose logs name no build id matches nothing.

Each session that ran lab tests ends with one line per test, so an agent can wait on `^LAB ` alone:

    LAB PASSED|FAILED|SKIPPED <node id> <run folder, or - when the test made no run>
"""
import hashlib
import json
import os
import re
from datetime import datetime
from pathlib import Path

import pytest

from coopkit import build, tiers
from coopkit.awake import keep_awake
from coopkit.lab import LabFailure, lock, workspace
from coopkit.runner import run

LEDGER = "ledger.jsonl"
FAILURE = "failure.txt"   # in a failed test's run folder: the exception and pytest's failure text
BUILD_LINE = re.compile(r"CoopModCheck: build ([0-9a-f]{8})")
REPO = Path(__file__).resolve().parent.parent

RUN_FOLDER = pytest.StashKey[Path]()
RUN_KEY = pytest.StashKey[str]()


def tree_hash(roots: list[Path]) -> str:
    """SHA-256 of every file under the roots (compiled Python and caches excluded), by path and content."""
    h = hashlib.sha256()
    for root in roots:
        for path in sorted(p for p in root.rglob("*") if p.is_file() and "__pycache__" not in p.parts):
            h.update(path.relative_to(root).as_posix().encode())
            h.update(path.read_bytes())
    return h.hexdigest()


def logged_build_id(folder: Path) -> str | None:
    """The build id the first copy's log names, or None (a log that has no build line)."""
    for log in sorted(folder.glob("Launch-*.log")):
        with log.open(encoding="utf-8", errors="replace") as f:
            for line in f:
                m = BUILD_LINE.search(line)
                if m:
                    return m.group(1)
    return None


def ledger_entries() -> list[dict]:
    path = workspace() / LEDGER
    with lock("ledger"):
        text = path.read_text(encoding="utf-8") if path.exists() else ""
    return [json.loads(line) for line in text.splitlines() if line]


def ledger_add(entry: dict) -> None:
    with lock("ledger"):
        with (workspace() / LEDGER).open("a", encoding="utf-8") as f:
            f.write(json.dumps(entry) + "\n")


@pytest.fixture(scope="session")
def mod_package():
    return build.build_mod()


@pytest.fixture(scope="session")
def lab_build_id() -> str:
    return build.build_id()


@pytest.fixture(scope="session")
def lab_sources() -> list[Path]:
    """The folders whose files make part of a run's key: a change in any of them (a helper, a fixture file, coopkit)
    makes an earlier pass no proof of the test."""
    return [REPO / "coopkit", REPO / "tests", REPO / "tools" / "native"]


@pytest.fixture(scope="session")
def lab_code_hash(lab_sources) -> str:
    return tree_hash(lab_sources)


@pytest.fixture
def play(mod_package, lab_build_id, lab_code_hash, request):
    """play(Scenario) runs it on leased copies of the game and returns the RunResult. A test that already passed on
    this build with this scenario and this code is skipped instead."""
    item = request.node

    def _play(scenario):
        key = hashlib.sha256((lab_code_hash + repr(scenario) + build.native_build()).encode()).hexdigest()
        item.stash[RUN_KEY] = key
        if not (request.config.getoption("rerun") or os.environ.get("COOP_RERUN") == "1"):
            same = [e for e in ledger_entries() if (e["node"], e["build"], e["key"]) == (item.nodeid, lab_build_id, key)]
            passed = next((e for e in reversed(same) if e["outcome"] == "passed"), None)
            if passed:
                item.stash[RUN_FOLDER] = Path(passed["folder"])
                pytest.skip(f"already passed on build {lab_build_id} at {passed['at']}: {passed['folder']} "
                            f"(--rerun or COOP_RERUN=1 runs it again)")
            if same:
                print(f"lab: {item.nodeid} failed on build {lab_build_id} with these steps: {same[-1]['folder']}; "
                      f"running it again", flush=True)
        def started(folder: Path) -> None:
            item.stash[RUN_FOLDER] = folder

        with keep_awake():
            return run(item.name, mod_package, scenario, on_start=started)

    return _play


def pytest_addoption(parser):
    parser.addoption("--rerun", action="store_true",
                     help="run lab tests that already passed on this build with these steps (COOP_RERUN=1 does too)")
    parser.addoption("--tier", choices=tiers.TIERS,
                     help="run a tier of the lab tests (coopkit/tiers.py); replaces the -m selection")
    parser.addoption("--gallery-fixtures", action="store_true",
                     help=f"also run {tiers.FIXTURE_MAKER}, which makes the gallery's mission fixtures (needed only when "
                          "a fixture needs a refresh); a node id that names it runs it too")


@pytest.hookimpl(wrapper=True)
def pytest_runtest_makereport(item, call):
    report = yield
    lab_failure = call.excinfo is not None and call.excinfo.errisinstance(LabFailure)
    if lab_failure:
        report.user_properties.append(("lab_failure", True))
    if "play" in item.fixturenames:
        folder = item.stash.get(RUN_FOLDER, None)
        report.user_properties.append(("lab_run", str(folder or "")))
        if call.when == "call" and folder and RUN_KEY in item.stash and not report.skipped and not lab_failure:
            ledger_add({"node": item.nodeid, "build": logged_build_id(folder), "key": item.stash[RUN_KEY],
                        "outcome": report.outcome, "folder": str(folder), "at": f"{datetime.now():%Y-%m-%d %H:%M:%S}"})
        if call.when == "call" and folder and report.failed:
            # pytest prints a failure's text at the session's end only: the run folder has it while the session runs
            (folder / FAILURE).write_text(f"{item.nodeid}\n{call.excinfo.typename}: {call.excinfo.value}\n\n"
                                          f"{report.longreprtext}\n", encoding="utf-8")
    return report


def pytest_report_teststatus(report, config):
    """A run the lab could not carry out (a copy did not start) counts as an error, not as a failed test."""
    if report.failed and any(name == "lab_failure" for name, _ in report.user_properties):
        return "error", "E", "LAB FAILURE"


class EndLines:
    """Collects each lab test's outcome and run folder from its reports, in the order they arrive, and prints them."""

    def __init__(self):
        self.tests: dict[str, list[str]] = {}

    def pytest_runtest_logreport(self, report):
        props = dict(report.user_properties)
        if "lab_run" not in props:
            return
        word, folder = self.tests.setdefault(report.nodeid, ["PASSED", ""])
        if report.failed:
            self.tests[report.nodeid][0] = "FAILED"
        elif report.skipped and word != "FAILED":
            self.tests[report.nodeid][0] = "SKIPPED"
        if props["lab_run"]:
            self.tests[report.nodeid][1] = props["lab_run"]

    @pytest.hookimpl(trylast=True)
    def pytest_terminal_summary(self, terminalreporter):
        for node, (word, folder) in self.tests.items():
            terminalreporter.write_line(f"LAB {word} {node} {folder or '-'}")


def pytest_configure(config):
    config.pluginmanager.register(EndLines(), "coopkit-lab-end-lines")
    if config.getoption("tier"):
        # the tier picks the marks itself; pyproject's addopts -m would drop the guide, gallery and long tests
        config.option.markexpr = ""


def pytest_collection_modifyitems(config, items):
    """--tier selects a tier's tests; without it, the fixture maker still waits for --gallery-fixtures or its node id."""
    named = any(tiers.FIXTURE_MAKER in arg for arg in config.args)
    fixtures = config.getoption("gallery_fixtures") or named
    candidates = [tiers.Candidate(item.nodeid, item.name, item.originalname or item.name,
                                  frozenset(m.name for m in item.iter_markers())) for item in items]
    tier = config.getoption("tier")
    chosen = {c.nodeid for c in (tiers.select(tier, candidates, fixtures) if tier
                               else [c for c in candidates if fixtures or c.base != tiers.FIXTURE_MAKER])}
    dropped = [item for item, c in zip(items, candidates) if c.nodeid not in chosen]
    if dropped:
        config.hook.pytest_deselected(items=dropped)
        items[:] = [item for item in items if item not in dropped]
