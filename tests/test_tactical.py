"""Mission turns that leave a soldier's usual group or its usual action points: the Skirmisher's interrupt step in
the aliens' turn, stun, daze and mind control on a guest's soldier across the turn handoffs, and a mind-controlled
guest's soldier acting with the aliens. A hosts a cheat-start campaign and B joins as guest 1, as in
tests/test_mission.py.
"""
import re

import pytest

from coopkit.runner import Scenario
from tests.test_mission import LAUNCH, SQUAD
from tests.test_strategy import GUEST, HOST


def _fields(line: str) -> dict[str, str]:
    return dict(re.findall(r"(\w+)=(\S+)", line))


def _effects(text: str, spec: str) -> list[dict[str, str]]:
    """The fields of every "@effects SPEC" line in a log, in order."""
    return [_fields(m) for m in re.findall(rf"CoopTacSteps: effects {re.escape(spec)} (unit=.*)", text)]


def _interrupt_problems(label: str, before: dict, during: dict | None, after: list[dict]) -> list[str]:
    """The soldier's @effects lines: before its interrupt (in its owner's group), during its interrupt step (alone in
    a group of the effect's, out of the turn order, one action point) and after the effect ended at the next XCom turn
    (the same group as before, not removed, with as many members)."""
    found = []
    if during is None:
        return [f"{label}: no line from the interrupt step"]
    if ("SkirmisherInterrupt:" not in during.get("list", "") or during.get("members") != f"{during.get('unit')}/{during.get('owner')}"
            or during.get("inOrder") != "false" or during.get("ap") != "1"):
        found.append(f"{label}: during the interrupt step {during}, not the effect, a one-member group out of the turn "
                     "order and one action point")
    for seen in after:
        if seen.get("removed") != "false":
            found.append(f"{label}: after the interrupt its group {seen.get('group')} is removed: {seen}")
        if ("SkirmisherInterrupt:" in seen.get("list", "") or seen.get("group") != before.get("group")
                or len(seen.get("members", "").split(",")) != len(before.get("members", "").split(","))):
            found.append(f"{label}: after the interrupt {seen}, not back in group {before.get('group')} "
                         f"(members {before.get('members')}) without the effect")
    return found


@pytest.mark.parametrize("mode", [pytest.param("solo", marks=pytest.mark.reference), "coop"])
def test_interrupt(play, mode):
    # A soldier readies the Skirmisher's Interrupt in its owner's turn (SkirmisherInterruptInput). At the next alien
    # group's turn the host makes it interrupt that group as the game does when an enemy moves in its view:
    # SkirmisherInterrupt puts the soldier into a one-member group of its own (X2Effect_SkirmisherInterrupt) and that
    # group takes an interrupt step before the aliens go on. At the next XCom turn the effect ends and puts the
    # soldier back into the group it came from. solo: single player (nobody hosts), the game's own order. coop:
    # the guest's soldier interrupts in round 1 (the host hands the step to the guest and gets the aliens' turn back),
    # the host's in round 2; the host moves guest-owned soldiers into their owner's group and merges its own extra
    # groups as each XCom turn begins (CoopTactical.RegroupOwnedUnits). The aliens skip their actions (SkipAI), so
    # no soldier goes down before its effect ends.
    def ready(slot):
        return [f"1|@useability owner:{slot} SkirmisherInterruptInput owner:{slot}"]

    def look(slot):
        return [f"1|@effects owner:{slot}", "1|@xgroups", "1|@groups"]

    def arm(slot):
        return [f"1|@interrupt owner:{slot} newest:AdvTrooperM1"]

    turn = ["2|@endturn", "1|@waitmyturn"]
    drop = ["1|SkipAI", "1|@dropunit AdvTrooperM1 alien 12"]
    if mode == "solo":
        steps = {"A": ["2|@newcampaign", "1|@waitstrategy"] + SQUAD + LAUNCH + ["1|@waitmyturn"] + drop + arm(0)
                 + ready(0) + look(0) + turn + look(0) + turn + look(0) + turn + look(0) + ["1|@histinfo"]}
    else:
        steps = {"A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2"] + drop + arm(1) + look(1) + turn
                 + look(1) + ready(0) + arm(0) + look(0) + turn + look(0) + turn + look(0) + turn
                 + ["1|@xgroups", "1|@groups", "2|@endturn", "1|@sendfp", "1|@histinfo"],
                 "B": GUEST + ["1|@waittactical", "1|@waitmyturn"] + ready(1) + look(1) + turn + look(1) + turn
                 + look(1) + turn + look(0) + turn + ["1|@waitfp 600", "1|@histinfo"]}
    result = play(Scenario(steps, timeout=1800))
    a, b = (_effects(result.logs.get(key, ""), f"owner:{slot}") for key, slot in (("A", 0), ("B", 1)))
    if mode == "solo":
        also = _interrupt_problems("A", a[0] if a else {}, a[1] if len(a) > 1 else None, a[2:])
    else:
        a1, b0 = _effects(result.logs["A"], "owner:1"), _effects(result.logs["B"], "owner:0")
        also = (_interrupt_problems("guest's soldier", b[0] if b else {}, b[1] if len(b) > 1 else None, a1[1:2] + b[2:3])
                + _interrupt_problems("host's soldier", a[0] if a else {}, a[1] if len(a) > 1 else None, a[2:3] + b0[:1]))
    result.check({"A": ["interrupt fired unit="]},
                 forbid={"A": ["alien=0 lost=", "xgroup order entry"], "B": ["Accessed None 'PRES'", "xgroup order entry"]},
                 match={} if mode == "solo" else {
                     "B": [r"switch turn received: taking over initiative \d+ index \d+ flags 1"],
                     "A": [r"switch turn received: taking over initiative \d+ index \d+ flags 2"]},
                 also=also)


# Squad of six, three soldiers per player. In the host's first turn three aliens dropped next to the squad hit the
# guest's three soldiers, one each, with the outcome forced: contest 3-4 of the Stun Lancer's stun contest
# (StunImpairingAbility, which its StunLance triggers) stuns, Mind Scorch's 1-4 band dazes, the Avatar's mind control
# takes the third.
SQUAD6 = ["1|@squad 6", "1|@tagsquad", "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies"]
HITS = ["1|@dropunit AdvStunLancerM1 alien 3", "1|@hit newest:AdvStunLancerM1 StunImpairingAbility 1 0 contest:3",
        "1|@dropunit ChosenWarlock alien 4", "1|@hit newest:ChosenWarlock MindScorch 1 1 contest:1",
        "1|@dropunit AdvPsiWitchM3 alien 4", "1|@hit newest:AdvPsiWitchM3 PsiMindControl 1 2"]
# Each hit soldier, as the game's numbers have it (single player; NOTES 2026-11-14/15). Host: right after the hits,
# then at its turns 2, 3, 4. Guest: at its turns 1 to 4.
# StunImpairingAbility: the turn setup of the soldier's next group turn spends the one stunned action point and the
# effect's tick removes the effect there (X2Effect_Stunned ticks on the group's turn begin): guest turn 1 has one
# action point.
# MindScorch: 4 stun points (X2Effect_Dazed) cost guest turns 1 and 2; the tick ends the daze at turn 3.
# PsiMindControl: MIND_CONTROL_AI_TURNS_DURATION 2, +1 for the turn it lands, ticking as the XCom turn begins: back
#   with its owner, two action points, at XCom turn 4.
EXPECT = {
    "StunImpairingAbility": ([{"stunned": "true", "stunAP": "1"}, {"stunned": "false"}, {"stunned": "false"}, {"stunned": "false"}],
                             [{"ap": "1", "stunned": "false"}, {"ap": "2", "stunned": "false"}, {"ap": "2"}, {"ap": "2"}]),
    "MindScorch": ([{"stunAP": "4", "dazed": "true"}, {"stunAP": "2", "dazed": "true"}, {"stunAP": "0", "dazed": "true"},
                    {"dazed": "false"}],
                   [{"ap": "0", "stunAP": "2", "dazed": "true"}, {"ap": "0", "stunAP": "0", "dazed": "true"},
                    {"ap": "2", "dazed": "false"}, {"ap": "2", "dazed": "false"}]),
    "PsiMindControl": ([{"mc": "true", "team": "eTeam_Alien"}, {"mc": "true"}, {"mc": "true"},
                        {"mc": "false", "team": "eTeam_XCom"}],
                       [{"mc": "true"}, {"mc": "true"}, {"mc": "true"}, {"mc": "false", "team": "eTeam_XCom", "ap": "2"}]),
}
# the machine that runs the effect's tick repairs its listener after a handoff: the guest for the group-turn ticks of
# its own soldiers, the host for the XCom player's turn
REPAIRED = {"StunImpairingAbility": ("B", r"listener repair: effect \d+ Stunned "), "MindScorch": ("B", r"listener repair: effect \d+ Dazed "),
            "PsiMindControl": ("A", r"listener repair: effect \d+ MindControl ")}


def test_effects_guest(play):
    # Four rounds after the hits: host group, guest group, aliens (SkipAI: the aliens stop acting, so nobody dies).
    # Each copy logs the soldiers' control lines (@mcstate) once per own turn. The guest runs its own group's turns,
    # so effects that tick on that group's turn tick there; the mind control ticks on the XCom player's turn, which
    # begins on the host.
    look = ["1|@stunned 1", "1|@mcstate"]
    result = play(Scenario({
        "A": HOST + SQUAD6 + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2"] + HITS + ["1|SkipAI"] + look
             + (["2|@endturn", "1|@waitmyturn"] + look) * 3 + ["2|@endturn", "3|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical"] + (["1|@waitmyturn"] + look + ["2|@endturn"]) * 3 + ["1|@waitmyturn"] + look
             + ["1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    targets = dict(re.findall(r"CoopTacSteps: hit (\w+) slot=1 index=\d+ unit=(\d+)", result.logs["A"]))
    also = []
    for ability, (expect_a, expect_b) in EXPECT.items():
        unit = targets.get(ability)
        if not unit or f"target={unit} (eTeam_XCom owner=1) submitted=true" not in result.logs["A"]:
            also.append(f"{ability}: the hit on the guest's soldier was not submitted")
            continue
        for key, expected in (("A", expect_a), ("B", expect_b)):
            seen = [_fields(line) for line in re.findall(rf"CoopContent: (control unit={unit} .*)", result.logs[key])]
            if len(seen) != len(expected):
                also.append(f"{ability} {key}: {len(seen)} control lines of soldier {unit}, not {len(expected)}")
            for turn, (want, got) in enumerate(zip(expected, seen), 1):
                wrong = {k: got.get(k) for k, v in want.items() if got.get(k) != v}
                if wrong:
                    also.append(f"{ability} {key}: soldier {unit} at look {turn}: {wrong}, not {want}")
        key, pattern = REPAIRED[ability]
        if not re.search(pattern, result.logs[key]):
            also.append(f"{ability} {key}: no line matches {pattern!r}")
    result.check(forbid={"A": ["alien=0 lost=", "WARNING kismet state not applied"],
                         "B": ["Accessed None 'PRES'", "WARNING kismet state not applied"]}, also=also)


def _control(text: str, unit: str) -> list[dict[str, str]]:
    """The fields of every @mcstate line of one unit in a log, in order."""
    return [_fields(line) for line in re.findall(rf"CoopContent: (control unit={unit} .*)", text)]


def _mindcontrol_problems(a: str, b: str) -> list[str]:
    """The Sectoid's mind control of the guest's soldier, from the @mcstate lines (A: before the control, after it, at
    its turn 2, after the Sectoid's death; B: at its turns 1 and 2), the pod of the @effects line and the soldier's
    @mcwatch lines."""
    hit = re.search(r"CoopTacSteps: hit PsiMindControl slot=1 index=0 unit=(\d+)", a)
    if not hit or f"target={hit.group(1)} (eTeam_XCom owner=1) submitted=true" not in a:
        return ["A: the mind control of the guest's soldier was not submitted"]
    unit = hit.group(1)
    found = []
    if not re.search(rf"CoopTacSteps: sethp unit={unit} owner=1 hp=99/", a):
        found.append(f"A: the health of soldier {unit} was not raised to 99")
    found += [f"A: soldier {unit} died: {line}" for line in re.findall(rf"CoopContent: (unit died id={unit} .*)", a)]
    if not re.search(rf"CoopContent: mind control: unit {unit} \S+ joins its controller's group", a):
        found.append(f"A: no CoopMindControlGroups line for soldier {unit}")
    pod = re.search(r"CoopTacSteps: effects newest:Sectoid unit=\d+ .* group=(\d+) groupTeam=eTeam_Alien \S+ members=(\S+)", a)
    if not pod or f"{unit}/1" not in pod.group(2).split(","):
        found.append(f"A: the Sectoid's group has not got soldier {unit}: {pod.group(0) if pod else 'no @effects line'}")
        return found
    pod_id = pod.group(1)
    seen_a, seen_b = _control(a, unit), _control(b, unit)
    if len(seen_a) != 4 or len(seen_b) != 2:
        return found + [f"soldier {unit}: {len(seen_a)} control lines on A, {len(seen_b)} on B, not 4 and 2"]
    own = seen_a[0].get("group")
    controlled = {"team": "eTeam_Alien", "mc": "true", "group": pod_id, "groupTeam": "eTeam_Alien"}
    back = {"team": "eTeam_XCom", "mc": "false", "group": own, "groupTeam": "eTeam_XCom"}
    expected = [("A", "before the control", seen_a[0], {"team": "eTeam_XCom", "mc": "false", "groupTeam": "eTeam_XCom"}),
                ("A", "after the control", seen_a[1], controlled), ("A", "at turn 2", seen_a[2], controlled),
                ("A", "after the Sectoid died", seen_a[3], back),
                ("B", "at turn 1", seen_b[0], controlled), ("B", "at turn 2", seen_b[1], {**back, "ap": "2"})]
    for key, when, got, want in expected:
        wrong = {k: got.get(k) for k, v in want.items() if got.get(k) != v}
        if wrong:
            found.append(f"{key}: soldier {unit} {when}: {wrong}, not {want}")
    used = re.findall(rf"CoopTacSteps: mcwatch: unit={unit} used (\S+) owner=1 team=\S+ group=(\S+) groupTeam=\S+ turn=(\S+)", a)
    if not any(group == pod_id and turn == "eTeam_Alien" for _, group, turn in used):
        found.append(f"A: soldier {unit} used no ability in the aliens' turn as a member of the Sectoid's group {pod_id}: {used}")
    found += [f"A: soldier {unit} used {ability} in a turn of {turn}" for ability, _, turn in used if turn != "eTeam_Alien"]
    return found


def test_mindcontrol_guest(play):
    # A Sectoid mind-controls a guest's soldier in the host's first turn (PsiMindControl, with the contest result that
    # takes the soldier). The soldier leaves the guest's group for the Sectoid's pod, as in single player
    # (X2EventListener_CoopCampaign.JoinControllerGroup, the CoopMindControlGroups listener: CHL moves the unit only in
    # single player), and both copies have it there. The aliens play their turn (no SkipAI): the Sectoid's pod is
    # revealed (its drop scampers), and the host's @mcwatch sees the soldier use an ability in the aliens' turn as a
    # member of the pod, never in an XCom turn. The Sectoid and the soldier have 99 health (@sethp), so neither dies in
    # the aliens' turn: a soldier that panics there shoots the nearest enemy, which may be either of them. In the host's
    # turn 2 the host kills the Sectoid, which ends the control (bRemoveWhenSourceDies): the soldier is an XCom unit
    # again, in the guest's group it came from, before an XCom turn's regroup could put it there
    # (CoopTactical.RegroupOwnedUnits), and it has two action points at the guest's turn 2. The guest only ends its
    # turns, so it waits with @waitturn, which also counts a turn the game passes over.
    look = ["1|@mcstate"]
    result = play(Scenario({
        "A": HOST + SQUAD6 + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "1|@mcwatch"] + look
             + ["1|@dropunit Sectoid alien 4 scamper seen", "1|@sethp newest:Sectoid 99",
                "2|@hit newest:Sectoid PsiMindControl 1 0 contest:1", "1|@sethp mcalien 99", "1|@effects newest:Sectoid"]
             + look + ["2|@endturn", "1|@waitmyturn"] + look
             + ["1|@kill newest:Sectoid"] + look + ["2|@endturn", "3|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitturn 1"] + look + ["2|@endturn", "1|@waitturn 2"] + look
             + ["1|@waitfp 600", "1|@histinfo"],
    }, timeout=1500))
    result.check({"A": ["mcwatch armed"]},
                 forbid={"A": ["alien=0 lost=", "WARNING kismet state not applied"],
                         "B": ["Accessed None 'PRES'", "WARNING kismet state not applied"]},
                 match={"A": [r"mind control: unit \d+ \S+ joins its controller's group",
                              r"mcwatch: unit=\d+ used \S+ owner=1 team=eTeam_Alien group=\d+ groupTeam=eTeam_Alien turn=eTeam_Alien",
                              r"sethp unit=\d+ owner=1 hp=99/", r"kill unit=\d+ owner=-1 dead=true"]},
                 also=_mindcontrol_problems(result.logs.get("A", ""), result.logs.get("B", "")))


# the Warlock's reveal matinee as CoopCutsceneSkip logs it once it plays
WARLOCK_REVEAL = "cutscene skipped X2Action_RevealAIBegin:CIN_ChosenWarlock_Reveal"


def test_reveal_guest(play):
    # A unit created after the guest loaded the mission reveals itself, and the guest plays its reveal matinee as the
    # host does. Once the guest has the mission map, the host drops the Warlock in view of the squad with its group's
    # reveal allowed and shoots it; the group reveals itself. A Chosen's reveal matinee always plays (a pod's is left
    # out, on each machine by itself, when the camera's view of it is blocked). The Warlock's is in CIN_XP_ChosenWarlock,
    # a cinematic map no unit of the mission's start needs: the game streams it on the machine that creates the unit.
    # The guest gets the Warlock in the host's frames and plays the reveal as it watches the turn.
    result = play(Scenario({
        "A": HOST + SQUAD + LAUNCH + ["1|@waitmyturn", "1|@waitloaded 2", "1|@dropunit ChosenWarlock alien 8 scamper",
                                     # the Warlock's reveal plays on both copies before the AI turn is skipped
                                     "4|@shoot owner:0", "10|SkipAI", "1|@endturn", "1|@waitmyturn", "2|@endturn",
                                     "1|@sendfp", "1|@histinfo"],
        "B": GUEST + ["1|@waittactical", "1|@waitmyturn", "2|@endturn", "1|@waitmyturn", "1|@waitfp 600",
                      "1|@histinfo"],
    }, timeout=1200))
    result.check({"A": [WARLOCK_REVEAL], "B": [WARLOCK_REVEAL]},
                 forbid={"A": ["alien=0 lost="], "B": ["Accessed None 'PRES'"]})
