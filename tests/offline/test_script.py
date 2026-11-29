"""The mod's UnrealScript tests (tests/script/WOTCCoopScriptTests), run by the SDK without a game copy
(coopkit.scriptunit): one item per script test. The first item builds the test project when the mod's or the tests'
source changed (about 20 s, under the SDK lock) and runs every script test in one engine process (about 9 s); the
other items read that run's outcomes. Each script test's header names its break.
"""
import os

import pytest

from coopkit import scriptunit

pytestmark = pytest.mark.skipif(not (os.environ.get("XCOM2_SDK") and os.environ.get("COOP_WORKSPACE")),
                                reason="the script tests build and run in the SDK: set XCOM2_SDK and COOP_WORKSPACE")


@pytest.fixture(scope="module")
def script_run():
    return scriptunit.run()


@pytest.mark.parametrize("name", scriptunit.test_names())
def test_script(script_run, name):
    if name not in script_run.outcomes:
        if script_run.running == name:
            pytest.fail(f"the engine ended during {name}:\n{script_run.error}\nlog {script_run.log}")
        pytest.fail(f"{name} did not run: the engine ended during {script_run.running or 'start-up'}:\n"
                    f"{script_run.error}\nlog {script_run.log}")
    kind, detail = script_run.outcomes[name]
    if kind == "SKIP":
        pytest.skip(detail)
    assert kind == "PASS", f"{detail}\nloaded: {script_run.loaded}\nlog {script_run.log}"
