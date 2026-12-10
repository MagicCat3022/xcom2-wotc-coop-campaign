"""install.ps1 in Windows PowerShell 5.1, the shell players have: a fake release, Steam library, game folder and settings
folder. The release carries the native DLL (Native\\), its pins and SHA256SUMS.txt; the game folder has the pinned
XCom2.exe and the Community Highlander in its Mods folder. Each test points the Smart App Control read at its own
HKCU key (WOTCCOOP_SAC_KEY).

Every test names its break: the change to install.ps1 that turns it red.
"""

import hashlib
import json
import os
import shutil
import subprocess
import uuid
import winreg
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
POWERSHELL = Path(os.environ["SystemRoot"]) / "System32" / "WindowsPowerShell" / "v1.0" / "powershell.exe"
EXE = b"MZ fake XCom2.exe"
UAL = b"MZ fake loader InitializeASI"
NATIVE = ["Binaries/Win64/scripts/WOTCCoopNative.asi", "Binaries/Win64/scripts/WOTCCoopNative.ini"]
UAL_FILES = ["Binaries/Win64/dinput8.dll", "Binaries/Win64/UltimateASILoader-LICENSE.txt"]


class Setup:
    def __init__(self, tmp: Path, sac_key: str):
        self.tmp = tmp
        self.sac_key = sac_key
        self.release = tmp / "release"
        mod = self.release / "WOTCCoopCampaign"
        (mod / "Script").mkdir(parents=True)
        (mod / "WOTCCoopCampaign.XComMod").write_text("[mod]\n")
        (mod / "Script" / "WOTCCoopCampaign.u").write_text("new")
        native = self.release / "Native"
        native.mkdir()
        (native / "WOTCCoopNative.asi").write_bytes(b"MZ native")
        (native / "WOTCCoopNative.ini").write_text("[Native]\nEnabled=1\n")
        (native / "dinput8.dll").write_bytes(UAL)
        (native / "UltimateASILoader-LICENSE.txt").write_text("MIT License\n")
        pins = {"exe": [{"name": "steam-test", "sha256": hashlib.sha256(EXE).hexdigest(), "size": len(EXE),
                         "timestamp": "0x0"}], "ual": {}}
        (native / "native_pins.json").write_text(json.dumps(pins))
        shutil.copy(REPO / "install.ps1", self.release)
        self.write_sums()
        self.steam = tmp / "Steam"
        (self.steam / "steamapps").mkdir(parents=True)
        self.library = tmp / "Games Library"
        escaped = str(self.library).replace("\\", "\\\\")
        (self.steam / "steamapps" / "libraryfolders.vdf").write_text(
            f'"libraryfolders"\n{{\n\t"0"\n\t{{\n\t\t"path"\t\t"{escaped}"\n\t}}\n}}\n')
        self.game = self.library / "steamapps" / "common" / "XCOM 2" / "XCom2-WarOfTheChosen"
        (self.game / "XComGame" / "Mods").mkdir(parents=True)
        self.bin = self.game / "Binaries" / "Win64"
        self.bin.mkdir(parents=True)
        (self.bin / "XCom2.exe").write_bytes(EXE)
        (self.bin / "bink2w64.dll").write_bytes(b"MZ the game's own bink")
        chl = self.game / "XComGame" / "Mods" / "X2WOTCCommunityHighlander"
        chl.mkdir()
        (chl / "X2WOTCCommunityHighlander.XComMod").write_text("[mod]\n")
        self.workshop = self.library / "steamapps" / "workshop" / "content" / "268500"
        self.config = tmp / "Config"
        self.config.mkdir()
        (self.config / "XComModOptions.ini").write_text("[Engine.XComModOptions]\nActiveMods=OtherMod\n\n[Other]\nKey=1\n")

    def write_sums(self):
        lines = []
        for path in sorted(self.release.rglob("*")):
            if path.is_file() and path.name != "SHA256SUMS.txt":
                lines.append(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(self.release).as_posix()}")
        (self.release / "SHA256SUMS.txt").write_text("\n".join(lines) + "\n")

    def run(self, *args: str) -> subprocess.CompletedProcess:
        env = dict(os.environ, WOTCCOOP_SAC_KEY=self.sac_key)
        result = subprocess.run(
            [str(POWERSHELL), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(self.release / "install.ps1"),
             "-SteamDir", str(self.steam), "-ConfigDir", str(self.config), *args],
            capture_output=True, text=True, timeout=60, env=env,
        )
        result.output = result.stdout + result.stderr
        return result

    def game_files(self) -> set[str]:
        return {p.relative_to(self.game).as_posix() for p in self.game.rglob("*") if p.is_file()}


@pytest.fixture
def s(tmp_path):
    sub = rf"Software\WOTCCoopInstallerTest\{uuid.uuid4().hex}"
    winreg.CreateKey(winreg.HKEY_CURRENT_USER, sub).Close()
    try:
        yield Setup(tmp_path, "HKCU:\\" + sub)
    finally:
        winreg.DeleteKey(winreg.HKEY_CURRENT_USER, sub)


def set_sac(s: Setup, state: int):
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, s.sac_key.removeprefix("HKCU:\\"), 0, winreg.KEY_SET_VALUE) as key:
        winreg.SetValueEx(key, "VerifiedAndReputablePolicyState", 0, winreg.REG_DWORD, state)


def assert_refused(s: Setup, result, text: str, before: set[str]):
    """Stopped with the message, wrote nothing in the game folder and left the mod off."""
    assert result.returncode != 0
    assert text in result.output
    assert s.game_files() == before
    assert "WOTCCoopCampaign" not in (s.config / "XComModOptions.ini").read_text()


def test_installs_mod_dll_and_loader_and_turns_mod_on(s):
    """Break: drop the UAL copy, or the .asi copy into Binaries\\Win64\\scripts, or the line that says where the kept
    co-op logs are."""
    old = s.game / "XComGame" / "Mods" / "WOTCCoopCampaign"
    (old / "Script").mkdir(parents=True)
    (old / "Script" / "Stale.u").write_text("old")

    result = s.run()

    assert result.returncode == 0, result.output
    assert (old / "Script" / "WOTCCoopCampaign.u").read_text() == "new"
    assert not (old / "Script" / "Stale.u").exists()
    assert (s.bin / "scripts" / "WOTCCoopNative.asi").read_bytes() == b"MZ native"
    assert (s.bin / "dinput8.dll").read_bytes() == UAL
    assert (s.config / "XComModOptions.ini").read_text().splitlines() == [
        "[Engine.XComModOptions]", "ActiveMods=WOTCCoopCampaign", "ActiveMods=OtherMod", "", "[Other]", "Key=1"]
    manifest = json.loads((s.game / "WOTCCoopCampaign.install.json").read_text())
    assert {f.replace("\\", "/") for f in manifest["files"]} == {
        "XComGame/Mods/WOTCCoopCampaign/WOTCCoopCampaign.XComMod", "XComGame/Mods/WOTCCoopCampaign/Script/WOTCCoopCampaign.u",
        *NATIVE, *UAL_FILES}
    assert f"co-op games in {s.config.parent / 'CoopLogs'}." in result.stdout.replace("\n", "")
    assert "In Steam, choose Play > Open Original Mod Launcher" in result.stdout
    assert "Open New Mod Launcher can omit this local install." in result.stdout


def test_second_install_keeps_one_active_entry_and_its_loader(s):
    """Break: drop the manifest check that counts the installer's own dinput8.dll as its own (the second run then
    stops at a UAL it takes for another mod's and never refreshes it)."""
    s.run()
    (s.release / "Native" / "dinput8.dll").write_bytes(UAL + b" v2")
    s.write_sums()

    result = s.run()

    assert result.returncode == 0, result.output
    assert (s.config / "XComModOptions.ini").read_text().count("WOTCCoopCampaign") == 1
    assert (s.bin / "dinput8.dll").read_bytes() == UAL + b" v2"
    manifest = json.loads((s.game / "WOTCCoopCampaign.install.json").read_text())
    assert manifest["ual"]["sha256"] == hashlib.sha256(UAL + b" v2").hexdigest()


def test_existing_loader_under_another_name_is_used(s):
    """X2Access-style UAL as version.dll: no dinput8.dll is added, the manifest names no UAL.
    Break: probe dinput8.dll alone."""
    (s.bin / "version.dll").write_bytes(UAL)

    result = s.run()

    assert result.returncode == 0, result.output
    assert not (s.bin / "dinput8.dll").exists()
    assert "already in" in result.output and "version.dll" in result.output
    assert (s.bin / "scripts" / "WOTCCoopNative.asi").exists()
    manifest = json.loads((s.game / "WOTCCoopCampaign.install.json").read_text())
    assert manifest["ual"] is None
    assert not any("dinput8" in f for f in manifest["files"])


def test_other_programs_dinput8_is_refused(s):
    """A dinput8.dll that is not UAL. Break: treat any dinput8.dll as a loader."""
    (s.bin / "dinput8.dll").write_bytes(b"MZ some other proxy")
    before = s.game_files()

    result = s.run()

    assert_refused(s, result, "is not Ultimate ASI Loader", before)


def test_unknown_exe_is_refused(s):
    """Break: skip Assert-GameExe, or compare the size alone."""
    (s.bin / "XCom2.exe").write_bytes(EXE[:-1] + b"!")
    before = s.game_files()

    result = s.run()

    assert_refused(s, result, "This version of XCOM 2 is not supported", before)


def test_smart_app_control_on_is_refused(s):
    """Break: test the state for 2 (evaluation) instead of 1, or skip the read."""
    set_sac(s, 1)
    before = s.game_files()

    result = s.run()

    assert_refused(s, result, "Smart App Control is on", before)


def test_reinstall_drops_own_loader_when_another_mod_brings_one(s):
    """Another mod added UAL as version.dll and its plugin after the first install: the next install removes its own
    dinput8.dll, so one loader loads each plugin once. Break: keep the own UAL for the other plugin
    (pass $false as Remove-Installed's $otherLoader)."""
    s.run()
    (s.bin / "version.dll").write_bytes(UAL)
    (s.bin / "scripts" / "X2Access.asi").write_bytes(b"MZ another plugin")

    result = s.run()

    assert result.returncode == 0, result.output
    assert not (s.bin / "dinput8.dll").exists()
    assert not (s.bin / "UltimateASILoader-LICENSE.txt").exists()
    assert (s.bin / "version.dll").exists() and (s.bin / "scripts" / "X2Access.asi").exists()


def test_smart_app_control_evaluation_installs_with_a_warning(s):
    """Evaluation mode does not block DLLs. Break: refuse any state but 0."""
    set_sac(s, 2)

    result = s.run()

    assert result.returncode == 0, result.output
    assert "evaluation mode" in result.output
    assert (s.bin / "scripts" / "WOTCCoopNative.asi").exists()


def test_workshop_copy_is_refused(s):
    """Break: look for the Workshop copy under another DLCName, or after the copy."""
    item = s.workshop / "3333333333"
    item.mkdir(parents=True)
    (item / "WOTCCoopCampaign.XComMod").write_text("[mod]\n")
    before = s.game_files()

    result = s.run()

    assert_refused(s, result, "also installed from the Steam Workshop", before)


def test_missing_highlander_is_refused(s):
    """Break: skip the Mods folder or the Workshop in the search, or drop the check."""
    shutil.rmtree(s.game / "XComGame" / "Mods" / "X2WOTCCommunityHighlander")
    before = s.game_files()

    result = s.run()

    assert_refused(s, result, "1134256495", before)


def test_highlander_from_workshop_counts(s):
    """Break: look for the Highlander in the Mods folder alone."""
    shutil.rmtree(s.game / "XComGame" / "Mods" / "X2WOTCCommunityHighlander")
    item = s.workshop / "1134256495"
    item.mkdir(parents=True)
    (item / "X2WOTCCommunityHighlander.XComMod").write_text("[mod]\n")

    result = s.run()

    assert result.returncode == 0, result.output


def add_alien_hunters(s: Setup):
    dlc = s.game / "XComGame" / "DLC" / "DLC_2"
    dlc.mkdir(parents=True)
    (dlc / "DLC_2.XComDLC").write_text("[DLC]\n")


def test_alien_hunters_without_its_highlander_installs_with_a_warning(s):
    """CHL needs its Alien Hunters component, co-op does not. Break: drop the warning, or stop the install."""
    add_alien_hunters(s)

    result = s.run()

    assert result.returncode == 0, result.output
    # Write-Warning wraps at the console's width
    text = " ".join(result.output.split())
    assert "Subscribe to \"[WOTC] Alien Hunters Community Highlander\" on the Steam Workshop (item 2534737016" in text
    assert (s.bin / "scripts" / "WOTCCoopNative.asi").exists()
    assert "ActiveMods=WOTCCoopCampaign" in (s.config / "XComModOptions.ini").read_text()


@pytest.mark.parametrize("where", ["none", "workshop", "mods"])
def test_no_warning_without_alien_hunters_or_with_its_highlander(s, where):
    """The component off in the launcher gets the same hint as CHL. Break: warn without the DLC, look for the component
    in the Workshop or the Mods folder alone, or drop the hint."""
    if where != "none":
        add_alien_hunters(s)
        folder = (s.workshop / "2534737016" if where == "workshop"
                  else s.game / "XComGame" / "Mods" / "DLC2CommunityHighlander")
        folder.mkdir(parents=True)
        (folder / "DLC2CommunityHighlander.XComMod").write_text("[mod]\n")

    result = s.run()

    assert result.returncode == 0, result.output
    assert "2534737016" not in result.output
    assert ("Tick DLC2CommunityHighlander" in result.output) == (where != "none")


def test_damaged_release_is_refused(s):
    """A file that differs from SHA256SUMS.txt. Break: skip Test-Package's hash compare."""
    (s.release / "Native" / "WOTCCoopNative.asi").write_bytes(b"MZ cut sho")
    before = s.game_files()

    result = s.run()

    assert_refused(s, result, "damaged or incomplete (Native/WOTCCoopNative.asi)", before)


def test_uninstall_removes_only_manifest_files(s):
    """Break: remove Binaries\\Win64\\scripts whole, or the files by pattern instead of the manifest's list."""
    before = s.game_files()
    s.run()
    (s.bin / "scripts" / "other.ini").write_text("another mod's file")
    (s.game / "XComGame" / "Mods" / "WOTCCoopCampaign" / "notes.txt").write_text("the player's file")

    result = s.run("-Uninstall")

    assert result.returncode == 0, result.output
    assert s.game_files() == before | {"Binaries/Win64/scripts/other.ini", "XComGame/Mods/WOTCCoopCampaign/notes.txt"}
    assert (s.config / "XComModOptions.ini").read_text().splitlines() == [
        "[Engine.XComModOptions]", "ActiveMods=OtherMod", "", "[Other]", "Key=1"]


def test_uninstall_keeps_loader_another_plugin_uses(s):
    """Break: drop the other-plugins check in Remove-Installed."""
    s.run()
    (s.bin / "scripts" / "X2Access.asi").write_bytes(b"MZ another plugin")

    result = s.run("-Uninstall")

    assert result.returncode == 0, result.output
    assert (s.bin / "dinput8.dll").read_bytes() == UAL
    assert not (s.bin / "scripts" / "WOTCCoopNative.asi").exists()
    assert "X2Access.asi" in result.output


def test_release_without_dll_removes_the_previous_dll(s):
    """-Version of a release from before the DLL: the mod alone, and the previous install's native files go.
    Break: keep the previous manifest's files the new install lacks."""
    before = s.game_files()
    s.run()
    shutil.rmtree(s.release / "Native")
    (s.release / "SHA256SUMS.txt").unlink()

    result = s.run()

    assert result.returncode == 0, result.output
    assert s.game_files() == before | {"WOTCCoopCampaign.install.json", "XComGame/Mods/WOTCCoopCampaign/WOTCCoopCampaign.XComMod",
                                       "XComGame/Mods/WOTCCoopCampaign/Script/WOTCCoopCampaign.u"}
    assert not (s.bin / "scripts").exists()


def test_folder_without_game_is_refused(s):
    before = (s.config / "XComModOptions.ini").read_text()

    result = s.run("-GameDir", str(s.tmp / "XCOM 2"))

    assert result.returncode != 0
    assert "has no XComGame folder" in result.output
    assert (s.config / "XComModOptions.ini").read_text() == before
