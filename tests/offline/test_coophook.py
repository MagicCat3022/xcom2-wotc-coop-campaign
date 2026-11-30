"""The heap check's own tests (tools/coophook, cargo test): which block freed twice is the engine's double free at
exit (engine_exit_free), on reports copied from lab runs (data/heap-exit-A.log, data/heap-doublefree-A.log). Each Rust
test names its break.
"""
import shutil
import subprocess

import pytest

from coopkit.build import REPO


@pytest.mark.skipif(shutil.which("cargo") is None, reason="the hook's tests build with cargo (the Rust toolchain)")
def test_hook_tests_pass():
    done = subprocess.run(
        ["cargo", "test", "--quiet", "--manifest-path", str(REPO / "tools" / "coophook" / "Cargo.toml"),
         "--target-dir", str(REPO / ".build" / "coophook")],
        capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW,
    )
    assert done.returncode == 0, done.stdout + done.stderr
