"""The offline suite on pytest-xdist workers (`uv run pytest tests/offline -n 4`). pyproject's addopts deal the lab's
tests with --dist worksteal, which would split the script tests over the workers, and each worker would then start the
engine for them. Here each test goes to a free worker by itself, except the tests of a module in ONE_WORKER, which go
to one worker together. `-n 0` still runs the suite one test at a time."""
from xdist.scheduler import LoadScopeScheduling

ONE_WORKER = (
    "test_script.py",   # each mode's tests share one engine run (the module's fixtures)
    "test_native.py",   # cargo's target folders: a build there replaces the DLL another test copies
)


class OfflineScheduling(LoadScopeScheduling):
    def _split_scope(self, nodeid: str) -> str:
        module = nodeid.split("::", 1)[0]
        return module if module.rsplit("/", 1)[-1] in ONE_WORKER else nodeid


def pytest_xdist_make_scheduler(config, log):
    if config.getoption("dist") == "worksteal":
        return OfflineScheduling(config, log)
