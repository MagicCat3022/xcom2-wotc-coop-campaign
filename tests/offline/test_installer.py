"""install.ps1 in Windows PowerShell 5.1, the shell players have: a fake Steam library, game folder and settings folder."""

import os
import shutil
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
POWERSHELL = Path(os.environ["SystemRoot"]) / "System32" / "WindowsPowerShell" / "v1.0" / "powershell.exe"


def run(script: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(POWERSHELL), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(script), *args],
        capture_output=True, text=True, timeout=60,
    )


def setup(tmp: Path):
    """A release folder (install.ps1 beside the mod package), Steam with the game in a second library, a settings folder."""
    release = tmp / "release"
    (release / "WOTCCoopCampaign" / "Script").mkdir(parents=True)
    (release / "WOTCCoopCampaign" / "WOTCCoopCampaign.XComMod").write_text("[mod]\n")
    (release / "WOTCCoopCampaign" / "Script" / "WOTCCoopCampaign.u").write_text("new")
    shutil.copy(REPO / "install.ps1", release)
    steam = tmp / "Steam"
    (steam / "steamapps").mkdir(parents=True)
    library = tmp / "Games Library"
    escaped = str(library).replace("\\", "\\\\")
    (steam / "steamapps" / "libraryfolders.vdf").write_text(
        f'"libraryfolders"\n{{\n\t"0"\n\t{{\n\t\t"path"\t\t"{escaped}"\n\t}}\n}}\n')
    game = library / "steamapps" / "common" / "XCOM 2" / "XCom2-WarOfTheChosen"
    (game / "XComGame" / "Mods").mkdir(parents=True)
    config = tmp / "Config"
    config.mkdir()
    (config / "XComModOptions.ini").write_text("[Engine.XComModOptions]\nActiveMods=OtherMod\n\n[Other]\nKey=1\n")
    return release / "install.ps1", steam, game, config


def test_installs_into_steam_library_and_turns_mod_on(tmp_path):
    script, steam, game, config = setup(tmp_path)
    old = game / "XComGame" / "Mods" / "WOTCCoopCampaign"
    (old / "Script").mkdir(parents=True)
    (old / "Script" / "Stale.u").write_text("old")

    result = run(script, "-SteamDir", str(steam), "-ConfigDir", str(config))

    assert result.returncode == 0, result.stderr
    assert (old / "Script" / "WOTCCoopCampaign.u").read_text() == "new"
    assert not (old / "Script" / "Stale.u").exists()
    assert (config / "XComModOptions.ini").read_text().splitlines() == [
        "[Engine.XComModOptions]", "ActiveMods=WOTCCoopCampaign", "ActiveMods=OtherMod", "", "[Other]", "Key=1"]


def test_second_install_keeps_one_active_entry(tmp_path):
    script, steam, game, config = setup(tmp_path)

    run(script, "-SteamDir", str(steam), "-ConfigDir", str(config))
    result = run(script, "-SteamDir", str(steam), "-ConfigDir", str(config))

    assert result.returncode == 0, result.stderr
    assert (config / "XComModOptions.ini").read_text().count("WOTCCoopCampaign") == 1


def test_uninstall_removes_mod_and_entry(tmp_path):
    script, steam, game, config = setup(tmp_path)
    run(script, "-SteamDir", str(steam), "-ConfigDir", str(config))

    result = run(script, "-SteamDir", str(steam), "-ConfigDir", str(config), "-Uninstall")

    assert result.returncode == 0, result.stderr
    assert not (game / "XComGame" / "Mods" / "WOTCCoopCampaign").exists()
    assert (config / "XComModOptions.ini").read_text().splitlines() == [
        "[Engine.XComModOptions]", "ActiveMods=OtherMod", "", "[Other]", "Key=1"]


def test_folder_without_game_is_refused(tmp_path):
    script, steam, game, config = setup(tmp_path)
    before = (config / "XComModOptions.ini").read_text()

    result = run(script, "-GameDir", str(tmp_path / "XCOM 2"), "-ConfigDir", str(config))

    assert result.returncode != 0
    assert "has no XComGame folder" in result.stderr + result.stdout
    assert (config / "XComModOptions.ini").read_text() == before
