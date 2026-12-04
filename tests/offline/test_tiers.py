"""The lab tiers (coopkit.tiers): which collected lab tests `pytest --tier smoke|integration|release` selects."""
import re
from pathlib import Path

from coopkit import tiers
from coopkit.tiers import Candidate


def candidate(name: str, *marks: str) -> Candidate:
    return Candidate(f"tests/test_x.py::{name}", name, name.split("[")[0], frozenset(marks))


def names(chosen: list[Candidate]) -> list[str]:
    return [c.name for c in chosen]


def test_every_listed_test_is_defined_in_a_lab_test_file():
    # a rename or a drop must reach the tier lists. break: leave a dropped test's name in SMOKE or RELEASE_ONLY
    defined = {m[1] for path in Path(__file__).resolve().parents[1].glob("test_*.py")
               for m in re.finditer(r"^def (test_\w+)\(", path.read_text(encoding="utf-8"), re.M)}
    listed = {name.split("[")[0] for name in tiers.SMOKE + tiers.RELEASE_ONLY}
    assert sorted(listed - defined) == []


def test_smoke_takes_every_run_of_a_listed_test():
    # break: match the full name only
    chosen = tiers.select("smoke", [candidate("test_baton_objects"), candidate("test_squad_lend_clock"),
                                    candidate("test_guest_control[x]")])
    assert names(chosen) == ["test_baton_objects", "test_guest_control[x]"]


def test_integration_is_the_default_suite_less_the_release_only_runs():
    # break: leave a mark out of tiers.MARKS, or match a parametrized name by its base only when a single id is listed
    chosen = tiers.select("integration", [
        candidate("test_join"), candidate("test_soak4"), candidate("test_soak40", "long"),
        candidate("test_guide_campaign", "guide"), candidate("test_avengerdefense_hqassault[coop]"),
        candidate("test_avengerdefense_hqassault[solo]", "reference"), candidate("test_transfer_during_save[solo]"),
        candidate("test_transfer_during_save[coop]"), candidate("test_finaltransfer[host]")])
    assert names(chosen) == ["test_join", "test_transfer_during_save[solo]"]


def test_release_takes_every_mark_and_drops_the_run_a_clip_repeats():
    # break: drop test_shared_turn when the clip is absent, or keep it beside the clip
    both = [candidate("test_shared_turn"), candidate("test_clips_shared_turn", "guide"), candidate("test_soak40", "long")]
    assert names(tiers.select("release", both)) == ["test_clips_shared_turn", "test_soak40"]
    assert names(tiers.select("release", both[:1] + both[2:])) == ["test_shared_turn", "test_soak40"]


def test_the_gallery_fixture_maker_runs_only_when_asked():
    # break: select it in a tier by default
    tests = [candidate("test_gallery_fixtures[turns]", "gallery"), candidate("test_gallery[avenger]", "gallery")]
    assert names(tiers.select("release", tests)) == ["test_gallery[avenger]"]
    assert names(tiers.select("release", tests, gallery_fixtures=True)) == names(tests)
