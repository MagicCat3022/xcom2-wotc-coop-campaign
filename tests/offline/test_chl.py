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
SUBMODULE = REPO / chl.MAIN.name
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
    # Break: bump the submodule without coopkit.chl's TAG and the builds' sha256, or the other way round.
    described = subprocess.run(["git", "describe", "--tags", "--exact-match"], cwd=SUBMODULE, capture_output=True,
                               text=True, check=True).stdout.strip()
    assert chl.TAG == described == "v{}.{}.{}".format(*pinned_version())


def cache(build: chl.Build) -> Path:
    """A build of the pin in the workspace's cache: its .XComMod, one package and the stamp."""
    folder = build.cached()
    (folder / "Script").mkdir(parents=True)
    (folder / f"{build.name}.XComMod").write_text("[mod]\npublishedFileId=0\n")
    (folder / "Script" / f"{build.name}.u").write_bytes(b"pinned")
    (folder / chl.STAMP).write_text(build.sha256)
    return folder


@pytest.fixture
def lab(tmp_path, monkeypatch):
    """A workspace whose cache holds both builds of the pin."""
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path / "lab"))
    cache(chl.MAIN)
    cache(chl.DLC2)


def test_install_copies_the_pinned_build_once(lab, tmp_path):
    # Break: install copies on every run, or skips a copy that holds another build.
    copy = Copy("A", tmp_path / "XCom2-WarOfTheChosen", 0)
    package = copy.game / "Mods" / chl.MAIN.name / "Script" / f"{chl.MAIN.name}.u"
    chl.install(copy)
    assert package.read_bytes() == b"pinned"
    package.write_bytes(b"left by the last run")
    chl.install(copy)
    assert package.read_bytes() == b"left by the last run"
    (package.parents[1] / chl.STAMP).write_text("another build")
    (package.parent / "stale.u").write_bytes(b"")
    chl.install(copy)
    assert package.read_bytes() == b"pinned"
    assert not (package.parent / "stale.u").exists()


def test_alien_hunters_component_runs_only_with_the_dlc(lab, tmp_path):
    # CHL needs its Alien Hunters component in a game with that DLC, and the component's readme forbids it in a game
    # without; a test of a player without it (Scenario.no_chl_component) leaves it out. Break: install the component in
    # every copy or in none, leave it in a copy without the DLC or in a test's copy without it, or leave it out of the
    # names prepare makes active.
    copy = Copy("A", tmp_path / "XCom2-WarOfTheChosen", 0)
    component = copy.game / "Mods" / chl.DLC2.name
    component.mkdir(parents=True)
    assert chl.install(copy) == [chl.MAIN.name]
    assert not component.exists()
    (copy.game / "DLC" / "DLC_2").mkdir(parents=True)
    (copy.game / "DLC" / "DLC_2" / "DLC_2.XComDLC").write_text("[DLC]\n")
    assert chl.install(copy) == [chl.MAIN.name, chl.DLC2.name]
    assert (component / "Script" / f"{chl.DLC2.name}.u").read_bytes() == b"pinned"
    assert (component / chl.STAMP).read_text() == chl.DLC2.sha256
    assert chl.install(copy, component=False) == [chl.MAIN.name]
    assert not component.exists()


@pytest.mark.parametrize("build", [chl.MAIN, chl.DLC2], ids=lambda b: b.name)
def test_unpack_refuses_another_build(tmp_path, build):
    # Break: unpack takes any archive.
    archive = tmp_path / f"{build.name}.zip"
    with zipfile.ZipFile(archive, "w") as z:
        z.writestr(f"{build.name}/{build.name}.XComMod", "[mod]\npublishedFileId=0\n")
    with pytest.raises(RuntimeError, match="SHA256"):
        build.unpack(archive, tmp_path / "unpacked")
    assert not (tmp_path / "unpacked").exists()
