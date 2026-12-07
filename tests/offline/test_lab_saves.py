"""A run starts with no saves of earlier runs in its copies (coopkit.game.clear_saves), and keeps the saves its copies
made in its run folder (coopkit.game.keep_saves).

Every test names its break: the change to the code under test that turns it red.
"""
from pathlib import Path

from coopkit import fixtures, game
from coopkit.lab import Copy

# the first 24 bytes of fixture soak4's "save_Save 500", which run 20261129-102203-test_soak4 logged as
# "CoopHarness: save slot=500"
SOAK4_HEADER = Path(__file__).parent / "data" / "soak4-save-header.bin"


def test_clearing_saves_deletes_every_save_and_keeps_the_profile(tmp_path):
    # break: delete the profile too, or leave a save of an earlier run
    copy = Copy("A", tmp_path / "XCom2-WarOfTheChosen", 0)
    saves = copy.game / "SaveData"
    saves.mkdir(parents=True)
    for name in ("save_Save 98", "save_Save 103", "save_Autosave 1", "profile.bin"):
        (saves / name).write_bytes(b"x")
    game.clear_saves(copy)
    assert sorted(p.name for p in saves.iterdir()) == ["profile.bin"]


def test_a_runs_saves_stay_in_its_run_folder_after_the_next_runs_start(tmp_path):
    # break: keep_saves moves nothing (the next run's clear_saves deletes the save fixtures.store reads, as in run
    # 20261207-112918-test_heartbeat_load_failed-6_3w4jug), or moves the fixture the run started from too
    copy = Copy("A", tmp_path / "XCom2-WarOfTheChosen", 0)
    saves = copy.game / "SaveData"
    saves.mkdir(parents=True)
    saves.joinpath("save_Save 1").write_bytes(SOAK4_HEADER.read_bytes())
    for name in ("save_Fixture loadfail", "profile.bin"):
        (saves / name).write_bytes(b"x")
    outdir = tmp_path / "20261207-112918-test_heartbeat_load_failed-6_3w4jug"
    outdir.mkdir()
    game.keep_saves(copy, fixtures.run_saves(outdir, "A"), "save_Fixture loadfail")
    game.clear_saves(copy)    # the next run's start
    assert sorted(p.name for p in fixtures.run_saves(outdir, "A").iterdir()) == ["save_Save 1"]
    assert fixtures.saved_file(fixtures.run_saves(outdir, "A"), 500, since=0).name == "save_Save 1"
