"""The file work of coopkit.game and coopkit.fixtures on a lab copy laid out in tmp_path.

Every test names its break: the change to the code under test that turns it red.
"""
import os
import struct
from datetime import datetime
from pathlib import Path

import pytest

from coopkit import chl, fixtures, game
from coopkit.lab import Copy

# the first 24 bytes of fixture soak4's "save_Save 500", which run 20261129-102203-test_soak4 logged as
# "CoopHarness: save slot=500"
SOAK4_HEADER = Path(__file__).parent / "data" / "soak4-save-header.bin"

ENGINE_INI = "[SystemSettings]\nShadows=True\nMaxAnisotropy=16\n[SystemSettingsEditor]\nShadows=True\n"


def test_ini_key_is_set_in_its_section_only(tmp_path):
    # break: set the key in the first section that has it, or in every section
    ini = tmp_path / "XComEngine.ini"
    ini.write_text(ENGINE_INI)
    game.set_ini_keys(ini, "SystemSettingsEditor", {"Shadows": "False"})
    assert ini.read_bytes() == (b"[SystemSettings]\r\nShadows=True\r\nMaxAnisotropy=16\r\n"
                                b"[SystemSettingsEditor]\r\nShadows=False\r\n")


def test_ini_key_the_section_lacks_is_added_at_its_end(tmp_path):
    # break: append the key at the end of the file (inside the next section)
    ini = tmp_path / "XComEngine.ini"
    ini.write_text(ENGINE_INI)
    game.set_ini_keys(ini, "SystemSettings", {"MotionBlur": "False"})
    assert ini.read_bytes() == (b"[SystemSettings]\r\nShadows=True\r\nMaxAnisotropy=16\r\nMotionBlur=False\r\n"
                                b"[SystemSettingsEditor]\r\nShadows=True\r\n")


def test_ini_write_does_not_go_through_a_hard_link(tmp_path):
    # a lab copy's files can be hard links to another copy's. break: write the file in place (no unlink first)
    ini, other = tmp_path / "XComEngine.ini", tmp_path / "other.ini"
    ini.write_text(ENGINE_INI)
    os.link(ini, other)
    game.set_ini_keys(ini, "SystemSettings", {"Shadows": "False"})
    assert other.read_text() == ENGINE_INI


@pytest.fixture
def copy(tmp_path) -> Copy:
    c = Copy("B", tmp_path / "XCom2-WarOfTheChosen", 1)
    (c.game / "Config").mkdir(parents=True)
    c.log.parent.mkdir(parents=True)
    return c


def test_steps_are_written_where_and_as_the_harness_reads_them(copy):
    # CoopHarness reads its config from the mod's XComCoopHarness.ini. break: invert bSkipCutscenes, bSkipEndScreens
    # or bZipMode, or change the .Steps line
    copy.mod.joinpath("Config").mkdir(parents=True)
    game.write_steps(copy, ["2|@connect 127.0.0.1 7778", "0.5|@waitstrategy"], cutscenes=False, end_screens=True,
                     normal_speed=True)
    assert copy.mod.joinpath("Config", "XComCoopHarness.ini").read_bytes() == (
        b'[WOTCCoopCampaign.CoopHarness]\r\nInstanceTag="B"\r\nbSkipCutscenes=true\r\nbSkipEndScreens=false\r\n'
        b'bZipMode=false\r\n'
        b'.Steps=(Delay=2,Cmd="@connect 127.0.0.1 7778")\r\n.Steps=(Delay=0.5,Cmd="@waitstrategy")\r\n')


def test_the_default_pause_is_replaced_and_other_delays_stay(copy, monkeypatch):
    # COOP_STEP_PAUSE shortens only the pause that scenarios spell "1|". break: scale every delay, or ignore STEP_PAUSE
    copy.mod.joinpath("Config").mkdir(parents=True)
    monkeypatch.setattr(game, "STEP_PAUSE", 0.3)
    game.write_steps(copy, ["1|@hud", "2|@endturn", "1.0|@histinfo", "0.5|@waitstrategy"], cutscenes=False)
    steps = [line for line in copy.mod.joinpath("Config", "XComCoopHarness.ini").read_text().splitlines()
             if line.startswith(".Steps=")]
    assert steps == ['.Steps=(Delay=0.3,Cmd="@hud")', '.Steps=(Delay=2,Cmd="@endturn")',
                     '.Steps=(Delay=0.3,Cmd="@histinfo")', '.Steps=(Delay=0.5,Cmd="@waitstrategy")']


def test_writing_steps_removes_the_games_own_harness_config(copy):
    # break: keep the game's own XComCoopHarness.ini (the game would read it instead of the mod's)
    copy.mod.joinpath("Config").mkdir(parents=True)
    copy.game.joinpath("Config", "XComCoopHarness.ini").write_text("[WOTCCoopCampaign.CoopHarness]\n")
    game.write_steps(copy, ["1|@histinfo"], cutscenes=True)
    assert not copy.game.joinpath("Config", "XComCoopHarness.ini").exists()


# a Launch.log as a game starts it: the engine writes the time it opened it first
OLD_LOG = b'Log: Log file open, 12/09/26 03:07:26\r\nCoopTest: {"event":"ready"}\r\nCoopTest: {"event":"done"}\r\n'
NEW_LOG = b"Log: Log file open, 12/09/26 03:09:07\r\nInit: WinSock: version 1.1 (2.2)\r\n"


def test_a_restart_keeps_the_last_games_log_and_reads_only_the_new_one(copy):
    # the native DLL keeps the last game at the next start from this file (archive.rs), and the runner must not take
    # its "done" for the new game's. break: remove the log at a restart (write_steps), or read the kept log
    copy.mod.joinpath("Config").mkdir(parents=True)
    copy.log.write_bytes(OLD_LOG)
    game.keep_last_log(copy)
    game.write_steps(copy, ["1|@histinfo"], cutscenes=True)
    assert copy.log.read_bytes() == OLD_LOG
    assert game.read_log(copy) == ""
    # the engine starts a new Launch.log in its place
    copy.log.write_bytes(b"")
    assert game.read_log(copy) == ""
    copy.log.write_bytes(NEW_LOG)
    assert game.read_log(copy) == NEW_LOG.decode()


def prepare_copy(copy: Copy, tmp_path: Path, monkeypatch) -> None:
    """game.prepare on the copy, with the Community Highlander's builds in the lab's cache and an empty mod package."""
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path / "lab"))
    for build in (chl.MAIN, chl.DLC2):
        build.cached().mkdir(parents=True)
        build.cached().joinpath(chl.STAMP).write_text(build.sha256)
    copy.game.joinpath("DLC", "DLC_2").mkdir(parents=True)
    copy.game.joinpath("DLC", "DLC_2", "DLC_2.XComDLC").write_text("[DLC]\n")
    package = tmp_path / "package"
    package.joinpath("Config").mkdir(parents=True)
    copy.game.joinpath("Config", "XComEngine.ini").write_text(ENGINE_INI)
    for name in ("DefaultGame.ini", "XComGame.ini"):
        copy.game.joinpath("Config", name).write_text("[XComGame.RedScreenManager]\nbDisabled=false\n")
    game.prepare(copy, package, ["1|@histinfo"], cutscenes=False, extra_mods=["CoopDummyMod"])


def test_a_runs_first_start_begins_with_no_log(copy, tmp_path, monkeypatch):
    # a log left from the last run would hold its events, also one a restart of that run kept. break: keep the old
    # Launch.log at a lease's first start, or keep reading nothing from a new log after an earlier restart
    copy.log.write_bytes(OLD_LOG)
    game.keep_last_log(copy)
    prepare_copy(copy, tmp_path, monkeypatch)
    assert not copy.log.exists()
    copy.log.write_bytes(OLD_LOG)
    assert game.read_log(copy) == OLD_LOG.decode()


def test_copy_opens_no_red_screen(copy, tmp_path, monkeypatch):
    # a red screen on top takes the keys and clicks of the steps. break: set bDisabled only in XComGame.ini (the game
    # makes it again from DefaultGame.ini when the mod list changes), or in neither
    prepare_copy(copy, tmp_path, monkeypatch)
    for name in ("DefaultGame.ini", "XComGame.ini"):
        assert copy.game.joinpath("Config", name).read_bytes() == b"[XComGame.RedScreenManager]\r\nbDisabled=True\r\n"


def test_chl_mod_and_extra_mods_are_the_only_active_mods(copy, tmp_path, monkeypatch):
    # the game rebuilds XComModOptions.ini from DefaultModOptions.ini. break: keep the old XComModOptions.ini, or
    # leave out the Community Highlander, its Alien Hunters component (the copy has that DLC) or the extra mods
    copy.game.joinpath("Config", "XComModOptions.ini").write_text("[Engine.XComModOptions]\nActiveMods=OtherMod\n")
    prepare_copy(copy, tmp_path, monkeypatch)
    assert copy.game.joinpath("Config", "DefaultModOptions.ini").read_bytes() == (
        b"[Engine.XComModOptions]\r\nActiveMods=X2WOTCCommunityHighlander\r\nActiveMods=DLC2CommunityHighlander\r\n"
        b"ActiveMods=WOTCCoopCampaign\r\nActiveMods=CoopDummyMod\r\n")
    assert not copy.game.joinpath("Config", "XComModOptions.ini").exists()
    for build in (chl.MAIN, chl.DLC2):
        assert copy.game.joinpath("Mods", build.name, chl.STAMP).read_text() == build.sha256


def test_step_with_a_double_quote_is_refused(copy):
    # the ini string would end at the quote. break: drop the check
    copy.mod.joinpath("Config").mkdir(parents=True)
    with pytest.raises(ValueError):
        game.write_steps(copy, ['1|@say "hi"'], cutscenes=False)


def test_save_header_names_the_slot_it_was_saved_in():
    # break: read another field of the header
    assert fixtures.header_save_id(SOAK4_HEADER) == 500


def test_saved_file_is_the_newest_save_of_the_slot_since_the_run_started(tmp_path):
    # break: drop the slot or the time filter, or take the oldest match
    saves = tmp_path / "SaveData"
    saves.mkdir()
    header = SOAK4_HEADER.read_bytes()
    other_slot = header[:20] + struct.pack("<i", 480)
    for name, data, mtime in [("save_Save 1", header, 100), ("save_Save 2", header, 300), ("save_Save 3", header, 200),
                              ("save_Save 4", other_slot, 400)]:
        saves.joinpath(name).write_bytes(data)
        os.utime(saves / name, (mtime, mtime))
    assert fixtures.saved_file(saves, 500, since=150).name == "save_Save 2"


def test_fixture_install_replaces_the_copy_without_writing_through_a_hard_link(tmp_path, monkeypatch):
    # break: copy over the old file in place (it can be a hard link to the fixture), or name it otherwise
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path / "lab"))
    stored = tmp_path / "lab" / "fixtures" / "soak4"
    stored.mkdir(parents=True)
    stored.joinpath("fixture.json").write_text('{"file": "save_Save 500"}')
    stored.joinpath("save_Save 500").write_bytes(b"new campaign")
    game_dir = tmp_path / "XComGame"
    game_dir.joinpath("SaveData").mkdir(parents=True)
    old = tmp_path / "old save"
    old.write_bytes(b"old campaign")
    os.link(old, game_dir / "SaveData" / "save_Fixture soak4")
    assert fixtures.install(game_dir, "soak4") == "save_Fixture soak4"
    assert game_dir.joinpath("SaveData", "save_Fixture soak4").read_bytes() == b"new campaign"
    assert old.read_bytes() == b"old campaign"


# PhotoboothData.x2 as the game writes it (test-install-b's file, 2026-11-30): 12 bytes, the campaign count (u32), then
# each campaign's headshot entries, whose paths name the campaign's folder
PHOTOBOOTH_PREFIX = bytes.fromhex("07b070f04d03000078000000")


def photobooth(copy: Copy, counted: int, campaigns: int) -> Path:
    data = copy.game / "Photobooth" / "PhotoboothData.x2"
    data.parent.mkdir(parents=True)
    data.write_bytes(PHOTOBOOTH_PREFIX + struct.pack("<I", counted) + b"".join(
        b"\x01\x00\x00\x00@\x00\x00\x00..\\..\\XComGame\\Photobooth\\Campaign_%d\\HeadShots\\Headshot_000.png\x00" % n
        for n in range(1, campaigns + 1)))
    return data


def test_photobooth_data_that_names_every_counted_campaign_stays(copy):
    # break: move the file whatever it holds, or read the count from another offset
    data = photobooth(copy, 3, 3)
    before = data.read_bytes()
    game.drop_cut_photobooth(copy)
    assert data.read_bytes() == before


def test_photobooth_data_cut_before_its_last_campaign_is_moved_aside(copy, capsys):
    # run 20261130-093946-test_joinrefused_dialog: the runner killed copy A while it wrote this file, which named 332
    # of the 384 campaigns its header counted, and every later start of that copy hung or ran out of memory. break:
    # keep the file, or delete it
    data = photobooth(copy, 3, 2)
    before = data.read_bytes()
    game.drop_cut_photobooth(copy)
    assert not data.exists()
    assert data.with_name("PhotoboothData.x2.cut").read_bytes() == before
    assert "names 2 campaigns and its header counts 3: moved to" in capsys.readouterr().out


def test_kept_games_are_the_ones_that_opened_their_log_in_this_lease(copy):
    # the runner copies these into the run folder; an earlier run's game kept at this lease's first start is not this
    # run's. break: compare with the folder's modified time, or keep the earlier game
    root = copy.game / "CoopLogs"
    for name in ("20261208-235959", "20261209-010203", "20261209-010500", "notes"):
        (root / name).mkdir(parents=True)
    leased_at = datetime(2026, 12, 9, 1, 2, 3, 400000).timestamp()
    assert [p.name for p in game.kept_games(copy, leased_at)] == ["20261209-010203", "20261209-010500"]
