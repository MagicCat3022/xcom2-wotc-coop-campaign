"""The lab's three test tiers, as a selection of lab tests (`pytest --tier smoke|integration|release`).

- smoke: the tests that cover the main paths of the mod, for a feature branch (with the branch's own tests and the
  tests whose scenario drives a class it changed: lab skill rule 1).
- integration: the default suite less the long-content runs of RELEASE_ONLY; the integrator runs it on the merged head
  after a batch of merges.
- release: every lab test (the guide, gallery, long and reference marks too), once per release.

A name below is a test function name, or "name[id]" for one parametrized run.
"""
from typing import NamedTuple

SMOKE = (
    "test_join",                    # join, mod check, chat
    "test_joinrefused_dialog",      # a refused join
    "test_baton_objects",           # the baton
    "test_edit_gate",               # the edit gate
    "test_mission",                 # a mission round
    "test_squad_lend",              # the squad screen
    "test_shared_turn",             # a shared turn
    "test_debrief",                 # mission end, return, debrief
    "test_dropwait_rejoin",         # a guest drops and rejoins
    "test_saveload",                # save and restart
    "test_guest_control",           # a third player on the Avenger
)

# the default suite's long-content runs: late-game missions, endings, the saved-campaign joins, and the runs of a
# slow campaign mechanism. Rule 1 still pulls one into a feature branch whose change reaches a class it drives.
RELEASE_ONLY = (
    "test_stronghold", "test_chosenassault", "test_avengerdefense", "test_avengerdefense_guestends",
    "test_avengerdefense_hqassault[coop]", "test_finalmission_lost", "test_finaltransfer",
    "test_transfer_during_save[coop]",
    "test_doomloss", "test_doomloss_guestclock",
    "test_fixture_join", "test_soak4",
    "test_tutorial_host", "test_lategame_busyjoin", "test_end_closes_the_game",
    "test_retaliation_projects", "test_georegions_geoactions", "test_monthend_guestclock",
    "test_ambush_guestclock", "test_avengerattack_guestclock",
    "test_story_objectives", "test_missionend",
)

# a test a release run leaves out: the clip runs the same checks (run_shared_turn), so the session that has the clip
# needs no second run
DUPLICATED_BY = {"test_shared_turn": "test_clips_shared_turn"}
# makes the gallery's mission fixtures: run it when a fixture needs a refresh (a new FixtureParts format), not per run
FIXTURE_MAKER = "test_gallery_fixtures"
MARKS = ("long", "reference", "guide", "gallery")


class Candidate(NamedTuple):
    nodeid: str         # "tests/test_endgame.py::test_finaltransfer[host]"
    name: str           # "test_finaltransfer[host]"
    base: str           # "test_finaltransfer"
    marks: frozenset[str]


def listed(test: Candidate, names: tuple[str, ...]) -> bool:
    return test.name in names or test.base in names


def select(tier: str, tests: list[Candidate], gallery_fixtures: bool = False) -> list[Candidate]:
    """The tests of a tier among the collected `tests`. The fixture maker is left out of every tier unless
    `gallery_fixtures`."""
    if tier == "smoke":
        chosen = [t for t in tests if listed(t, SMOKE)]
    elif tier == "integration":
        chosen = [t for t in tests if not t.marks.intersection(MARKS) and not listed(t, RELEASE_ONLY)]
    elif tier == "release":
        bases = {t.base for t in tests}
        chosen = [t for t in tests if DUPLICATED_BY.get(t.base) not in bases]
    else:
        raise ValueError(f"unknown tier {tier!r}")
    return [t for t in chosen if gallery_fixtures or t.base != FIXTURE_MAKER]
