"""The mod's native DLL (tools/native) without the game: its Rust tests in both builds (the exe pin and byte checks, the
bridge's commands, the start marker, the ini, the crash record's names, the lab's heap check on reports copied from lab
runs), the player build's contents, the build lab runs load (COOP_NATIVE), and the DLL loaded into a stand-in for
XCom2.exe (tools/native/examples/host.rs) the way Ultimate ASI Loader loads it: its log, its start marker over normal
exits and crashes, the crash record and the safe mode after two crashes in a row. The stand-in is no pinned exe, so the
DLL patches nothing in it (exe=unknown).

Every test names its break: the change to the code under test that turns it red.
"""
import shutil
import subprocess
from pathlib import Path

import pytest

from coopkit import build
from coopkit.build import NATIVE_INI, REPO

CRATE = REPO / "tools" / "native"
TARGET = REPO / ".build" / "native"
NO_WINDOW = subprocess.CREATE_NO_WINDOW

pytestmark = pytest.mark.skipif(shutil.which("cargo") is None,
                                reason="the native DLL builds with cargo (the Rust toolchain)")


def cargo(*args: str, target: Path = TARGET) -> None:
    done = subprocess.run(["cargo", *args, "--quiet", "--manifest-path", str(CRATE / "Cargo.toml"),
                           "--target-dir", str(target)], capture_output=True, text=True, creationflags=NO_WINDOW)
    assert done.returncode == 0, done.stdout + done.stderr


@pytest.mark.parametrize("features", [[], ["--features", "lab"]], ids=["player", "lab"])
def test_rust_tests_pass(features):
    # each Rust test names its break
    cargo("test", *features, target=REPO / ".build" / ("native-lab" if features else "native"))


def test_player_build_holds_no_lab_part(tmp_path):
    # break: make "lab" a default feature in Cargo.toml (the build script then refuses the player build)
    done = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                           str(REPO / "tools" / "build_native.ps1"), "-OutDir", str(tmp_path)],
                          capture_output=True, text=True, creationflags=NO_WINDOW)
    assert done.returncode == 0, done.stdout + done.stderr
    assert sorted(p.name for p in tmp_path.iterdir()) == ["WOTCCoopNative.asi", "WOTCCoopNative.ini",
                                                          "WOTCCoopNative.pdb"]
    data = (tmp_path / "WOTCCoopNative.asi").read_bytes()
    assert b"InitializeASI" in data
    for name in (b"CreateRemoteThread", b"WriteProcessMemory", b"COOPHOOK"):
        assert name not in data


@pytest.mark.parametrize("choice, lab", [(None, True), ("lab", True), ("player", False)])
def test_coop_native_picks_the_dll_lab_runs_load(monkeypatch, tmp_path, choice, lab):
    # break: build_native ignores COOP_NATIVE (every run loads the lab build), or builds the player DLL with the lab
    # feature
    if choice:
        monkeypatch.setenv("COOP_NATIVE", choice)
    else:
        monkeypatch.delenv("COOP_NATIVE", raising=False)
    build.build_native(tmp_path)
    data = (tmp_path / "WOTCCoopNative.asi").read_bytes()
    assert b"InitializeASI" in data
    assert (b"COOPHOOK" in data) == lab


def test_coop_native_refuses_another_name(monkeypatch, tmp_path):
    # break: accept any value, so a typo such as "players" runs the lab build with no word
    monkeypatch.setenv("COOP_NATIVE", "players")
    with pytest.raises(ValueError, match="COOP_NATIVE is lab or player"):
        build.build_native(tmp_path)


class Game:
    """<root>\\Binaries\\Win64\\XCom2.exe (the stand-in) with the DLL and its ini in Binaries\\Win64\\scripts, as
    install.ps1 lays them out. Started with -nohomedir, the DLL keeps its files in <root>\\XComGame\\Logs."""

    def __init__(self, root: Path):
        cargo("build", "--release", "--lib", "--example", "host")
        self.bin = root / "Binaries" / "Win64"
        (self.bin / "scripts").mkdir(parents=True)
        shutil.copyfile(TARGET / "release" / "examples" / "host.exe", self.bin / "XCom2.exe")
        self.asi = self.bin / "scripts" / "WOTCCoopNative.asi"
        shutil.copyfile(TARGET / "release" / "WOTCCoopNative.dll", self.asi)
        shutil.copyfile(NATIVE_INI, self.asi.with_suffix(".ini"))
        self.files = root / "XComGame" / "Logs" / "WOTCCoopNative"

    def run(self, crash: bool = False) -> int:
        # dbghelp: XCom2.exe imports it, so the crash record finds it loaded
        args = [str(self.bin / "XCom2.exe"), str(self.asi), "dbghelp", *(["crash"] if crash else []), "-nohomedir"]
        return subprocess.run(args, capture_output=True, timeout=60, creationflags=NO_WINDOW).returncode & 0xFFFFFFFF

    def log(self) -> str:
        return (self.files / "WOTCCoopNative.log").read_text(encoding="utf-8")

    def marker(self) -> list[str]:
        return (self.files / "start.txt").read_text(encoding="utf-8").splitlines()


def test_normal_exit_reads_clean_and_an_unknown_exe_patches_nothing(tmp_path):
    # break: skip set_clean at DLL_PROCESS_DETACH (the marker stays "running"), or patch without a pinned row
    game = Game(tmp_path)
    assert game.run() == 0
    log = game.log()
    assert "exe unknown (timestamp 0x" in log and "bridge off, safe mode off (unclean exits 0)" in log
    assert "unknown exe: no row for timestamp 0x" in log
    assert "exit: the game ended normally" in log
    assert game.marker() == ["state=clean", "unclean=0"]


def test_crash_record_then_safe_mode_after_two_crashes(tmp_path):
    # break: drop the minidump write (crash.rs), or start safe mode after one unclean exit (SAFE_AFTER = 1, marker.rs)
    game = Game(tmp_path)
    assert game.run(crash=True) == 0xC0000005
    dumps = sorted(game.files.glob("crash-*.dmp"))
    assert len(dumps) == 1 and dumps[0].read_bytes()[:4] == b"MDMP"
    assert "code=0xc0000005 " in game.log() and f"exe=unknown dump={dumps[0]}" in game.log()
    assert game.marker()[:2] == ["state=running", "unclean=0"]

    assert game.run(crash=True) == 0xC0000005
    assert "safe mode off (unclean exits 1)" in game.log()
    assert game.run() == 0
    assert "safe mode on (unclean exits 2)" in game.log()
    marker = game.marker()
    # the events wait in the marker until the script asks (coopnative events), in the order they came
    assert marker[:2] == ["state=clean", "unclean=0"]
    assert [line.split(" rva=")[0] for line in marker[2:]] == [
        "event crash", "event unclean exits=1", "event crash", "event unclean exits=2"]
    assert marker[2].endswith(f"dump={dumps[0].name}")


def test_the_start_after_a_coop_game_keeps_it_in_coop_logs(tmp_path):
    # The start after a host's co-op game keeps that game's Launch.log, its crash dump and each guest's log decoded
    # (the same text tools/extract_guest_log.py rebuilds) in XComGame\CoopLogs\<the time its log opened>.
    # break: skip archive::keep in start() (lib.rs)
    from tests.offline.test_extract_guest_log import EXCERPT
    from tools.extract_guest_log import rebuild
    game = Game(tmp_path)
    host_log = (b"Log: Log file open, 12/06/26 23:50:30\r\n[0023.04] CoopLink: host: server opened on port 7778\r\n"
                + EXCERPT.read_bytes())
    game.files.mkdir(parents=True)
    (game.files.parent / "Launch.log").write_bytes(host_log)
    (game.files / "WOTCCoopNative.log").write_bytes(b"the last game's line\r\n")
    (game.files / "crash-20261206-235959.dmp").write_bytes(b"MDMP")
    assert game.run() == 0
    kept = tmp_path / "XComGame" / "CoopLogs" / "20261206-235030"
    assert (kept / "Launch.log").read_bytes() == host_log
    assert (kept / "WOTCCoopNative.log").read_bytes() == b"the last game's line\r\n"
    assert (kept / "crash-20261206-235959.dmp").read_bytes() == b"MDMP"
    (guest,) = rebuild([host_log.decode("utf-8")])
    assert (kept / "guest-1-20261206-235054.log").read_bytes() == guest.text.encode("utf-8")
    assert f"co-op logs: kept the last game in {kept}: 2 file(s), 1 guest log(s), 1 crash record(s)" in game.log()
