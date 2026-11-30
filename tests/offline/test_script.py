"""The mod's UnrealScript tests (tests/script/WOTCCoopScriptTests), run by the SDK without a game copy
(coopkit.scriptunit): one item per script test. The first item builds the test project when the mod's or the tests'
source changed (about 20 s, under the SDK lock). The commandlet tests run in one engine process (about 9 s), the
template tests in one start of the editor (CoopTemplateTests); the other items read their run's outcomes. Each
script test's header names its break.
"""
import os

import pytest

from coopkit import scriptunit

pytestmark = pytest.mark.skipif(not (os.environ.get("XCOM2_SDK") and os.environ.get("COOP_WORKSPACE")),
                                reason="the script tests build and run in the SDK: set XCOM2_SDK and COOP_WORKSPACE")


@pytest.fixture(scope="module")
def script_run():
    return scriptunit.run()


@pytest.fixture(scope="module")
def template_run():
    return scriptunit.run(templates=True)


def check(run: scriptunit.Result, name: str):
    if name not in run.outcomes:
        if run.running == name:
            pytest.fail(f"the engine ended during {name}:\n{run.error}\nlog {run.log}")
        pytest.fail(f"{name} did not run: the engine ended during {run.running or 'start-up'}:\n"
                    f"{run.error}\nlog {run.log}")
    kind, detail = run.outcomes[name]
    if kind == "SKIP":
        pytest.skip(detail)
    assert kind == "PASS", f"{detail}\nloaded: {run.loaded}\nlog {run.log}"


@pytest.mark.parametrize("name", scriptunit.test_names())
def test_script(script_run, name):
    check(script_run, name)


@pytest.mark.parametrize("name", scriptunit.test_names(templates=True))
def test_template_script(template_run, name):
    check(template_run, name)
