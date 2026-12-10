"""The lab tiers (coopkit.tiers): which collected lab tests `pytest --tier smoke|integration|release|docs-only` selects."""
import re
from pathlib import Path

from coopkit import tiers
from coopkit.tiers import Candidate


def candidate(name: str, *marks: str) -> Candidate:
    return Candidate(f"tests/test_x.py::{name}", name, name.split("[")[0], frozenset(marks))


def names(chosen: list[Candidate]) -> list[str]:
    return [c.name for c in chosen]


def test_every_listed_test_is_defined_in_a_lab_test_file():
    # A listed test must still exist in the lab suite.
    defined = {m[1] for path in Path(__file__).resolve().parents[1].glob("test_*.py")
               for m in re.finditer(r"^def (test_\w+)\(", path.read_text(encoding="utf-8"), re.M)}
    listed = {name.split("[")[0] for name in
              tiers.SMOKE + tiers.RELEASE_ONLY + tiers.INTEGRATION_COVERED + tiers.DOCS + tiers.NO_TIER}
    assert sorted(listed - defined) == []


def test_smoke_takes_every_run_of_a_listed_test():
    # break: match the full name only
    chosen = tiers.select("smoke", [candidate("test_baton_objects"), candidate("test_squad_lend_clock"),
                                    candidate("test_guest_control[x]")])
    assert names(chosen) == ["test_baton_objects", "test_guest_control[x]"]


def test_integration_is_the_default_suite_less_the_release_only_runs():
    # break: leave a mark out of tiers.MARKS, keep a NO_TIER run, or match a parametrized name by its base only when a
    # single id is listed
    chosen = tiers.select("integration", [
        candidate("test_join"), candidate("test_soak4"), candidate("test_soak40", "long"), candidate("test_lategame_soak"),
        candidate("test_guide_campaign", "guide"), candidate("test_avengerdefense_hqassault[coop]"),
        candidate("test_avengerdefense_hqassault[solo]", "reference"), candidate("test_transfer_during_save[solo]"),
        candidate("test_transfer_during_save[coop]"), candidate("test_finaltransfer[host]")])
    assert names(chosen) == ["test_join", "test_transfer_during_save[solo]"]


def test_release_takes_every_mark_less_the_docs_and_untiered_runs():
    # test_shared_turn runs although the clip that repeats its checks is collected: the clip is a docs-only run.
    # break: keep a DOCS or NO_TIER run, drop test_shared_turn beside the clip, or drop every run of a function NO_TIER
    # names by id
    tests = [candidate("test_shared_turn"), candidate("test_clips_shared_turn", "guide"),
             candidate("test_guide_campaign", "guide"), candidate("test_guide_follow", "guide"),
             candidate("test_stronghold", "long"), candidate("test_soak40_solo", "reference"),
             candidate("test_fixture_join[soak4]"), candidate("test_fixture_join[grown12mb-m4]"),
             candidate("test_lategame_size[64]", "long")]
    assert names(tiers.select("release", tests)) == ["test_shared_turn", "test_guide_campaign", "test_stronghold",
                                                    "test_fixture_join[grown12mb-m4]"]


def test_integration_runs_the_ufo_attack_while_release_runs_the_chosen_attack():
    tests = [candidate("test_avengerattack_guestclock[ufo]"), candidate("test_avengerattack_guestclock[chosen]")]
    assert names(tiers.select("integration", tests)) == ["test_avengerattack_guestclock[ufo]"]
    assert names(tiers.select("release", tests)) == ["test_avengerattack_guestclock[chosen]"]


def test_docs_only_takes_only_the_docs_runs():
    # break: take every guide-marked test (test_guide_campaign), or a test of another tier
    tests = [candidate("test_guide_campaign", "guide"), candidate("test_clips_mission", "guide"),
             candidate("test_guide_drops", "guide"), candidate("test_shared_turn")]
    assert names(tiers.select("docs-only", tests)) == ["test_clips_mission", "test_guide_drops"]


def test_the_gallery_fixture_maker_runs_only_when_asked():
    # break: select it in a tier by default
    tests = [candidate("test_gallery_fixtures[turns]", "gallery"), candidate("test_gallery[avenger]", "gallery")]
    assert names(tiers.select("release", tests)) == ["test_gallery[avenger]"]
    assert names(tiers.select("release", tests, gallery_fixtures=True)) == names(tests)
