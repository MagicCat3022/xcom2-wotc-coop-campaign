"""The Community Highlander (CHL) in the lab's game copies. The mod refuses to host or join without it
(CoopRequirements), so every copy runs it, as every player does.

Players run the Workshop item 1134256495. The lab runs the same build: the GitHub release asset of the pinned tag. For
v1.32.0 the asset and the Workshop item are one upload (checked 2026-12-08: the item's file size, 23,414,503 bytes,
is the asset's unpacked size, and the asset's .XComMod names publishedFileId 1134256495). The pin is the tag of the
submodule X2WOTCCommunityHighlander, which the mod compiles against; a new pin needs a new SHA256 here.

A game with the Alien Hunters DLC (XComGame\\DLC\\DLC_2) also needs CHL's Alien Hunters component, the mod
DLC2CommunityHighlander (Workshop item 2534737016, "[WOTC] Alien Hunters Community Highlander"). Without it CHL logs
"DLC_2 -- NOT LOADED - REQUIRED" and raises its own dialog on the main menu, over any screen the mod pushes there
(run 20261209-012359-test_joinrefused_dialog-nb8ny00f). The release of the same tag carries it as a second asset; for
v1.32.0 that asset is the Workshop item's upload too (checked 2026-12-09: the item's file size, 2,216,365 bytes, is the
asset's unpacked size, and the asset's PublishedFileId.ID names 2534737016). Each copy with the DLC runs it.

Each build is unpacked once into <workspace>\\chl\\<tag>\\<name>, and each run's prepare (coopkit.game.prepare)
copies it into the copy's XComGame\\Mods when the copy holds another build or none.

  uv run python -m coopkit.chl fetch     # download, check and unpack the pinned builds (prepare does it when missing)
"""
import hashlib
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from dataclasses import dataclass
from pathlib import Path

from coopkit.lab import Copy, lock, workspace

TAG = "v1.32.0"
# the file in an installed copy that names the build it holds
STAMP = "coopkit-chl.sha256"


@dataclass(frozen=True)
class Build:
    """A mod of CHL's release TAG: the asset <name>.zip holds the folder <name> with <name>.XComMod."""
    name: str
    sha256: str

    @property
    def url(self) -> str:
        return f"https://github.com/X2CommunityCore/X2WOTCCommunityHighlander/releases/download/{TAG}/{self.name}.zip"

    def cached(self) -> Path:
        """The unpacked pinned build: <workspace>\\chl\\<tag>\\<name>."""
        return workspace() / "chl" / TAG / self.name

    def unpack(self, archive: Path, into: Path) -> Path:
        """Checks the archive against sha256 and unpacks its mod folder into into\\<name>."""
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
        if digest != self.sha256:
            raise RuntimeError(f"{archive}: SHA256 {digest}, the pin {TAG} is {self.sha256}")
        with zipfile.ZipFile(archive) as z:
            z.extractall(into)
        folder = into / self.name
        if not (folder / f"{self.name}.XComMod").exists():
            raise RuntimeError(f"{archive} holds no {self.name}\\{self.name}.XComMod")
        (folder / STAMP).write_text(self.sha256)
        return folder

    def fetch(self) -> Path:
        """The cached build; downloads and unpacks it first when the workspace has none. One process at a time."""
        target = self.cached()
        with lock("chl"):
            if (target / STAMP).exists():
                return target
            target.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(dir=target.parent) as tmp:
                archive = Path(tmp) / f"{self.name}.zip"
                with urllib.request.urlopen(self.url, timeout=120) as response, archive.open("wb") as out:
                    shutil.copyfileobj(response, out)
                folder = self.unpack(archive, Path(tmp) / "unpacked")
                shutil.rmtree(target, ignore_errors=True)
                folder.rename(target)
        return target

    def install(self, copy: Copy) -> None:
        """Puts the pinned build into the copy's XComGame\\Mods\\<name>, unless the copy has it."""
        installed = copy.game / "Mods" / self.name
        stamp = installed / STAMP
        if stamp.exists() and stamp.read_text() == self.sha256:
            return
        source = self.fetch()
        if installed.exists():
            shutil.rmtree(installed)
        shutil.copytree(source, installed)


MAIN = Build("X2WOTCCommunityHighlander", "5d75e157be3787a00dc66781cd0de22dc91e50fe47eff76f5c008336edbfd41d")
DLC2 = Build("DLC2CommunityHighlander", "23393ccabaaaf0c9f3c658983d20787bacb7fef4cf137a176cfbb7818aadf3ee")


def alien_hunters(copy: Copy) -> bool:
    """The copy has the Alien Hunters DLC, as the game's "Checking DLC installation" lines find it."""
    return (copy.game / "DLC" / "DLC_2" / "DLC_2.XComDLC").exists()


def install(copy: Copy, component: bool = True) -> list[str]:
    """Installs CHL, and its Alien Hunters component when the copy has that DLC, and removes the component from a copy
    without it (its readme: the component breaks a game without the DLC). component=False leaves the component out of
    a copy with the DLC too, as a player who did not install it has. Returns the names of the mods it installed, for
    the copy's active mods."""
    MAIN.install(copy)
    if not (component and alien_hunters(copy)):
        shutil.rmtree(copy.game / "Mods" / DLC2.name, ignore_errors=True)
        return [MAIN.name]
    DLC2.install(copy)
    return [MAIN.name, DLC2.name]


if __name__ == "__main__":
    if sys.argv[1:] != ["fetch"]:
        sys.exit(__doc__)
    for build in (MAIN, DLC2):
        print(build.fetch())
