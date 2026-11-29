"""Script tests: UnrealScript tests of the mod's logic, run by the SDK without a game copy, a map or the lab.

The tests live in a project of their own, tests/script/WOTCCoopScriptTests, which never ships: the SDK compiles it
with the mod's source (coopkit.build.build_script_tests). The SDK's XComGame.com runs the commandlet
WOTCCoopScriptTests.CoopScriptTestsCommandlet in an editor engine: no map, no template managers, so each test builds
the state objects it needs in a history of its own (CoopScriptTestsCommandlet's header says what works).

The run loads every script package from that build's Script folder: an engine ini of the run's own replaces the
SDK's script folder, so a build of another checkout after this one's changes nothing this run loads. The fixtures
(<workspace>\\fixtures) stored with the mod's fingerprint format go to the commandlet as histories: a save without
its header is the history file the engine reads (XComGameStateHistory.ReadHistoryFromFile).
The commandlet logs "ScriptUnit: RUN <name>", then PASS, FAIL or SKIP per test, and "ScriptUnit: done" at the end.
A native assert ends the process early: the test that was running fails with the engine's error, and the tests
after it did not run.

  uv run python -m coopkit.scriptunit [name ...]     # build if needed, run the named tests (default all)
"""
import hashlib
import json
import os
import re
import struct
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

from coopkit import fixtures
from coopkit.build import REPO, SCRIPT_TESTS, build_script_tests
from coopkit.lab import MOD, FileLock, lock

COMMANDLET = f"{SCRIPT_TESTS}.CoopScriptTestsCommandlet"
COMMANDLET_SOURCE = (REPO / "tests" / "script" / SCRIPT_TESTS / "Src" / SCRIPT_TESTS / "Classes"
                     / "CoopScriptTestsCommandlet.uc")
RUN_SECONDS = 300
# The SDK lists these packages for editing but ships no compiled package for them; while one is listed, the engine
# refuses every commandlet but make ("Scripts are outdated. Please build them.").
ENGINE_INI = """
[Core.System]
-ScriptPaths=..\\..\\%GAME%Game\\Script
+ScriptPaths={script}

[UnrealEd.EditorEngine]
-EditPackages=OnlineSubsystemPC
-EditPackages=OnlineSubsystemLive
-EditPackages=OnlineSubsystemPSN
-EditPackages=XCom_DLC_Day0

[Editor.EditorEngine]
-EditPackages=OnlineSubsystemPC
-EditPackages=OnlineSubsystemLive
-EditPackages=OnlineSubsystemPSN
"""
LINE = re.compile(r"ScriptUnit: (RUN|PASS|FAIL|SKIP) (\w+)(?:: (.*))?$")


@dataclass
class Result:
    outcomes: dict[str, tuple[str, str]] = field(default_factory=dict)    # name -> (PASS, FAIL or SKIP, detail)
    finished: bool = False      # the commandlet logged "done"
    error: str = ""             # the engine's error lines when it ended early
    running: str = ""           # the test that was running when it ended early
    log: Path | None = None
    seconds: float = 0.0
    loaded: str = ""            # the checkout and the hashes of the mod and test packages the run loaded


def test_names() -> list[str]:
    """The tests the commandlet runs, in order (its Tests list)."""
    text = COMMANDLET_SOURCE.read_text(encoding="utf-8")
    return re.findall(r"Tests\.Add\(class'CoopTest_(\w+)'\)", text)


def parse(text: str) -> Result:
    result = Result()
    for line in text.splitlines():
        if "ScriptUnit: done" in line:
            result.finished = True
            continue
        m = LINE.search(line.rstrip())
        if not m:
            continue
        kind, name, detail = m.group(1), m.group(2), m.group(3) or ""
        if kind == "RUN":
            result.running = name
        else:
            result.outcomes[name] = (kind, detail)
            result.running = ""
    if not result.finished:
        errors = [ln.strip() for ln in text.splitlines() if re.search(r"\] Critical: |Crash Detected", ln)]
        result.error = "\n".join(errors[:4]) or "the commandlet ended without its done line"
    return result


def _fixture_args(sdk: Path, work: Path) -> list[str]:
    """fixture=<folder relative to XComGame>|<name>|<fingerprint>, for each fixture of the mod's fingerprint format:
    its save without the SaveGameHeader (HeaderSize, the second int, counts the header's bytes)."""
    folder = work / "fixtures"
    folder.mkdir(exist_ok=True)
    try:
        relative = os.path.relpath(folder, sdk / "XComGame")
    except ValueError:      # another drive: ReadHistoryFromFile takes a path relative to the game folder only
        return []
    if " " in relative:
        return []
    args = []
    for info_path in sorted(fixtures.root().glob(f"*/{fixtures.INFO}")):
        info = json.loads(info_path.read_text(encoding="utf-8"))
        save = info_path.parent / info.get("file", "")
        if info.get("fp_format") != fixtures.fp_format() or not save.is_file():
            continue
        data = save.read_bytes()
        name = info_path.parent.name
        (folder / f"{name}.x2hist").write_bytes(data[struct.unpack_from("<i", data, 4)[0]:])
        args.append(f"fixture={relative}|{name}|{info['fp']}")
    return args


def _loaded(script: Path) -> str:
    head = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=REPO, capture_output=True, text=True).stdout
    hashes = " ".join(f"{p}={hashlib.sha256((script / p).read_bytes()).hexdigest()[:12]}"
                      for p in (f"{MOD}.u", f"{SCRIPT_TESTS}.u"))
    return f"{REPO} at {head.strip()} with its working tree; {hashes}"


def run(names: list[str] | tuple[str, ...] = ()) -> Result:
    """Builds the test project if its source changed, runs the named tests (default all), returns their outcomes."""
    if not os.environ.get("XCOM2_SDK"):
        raise RuntimeError("set XCOM2_SDK")
    sdk = Path(os.environ["XCOM2_SDK"])
    script = build_script_tests() / "Script"
    work = REPO / ".build" / "scriptunit"
    work.mkdir(parents=True, exist_ok=True)
    log = work / "run.log"
    # one run at a time per checkout: the ini, history and log files are the checkout's
    with FileLock(work / "run.lock"):
        default_ini = work / "DefaultEngine.ini"
        engine_ini = work / "XComEngine.ini"
        engine_ini.unlink(missing_ok=True)    # the engine writes it from DefaultEngine.ini
        log.unlink(missing_ok=True)
        base = (sdk / "XComGame" / "Config" / "DefaultEngine.ini").read_text(encoding="utf-8", errors="replace")
        default_ini.write_text(base + ENGINE_INI.format(script=script), encoding="utf-8")
        args = [f"test={name}" for name in names] + _fixture_args(sdk, work)
        loaded = _loaded(script)
        # the engine creates the game's single-instance mutex, and a lab copy that starts meanwhile exits at once
        # (coopkit.game); lab starts take the SDK lock as well
        with lock("sdk"):
            start = time.monotonic()
            subprocess.run(
                [str(sdk / "Binaries" / "Win64" / "XComGame.com"), "run", COMMANDLET, *args, "-unattended", "-nopause",
                 f"-DEFENGINEINI={default_ini}", f"-ENGINEINI={engine_ini}", f"-ABSLOG={log}"],
                cwd=sdk / "Binaries" / "Win64", capture_output=True, timeout=RUN_SECONDS,
                creationflags=subprocess.CREATE_NO_WINDOW,
            )
            seconds = time.monotonic() - start
        text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    if f"Caching packages from path {script}:" not in text:
        raise RuntimeError(f"the engine did not load the build's script packages from {script}; see {log}")
    result = parse(text)
    result.log, result.seconds, result.loaded = log, seconds, loaded
    return result


def main(argv: list[str]) -> int:
    result = run(argv)
    print(f"loaded: {result.loaded}")
    for name, (kind, detail) in result.outcomes.items():
        print(f"{kind} {name}" + (f": {detail}" if detail else ""))
    if not result.finished:
        print(f"ENDED EARLY in {result.running or 'start-up'}:\n{result.error}")
    print(f"{len(result.outcomes)} tests in {result.seconds:.1f} s; log {result.log}")
    return 0 if result.finished and all(kind != "FAIL" for kind, _ in result.outcomes.values()) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
