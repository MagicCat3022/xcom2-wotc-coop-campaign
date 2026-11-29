import pytest

from coopkit.awake import keep_awake
from coopkit.build import build_mod
from coopkit.lab import LabFailure
from coopkit.runner import Scenario, run


@pytest.hookimpl(wrapper=True)
def pytest_runtest_makereport(item, call):
    report = yield
    if call.excinfo is not None and call.excinfo.errisinstance(LabFailure):
        report.user_properties.append(("lab_failure", True))
    return report


def pytest_report_teststatus(report, config):
    """A run the lab could not carry out (a copy did not start) counts as an error, not as a failed test."""
    if report.failed and any(name == "lab_failure" for name, _ in report.user_properties):
        return "error", "E", "LAB FAILURE"


@pytest.fixture(scope="session")
def mod_package():
    return build_mod()


@pytest.fixture
def play(mod_package, request):
    """play(Scenario) runs it on leased copies of the game and returns the RunResult."""

    def _play(scenario: Scenario):
        with keep_awake():
            return run(request.node.name, mod_package, scenario)

    return _play
