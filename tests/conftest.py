import pytest

from coopkit.awake import keep_awake
from coopkit.build import build_mod
from coopkit.runner import Scenario, run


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
