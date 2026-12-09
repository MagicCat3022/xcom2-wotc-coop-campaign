"""coopkit.build's builds shared by the checkouts of this PC (<workspace>\\builds): a checkout whose source another
checkout built copies that build. The SDK build is faked: it writes the package from the checkout's source file.

Every test names its break: the change to the code under test that turns it red.
"""
import subprocess
from pathlib import Path
from types import SimpleNamespace

from coopkit import build


def test_a_checkout_copies_the_build_another_checkout_made_of_the_same_source(tmp_path, monkeypatch):
    # break: key the kept builds by anything but the source (the checkout's path, nothing at all), or keep none
    monkeypatch.setenv("COOP_WORKSPACE", str(tmp_path / "lab"))
    built = []

    def sdk_build(args, **kwargs):
        package = Path(args[args.index("-OutDir") + 1]) / "Pkg"
        package.mkdir(parents=True, exist_ok=True)
        (package / "file.txt").write_text((build.REPO / "src" / "file.txt").read_text())
        built.append(build.REPO.name)
        return SimpleNamespace(returncode=0)

    monkeypatch.setattr(build, "subprocess", SimpleNamespace(run=sdk_build, STDOUT=subprocess.STDOUT, CREATE_NO_WINDOW=0))

    def build_in(name: str, text: str) -> str:
        checkout = tmp_path / name
        (checkout / "src").mkdir(parents=True)
        (checkout / "src" / "file.txt").write_text(text)
        monkeypatch.setattr(build, "REPO", checkout)
        out = checkout / ".build"
        package = build._build(out / "Out" / "Pkg", out / "stamp", out / "log", ("src",), ["-OutDir", str(out / "Out")],
                               None)
        return (package / "file.txt").read_text()

    assert [build_in("a", "v1"), build_in("b", "v1"), build_in("c", "v2")] == ["v1", "v1", "v2"]
    assert built == ["a", "c"]
