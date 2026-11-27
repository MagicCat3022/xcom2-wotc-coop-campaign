"""Build the mod package once per source state (tools/build_mod.ps1 serializes builds on the SDK)."""
import hashlib
import subprocess
from pathlib import Path

from coopkit.lab import MOD, FileLock

REPO = Path(__file__).resolve().parent.parent


def source_hash() -> str:
    h = hashlib.sha256()
    for root in (REPO / MOD, REPO / ".scripts"):
        for p in sorted(root.rglob("*")):
            if p.is_file():
                h.update(p.relative_to(REPO).as_posix().encode())
                h.update(p.read_bytes())
    return h.hexdigest()


def build_mod() -> Path:
    """Returns the built package folder (<repo>\\.build\\Mods\\WOTCCoopCampaign)."""
    out = REPO / ".build"
    package = out / "Mods" / MOD
    stamp = out / "source.sha256"
    with FileLock(out / "build.lock"):
        digest = source_hash()
        if package.exists() and stamp.exists() and stamp.read_text() == digest:
            return package
        stamp.unlink(missing_ok=True)
        log = out / "build.log"
        with log.open("w", encoding="utf-8") as f:
            done = subprocess.run(
                ["pwsh", "-NoProfile", "-File", str(REPO / "tools" / "build_mod.ps1"), "-OutDir", str(out / "Mods")],
                # a hidden console, shared by the Windows PowerShell and compiler processes the build starts
                stdout=f, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW,
            )
        if done.returncode != 0:
            tail = log.read_text(encoding="utf-8", errors="replace").splitlines()[-30:]
            raise RuntimeError(f"build failed ({done.returncode}), {log}:\n" + "\n".join(tail))
        stamp.write_text(digest)
        return package
