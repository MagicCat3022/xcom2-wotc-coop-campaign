"""A run starts with no saves of earlier runs in its copies (coopkit.game.clear_saves)."""
from coopkit import game
from coopkit.lab import Copy


def test_clearing_saves_deletes_every_save_and_keeps_the_profile(tmp_path):
    copy = Copy("A", tmp_path / "XCom2-WarOfTheChosen", 0)
    saves = copy.game / "SaveData"
    saves.mkdir(parents=True)
    for name in ("save_Save 98", "save_Save 103", "save_Autosave 1", "profile.bin"):
        (saves / name).write_bytes(b"x")
    game.clear_saves(copy)
    assert sorted(p.name for p in saves.iterdir()) == ["profile.bin"]
