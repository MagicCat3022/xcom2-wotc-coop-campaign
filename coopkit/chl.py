"""The Community Highlander (CHL) in the lab's game copies. The mod refuses to host or join without it
(CoopRequirements), so every copy runs it, as every player does.

Players run the Workshop item 1134256495. The lab runs the same build: the GitHub release asset of the pinned tag. For
v1.32.0 the asset and the Workshop item are one upload (checked 2026-12-08: the item's file size, 23,414,503 bytes,
is the asset's unpacked size, and the asset's .XComMod names publishedFileId 1134256495). The pin is the tag of the
submodule X2WOTCCommunityHighlander, which the mod compiles against; a new pin needs a new SHA256 here.

The build is unpacked once into <workspace>\\chl\\<tag>, and each run's prepare (coopkit.game.prepare) copies it into the
copy's XComGame\\Mods when the copy holds another build or none.

  uv run python -m coopkit.chl fetch     # download, check and unpack the pinned build (prepare does it when missing)
"""
import hashlib
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

from coopkit.lab import Copy, lock, workspace

NAME = "X2WOTCCommunityHighlander"
TAG = "v1.32.0"
URL = f"https://github.com/X2CommunityCore/{NAME}/releases/download/{TAG}/{NAME}.zip"
SHA256 = "5d75e157be3787a00dc66781cd0de22dc91e50fe47eff76f5c008336edbfd41d"
# the file in an installed copy that names the build it holds
STAMP = "coopkit-chl.sha256"


def cached() -> Path:
    """The unpacked pinned build: <workspace>\\chl\\<tag>\\X2WOTCCommunityHighlander."""
    return workspace() / "chl" / TAG / NAME


def unpack(archive: Path, into: Path) -> Path:
    """Checks the archive against SHA256 and unpacks its mod folder into into\\X2WOTCCommunityHighlander."""
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    if digest != SHA256:
        raise RuntimeError(f"{archive}: SHA256 {digest}, the pin {TAG} is {SHA256}")
    with zipfile.ZipFile(archive) as z:
        z.extractall(into)
    folder = into / NAME
    if not (folder / f"{NAME}.XComMod").exists():
        raise RuntimeError(f"{archive} holds no {NAME}\\{NAME}.XComMod")
    (folder / STAMP).write_text(SHA256)
    return folder


def fetch() -> Path:
    """The cached build; downloads and unpacks it first when the workspace has none. One process at a time."""
    target = cached()
    with lock("chl"):
        if (target / STAMP).exists():
            return target
        target.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
            archive = Path(tmp) / f"{NAME}.zip"
            with urllib.request.urlopen(URL, timeout=120) as response, archive.open("wb") as out:
                shutil.copyfileobj(response, out)
            folder = unpack(archive, Path(tmp) / "unpacked")
            shutil.rmtree(target, ignore_errors=True)
            folder.rename(target)
    return target


def install(copy: Copy) -> None:
    """Puts the pinned build into the copy's XComGame\\Mods\\X2WOTCCommunityHighlander, unless the copy has it."""
    installed = copy.game / "Mods" / NAME
    stamp = installed / STAMP
    if stamp.exists() and stamp.read_text() == SHA256:
        return
    source = fetch()
    if installed.exists():
        shutil.rmtree(installed)
    shutil.copytree(source, installed)


if __name__ == "__main__":
    if sys.argv[1:] != ["fetch"]:
        sys.exit(__doc__)
    print(fetch())
