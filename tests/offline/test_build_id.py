"""tools/build_id.ps1, the id that every build writes into the package and the mod check compares: it names the mod's
source, wherever the source lies and whatever line endings its checkout has."""
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

from coopkit import build as coopkit_build
from coopkit.build import build_script_tests

REPO = Path(__file__).resolve().parents[2]
MOD = REPO / "WOTCCoopCampaign"


def build_id(source: Path) -> str:
    done = subprocess.run(["pwsh", "-NoProfile", "-File", str(REPO / "tools" / "build_id.ps1"), "-Source", str(source)],
                          capture_output=True, text=True, timeout=60)
    assert done.returncode == 0, done.stderr
    return done.stdout.strip()


def copy_of_mod(tmp: Path, name: str = "WOTCCoopCampaign") -> Path:
    """A copy of the mod's source in another folder, with new file times."""
    copy = tmp / name
    shutil.copytree(MOD, copy, copy_function=shutil.copy)
    return copy


def test_same_source_same_id(tmp_path):
    # Break: the id mixes in the folder's location, the file times or a random value.
    assert build_id(copy_of_mod(tmp_path)) == build_id(MOD)


def test_python_id_is_the_scripts_id(tmp_path):
    # coopkit.build.build_id names the source the lab runs on before any game logs it; the mod logs the script's id.
    # Break: any difference from the script (line endings, the .x2proj, the file order, the manifest's separator).
    assert coopkit_build.build_id(MOD) == build_id(MOD)


def test_changed_source_new_id(tmp_path):
    # Break: the id leaves out the files' contents.
    copy = copy_of_mod(tmp_path)
    ini = copy / "Config" / "XComCoopCampaign.ini"
    ini.write_bytes(ini.read_bytes() + b"\r\n")
    assert build_id(copy) != build_id(MOD)


def test_line_endings_same_id(tmp_path):
    # A checkout with LF and one with CRLF (git's core.autocrlf) hold the same source. The UTF-16 .rus file, which git
    # keeps as it is, stays as it is in both copies.
    # Break: the id hashes the text files' bytes as checked out.
    lf, crlf = copy_of_mod(tmp_path, "lf"), copy_of_mod(tmp_path, "crlf")
    for path in lf.rglob("*"):
        data = path.read_bytes() if path.is_file() else b""
        if data and b"\0" not in data:
            text = data.replace(b"\r\n", b"\n")
            path.write_bytes(text)
            (crlf / path.relative_to(lf)).write_bytes(text.replace(b"\n", b"\r\n"))
    assert build_id(lf) == build_id(crlf)


def test_project_file_not_in_id(tmp_path):
    # The package does not ship the .x2proj, so a change there (a Workshop id for the first upload) keeps the id.
    # Break: the id hashes the .x2proj.
    project = copy_of_mod(tmp_path) / "WOTCCoopCampaign.x2proj"
    text, changed = re.subn(rb"<SteamPublishID>\d+<", b"<SteamPublishID>3141592653<", project.read_bytes())
    assert changed == 1
    project.write_bytes(text)
    assert build_id(project.parent) == build_id(MOD)


@pytest.mark.skipif(not (os.environ.get("XCOM2_SDK") and os.environ.get("COOP_WORKSPACE")),
                    reason="the build runs in the SDK: set XCOM2_SDK and COOP_WORKSPACE")
def test_build_carries_source_id():
    # The compiled mod package holds the id build_id.ps1 gives for the repo's source.
    # Break: the build writes the id of another folder, or none.
    package = build_script_tests() / "Script" / "WOTCCoopCampaign.u"
    assert build_id(MOD).encode() in package.read_bytes()
