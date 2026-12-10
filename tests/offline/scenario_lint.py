"""Checks every lab test's scenarios and checks against the mod's sources, without the game (tests.offline.dryrun
records them): each step names a harness command the harness runs (or an exec function the game has), the copy tags
and step strings are ones the runner takes, every copy the runner compares logs a fingerprint, every fingerprint
barrier has a sender, no copy waits for a fingerprint while it watches a mission, the final fingerprints the runner
compares are of one moment of a mission, every line a run waits for, expects or forbids is one the mod can log or a
known line of the engine (KNOWN_LINES), every turn counter text a run waits for or expects is one the counter can
show (counter_texts), and every step pause of PAUSE_LIMIT seconds or more has a reason comment (pause_problems).

    uv run python -m tests.offline.scenario_lint       (prints the findings of every lab test)
"""
import ast
import io
import json
import re
import subprocess
import sys
import tempfile
import tokenize
from functools import cache
from pathlib import Path

from tests.offline import ucsource

REPO = ucsource.REPO
TAGS = "ABCD"
EXTRA_MOD_PREFIX = "CoopDummy"
# what the runner puts for each placeholder of a step (coopkit.runner.run)
PLACEHOLDERS = {"{port}": "7778", "{fixture}": "save_Fixture soak4", "{saved}": "save_Save 12"}
# Lines of the engine and the base game that tests name (and mod lines whose named text is a value), each copied from
# a lab run's log with the run in a comment above it. A line a test names is known when one of these holds it.
KNOWN_LINES = Path(__file__).parent / "data" / "known_lines.log"
LOCALIZATION = REPO / "WOTCCoopCampaign" / "Localization" / "WOTCCoopCampaign.int"
# the texts in a log line before the turn counter's "label / line / dial" (CoopTurnCounter.Apply; the shot of the
# drawn counter, CoopContentTests.LogText)
COUNTER_LOGS = ("turn counter: ", "CoopTurnCounter on UISpecialMissionHUD: ")
COUNTER_WAIT = "@waitcounter "
# the dial: no number ("-"), or the players still to finish in a shared turn (CoopSharedTurn.StillToFinish)
DIALS = ("-", "1", "2", "3", "4")
# stands for the Steam name the lab's copies share: a copy's player name without its @playername step
STEAM_NAME = "Steam name"
# barrier steps that wait for a step of another copy
BARRIERS = {"@waitfp": "@sendfp", "@waitsynced": "@syncfp", "@waitsignal": "@signal"}
# steps that end a tactical mission on the copy that runs them (the win, the EndBattle cheat, the move to the
# mission's next map), the steps of another copy that wait for that end, and the steps that wait for a copy's turn
MISSION_ENDS = ("@winmission", "EndBattle", "@transfer")
END_WAITS = ("@waitstrategy", "@waitpostmission", "@waitmapchange")
TURN_WAITS = ("@waitmyturn", "@waitturn")
# steps after which a copy in a mission holds the frames of the turns played on other machines: its turn begins (the
# hand-over brings them), it loads the mission map (with the whole history), or the mission ends
FRAMES_IN = TURN_WAITS + ("@waittactical", "@passturns") + MISSION_ENDS + END_WAITS
# a step whose delay is this many seconds or more has a comment that says why, on the step's source line or a comment
# line right above it: a pause stands for a wait on a state, unless the delay itself is what the test checks
PAUSE_LIMIT = 5.0
LAB_SOURCES = tuple(sorted((REPO / "tests").glob("test_*.py")))


def log_keys(scenario: dict) -> set[str]:
    tags = set(scenario["steps"])
    return tags | {f"{t}1" for t in {*scenario["rejoin"], *scenario["restart"]}}


@cache
def known_lines() -> tuple[str, ...]:
    return tuple(line for line in KNOWN_LINES.read_text(encoding="utf-8").splitlines() if not line.startswith("#"))


@cache
def line_problem(line: str) -> str | None:
    """Why neither the mod nor a known engine line can hold this line (None: one can)."""
    if not line.strip():
        return "an empty line matches every log"
    if any(line in known for known in known_lines()) or ucsource.find_format(line):
        return None
    return "no format in the mod's sources holds it, and no known engine line (data/known_lines.log)"


@cache
def localized(section: str) -> dict[str, str]:
    """The texts of one section of the mod's English localization, by key."""
    found, inside = {}, False
    for line in LOCALIZATION.read_text(encoding="utf-8").splitlines():
        if line.startswith("["):
            inside = line.strip() == f"[{section}]"
        elif inside and (m := re.match(r'(\w+)="(.*)"\s*$', line)):
            found[m.group(1)] = m.group(2)
    return found


def body_tokens(cls: str, function: str, kind: str) -> list[str]:
    """The texts of the tokens of one kind ("word", "str") in a function of the mod or its lab harness; a string
    literal unquoted."""
    c = ucsource.code(ucsource.class_file(cls))
    span = c.body(function)
    return [ucsource.unquote(t.text) if kind == "str" else t.text for t in c.toks[span.start:span.end] if t.kind == kind]


def player_names(scenarios: list[dict]) -> tuple[str, ...]:
    """The names the scenarios give their players (@playername), as the counter writes them: cut to
    CoopRoster.MAX_NAME_CHARS (ShortName), without the characters CoopTurnCounter.Clean drops. A copy without the
    step has the lab's Steam name, which a test cannot know: STEAM_NAME stands for it."""
    names = set()
    for sc in scenarios:
        for tag in sc["steps"]:
            named = False
            for field in ("steps", "rejoin", "restart"):
                for step in sc[field].get(tag, []):
                    cmd = step.split("|", 1)[-1]
                    if cmd.lower().startswith("@playername "):
                        name = cmd.split(" ", 1)[1]
                        name = name[:21] + "..." if len(name) > 24 else name
                        names.add(re.sub("[<>&]", "", name))
                        named = True
            if not named:
                names.add(STEAM_NAME)
    return tuple(sorted(names))


@cache
def counter_texts(names: tuple[str, ...]) -> tuple[str, ...]:
    """Every "label / line / dial" the turn counter can show with these player names (CoopTurnCounter.Describe).
    Label: a literal of CoopTurnBanner.TurnText, alone or after a name in capitals. Line: a localized text of
    CoopSharedTurn that its counter lines take (CounterLine, WaitLine, CoopTurnCounter.SharedLine), with each name for
    %NAME, or a literal of CoopTurnCounter.LineText, alone or after a count or the names of one or two watchers."""
    labels = [pre + lit for lit in body_tokens("CoopTurnBanner", "TurnText", "str")
              for pre in ("", *(n.upper() for n in names))]
    texts = localized("CoopSharedTurn")
    keys = {w for cls, fn in (("CoopSharedTurn", "CounterLine"), ("CoopSharedTurn", "WaitLine"),
                              ("CoopTurnCounter", "SharedLine"))
            for w in body_tokens(cls, fn, "word") if w in texts}
    lines = [texts[k].replace("%NAME", n) for k in keys for n in (names if "%NAME" in texts[k] else ("",))]
    watchers = [*DIALS[1:], *names, *(f"{a}, {b}" for a in names for b in names if a != b)]
    lines += [pre + lit for lit in body_tokens("CoopTurnCounter", "LineText", "str")
              for pre in ("", *(w + " " for w in watchers))]
    return tuple(f"{label} / {line} / {dial}" for label in labels for line in lines for dial in DIALS)


def counter_problem(line: str, kind: str, names: tuple[str, ...]) -> str | None:
    """Why the turn counter cannot show the counter text of an expected line (a substring of a log line) or of a
    match line (a regular expression); None: it can, or the line names no counter text."""
    log = next((p for p in COUNTER_LOGS if p in line), None)
    if log is None:
        return None
    text = line.split(log, 1)[1]
    if kind == "match":
        try:
            shown = re.compile(text)
        except re.error:
            return None
        if any(shown.match(t) for t in counter_texts(names)):
            return None
    elif any(t.startswith(text) for t in counter_texts(names)):
        return None
    return (f"the turn counter shows no {text!r} (CoopTurnBanner.TurnText, CoopTurnCounter.LineText, the counter "
            f"lines of CoopSharedTurn in {LOCALIZATION.name}; player names {list(names)})")


def regex_samples(pattern: str) -> list[str]:
    """Shortest texts the regular expression matches, with "1" for a digit class and "x" for any other class or
    character, one for each part between its wildcard runs (".*", ".+": any text, spaces included), so the lint can
    look each up like an expected line."""
    c = re._constants

    def chars(items) -> str:
        negate = any(op is c.NEGATE for op, _ in items)
        for op, arg in items:
            if negate:
                return "y" if (c.LITERAL, ord("x")) in items else "x"
            if op is c.LITERAL:
                return chr(arg)
            if op is c.RANGE:
                return chr(arg[0])
            if op is c.CATEGORY:
                return {c.CATEGORY_DIGIT: "1", c.CATEGORY_SPACE: " "}.get(arg, "x")
        return "x"

    def text(items) -> str:
        out = ""
        for op, arg in items:
            if op is c.LITERAL:
                out += chr(arg)
            elif op is c.NOT_LITERAL:
                out += "y" if chr(arg) == "x" else "x"
            elif op is c.ANY:
                out += "x"
            elif op is c.IN:
                out += chars(arg)
            elif op in (c.MAX_REPEAT, c.MIN_REPEAT, c.POSSESSIVE_REPEAT):
                out += "\0" if list(arg[2]) == [(c.ANY, None)] else text(arg[2]) * arg[0]
            elif op in (c.SUBPATTERN, c.ATOMIC_GROUP):
                out += text(arg[-1])
            elif op is c.BRANCH:
                out += text(arg[1][0])
            elif op is c.CATEGORY:
                out += chars([(op, arg)])
        return out

    return [s for s in text(re._parser.parse(pattern)).split("\0") if len(re.sub(r"\W", "", s)) >= 4]


def step_problems(step: str, where: str, scenario: dict, tag: str, second: bool, sdk) -> list[str]:
    found = []
    if "|" not in step:
        return [f"{where}: {step!r} has no delay (\"delay|command\")"]
    delay, cmd = step.split("|", 1)
    try:
        if float(delay) < 0:
            found.append(f"{where}: {step!r} has a negative delay")
    except ValueError:
        found.append(f"{where}: {step!r}: the delay {delay!r} is not a number")
    if '"' in cmd:
        found.append(f"{where}: {step!r} holds a double quote (write_steps refuses it)")
    for ph in re.findall(r"\{[^}]*\}", cmd):
        if ph not in PLACEHOLDERS:
            found.append(f"{where}: {step!r}: the runner fills no {ph} (an f-string without its f?)")
        elif ph == "{fixture}" and tag not in scenario["fixtures"]:
            found.append(f"{where}: {step!r}: copy {tag} has no fixture for {{fixture}}")
        elif ph == "{saved}" and not second:
            found.append(f"{where}: {step!r}: {{saved}} names the first process's save; only a restart or rejoin "
                         "has one")
    for ph, value in PLACEHOLDERS.items():
        cmd = cmd.replace(ph, value)
    if cmd.startswith("@"):
        if ucsource.harness_handler(cmd[1:]) is None:
            found.append(f"{where}: {step!r}: no harness branch takes @{cmd[1:].split(' ')[0]} "
                         "(the harness logs \"unknown harness command\")")
        if cmd.lower().startswith(COUNTER_WAIT):
            wanted, names = cmd[len(COUNTER_WAIT):], player_names([scenario])
            if not any(wanted.lower() in t.lower() for t in counter_texts(names)):
                found.append(f"{where}: {step!r}: the turn counter shows no text with {wanted!r} (any case; "
                             f"CoopTurnBanner.TurnText, CoopTurnCounter.LineText, the counter lines of CoopSharedTurn "
                             f"in {LOCALIZATION.name}; player names {list(names)})")
    elif sdk is not None:
        name = cmd.split(" ", 1)[0].lower()
        if name not in ucsource.exec_functions(sdk):
            found.append(f"{where}: {step!r}: no exec function {name} in the mod or the SDK sources")
    return found


def commands(steps: list[str]) -> list[str]:
    return [s.split("|", 1)[1].split(" ", 1)[0] for s in steps if "|" in s]


def scenario_problems(n: int, sc: dict, sdk) -> list[str]:
    at = f"scenario {n}" if n else "scenario"
    found = []
    tags = sorted(sc["steps"])
    if tags != list(TAGS[:len(tags)]):
        found.append(f"{at}: steps for copies {tags}; the runner takes A, B, ... in order")
    for field in ("rejoin", "restart", "start_after", "extra_mods", "fixtures"):
        for tag in sc[field]:
            if tag not in sc["steps"]:
                found.append(f"{at}: {field} names copy {tag}, which has no steps")
    for tag in sc["apart"]:
        if tag not in sc["steps"]:
            found.append(f"{at}: apart names copy {tag}, which has no steps")
    for tag in set(sc["rejoin"]) & set(sc["restart"]):
        found.append(f"{at}: copy {tag} has rejoin and restart steps; the runner keeps only the restart")
    for tag, names in sc["extra_mods"].items():
        found += [f"{at}: extra mod {m} of copy {tag} does not start with {EXTRA_MOD_PREFIX}" for m in names
                  if not m.startswith(EXTRA_MOD_PREFIX)]
    for field, second in (("steps", False), ("rejoin", True), ("restart", True)):
        for tag, steps in sc[field].items():
            for i, step in enumerate(steps):
                found += step_problems(step, f"{at} {field}[{tag}][{i}]", sc, tag, second, sdk)
            delays = sum(float(s.split("|", 1)[0]) for s in steps if re.match(r"[\d.]+\|", s))
            if delays > sc["timeout"]:
                found.append(f"{at} {field}[{tag}]: its delays add up to {delays:.0f} s, past the run's timeout "
                             f"of {sc['timeout']:.0f} s")
            # a slowed copy (@slomo below 1) stretches the game's animations so that they outlast a wait; Zip Mode
            # shortens them again (run 20261210-021330-test_shared_hack-gdhyfd27: 5.2 s of replay, 17.4 s or more before)
            if not sc["normal_speed"] and any(float(s.split("@slomo ", 1)[1].split()[0]) < 1
                                              for s in steps if "|@slomo " in s):
                found.append(f"{at} {field}[{tag}]: slows its game with @slomo while Zip Mode shortens the animations "
                             "it stretches: give the scenario normal_speed=True")
    for tag, (other, line) in sc["start_after"].items():
        if other not in sc["steps"]:
            found.append(f"{at}: copy {tag} starts after copy {other}, which has no steps")
        if why := line_problem(line):
            found.append(f"{at}: copy {tag} starts after {other} logs {line!r}: {why}")
    for tag, other, line, seconds in sc["freezes"]:
        for named in (tag, other):
            if named not in sc["steps"]:
                found.append(f"{at}: a freeze names copy {named}, which has no steps")
        if why := line_problem(line):
            found.append(f"{at}: copy {tag} freezes once {other} logs {line!r}: {why}")
        if seconds <= 0:
            found.append(f"{at}: copy {tag} freezes for {seconds} s")
    if sc["end_on"]:
        tag, line = sc["end_on"]
        if tag not in sc["steps"]:
            found.append(f"{at}: end_on names copy {tag}, which has no steps")
        if why := line_problem(line):
            found.append(f"{at}: end_on {line!r}: {why}")
    every = [c for field in ("steps", "rejoin", "restart") for steps in sc[field].values() for c in commands(steps)]
    for barrier, sender in BARRIERS.items():
        if barrier in every and sender not in every:
            found.append(f"{at}: {barrier} waits for a {sender} step, and no copy has one")
    return found


def fingerprint_problems(n: int, sc: dict) -> list[str]:
    """problems() compares the last "hist" event (logged by @histinfo) of the final log of every copy not apart."""
    at = f"scenario {n}" if n else "scenario"
    found = []
    for tag in sc["steps"]:
        if tag in sc["apart"]:
            continue
        field = "restart" if tag in sc["restart"] else "rejoin" if tag in sc["rejoin"] else "steps"
        if "@histinfo" not in commands(sc[field][tag]):
            found.append(f"{at}: {field}[{tag}] has no @histinfo step: problems() reports \"final fingerprints "
                         f"differ: {tag}=\" (or put {tag} in apart)")
    return found


@cache
def step_literals(path: Path) -> tuple[tuple[re.Pattern, int, bool], ...]:
    """The step-shaped string literals of a Python source ("delay|command"; an f-string's fields match any text), each
    with its line and whether it has a reason: a comment on that line or a comment line right above it."""
    text = path.read_text(encoding="utf-8")
    lines = text.splitlines()
    comments = {tok.start[0] for tok in tokenize.generate_tokens(io.StringIO(text).readline)
                if tok.type == tokenize.COMMENT}
    tree = ast.parse(text)
    parts = {id(v) for node in ast.walk(tree) if isinstance(node, ast.JoinedStr) for v in node.values}
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.JoinedStr):
            pieces = [v.value if isinstance(v, ast.Constant) else None for v in node.values]
        elif isinstance(node, ast.Constant) and isinstance(node.value, str) and id(node) not in parts:
            pieces = [node.value]
        else:
            continue
        shape = "".join("{}" if p is None else p for p in pieces)
        if not re.match(r"(?:[\d.]+|\{\})\|", shape):
            continue
        pattern = re.compile("".join(".*" if p is None else re.escape(p) for p in pieces), re.S)
        above = lines[node.lineno - 2].lstrip() if node.lineno > 1 else ""
        found.append((pattern, node.lineno, node.lineno in comments or above.startswith("#")))
    return tuple(found)


def pause_problems(n: int, sc: dict, source: Path) -> list[str]:
    """Every step that pauses PAUSE_LIMIT seconds or more comes from a literal with a reason comment (step_literals):
    one of the test's own source if any makes it, else one of the lab test modules (shared step lists)."""
    at = f"scenario {n}" if n else "scenario"
    found = []
    for field in ("steps", "rejoin", "restart"):
        for tag, steps in sc[field].items():
            for step in steps:
                m = re.match(r"([\d.]+)\|", step)
                if not m or float(m[1]) < PAUSE_LIMIT:
                    continue
                homes = [(source, line, reason) for pattern, line, reason in step_literals(source)
                         if pattern.fullmatch(step)]
                homes = homes or [(path, line, reason) for path in LAB_SOURCES for pattern, line, reason
                                  in step_literals(path) if pattern.fullmatch(step)]
                where = f"{at} {field}[{tag}]: {step!r} pauses {float(m[1]):g} s"
                if not homes:
                    found.append(f"{where}, and no step literal of the lab test sources makes it: write it as one "
                                 "literal with a comment that says why it pauses")
                found += [f"{where} with no comment on its line or the line above that says why ({path.name}:{line})"
                          for path, line, reason in homes if not reason]
    return list(dict.fromkeys(found))


def turn_count_problems(n: int, sc: dict) -> list[str]:
    """A mission played to its end on counted turns: one copy ends a fixed number of its turns (@endturn) and then
    waits for the mission's end, which another copy brings after waiting for its own turns. The script counts on one
    turn per copy per round, while the game decides how many each copy gets: it passes over a group none of whose
    soldiers can act. One turn more or less leaves a copy waiting for a turn the other copy never ends (run
    20261129-174706-test_stronghold: the guest went on to @waitstrategy after its three turns, and the host's fourth
    @waitmyturn timed out). A copy that ends every further turn until the mission ends (@passturns before its wait)
    is safe, and so is a copy that ends the mission itself before its wait. Steps that wait for or end a number of
    turns with no mission end between the copies are not this pattern (test_missiontimer_coop)."""
    at = f"scenario {n}" if n else "scenario"
    lists = [(f"{field}[{tag}]", tag, commands(steps)) for field in ("steps", "rejoin", "restart")
             for tag, steps in sc[field].items()]
    enders = []
    for where, tag, cmds in lists:
        end = next((i for i, c in enumerate(cmds) if c in MISSION_ENDS and any(w in cmds[:i] for w in TURN_WAITS)),
                   None)
        if end is not None:
            enders.append((where, tag, cmds[end], sum(c in TURN_WAITS for c in cmds[:end])))
    found = []
    for where, tag, cmds in lists:
        # the first wait for a mission's end that follows @endturn steps with no @passturns and no mission end of the
        # copy's own after the last of them
        ended, passing, wait = 0, False, None
        for i, c in enumerate(cmds):
            if c == "@endturn":
                ended, passing = ended + 1, False
            elif c == "@passturns":
                passing = True
            elif c in MISSION_ENDS:
                ended, passing = 0, False
            elif c in END_WAITS:
                if ended and not passing:
                    wait = i
                    break
                ended, passing = 0, False
        if wait is None:
            continue
        for other, other_tag, end, turns in enders:
            if other_tag != tag:
                found.append(f"{at}: {where} waits for the mission's end ({cmds[wait]}) after {ended} @endturn "
                             f"steps, and {other} ends the mission ({end}) after {turns} turn waits: the game decides "
                             "how many turns each copy gets, and one more or less leaves a copy waiting for a turn "
                             f"the other never ends (end {where}'s further turns with @passturns before its wait)")
    return found


def watching_fp_problems(n: int, sc: dict) -> list[str]:
    """A copy ends its turn in a mission and waits for a fingerprint (@waitfp) before its next turn. A copy that
    watches gets the frames of the turns after its own only with its next turn: each hand-over carries the frames
    since the last one. The sender's fingerprint, taken after turns it played since, can hold changes the watcher
    has no frames of yet: in the aliens' turn a pod comes into view and each soldier rolls for will (run
    20261130-021608-test_guestdies_launch[wait]: four will rolls in the aliens' turn after the guest's, and the
    guest's @waitfp timed out with the soldier part it had before the mission)."""
    at = f"scenario {n}" if n else "scenario"
    found = []
    for field in ("steps", "rejoin", "restart"):
        for tag, steps in sc[field].items():
            cmds = commands(steps)
            for i, c in enumerate(cmds):
                last = next((p for p in reversed(cmds[:i]) if p == "@endturn" or p in FRAMES_IN), None)
                if c == "@waitfp" and last == "@endturn":
                    found.append(f"{at}: {field}[{tag}] waits for a fingerprint (@waitfp) after its @endturn and "
                                 "before its next turn: a copy that watches gets the frames of the turns after its "
                                 "own only with its next turn (wait for it with @waitmyturn first, and send the "
                                 "fingerprint after the hand-over: @endturn, then @sendfp)")
    return found


def handover_fp_problems(n: int, sc: dict) -> list[str]:
    """problems() compares the last @histinfo of every copy not apart (fingerprint_problems). A copy that takes it after
    its @endturn, with no step after it that brings frames, holds the mission as of its hand-over; a copy that takes
    it after a turn wait holds the turns played since, the aliens' turn among them. Without a fingerprint barrier
    between that turn wait and its @histinfo, the run compares two moments of the mission, which differ once the turns
    between change the campaign (run 20261209-062818-test_restart_mission-jirvciad: the guest took its fingerprint
    right after its @endturn and the host after the aliens' turn, whose three will rolls changed sol:)."""
    at = f"scenario {n}" if n else "scenario"
    lasts = {}
    for tag in sc["steps"]:
        if tag in sc["apart"]:
            continue
        field = "restart" if tag in sc["restart"] else "rejoin" if tag in sc["rejoin"] else "steps"
        cmds = commands(sc[field][tag])
        if "@histinfo" not in cmds:
            continue
        hist = len(cmds) - 1 - cmds[::-1].index("@histinfo")
        last = next((i for i in range(hist - 1, -1, -1) if cmds[i] == "@endturn" or cmds[i] in FRAMES_IN), None)
        if last is not None:
            lasts[tag] = (f"{field}[{tag}]", cmds[last], "@waitfp" in cmds[last + 1:hist])
    found = []
    for tag, (where, last, waits) in lasts.items():
        # a copy that waits for a fingerprint after its @endturn compares there (watching_fp_problems checks that wait)
        if last != "@endturn" or waits:
            continue
        for other, (other_where, other_last, barrier) in lasts.items():
            if other != tag and other_last in TURN_WAITS and not barrier:
                found.append(f"{at}: {where} takes its final fingerprint (@histinfo) after its @endturn, and "
                             f"{other_where} after its {other_last} with no @waitfp before it: the run compares the "
                             "mission before and after the turns between (wait for the turn the hand-over gives "
                             "with @waitmyturn and compare there: @endturn, then @sendfp on one copy, @waitfp on the "
                             "other)")
    return found


def check_problems(n: int, check: dict, keys: set[str], names: tuple[str, ...]) -> list[str]:
    at = f"check {n}" if n else "check"
    found = []
    for kind in ("expect", "forbid", "match"):
        for key, lines in check[kind].items():
            if key not in keys and kind != "forbid":
                found.append(f"{at}: {kind} lines for log {key}, which the run does not have: problems() never "
                             "reads them")
            for line in lines:
                if kind == "match":
                    try:
                        samples = regex_samples(line)
                    except re.error as e:
                        found.append(f"{at}: match[{key}] {line!r} is no regular expression: {e}")
                        continue
                    if any(re.search(line, known) for known in known_lines()):
                        continue
                    found += [f"{at}: match[{key}] {line!r} (text it matches: {sample!r}): {why}"
                              for sample in samples if (why := line_problem(sample))]
                elif why := line_problem(line):
                    found.append(f"{at}: {kind}[{key}] {line!r}: {why}")
                # a forbidden counter text may be one the counter no longer shows: a guard against old words
                if kind != "forbid" and (why := counter_problem(line, kind, names)):
                    found.append(f"{at}: {kind}[{key}] {line!r}: {why}")
    return found


def lint(rec: dict, sdk=None) -> list[str]:
    """The findings of one recorded lab test."""
    found = []
    if not rec["played"]:
        found.append(f"the test ended before it played a scenario: {rec['error']}")
    found += [f"reads log {key}, which its run does not have" for key in rec["missing_logs"]]
    keys = set()
    for n, sc in enumerate(rec["scenarios"]):
        keys |= log_keys(sc)
        found += scenario_problems(n if len(rec["scenarios"]) > 1 else 0, sc, sdk)
        if rec["checks"]:
            found += fingerprint_problems(n if len(rec["scenarios"]) > 1 else 0, sc)
            found += handover_fp_problems(n if len(rec["scenarios"]) > 1 else 0, sc)
        found += turn_count_problems(n if len(rec["scenarios"]) > 1 else 0, sc)
        found += watching_fp_problems(n if len(rec["scenarios"]) > 1 else 0, sc)
        found += pause_problems(n if len(rec["scenarios"]) > 1 else 0, sc, Path(rec["source"]))
    names = player_names(rec["scenarios"])
    for n, check in enumerate(rec["checks"]):
        found += check_problems(n if len(rec["checks"]) > 1 else 0, check, keys, names)
    return found


def record() -> list[dict]:
    """Runs tests.offline.dryrun in a python -O process and returns its records."""
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "records.json"
        subprocess.run([sys.executable, "-O", "-m", "tests.offline.dryrun", str(out)], cwd=REPO, check=True,
                       capture_output=True, text=True)
        return json.loads(out.read_text(encoding="utf-8"))


def main() -> None:
    sdk = ucsource.sdk_root()
    if sdk is None:
        print("SDK sources not found (XCOM2_SDK): console commands are not checked")
    for rec in record():
        for problem in lint(rec, sdk):
            print(f"{rec['id']}: {problem}")


if __name__ == "__main__":
    main()
