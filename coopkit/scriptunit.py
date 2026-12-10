"""Script tests: UnrealScript tests of the mod's logic, run by the SDK without a game copy, a map or the lab.

The tests live in a project of their own, tests/script/WOTCCoopScriptTests, which never ships: the SDK compiles it
with the mod's and the lab harness's source (coopkit.build.build_script_tests). Two modes run them:
- Commandlet (default): the SDK's XComGame.com runs the commandlet WOTCCoopScriptTests.CoopScriptTestsCommandlet in an
  editor engine: no map, no template managers, so each test builds the state objects it needs in a history of its
  own (CoopScriptTestsCommandlet's header says what works).
- Templates: tests of code that looks up game templates. Only the editor's start-up (XComEditorEngine.Init) creates
  the template managers, so XComGame.exe starts the editor unattended, and the validation of a template of the test
  project runs the tests (CoopTemplateTests); this module ends the editor once they are done, before its window
  opens. The run's engine ini names the tests and the fixtures.

The run loads every script package from that build's Script folder: an engine ini of the run's own replaces the
SDK's script folder and the editor's mod folder, so a build of another checkout after this one's changes nothing this
run loads. The fixtures (<workspace>\\fixtures) stored with the mod's fingerprint format go to the template tests as
histories: a save without its header is the history file the engine reads (XComGameStateHistory.ReadHistoryFromFile).
The mod's .int file is staged under the run's own Localization\\INT and listed in its ini, so the `localized` strings of
the mod's classes hold their text.
The tests log "ScriptUnit: RUN <name>", then PASS, FAIL or SKIP per test, and "ScriptUnit: done" at the end.
A native assert ends the process early: the test that was running fails with the engine's error, and the tests
after it did not run.

  uv run python -m coopkit.scriptunit [--templates] [name ...]     # build if needed, run the named tests (default all)
"""
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path

from coopkit import fixtures
from coopkit.build import REPO, SCRIPT_TESTS, build_script_tests
from coopkit.game import release_mutex
from coopkit.lab import HARNESS, MOD, FileLock, lock

COMMANDLET = f"{SCRIPT_TESTS}.CoopScriptTestsCommandlet"
CLASSES = REPO / "tests" / "script" / SCRIPT_TESTS / "Src" / SCRIPT_TESTS / "Classes"
COMMANDLET_SOURCE = CLASSES / "CoopScriptTestsCommandlet.uc"
TEMPLATES_SOURCE = CLASSES / "CoopTemplateTests.uc"
RUN_SECONDS = 300
# The SDK lists these packages for editing but ships no compiled package for them; while one is listed, the engine
# refuses every commandlet but make ("Scripts are outdated. Please build them.").
ENGINE_INI = """
[Core.System]
-ScriptPaths=..\\..\\%GAME%Game\\Script
+ScriptPaths={script}
+LocalizationPaths={localization}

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
# The editor's log lines after which the template tests have nothing more to log: their end, or the end of the
# engine's start-up (the template validation that runs the tests is part of it). A crash ends the editor itself, after
# its report.
EDITOR_END = re.compile(rb"ScriptUnit: done|\] Log: Initializing Engine Completed")


@dataclass
class Result:
    outcomes: dict[str, tuple[str, str]] = field(default_factory=dict)    # name -> (PASS, FAIL or SKIP, detail)
    finished: bool = False      # the tests logged "done"
    error: str = ""             # the engine's error lines when it ended early
    running: str = ""           # the test that was running when it ended early
    log: Path | None = None
    seconds: float = 0.0
    loaded: str = ""            # the checkout and the hashes of the mod and test packages the run loaded


def test_names(templates: bool = False) -> list[str]:
    """The tests a mode runs, in order (the Tests list of CoopTemplateTests or of the commandlet)."""
    text = (TEMPLATES_SOURCE if templates else COMMANDLET_SOURCE).read_text(encoding="utf-8")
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
        result.error = "\n".join(errors[:4]) or "the engine ended without the tests' done line"
    return result


def _fixtures(sdk: Path, folder: Path) -> list[str]:
    """<folder relative to XComGame>|<name>|<fingerprint>, for each fixture of the mod's fingerprint format: its save
    without the SaveGameHeader (HeaderSize, the second int, counts the header's bytes), written to folder."""
    folder.mkdir(exist_ok=True)
    try:
        relative = os.path.relpath(folder, sdk / "XComGame")
    except ValueError:      # another drive: ReadHistoryFromFile takes a path relative to the game folder only
        return []
    found = []
    for info_path in sorted(fixtures.root().glob(f"*/{fixtures.INFO}")):
        info = json.loads(info_path.read_text(encoding="utf-8"))
        save = info_path.parent / info.get("file", "")
        if info.get("fp_format") != fixtures.fp_format() or not save.is_file():
            continue
        name = info_path.parent.name
        # the engine opens <Binaries\Win64>\..\..\XComGame\<relative>\<name>.x2hist as it is, without the long-path
        # prefix: from MAX_PATH (260) characters on, the read fails ("Failed to read file")
        opened = f"{sdk}\\Binaries\\Win64\\..\\..\\XComGame\\{relative}\\{name}.x2hist"
        if len(opened) >= 260:
            raise RuntimeError(f"the engine cannot open {opened}: {len(opened)} characters, 259 at most")
        data = save.read_bytes()
        (folder / f"{name}.x2hist").write_bytes(data[struct.unpack_from("<i", data, 4)[0]:])
        found.append(f"{relative}|{name}|{info['fp']}")
    return found


def _loaded(script: Path) -> str:
    head = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=REPO, capture_output=True, text=True).stdout
    hashes = " ".join(f"{p}={hashlib.sha256((script / p).read_bytes()).hexdigest()[:12]}"
                      for p in (f"{MOD}.u", f"{HARNESS}.u", f"{SCRIPT_TESTS}.u"))
    return f"{REPO} at {head.strip()} with its working tree; {hashes}"


def _start_engine(command: list[str], cwd: Path, **popen) -> subprocess.Popen:
    """Starts the SDK's engine. It creates the game's single-instance mutex, and a lab copy that starts meanwhile exits
    at once (coopkit.game), so it starts under the mutex lock, held until the engine's handle of the mutex is
    closed."""
    with lock("mutex"):
        process = subprocess.Popen(command, cwd=cwd, **popen)
        try:
            release_mutex(process)
        except BaseException:
            process.kill()
            raise
    return process


def _run_editor(command: list[str], cwd: Path, log: Path) -> None:
    """Runs the editor until its log reaches EDITOR_END (or RUN_SECONDS pass), then ends it: the editor stays open
    for a user otherwise."""
    process = _start_engine(command, cwd)
    try:
        deadline = time.monotonic() + RUN_SECONDS
        read = 0
        tail = b""
        while process.poll() is None and time.monotonic() < deadline:
            if log.exists():
                with log.open("rb") as f:
                    f.seek(read)
                    chunk = f.read()
                read += len(chunk)
                tail = tail[-200:] + chunk      # a line split between two reads
                if EDITOR_END.search(tail):
                    break
            time.sleep(0.2)
    finally:
        if process.poll() is None:
            process.kill()
            process.wait()


def run(names: list[str] | tuple[str, ...] = (), templates: bool = False) -> Result:
    """Builds the test project if its source changed, runs the named tests of a mode (default all), returns their
    outcomes."""
    if not os.environ.get("XCOM2_SDK"):
        raise RuntimeError("set XCOM2_SDK")
    sdk = Path(os.environ["XCOM2_SDK"])
    binaries = sdk / "Binaries" / "Win64"
    script = build_script_tests() / "Script"
    work = REPO / ".build" / "scriptunit" / ("templates" if templates else "")
    work.mkdir(parents=True, exist_ok=True)
    log = work / "run.log"
    # one run at a time per checkout and mode: the ini, history and log files are the checkout's
    with FileLock(work / "run.lock"):
        default_ini = work / "DefaultEngine.ini"
        engine_ini = work / "XComEngine.ini"
        engine_ini.unlink(missing_ok=True)    # the engine writes it from DefaultEngine.ini
        log.unlink(missing_ok=True)
        ini = (sdk / "XComGame" / "Config" / "DefaultEngine.ini").read_text(encoding="utf-8", errors="replace")
        # the engine reads <localization path>\INT\<package>.int: the mod's own file, staged under an INT folder
        localization = work / "Localization"
        (localization / "INT").mkdir(parents=True, exist_ok=True)
        shutil.copyfile(REPO / MOD / "Localization" / f"{MOD}.int", localization / "INT" / f"{MOD}.int")
        ini += ENGINE_INI.format(script=script, localization=localization)
        if templates:
            # the editor loads non-native packages at its start; listed in EditPackages or ModEditPackages instead,
            # they stop it ("Scripts are outdated")
            ini += (f"\n[Engine.ScriptPackages]\n+NonNativePackages={MOD}\n+NonNativePackages={HARNESS}\n"
                    f"+NonNativePackages={SCRIPT_TESTS}\n")
            # the editor installs the mods of its mod folders (the SDK's when the list is empty), and the SDK's
            # WOTCCoopCampaign.u is the last build of any checkout
            mods = work / "mods"
            mods.mkdir(exist_ok=True)
            ini += f"\n[Engine.DownloadableContentEnumerator]\n-ModRootDirs=../../XcomGame/Mods/\n+ModRootDirs={mods}\\\n"
            ini += f"\n[{SCRIPT_TESTS}.CoopTemplateTests]\n" + "".join(f"+Names={name}\n" for name in names)
            ini += "".join(f"+Fixtures={f}\n" for f in _fixtures(sdk, REPO / ".build" / "scriptunit" / "fixtures"))
        default_ini.write_text(ini, encoding="utf-8")
        ini_args = [f"-DEFENGINEINI={default_ini}", f"-ENGINEINI={engine_ini}", f"-ABSLOG={log}"]
        loaded = _loaded(script)
        # the SDK lock keeps a build and another run out of the SDK for the whole run; the engine's mutex is closed
        # right after its start (_start_engine), so a lab game start does not wait for the run
        with lock("sdk"):
            start = time.monotonic()
            if templates:
                # -forcelogflush: the log is read while the editor runs
                _run_editor([str(binaries / "XComGame.exe"), "editor", "-unattended", "-nopause", "-nosplash",
                             "-forcelogflush", *ini_args], binaries, log)
            else:
                process = _start_engine([str(binaries / "XComGame.com"), "run", COMMANDLET,
                                         *[f"test={n}" for n in names], "-unattended", "-nopause", *ini_args],
                                        binaries, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                        creationflags=subprocess.CREATE_NO_WINDOW)
                try:
                    process.wait(RUN_SECONDS)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                    raise
            seconds = time.monotonic() - start
        text = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    if f"Caching packages from path {script}:" not in text:
        raise RuntimeError(f"the engine did not load the build's script packages from {script}; see {log}")
    if "Checking DLC installation for" in text:
        raise RuntimeError(f"the editor installed a mod, whose packages are not this checkout's build; see {log}")
    result = parse(text)
    result.log, result.seconds, result.loaded = log, seconds, loaded
    return result


def main(argv: list[str]) -> int:
    templates = "--templates" in argv
    result = run([a for a in argv if a != "--templates"], templates)
    print(f"loaded: {result.loaded}")
    for name, (kind, detail) in result.outcomes.items():
        print(f"{kind} {name}" + (f": {detail}" if detail else ""))
    if not result.finished:
        print(f"ENDED EARLY in {result.running or 'start-up'}:\n{result.error}")
    print(f"{len(result.outcomes)} tests in {result.seconds:.1f} s; log {result.log}")
    return 0 if result.finished and all(kind != "FAIL" for kind, _ in result.outcomes.values()) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
