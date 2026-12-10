"""Build the mod package and the lab harness package once per source state (tools/build_mod.ps1 serializes builds on
the SDK), and pin a lab session to one build of the mod, of its lab harness and of its native DLL (pin)."""
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

from coopkit.lab import HARNESS, MOD, FileLock, lock, workspace

REPO = Path(__file__).resolve().parent.parent
SCRIPT_TESTS = "WOTCCoopScriptTests"
# The build's own scripts: they compile the package and write the build id of the mod's source into it.
BUILD_SCRIPTS = (".scripts", "tools/build_mod.ps1", "tools/build_id.ps1")
# the native DLL's default settings, installed beside the DLL (tools/build_native.ps1 copies the same file)
NATIVE_INI = REPO / "tools" / "native" / "WOTCCoopNative.ini"
# The Community Highlander the build compiles against (.scripts/build.ps1): its script source and the version its build
# writes into that source. A new CHL pin builds the mod and the script tests again.
CHL = "X2WOTCCommunityHighlander"
CHL_SOURCES = (f"{CHL}/{CHL}/Src", f"{CHL}/VERSION.ps1", f"{CHL}/.scripts/update_version.ps1")
# the native DLL's source: what cargo compiles into the DLL, and its default settings
NATIVE_SOURCES = ("tools/native/Cargo.toml", "tools/native/Cargo.lock", "tools/native/src", "tools/native/WOTCCoopNative.ini")
NATIVE_DLL = "WOTCCoopNative.asi"
BUILD_INFO = re.compile(r'const BUILD_ID = "([0-9a-f]{8})";')
PIN_FILE = "pin.json"
# Builds of each package kept in <workspace>\builds, by the hash of their source, for every checkout of this PC: a
# checkout whose source another one built copies that build instead of compiling (a new worktree, a branch switch).
BUILDS_KEPT = 6


def source_hash(roots: tuple[str, ...]) -> str:
    """SHA-256 of the repo files under each root (a folder or a file), by path and content."""
    h = hashlib.sha256()
    for root in roots:
        base = REPO / root
        for p in sorted(base.rglob("*")) if base.is_dir() else [base]:
            if p.is_file():
                h.update(p.relative_to(REPO).as_posix().encode())
                h.update(p.read_bytes())
    return h.hexdigest()


def build_id(source: Path = REPO / MOD) -> str:
    """The build id of a mod source folder, as tools/build_id.ps1 computes it (the id the built mod logs as
    "CoopModCheck: build"): the first 8 hex digits of a SHA-256 over the files' hashes by relative path. A file without
    a NUL byte counts with LF line endings; the .x2proj stays out."""
    files = sorted((p.relative_to(source).as_posix(), p) for p in source.rglob("*") if p.is_file() and p.suffix != ".x2proj")
    manifest = []
    for name, path in files:
        data = path.read_bytes()
        if b"\0" not in data:
            data = data.replace(b"\r\n", b"\n")
        manifest.append(f"{hashlib.sha256(data).hexdigest().upper()} {name}")
    return hashlib.sha256("\n".join(manifest).encode()).hexdigest()[:8]


def _keep(package: Path, cached: Path) -> None:
    """Copies a new build into <workspace>\\builds and deletes the oldest builds of that package past BUILDS_KEPT."""
    with lock("builds"):
        part = cached.with_name(cached.name + ".part")    # a copy cut short stays a part, which nothing reads
        if part.exists():
            shutil.rmtree(part)
        if not cached.exists():
            shutil.copytree(package, part)
            part.rename(cached)
        kept = sorted(cached.parent.glob(f"{package.name}-*"), key=lambda p: p.stat().st_mtime)
        for old in kept[:-BUILDS_KEPT]:
            shutil.rmtree(old)


def _build(package: Path, stamp: Path, log: Path, roots: tuple[str, ...], args: list[str], into: Path | None) -> Path:
    with FileLock(REPO / ".build" / "build.lock"):
        digest = source_hash(roots)
        if not (package.exists() and stamp.exists() and stamp.read_text() == digest):
            stamp.unlink(missing_ok=True)
            cached = workspace() / "builds" / f"{package.name}-{digest[:16]}"
            with lock("builds"):
                hit = cached.exists()
                if hit:
                    if package.exists():
                        shutil.rmtree(package)
                    shutil.copytree(cached, package)
                    os.utime(cached)    # the newest builds stay
            if hit:
                log.write_text(f"copied the build of the same source from {cached}\n", encoding="utf-8")
            else:
                with log.open("w", encoding="utf-8") as f:
                    done = subprocess.run(
                        ["pwsh", "-NoProfile", "-File", str(REPO / "tools" / "build_mod.ps1"), *args],
                        # a hidden console, shared by the Windows PowerShell and compiler processes the build starts
                        stdout=f, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW,
                    )
                if done.returncode != 0:
                    lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
                    errors = [line for line in lines if ": Error," in line]
                    raise RuntimeError(f"build failed ({done.returncode}), {log}:\n" + "\n".join(errors + lines[-30:]))
                _keep(package, cached)
            stamp.write_text(digest)
        if into is None:
            return package
        # under the build lock: a build of this checkout cannot change the package halfway through the copy
        shutil.copytree(package, into / package.name)
        return into / package.name


def build_mod(into: Path | None = None) -> Path:
    """Returns the built package folder (<repo>\\.build\\Mods\\WOTCCoopCampaign), or with `into` its copy there
    (<into>\\WOTCCoopCampaign)."""
    out = REPO / ".build"
    return _build(out / "Mods" / MOD, out / "source.sha256", out / "build.log", (MOD, *BUILD_SCRIPTS, *CHL_SOURCES),
                  ["-OutDir", str(out / "Mods")], into)


def build_harness(into: Path) -> str:
    """Builds the lab harness package against the mod's source when either changed (<repo>\\.build\\LabMods\\
    WOTCCoopLabHarness) and copies it into `into` (<into>\\WOTCCoopLabHarness). Returns the build id of the harness's
    source. A change of the harness alone builds only this package: the mod's build and its build id stay."""
    out = REPO / ".build"
    harness = build_id(REPO / HARNESS)
    _build(out / "LabMods" / HARNESS, out / "harness.sha256", out / "harness.log",
           (HARNESS, MOD, *BUILD_SCRIPTS, *CHL_SOURCES), ["-OutDir", str(out / "LabMods"), "-Harness"], into)
    return harness


def build_script_tests() -> Path:
    """Returns <repo>\\.build\\ScriptMods\\WOTCCoopScriptTests, the script tests compiled with the mod's and the lab
    harness's source. Its Script folder holds every script package the test commandlet loads, copied from the SDK in
    the same build."""
    out = REPO / ".build"
    return _build(out / "ScriptMods" / SCRIPT_TESTS, out / "scripttests.sha256", out / "scripttests.log",
                  (MOD, HARNESS, *BUILD_SCRIPTS, *CHL_SOURCES, "tests/script"),
                  ["-OutDir", str(out / "ScriptMods"), "-ScriptTests"], None)


def native_build() -> str:
    """The build of the native DLL lab runs load, from COOP_NATIVE: "lab" (the default), tools\\native with its cargo
    feature "lab" (the heap check and the net probe besides the player's parts), or "player", the DLL players get
    (tools\\build_native.ps1 and the release zip build the same one)."""
    name = os.environ.get("COOP_NATIVE") or "lab"
    if name not in ("lab", "player"):
        raise ValueError(f"COOP_NATIVE is lab or player, not {name!r}")
    return name


def build_native(into: Path) -> str:
    """Builds the native_build() of the mod's native DLL with cargo (when its source changed) and copies it with its
    default ini into `into` as WOTCCoopNative.asi and WOTCCoopNative.ini. Returns the SHA-256 of the source it was
    built from (NATIVE_SOURCES). Cargo builds into <repo>\\.build\\native-lab for the lab build (tools\\build_native.ps1
    -Lab) and <repo>\\.build\\native for the player build (tools\\build_native.ps1, with the same cargo command)."""
    lab = native_build() == "lab"
    out = REPO / ".build" / ("native-lab" if lab else "native")
    # a lock of the target folder's own, so the DLL's build never waits for a mod build of the checkout
    with FileLock(out.with_suffix(".lock")):
        source = source_hash(NATIVE_SOURCES)
        done = subprocess.run(
            ["cargo", "build", "--release", "--quiet", *(["--features", "lab"] if lab else []),
             "--manifest-path", str(REPO / "tools" / "native" / "Cargo.toml"), "--target-dir", str(out)],
            capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW,
        )
        if done.returncode != 0:
            raise RuntimeError(f"native DLL build failed ({done.returncode}):\n{done.stdout}{done.stderr}")
        into.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(out / "release" / "WOTCCoopNative.dll", into / NATIVE_DLL)
        shutil.copyfile(NATIVE_INI, into / NATIVE_DLL.replace(".asi", ".ini"))
        if source_hash(NATIVE_SOURCES) != source:
            raise RuntimeError(f"{REPO / 'tools' / 'native'} changed during the native DLL build")
    return source


@dataclass(frozen=True)
class Pin:
    """One build of the mod package, of the lab harness package and of the native DLL, copied into a folder of its
    own: the build every run of a lab session loads, whatever a merge, a checkout or a build in the checkout changes
    meanwhile."""
    folder: Path
    build_id: str   # the mod's build id, as the package logs it (CoopBuildInfo.BUILD_ID)
    native: str     # native_build() and the SHA-256 of the DLL's source, "lab:<sha256>"
    code: str       # the hash of the session's lab code (coopkit.labplugin.tree_hash), or ""
    harness: str    # the build id of the lab harness's source (build_id of WOTCCoopLabHarness)

    @property
    def package(self) -> Path:
        return self.folder / MOD

    @property
    def harness_package(self) -> Path:
        return self.folder / HARNESS

    @property
    def dll(self) -> Path:
        """The DLL, with its ini beside it (WOTCCoopNative.ini)."""
        return self.folder / NATIVE_DLL

    @property
    def kind(self) -> str:
        """The native_build() of the DLL: "lab" or "player"."""
        return self.native.split(":")[0]

    @staticmethod
    def load(folder: Path) -> "Pin":
        info = json.loads((folder / PIN_FILE).read_text(encoding="utf-8"))
        return Pin(folder, info["build"], info["native"], info["code"], info["harness"])


def pin(folder: Path, code: str = "") -> Pin:
    """Builds the mod, its lab harness and the native DLL of this checkout when their source changed and copies them
    into `folder` (a new folder), with pin.json, which Pin.load reads: the build id the copied package carries, the
    harness's source id, native_build() and the native source's hash, and `code`; also the DLL's SHA-256, the process
    and the time, which the session's end lines name."""
    mod_source = source_hash((MOD,))
    package = build_mod(folder)
    harness = build_harness(folder)
    # the harness is compiled against the mod's source: both builds must be of the same source
    if source_hash((MOD,)) != mod_source:
        raise RuntimeError(f"{REPO / MOD} changed between the mod's build and the lab harness's build")
    native = f"{native_build()}:{build_native(folder)}"
    info = package / "Src" / MOD / "Classes" / "CoopBuildInfo.uc"
    mod_id = BUILD_INFO.search(info.read_text(encoding="utf-8")).group(1)
    dll = hashlib.sha256((folder / NATIVE_DLL).read_bytes()).hexdigest()
    (folder / PIN_FILE).write_text(json.dumps({"build": mod_id, "harness": harness, "native": native, "code": code,
                                               "dll": dll, "pid": os.getpid(),
                                               "at": f"{datetime.now():%Y-%m-%d %H:%M:%S}"}),
                                   encoding="utf-8")
    return Pin(folder, mod_id, native, code, harness)


@contextmanager
def pinned() -> Iterator[Pin]:
    """A pin of this checkout's build in a folder of its own under <workspace>\\pins, for a run outside a pytest
    session; the folder goes at the end."""
    (workspace() / "pins").mkdir(parents=True, exist_ok=True)
    folder = Path(tempfile.mkdtemp(prefix="run-", dir=workspace() / "pins"))
    try:
        yield pin(folder)
    finally:
        shutil.rmtree(folder)
