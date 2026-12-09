"""Saved campaigns kept between runs (fixtures), so a test can start from a long campaign without playing it again.

A fixture is one save file in <workspace>\\fixtures\\<name>\\ with fixture.json beside it. A test stores one from a run
that passed (`store`); a scenario names it (Scenario(fixtures={"A": name})) and the runner installs it in that copy's
SaveData before the launch. The harness then loads it by its file name (`@loadfile {fixture}`): the engine's save IDs
are positions in the SaveData folder's name order, so a number picked before the list changes can name another file.

By hand:
    uv run python -m coopkit.fixtures list
    uv run python -m coopkit.fixtures install <name> <copy>    (copy: test-install, test-install-b, ...)
    uv run python -m coopkit.fixtures refresh <name>           (fingerprint of the current build, after a format change)
"""
import json
import re
import shutil
import struct
import subprocess
import sys
from datetime import datetime
from pathlib import Path

from coopkit.awake import keep_awake
from coopkit.build import REPO, pinned
from coopkit.lab import MOD, PAIRS, lock, workspace

INFO = "fixture.json"
SAVE_LINE = re.compile(r"CoopHarness: save slot=(\d+) frames=(\d+) fp=(\S+)")
SAVE_DONE = re.compile(r"CoopHarness: save done slot=(\d+) ok=true")
FP_FORMAT = re.compile(r"^const FORMAT = (\d+);", re.M)


def fp_format() -> int:
    """The fingerprint format of the mod source (CoopFingerprint.FORMAT): a fixture's fingerprint is comparable with
    the fingerprints of a build only when both have the same format."""
    source = REPO / MOD / "Src" / MOD / "Classes" / "CoopFingerprint.uc"
    return int(FP_FORMAT.search(source.read_text(encoding="utf-8")).group(1))


def root() -> Path:
    return workspace() / "fixtures"


def installed_name(name: str) -> str:
    """The file name a fixture gets in a copy's SaveData."""
    return f"save_Fixture {name}"


def header_save_id(path: Path) -> int:
    """SaveGameHeader.SaveID as written: the slot the save was made in (VersionNumber, HeaderSize, HeaderCRC,
    UncompressedSize and GameNum come first)."""
    with path.open("rb") as f:
        return struct.unpack("<6i", f.read(24))[5]


def run_saves(outdir: Path, tag: str) -> Path:
    """The folder of a run's folder that holds the saves copy `tag` made in the run (game.keep_saves)."""
    return outdir / f"{tag}-SaveData"


def saved_file(saves: Path, slot: int, since: float) -> Path:
    """The save file written in `slot` at or after `since` (a timestamp) in this saves folder (a copy's SaveData, or a
    run's run_saves)."""
    found = [p for p in saves.glob("save_*") if p.stat().st_mtime >= since and header_save_id(p) == slot]
    if not found:
        raise FileNotFoundError(f"{saves}: no save in slot {slot} written since {datetime.fromtimestamp(since)}")
    return max(found, key=lambda p: p.stat().st_mtime)


def load(name: str) -> dict | None:
    """The fixture's fixture.json, or None when there is no such fixture."""
    info = root() / name / INFO
    return json.loads(info.read_text(encoding="utf-8")) if info.exists() else None


def store(result, tag: str, name: str, meta: dict) -> Path:
    """Keep the last save copy `tag` made in this run as fixture `name` (it replaces an older one). meta: what the
    test knows about the campaign (missions, history_kb); the save's frames and fingerprint, the git commit, the
    mod build and the date are added."""
    log = result.logs[tag]
    saves = SAVE_LINE.findall(log)
    if not saves or not SAVE_DONE.search(log):
        raise RuntimeError(f"{result.outdir}: copy {tag} made no save")
    slot, frames, fp = saves[-1]
    since = result.outdir.stat().st_ctime
    save = saved_file(run_saves(result.outdir, tag), int(slot), since)
    git = lambda *args: subprocess.run(["git", *args], cwd=REPO, capture_output=True, text=True, check=True).stdout.strip()
    info = {
        **meta,
        "frames": int(frames),
        "fp": fp,
        "fp_format": fp_format(),
        "file": save.name,
        "run": result.outdir.name,
        "commit": git("rev-parse", "HEAD") + ("-dirty" if git("status", "--porcelain") else ""),
        "build": (REPO / ".build" / "source.sha256").read_text().strip(),
        "date": datetime.now().isoformat(timespec="seconds"),
    }
    folder = root() / name
    staging = root() / f".{name}.new"
    shutil.rmtree(staging, ignore_errors=True)
    staging.mkdir(parents=True)
    shutil.copyfile(save, staging / save.name)
    (staging / INFO).write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
    shutil.rmtree(folder, ignore_errors=True)
    staging.rename(folder)
    return folder


def install(game: Path, name: str) -> str:
    """Put fixture `name` in the SaveData of this XComGame folder; returns its file name there (for @loadfile)."""
    info = load(name)
    if info is None:
        raise FileNotFoundError(f"no fixture {name} in {root()}")
    target = game / "SaveData" / installed_name(name)
    target.parent.mkdir(parents=True, exist_ok=True)
    target.unlink(missing_ok=True)    # a new file, never a write through a hard link
    shutil.copyfile(root() / name / info["file"], target)
    return target.name


def refresh(name: str) -> str:
    """Load fixture `name` on one copy with the current build and keep the fingerprint the host logs right after the
    load as the fixture's fingerprint, with the current format. Returns the new fingerprint."""
    from coopkit.runner import Scenario, run    # runner imports this module

    info = load(name)
    if info is None:
        raise FileNotFoundError(f"no fixture {name} in {root()}")
    with keep_awake(), pinned() as pin:
        result = run(f"refresh-{name}", pin, Scenario(
            {"A": ["1|@port {port}", "2|@loadfile {fixture}", "1|@waitstrategy", "1|@histinfo"]},
            fixtures={"A": name}, timeout=900))
    result.check()
    fp = result.events("A", "hist")[0]["fp"]
    info.update(fp=fp, fp_format=fp_format(), fp_run=result.outdir.name)
    staging = root() / name / f".{INFO}.new"    # a test reading the fixture meanwhile sees the old file or the new one
    staging.write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
    staging.replace(root() / name / INFO)
    return fp


def _copy_game(copy: str) -> tuple[Path, int]:
    """A copy's folder name -> its XComGame folder and its pair."""
    for pair, dirs in enumerate(PAIRS):
        if copy in dirs:
            return workspace() / copy / "XCom2-WarOfTheChosen" / "XComGame", pair
    raise SystemExit(f"unknown copy {copy}; one of {', '.join(d for dirs in PAIRS for d in dirs)}")


def main(argv: list[str]) -> None:
    if argv[:1] == ["list"]:
        folders = sorted(p.parent for p in root().glob(f"*/{INFO}")) if root().exists() else []
        if not folders:
            print(f"no fixtures in {root()}")
        for folder in folders:
            info = load(folder.name)
            print(f"{folder.name}: {info.get('missions', '?')} missions, history {info.get('history_kb', '?')} KB, "
                  f"{info['frames']} frames, fp {info['fp']} (format {info.get('fp_format', 1)}), {info['date']}, "
                  f"commit {info['commit'][:12]}, run {info['run']}")
    elif argv[:1] == ["install"] and len(argv) == 3:
        game, pair = _copy_game(argv[2])
        with lock(f"pair-{pair}"):
            print(f"{argv[1]} -> {game / 'SaveData' / install(game, argv[1])}; load it with @loadfile")
    elif argv[:1] == ["refresh"] and len(argv) == 2:
        print(f"{argv[1]}: fp {refresh(argv[1])} (format {fp_format()})")
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
