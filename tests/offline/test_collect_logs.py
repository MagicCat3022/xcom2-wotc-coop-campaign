"""tools/collect_logs.ps1 in Windows PowerShell 5.1 on a fake PC: a Steam library with the game, the mod and a Workshop
copy of it, a My Games folder with logs (the host's Launch.log holds a guest's log as chunk lines), crash folders, ini
files, saves and a CoopLogs folder the native DLL kept, and %LOCALAPPDATA%\\CrashDumps.

Every test names its break: the change to collect_logs.ps1 that turns it red.
"""

import json
import os
import subprocess
import time
import zipfile
from pathlib import Path

import pytest

from tests.offline.test_extract_guest_log import EXCERPT
from tools.extract_guest_log import rebuild

REPO = Path(__file__).resolve().parents[2]
POWERSHELL = Path(os.environ["SystemRoot"]) / "System32" / "WindowsPowerShell" / "v1.0" / "powershell.exe"
OLD = time.time() - 3 * 24 * 3600


def write(path: Path, text: str = "x", old: bool = False) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    if old:
        os.utime(path, (OLD, OLD))
    return path


@pytest.fixture
def pc(tmp_path):
    library = tmp_path / "Games Library"
    steamapps = library / "steamapps"
    game = steamapps / "common" / "XCOM 2" / "XCom2-WarOfTheChosen"
    write(game / "XComGame" / "Mods" / "WOTCCoopCampaign" / "Src" / "WOTCCoopCampaign" / "Classes" / "CoopBuildInfo.uc",
          'class CoopBuildInfo extends Object;\r\n\r\nconst BUILD_ID = "abcd1234";\r\n')
    write(game / "Binaries" / "Win64" / "Version.txt", "Date: 02/22/22\r\nChangelist: 699445")
    write(game / "Binaries" / "Win64" / "XCom2.exe", "MZ")
    write(game / "Binaries" / "Win64" / "scripts" / "WOTCCoopNative.asi", "MZ")
    write(game / "Binaries" / "Win64" / "dinput8.dll", "MZ InitializeASI")
    write(steamapps / "appmanifest_268500.acf", '"AppState"\n{\n\t"appid"\t\t"268500"\n\t"buildid"\t\t"8270065"\n}\n')
    write(steamapps / "workshop" / "content" / "268500" / "3333" / "WOTCCoopCampaign.XComMod", "[mod]")

    my_games = tmp_path / "My Games" / "XCOM2 War of the Chosen"
    logs = my_games / "XComGame" / "Logs"
    launch = logs / "Launch.log"
    write(launch)
    launch.write_bytes(b"[0001.00] CoopNative: status coopnative 1 version=0.1.0 exe=steam-8270065 safe=0 features=bridge\r\n"
                       + EXCERPT.read_bytes())
    write(logs / "Launch-backup-2026.12.08-20.00.00.log")
    write(logs / "Launch-backup-2026.12.01-20.00.00.log", old=True)
    write(logs / "FileIO.log")
    write(logs / "XCom-PC-CL469133-2026.12.08-20.10.00-Crash" / "Minidump.dmp")
    old_crash = write(logs / "XCom-PC-CL469133-2026.12.01-20.10.00-Crash" / "Minidump.dmp", old=True)
    os.utime(old_crash.parent, (OLD, OLD))
    write(logs / "WOTCCoopNative" / "WOTCCoopNative.log")
    write(logs / "WOTCCoopNative" / "start.txt", "clean")
    write(logs / "WOTCCoopNative" / "crash-20261208-201000.dmp")
    config = my_games / "XComGame" / "Config"
    write(config / "XComModOptions.ini", "[Engine.XComModOptions]\nActiveMods=WOTCCoopCampaign\nActiveMods=X2WOTCCommunityHighlander\n")
    write(config / "XComCoopGuest.ini")
    write(config / "XComCoopSaves.ini")
    write(config / "XComEngine.ini")
    saves = my_games / "XComGame" / "SaveData"
    write(saves / "save_Playtest 6")
    write(saves / "save_Other")
    write(saves / "save_Picked")
    kept = my_games / "XComGame" / "CoopLogs" / "20261208-190000"
    write(kept / "Launch.log")
    write(kept / "guest-1-20261208-190500.log")
    write(kept / "Config" / "XComCoopGuest.ini")

    local = tmp_path / "LocalAppData"
    write(local / "CrashDumps" / "XCom2.exe.100.dmp")
    write(local / "CrashDumps" / "XCom2.exe(1).101.dmp")
    write(local / "CrashDumps" / "XCom2.exe.102.dmp", old=True)
    write(local / "CrashDumps" / "GCC.exe.103.dmp")

    def run(*args: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [str(POWERSHELL), "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(REPO / "tools" / "collect_logs.ps1"),
             "-GameDir", str(game), "-MyGamesDir", str(my_games), *args],
            capture_output=True, text=True, timeout=60, env=dict(os.environ, LOCALAPPDATA=str(local)), stdin=subprocess.DEVNULL,
        )

    run.tmp = tmp_path
    return run


def test_zip_holds_the_session_files_and_leaves_out_the_rest(pc):
    """Break: drop the -Hours filter on backups, crash folders or dumps, take every *.dmp of CrashDumps, take every ini of
    Config, take every save, or leave out the CoopLogs folder."""
    out = pc.tmp / "logs.zip"

    result = pc("-Marks", "1 20:01;3 20:41", "-Saves", "Playtest*;Picked", "-Out", str(out))

    assert result.returncode == 0, result.stdout + result.stderr
    with zipfile.ZipFile(out) as z:
        names = set(z.namelist())
        manifest = json.loads(z.read("manifest.json"))
    assert names == {
        "Logs/Launch.log",
        "Logs/guest-1-20261206-235054.log",
        "CoopLogs/20261208-190000/Launch.log",
        "CoopLogs/20261208-190000/guest-1-20261208-190500.log",
        "CoopLogs/20261208-190000/Config/XComCoopGuest.ini",
        "Logs/Launch-backup-2026.12.08-20.00.00.log",
        "Logs/XCom-PC-CL469133-2026.12.08-20.10.00-Crash/Minidump.dmp",
        "Logs/WOTCCoopNative/WOTCCoopNative.log",
        "Logs/WOTCCoopNative/start.txt",
        "Logs/WOTCCoopNative/crash-20261208-201000.dmp",
        "CrashDumps/XCom2.exe.100.dmp",
        "CrashDumps/XCom2.exe(1).101.dmp",
        "Config/XComModOptions.ini",
        "Config/XComCoopGuest.ini",
        "Config/XComCoopSaves.ini",
        "SaveData/save_Playtest 6",
        "SaveData/save_Picked",
        "manifest.json",
    }
    assert manifest["marks"] == ["1 20:01", "3 20:41"]
    assert manifest["build_id"] == "abcd1234"
    assert manifest["active_mods"] == ["WOTCCoopCampaign", "X2WOTCCommunityHighlander"]
    assert manifest["game_changelist"] == "699445" and manifest["steam_buildid"] == "8270065"
    assert manifest["native_status"].startswith("[0001.00] CoopNative: status coopnative 1")
    assert manifest["windows"] and manifest["gpu"]
    assert sorted(manifest["files"]) == sorted(names - {"manifest.json"})


def test_check_prints_install_state(pc):
    """Break: drop the Workshop copy warning, or look for the native status under another log line."""
    result = pc("-Check")

    assert result.returncode == 0, result.stdout + result.stderr
    out = result.stdout
    assert "Mod build id:    abcd1234" in out
    assert "changelist 699445 (Version.txt), Steam build 8270065" in out
    assert "WARNING: a Workshop copy of the mod is in" in out and "3333" in out
    assert "Highlander:      MISSING" in out
    assert "loader dinput8.dll" in out
    assert "safe=0" in out


def test_one_step_report_decodes_the_guests_logs_and_asks_nothing(pc):
    """The guest's log in the host's current Launch.log (a game the native DLL has not kept yet) lands in the zip
    decoded, with the same text tools/extract_guest_log.py rebuilds, and the script asks for no mark.
    Break: drop Get-GuestLogs from the zip, put the chunks together in their order with no regard to their offsets, or
    ask for marks again with Read-Host."""
    out = pc.tmp / "report.zip"

    result = pc("-Out", str(out))

    assert result.returncode == 0, result.stdout + result.stderr
    assert "mark" not in result.stdout.lower() and "1 co-op game(s) from CoopLogs" in result.stdout
    (guest,) = rebuild([EXCERPT.read_bytes().decode("utf-8")])
    with zipfile.ZipFile(out) as z:
        assert z.read("Logs/guest-1-20261206-235054.log") == guest.text.encode("utf-8")
        assert json.loads(z.read("manifest.json"))["marks"] == []
