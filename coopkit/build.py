"""Build the mod package once per source state (tools/build_mod.ps1 serializes builds on the SDK)."""
import hashlib
import os
import subprocess
from pathlib import Path

from coopkit.lab import MOD, FileLock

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


def _build(package: Path, stamp: Path, log: Path, roots: tuple[str, ...], args: list[str]) -> Path:
    with FileLock(REPO / ".build" / "build.lock"):
        digest = source_hash(roots)
        if package.exists() and stamp.exists() and stamp.read_text() == digest:
            return package
        stamp.unlink(missing_ok=True)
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
        stamp.write_text(digest)
        return package


def build_mod() -> Path:
    """Returns the built package folder (<repo>\\.build\\Mods\\WOTCCoopCampaign)."""
    out = REPO / ".build"
    return _build(out / "Mods" / MOD, out / "source.sha256", out / "build.log", (MOD, *BUILD_SCRIPTS, *CHL_SOURCES),
                  ["-OutDir", str(out / "Mods")])


def build_script_tests() -> Path:
    """Returns <repo>\\.build\\ScriptMods\\WOTCCoopScriptTests, the script tests compiled with the mod's source. Its
    Script folder holds every script package the test commandlet loads, copied from the SDK in the same build."""
    out = REPO / ".build"
    return _build(out / "ScriptMods" / SCRIPT_TESTS, out / "scripttests.sha256", out / "scripttests.log",
                  (MOD, *BUILD_SCRIPTS, *CHL_SOURCES, "tests/script"), ["-OutDir", str(out / "ScriptMods"), "-ScriptTests"])


def native_build() -> str:
    """The build of the native DLL lab runs load, from COOP_NATIVE: "lab" (the default), tools\\native with its cargo
    feature "lab" (the heap check and the net probe besides the player's parts), or "player", the DLL players get
    (tools\\build_native.ps1 and the release zip build the same one)."""
    name = os.environ.get("COOP_NATIVE") or "lab"
    if name not in ("lab", "player"):
        raise ValueError(f"COOP_NATIVE is lab or player, not {name!r}")
    return name


def build_native() -> Path:
    """Returns <repo>\\.build\\<target>\\release\\WOTCCoopNative.dll, the native_build() of the mod's native DLL, built
    with cargo when its source changed: target native-lab for the lab build (tools\\build_native.ps1 -Lab), native for
    the player build (tools\\build_native.ps1, with the same cargo command)."""
    lab = native_build() == "lab"
    out = REPO / ".build" / ("native-lab" if lab else "native")
    with FileLock(REPO / ".build" / "build.lock"):
        done = subprocess.run(
            ["cargo", "build", "--release", "--quiet", *(["--features", "lab"] if lab else []),
             "--manifest-path", str(REPO / "tools" / "native" / "Cargo.toml"), "--target-dir", str(out)],
            capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW,
        )
    if done.returncode != 0:
        raise RuntimeError(f"native DLL build failed ({done.returncode}):\n{done.stdout}{done.stderr}")
    return out / "release" / "WOTCCoopNative.dll"
