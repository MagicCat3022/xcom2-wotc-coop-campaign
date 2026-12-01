"""tools/build_id.ps1, the id that every build writes into the package and the mod check compares: it names the mod's
source, wherever the source lies."""
import shutil
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MOD = REPO / "WOTCCoopCampaign"


def build_id(source: Path) -> str:
    done = subprocess.run(["pwsh", "-NoProfile", "-File", str(REPO / "tools" / "build_id.ps1"), "-Source", str(source)],
                          capture_output=True, text=True, timeout=60)
    assert done.returncode == 0, done.stderr
    return done.stdout.strip()


def copy_of_mod(tmp: Path) -> Path:
    """A copy of the mod's source in another folder, with new file times."""
    copy = tmp / "WOTCCoopCampaign"
    shutil.copytree(MOD, copy, copy_function=shutil.copy)
    return copy


def test_same_source_same_id(tmp_path):
    # Break: the id mixes in the folder's location, the file times or a random value.
    assert build_id(copy_of_mod(tmp_path)) == build_id(MOD)


def test_changed_source_new_id(tmp_path):
    # Break: the id leaves out the files' contents.
    copy = copy_of_mod(tmp_path)
    ini = copy / "Config" / "XComCoopCampaign.ini"
    ini.write_bytes(ini.read_bytes() + b"\r\n")
    assert build_id(copy) != build_id(MOD)
