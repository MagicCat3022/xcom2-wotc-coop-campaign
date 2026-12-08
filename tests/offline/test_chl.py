"""The Community Highlander pin: the submodule the mod compiles against, the version the mod's check asks for
(CoopChl), and the build the lab installs into its copies (coopkit.chl).

Every test names its break: the change that turns it red.
"""
import re
import subprocess
import zipfile
from pathlib import Path

import pytest

from coopkit import chl
from coopkit.lab import Copy

REPO = Path(__file__).resolve().parents[2]
SUBMODULE = REPO / chl.NAME
COOP_CHL = REPO / "WOTCCoopCampaign" / "Src" / "WOTCCoopCampaign" / "Classes" / "CoopChl.uc"


def pinned_version() -> tuple[int, int, int]:
    """The version the submodule's build writes into CHL (VERSION.ps1)."""
    text = (SUBMODULE / "VERSION.ps1").read_text(encoding="utf-8")
    return tuple(int(re.search(rf"{part}Version = (\d+);", text).group(1)) for part in ("Major", "Minor", "Patch"))


def test_the_check_asks_for_the_pinned_version():
    # The mod compiles against the pinned CHL, so a player's CHL must be that version or later. Break: bump the
    # submodule without CoopChl's MIN_ constants, or the other way round.
    text = COOP_CHL.read_text(encoding="utf-8")
    asked = tuple(int(re.search(rf"const MIN_{part} = (\d+);", text).group(1)) for part in ("MAJOR", "MINOR", "PATCH"))
    assert asked == pinned_version()


def test_the_lab_installs_the_pinned_tag():
    # Break: bump the submodule without coopkit.chl's TAG and SHA256, or the other way round.
    described = subprocess.run(["git", "describe", "--tags", "--exact-match"], cwd=SUBMODULE, capture_output=True,
                               text=True, check=True).stdout.strip()
    assert chl.TAG == described == "v{}.{}.{}".format(*pinned_version())


@pytest.fixture
def lab(tmp_path, monkeypatch) -> Path:
    """A workspace whose cache holds a build of the pin: its .XComMod, one package and the stamp."""
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path / "lab"))
    build = chl.cached()
    (build / "CookedPCConsole").mkdir(parents=True)
    (build / f"{chl.NAME}.XComMod").write_text("[mod]\npublishedFileId=1134256495\n")
    (build / "CookedPCConsole" / "XComGame.upk").write_bytes(b"pinned")
    (build / chl.STAMP).write_text(chl.SHA256)
    return build


def test_install_copies_the_pinned_build_once(lab, tmp_path):
    # Break: install copies on every run, or skips a copy that holds another build.
    copy = Copy("A", tmp_path / "XCom2-WarOfTheChosen", 0)
    installed = copy.game / "Mods" / chl.NAME
    chl.install(copy)
    assert (installed / "CookedPCConsole" / "XComGame.upk").read_bytes() == b"pinned"
    (installed / "CookedPCConsole" / "XComGame.upk").write_bytes(b"left by the last run")
    chl.install(copy)
    assert (installed / "CookedPCConsole" / "XComGame.upk").read_bytes() == b"left by the last run"
    (installed / chl.STAMP).write_text("another build")
    (installed / "stale.upk").write_bytes(b"")
    chl.install(copy)
    assert (installed / "CookedPCConsole" / "XComGame.upk").read_bytes() == b"pinned"
    assert not (installed / "stale.upk").exists()


def test_unpack_refuses_another_build(tmp_path):
    # Break: unpack takes any archive.
    archive = tmp_path / "X2WOTCCommunityHighlander.zip"
    with zipfile.ZipFile(archive, "w") as z:
        z.writestr(f"{chl.NAME}/{chl.NAME}.XComMod", "[mod]\npublishedFileId=1134256495\n")
    with pytest.raises(RuntimeError, match="SHA256"):
        chl.unpack(archive, tmp_path / "unpacked")
    assert not (tmp_path / "unpacked").exists()
