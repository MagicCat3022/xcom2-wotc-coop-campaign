"""The lab's test tiers, as a selection of lab tests (`pytest --tier smoke|integration|release|docs-only`).

- smoke: the tests that cover the main paths of the mod, for a feature branch (with the branch's own tests and the
  tests whose scenario drives a class it changed: lab skill rule 1).
- integration: the default suite less the long-content runs of RELEASE_ONLY; the integrator runs it on the merged head
  after a batch of merges.
- release: every lab test (the guide, gallery, long and reference marks too) less DOCS, INTEGRATION_COVERED and
  NO_TIER, once per release.
- docs-only: the guide shots and README clips of DOCS, when the player's guide or the README's clips change. (A bare
  "docs" would name the repo's docs folder: pytest would read it as the path to test and never load the --tier option.)

A run of NO_TIER is in no tier: run it by its node id, or with its mark (-m long, -m reference).
A name below is a test function name, or "name[id]" for one parametrized run.
"""
from typing import NamedTuple

TIERS = ("smoke", "integration", "release", "docs-only")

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
# slow campaign mechanism; and test_shared_show_stall_red_screens_off, the players' path of the hang that
# test_shared_show_stall covers with red screens on. Rule 1 still pulls one into a feature branch whose change reaches
# a class it drives.
RELEASE_ONLY = (
    "test_stronghold", "test_avengerdefense_guestends",
    "test_avengerdefense_hqassault[coop]", "test_finalmission_lost", "test_finaltransfer",
    "test_transfer_during_save[coop]",
    "test_doomloss_guestclock",
    "test_fixture_join", "test_soak4",
    "test_tutorial_host", "test_lategame_busyjoin", "test_end_closes_the_game",
    "test_retaliation_projects", "test_georegions_geoactions", "test_monthend_guestclock",
    "test_ambush_guestclock", "test_avengerattack_guestclock[chosen]",
    "test_story_objectives", "test_missionend", "test_shared_show_stall_red_screens_off",
)

# These runs get their gate in integration. Smoke keeps its own selection.
INTEGRATION_COVERED = (
    "test_firstmission_coop_shared", "test_chosenassault", "test_avengerdefense", "test_join_noanswer",
    "test_heartbeat_guest_frozen", "test_heartbeat_guest_frozen_rollcall", "test_avengerattack_guestclock[ufo]",
    "test_baton_objects", "test_resync_three", "test_edit_gate", "test_midsave[guestturn]", "test_avengerfeed",
    "test_midsave[stopwaiting]", "test_midsave[ironman]", "test_doomloss",
)

# the docs-only tier: guide shots and README clips that caught no player bug (test value audit, 2026-12-07). The
# release tier keeps test_guide_campaign and test_guide_hosting, which caught 8, and test_shared_turn, whose checks
# test_clips_shared_turn repeats.
DOCS = ("test_clips_shared_turn", "test_clips_mission", "test_guide_cutscene", "test_guide_avenger_hud",
        "test_guide_drops", "test_guide_follow")
# in no tier: run one by its node id. test_soak40 carries the long-session checks on demand; the others repeat checks
# of test_soak40 or of a release run.
NO_TIER = (
    "test_soak40",              # 95 min a run: run it by its node id before a minor release (user Q165, 2026-12-09)
    "test_soak40_solo",         # the single-player reference of test_soak40
    "test_lategame_soak",       # test_soak40 measures memory at each of its 40 missions, not one peak
    "test_fixture_join[soak4]", "test_fixture_join[soak16]", "test_fixture_join[soak40]",  # [grown12mb-m4] stays
    "test_lategame_size[64]",   # test_fixture_join[grown12mb-m4] joins a 12 MB history
)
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
        chosen = [t for t in tests if not t.marks.intersection(MARKS) and not listed(t, RELEASE_ONLY + NO_TIER)]
    elif tier == "release":
        chosen = [t for t in tests if not listed(t, DOCS + INTEGRATION_COVERED + NO_TIER)]
    elif tier == "docs-only":
        chosen = [t for t in tests if listed(t, DOCS)]
    else:
        raise ValueError(f"unknown tier {tier!r}")
    return [t for t in chosen if gallery_fixtures or t.base != FIXTURE_MAKER]
