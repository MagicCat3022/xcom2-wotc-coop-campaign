"""Avenger follow mode with two copies (CoopFollow and its screen families CoopFollowRooms, CoopFollowArmory and
CoopFollowLists). The host holds control and walks every screen follow mode mirrors: five facility rooms (the
research list on top of the Laboratory), the Armory screens with a soldier change and an equip, and the list screens.
The guest follows: it opens each screen, shows each selection, redraws the loadout after the equip, and a click or a
key on a mirrored screen changes nothing. A dialog box on the guest stays above the screens it opens while the
Laboratory and the research list open. On the Armory main menu the host opens customization, which no family
mirrors, and the guest stays on the main menu. The guest shows the host with a long name and chats from its follow
bar. Then the guest stops following while a mirrored screen is open, follows again, and asks for control from the
follow bar twice: the host says no, and the guest still follows; then yes, and following ends. The guest's room
clicks work after that. The host follows the guest through the Armory and an equip, so the guest's batches reach a
follower through the host's receive path.

The checks read the "CoopFollow" lines of both logs: the follower shows every chain of screens the holder changed to,
in order; it holds no frame of its own while it follows; the holder never counts it as editing; no CoopFollow class
accesses None. Both copies take a screenshot at six points (SHOTS), and the follower's shot draws the holder's screen,
selected row, soldier and room parts, its follow bar at the top edge, and no co-op tag or panel ("shot:" lines,
shot_problems).
"""
import math
import re

from coopkit.runner import Scenario
from tests.test_strategy import BATON_RULES, GUEST, HOST, NEXT_PART, PART_LINE, split_parts

HOST_SLOT, GUEST_SLOT = 0, 1
# XComHQ.GetSoldiers() of the cheat start: the twelve starting soldiers (rookies and one faction hero), then the
# soldiers of XGStrategy.DebugInitSoldiers in DEBUG_StartingSoldierClasses order (Ranger, Sharpshooter, ... at rank 1,
# no rank-up pending). These two open UIArmory_Promotion; a rookie has no promotion screen and a hero has
# UIArmory_PromotionHero.
SOLDIER, OTHER_SOLDIER = 12, 13
# the guest's mark while the host's customization screen is up (prefix_problems)
CUSTOMIZE_MARK = "customize open"
CUSTOMIZE = "UICustomize"    # the class prefix: UICustomize_Menu, or UICustomize_SparkMenu for a SPARK

SENT = re.compile(r"^\[([\d.]+)\] CoopFollow: follow: sent want=\d+ (.*?)(?: unmirrored=(.*?))?\r?$", re.M)
SHOWN = re.compile(r"CoopFollow: follow: shown (.*?)\r?$", re.M)
STARTED = "CoopFollow: follow: started following player "
STOPPED = "CoopFollow: follow: stopped: "
FRAMES = re.compile(r"CoopFollow: follow: frames history=\d+ remote=\d+ local=(-?\d+)")
OWN_FRAME = "CoopCampaign: local frame without baton: "
LOCK_TEST = re.compile(r"CoopFollow: follow: (click|key) test top=(\S+) before=(.*?) after=(.*?) frames=(-?\d+)\r?$",
                       re.M)
LOCK_FAILED = re.compile(r"CoopFollow: follow: (?:click|key) test failed: [^\r\n]*")
REDRAW = re.compile(r"CoopFollow: follow: redraw UIArmory_Loadout objects=([\d,]+)")
EQUIP = "CoopFollow: fdrive: fequip top=UIArmory_Loadout"
DRIVE_FAILED = re.compile(r"CoopFollow: fdrive: [^\r\n]* failed: [^\r\n]*")
NOT_OPENED = re.compile(r"CoopFollow: follow: could not open [^\r\n]*")
CUSTOMIZE_OPENED = f"CoopFollow: fdrive: fopen customize top={CUSTOMIZE}"
STOP_STEP = re.compile(r"CoopHarness: step \d+ cmd=@(followbar stop|followbar take|follow off)\s*$")
SHOT_LINE = re.compile(r"CoopContent: shot: (.*?)\r?$")
# the longest name Steam allows (32 characters): the host plays with it, and the guest's follow bar shortens it to
# CoopRoster.MAX_NAME_CHARS
LONG_NAME = "Meowster's Kitten Extraordinaire"
SHORT_NAME = "Meowster's Kitten Ext..."
# the follow bar as a follower's shot draws it (CoopFollowBar): its text, its buttons (a guest's control button asks;
# chat is the H key, not a button) and the box around them all (FitText)
FOLLOW_BAR = [f"drawn CoopFollowBarText on CoopHUDScreen: Watching {SHORT_NAME}",
              "drawn CoopFollowStop on CoopHUDScreen: Stop following",
              "drawn CoopFollowTake on CoopHUDScreen: Ask for command",
              "drawn CoopFollowBarFit on CoopHUDScreen: fits"]
# the co-op tag and panel of the Avenger HUD (CoopPlayersPanel: the tag, the header and the rows), which take no clicks
# while following (CoopFollow.Lock): hidden then, as the follow bar has its own buttons
# the words a run before v0.2.10 used in place of "command" in these lines
CONTROL_WORDS = {"Ask for control": "Ask for command", "you have control": "you have command"}
HIDDEN_WHILE_FOLLOWING = ["drawn CoopTag on ", "drawn CoopHUDHeader on ", "drawn CoopPlayerRow on ",
                          "drawn CoopPanelAction on "]
# the parts of a facility room that UIFacility hides when the room loses the focus (CoopContentTests.LogDrawnRoom)
ROOM_PARTS = ["FacilityHeader", "StaffSlots", "UpgradeButton"]
CHAT_LINE = "Watching along"
ROOM_CLICK = re.compile(r"CoopFollow: roomclick Laboratory top=(\S+)")
CHAT_INPUT = re.compile(r"CoopFollow: follow: chat input [^\r\n]*")
ASK_EVENTS = re.compile(r"CoopFollow: followbar take clicked following=\w+|CoopCampaign: baton request: the holder said no"
                        r"|CoopFollow: follow: stopped: [^\r\n]*")
# a script warning from a CoopFollow class: the warning, the object, the function (CoopFollowArmory:Read:0754)
FOLLOW_WARNING = re.compile(r"ScriptWarning: Accessed None[^\r\n]*\r*\n\t[^\r\n]*\r*\n\t"
                            r"Function (?:WOTCCoopCampaign|WOTCCoopLabHarness)\."
                            r"(CoopFollow\w*:\w+):")
# The follower opens only the latest chain it received, so it may pass over a chain the holder replaced at once (a
# list that selects its first row a moment after it opens). Each step of the scenario (lockstep) keeps its chain for
# about 3 s: its two fingerprint barriers and the follower's wait.
SETTLE = 2.0


def top_class(chain: str) -> str:
    """The class of a chain's last screen ("" for base)."""
    return "" if chain == "base" else chain.split(" > ")[-1].split("{", 1)[0]


def holder_chains(before: str, window: str) -> list[tuple[float, str]]:
    """The chains the holder changed to in window (part of its log; before: its log up to the window), with the time
    of each: one per change (a sent line for a new want or activity text repeats the chain), without chains it
    replaced within SETTLE seconds and without the chain it held when the window began."""
    held = ([chain for _, chain, _ in SENT.findall(before)] or ["base"])[-1]
    runs = []
    for at, chain, _ in SENT.findall(window):
        if not runs or runs[-1][1] != chain:
            runs.append((float(at), chain))
    kept = []
    for (at, chain), until in zip(runs, [at for at, _ in runs[1:]] + [math.inf]):
        if until - at >= SETTLE and (kept[-1][1] if kept else held) != chain:
            kept.append((at, chain))
    return kept


def order_problems(before: str, window: str, follower_log: str, holder: str, follower: str) -> list[str]:
    """The follower showed every chain the holder changed to while it followed (holder_chains), in the holder's
    order; it may show more (its start, a chain shown again after it followed again). The chains it did not show in
    order are the holder's chains outside the longest common subsequence of both lists, so one chain shown out of order
    is one problem."""
    chains = holder_chains(before, window)
    if not chains:
        return [f"{holder}: changed no screen while {follower} followed"]
    shown = SHOWN.findall(follower_log)
    # longest[i][j]: the length of the longest common subsequence of chains[i:] and shown[j:]
    longest = [[0] * (len(shown) + 1) for _ in range(len(chains) + 1)]
    for i in reversed(range(len(chains))):
        for j in reversed(range(len(shown))):
            longest[i][j] = longest[i + 1][j + 1] + 1 if chains[i][1] == shown[j] else max(longest[i + 1][j],
                                                                                          longest[i][j + 1])
    found, i, j, last = [], 0, 0, "it started following"
    while i < len(chains):
        if j < len(shown) and chains[i][1] == shown[j]:
            last, i, j = repr(shown[j]), i + 1, j + 1
        elif j < len(shown) and longest[i][j + 1] >= longest[i + 1][j]:
            j += 1
        else:
            found.append(f"{follower}: did not show {chains[i][1]!r}, which {holder} sent at {chains[i][0]:.2f} s, "
                         f"in order (after {last})")
            i += 1
    return found


def frame_problems(log: str, tag: str) -> list[str]:
    """From each "follow: started" line to its "follow: stopped:" line (or the log's end) the copy's history held
    the same number of its own frames: every frames line there (the start's, the stop's, @followframes) has the same
    local count, and the copy submitted no frame of its own (CoopSession's "local frame without baton")."""
    sessions = []
    for line in log.splitlines():
        if STARTED in line:
            sessions.append((line.strip(), [], []))
        elif STOPPED in line:
            sessions.append(None)
        elif sessions and sessions[-1]:
            if m := FRAMES.search(line):
                sessions[-1][1].append(int(m[1]))
            elif OWN_FRAME in line:
                sessions[-1][2].append(line.strip())
    sessions = [s for s in sessions if s]
    if not sessions:
        return [f"{tag}: never followed"]
    found = []
    for start, local, own in sessions:
        if len(local) < 2:
            found.append(f"{tag}: {len(local)} frames line(s) from {start!r} to its stop, expected one at each end")
        elif len(set(local)) > 1:
            found.append(f"{tag}: its own frames changed while it followed ({start!r}): local={local}")
        found += [f"{tag}: made a frame while it followed ({start!r}): {line}" for line in own]
    return found


def lock_problems(log: str, tag: str, clicks: list[str], keys: list[str]) -> list[str]:
    """The follower's @followclick and @followkey steps each ran on the screen the scenario names (clicks, keys:
    the top screen of each, in order) and changed nothing: the same chain before and after, and no frame."""
    found = [f"{tag}: {line}" for line in LOCK_FAILED.findall(log)]
    for kind, want in (("click", clicks), ("key", keys)):
        tests = [m.groups()[1:] for m in LOCK_TEST.finditer(log) if m[1] == kind]
        if [top for top, *_ in tests] != want:
            found.append(f"{tag}: {kind} tests on {[top for top, *_ in tests]}, the scenario's on {want}")
        found += [f"{tag}: the {kind} on {top} changed the follower: before={before} after={after} frames={frames}"
                  for top, before, after, frames in tests if before != after or frames != "0"]
    return found


def redraw_problems(window: str, follower_log: str, holder: str, follower: str) -> list[str]:
    """After each equip of the holder in window (@fequip on the loadout), the follower redrew its loadout with the
    soldier among the changed objects. The follower showed the holder's chain of the moment (its last sent chain, with
    the soldier as the loadout's ObjectID) only once every earlier batch had merged, so the first redraw of the soldier
    after that shown line comes from the equip's batch."""
    found, chain, at, equips = [], "", 0, 0
    for line in window.splitlines():
        if m := SENT.search(line):
            chain = m[2]
        elif EQUIP in line:
            equips += 1
            unit = re.search(r"UIArmory_Loadout\{obj=(\d+)", chain)
            shown = next((m for m in SHOWN.finditer(follower_log, at) if m[1] == chain), None)
            redraw = next((r for r in REDRAW.finditer(follower_log, shown.end()) if unit[1] in r[1].split(",")),
                          None) if unit and shown else None
            if not unit:
                found.append(f"{holder}: equipped with no loadout in its last sent chain: {chain!r}")
            elif not shown:
                found.append(f"{follower}: did not show {chain!r}, where {holder} equipped unit {unit[1]}")
            elif not redraw:
                found.append(f"{follower}: did not redraw the loadout of unit {unit[1]} after {holder} equipped it")
            else:
                at = redraw.end()
    if not equips:
        found.append(f"{holder}: no equip on the loadout while {follower} followed")
    return found


def editing_problems(window: str, holder: str, follower_slot: int) -> list[str]:
    """The holder never saw the follower as editing (CoopActivity's line for the other player's activity)."""
    return [f"{holder}: saw player {follower_slot} editing while it followed: {line.strip()}" for line in
            re.findall(rf"CoopActivity: activity of player {follower_slot}: [^\r\n]* editing=true[^\r\n]*", window)]


def stop_problems(log: str, tag: str) -> list[str]:
    """Each step that ends following (the bar's Stop following, its control button once control arrives, @follow off)
    ran while the copy followed, and a "follow: stopped:" line came after it, before the copy followed again."""
    found, following, pending = [], False, None
    for line in log.splitlines():
        if STARTED in line:
            if pending:
                found.append(f"{tag}: no stop after @{pending}")
            following, pending = True, None
        elif STOPPED in line:
            following, pending = False, None
        elif m := STOP_STEP.search(line):
            if following:
                pending = m[1]
            else:
                found.append(f"{tag}: @{m[1]} ran while it did not follow")
    return found + ([f"{tag}: no stop after @{pending}"] if pending else [])


def prefix_problems(window: str, follower_log: str, holder: str, follower: str) -> list[str]:
    """A screen no family mirrors (customization, over the Armory main menu) leaves the follower on the mirrored
    screens below it. The holder's first sent line after it opened ends with the main menu and carries the screen's
    activity text (unmirrored=); the follower's first click test after its CUSTOMIZE_MARK ran on the main menu; and
    no follower line names the customization screen."""
    found = []
    opened = window.find(CUSTOMIZE_OPENED)
    sent = SENT.search(window, opened) if opened >= 0 else None
    if not sent or sent[3] is None or top_class(sent[2]) != "UIArmory_MainMenu":
        found.append(f"{holder}: its first sent line after it opened {CUSTOMIZE} does not end with the main menu "
                     f"and an unmirrored= text: {sent[0].strip() if sent else None!r}")
    mark = follower_log.find(f"CoopContent: mark {CUSTOMIZE_MARK}")
    click = next((m for m in LOCK_TEST.finditer(follower_log, mark) if m[1] == "click"), None) if mark >= 0 else None
    if not click or click[2] != "UIArmory_MainMenu" or top_class(click[3]) != "UIArmory_MainMenu":
        found.append(f"{follower}: its click test while {CUSTOMIZE} was up did not run on the main menu: "
                     f"{click[0].strip() if click else None!r}")
    if named := re.search(rf"[^\r\n]*{CUSTOMIZE}[^\r\n]*", follower_log):
        found.append(f"{follower}: names {CUSTOMIZE}: {named[0].strip()}")
    return found


def failure_problems(log: str, tag: str) -> list[str]:
    """Every holder step of the scenario ran ("fdrive: <cmd> failed:") and the follower opened every screen it got
    ("follow: could not open")."""
    return [f"{tag}: {line}" for pattern in (DRIVE_FAILED, NOT_OPENED) for line in pattern.findall(log)]


def shots(log: str) -> list[list[str]]:
    """The lines each @shot of the copy logged (CoopContentTests.LogDrawn) without their prefix, one list per shot."""
    found = []
    for line in log.splitlines():
        if "CoopContent: shot taken" in line:
            found.append([])
        elif found and (m := SHOT_LINE.search(line)):
            found[-1].append(m[1])
    return found


def shot_problems(holder_log: str, follower_log: str, holder: str, follower: str) -> list[str]:
    """Both copies took a @shot at each of SHOTS (screen class, key controls[, the holder's screen class when it
    differs]) while the follower showed the holder's chain: each shot shows the screen; the follower draws each key
    control's lines on it as the holder draws them (the selected row of each list, the soldier in the header) and the
    room parts (ROOM_PARTS) the holder draws, no more; it draws its follow bar (FOLLOW_BAR) and none of the Control
    box's buttons (HIDDEN_WHILE_FOLLOWING)."""
    held, followed = shots(holder_log), shots(follower_log)
    if len(held) != len(SHOTS) or len(followed) != len(SHOTS):
        return [f"{holder} took {len(held)} shots and {follower} {len(followed)}, the scenario has {len(SHOTS)}"]
    found = []
    for (top, keys, *holder_top), held_lines, followed_lines in zip(SHOTS, held, followed):
        # the Armory and list screens sit in the 3D movie, the rooms in the 2D movie
        for tag, lines, shown in ((holder, held_lines, (holder_top or [top])[0]), (follower, followed_lines, top)):
            if not any(line.startswith(f"shown {shown} in the ") for line in lines):
                found.append(f"{tag}: its shot on {top} does not show {shown}")
        for key in keys:
            want = sorted(line for line in held_lines if line.startswith(f"drawn {key} on {top}: "))
            got = sorted(line for line in followed_lines if line.startswith(f"drawn {key} on {top}: "))
            if not want or got != want:
                found.append(f"{follower}: its shot on {top} draws {got}, {holder}'s draws {want}")
        for part in ROOM_PARTS:
            want = sorted(line for line in held_lines if line.startswith(f"drawn {part} on "))
            got = sorted(line for line in followed_lines if line.startswith(f"drawn {part} on "))
            if got != want:
                found.append(f"{follower}: its shot on {top} draws {got}, {holder}'s draws {want}")
        found += [f"{follower}: its shot on {top} does not draw {bar!r}" for bar in FOLLOW_BAR
                  if not any(command_words(line).startswith(bar) for line in followed_lines)]
        found += [f"{follower}: its shot on {top} draws {line!r}" for line in followed_lines
                  if any(line.startswith(hidden) for hidden in HIDDEN_WHILE_FOLLOWING)]
    return found


def command_words(text: str) -> str:
    """The text with the words of a run before v0.2.10 (CONTROL_WORDS) in today's words."""
    for old, new in CONTROL_WORDS.items():
        text = text.replace(old, new)
    return text


def ask_problems(follower_part: str, follower: str) -> list[str]:
    """In its part of the scenario that asks for control (follower_part), the follower asked from the follow bar
    while it followed, the holder said no, the follower asked again while it still followed, and following ended once
    control arrived."""
    want = ["CoopFollow: followbar take clicked following=true", "CoopCampaign: baton request: the holder said no",
            "CoopFollow: followbar take clicked following=true", "CoopFollow: follow: stopped: you have command"]
    got = ASK_EVENTS.findall(command_words(follower_part))
    return [] if got == want else [f"{follower}: asked for control with {got}, not {want}"]


def chat_problems(holder_log: str, follower_log: str, holder: str, follower: str) -> list[str]:
    """The follower opened the chat with H while it followed: the chat window's input row opened and
    had the mouse while the stack's input gate stayed shut (the row types through the raw input), and its line
    (CHAT_LINE) reached both copies."""
    found = []
    opened = CHAT_INPUT.findall(follower_log)
    if opened != ["CoopFollow: follow: chat input open=true mouse=true gate=true following=true"]:
        found.append(f"{follower}: its chat input while it followed: {opened}")
    found += [f"{tag}: no chat line {CHAT_LINE!r}" for tag, log in ((holder, holder_log), (follower, follower_log))
              if not re.search(rf"CoopChat: chat [^\r\n]*: {CHAT_LINE}\r*$", log, re.M)]
    return found


def room_click_problems(log: str, tag: str) -> list[str]:
    """After following ended, a click on the Laboratory in the Avenger view opened its room (@roomclick)."""
    tops = ROOM_CLICK.findall(log)
    return [] if tops == ["UIFacility_Labs"] else [f"{tag}: its clicks on the Laboratory left on top: {tops}"]


def warning_problems(log: str, tag: str) -> list[str]:
    """No CoopFollow class accessed None (a script warning names the class and function)."""
    return [f"{tag}: accessed None in {where}" for where in sorted(set(FOLLOW_WARNING.findall(log)))]


def control_problems(logs: dict[str, str]) -> list[str]:
    """What test_follow's run did wrong with control, chat and room clicks around following, and its script
    warnings (the parts as follow_problems reads them)."""
    a, b = logs["A"], logs["B"]
    _, _, asking, _ = split_parts(logs, 4)
    return (ask_problems(asking["B"], "B") + chat_problems(a, b, "A", "B") + room_click_problems(b, "B")
            + warning_problems(a, "A") + warning_problems(b, "B"))


def lockstep(steps: list[tuple]) -> tuple[list[str], list[str]]:
    """The holder's and the follower's steps for (command, top[, follower commands[, holder commands]]) steps. The
    holder runs each command; the follower waits until it shows the holder's chain with the screen class top on top
    (base: none), then runs its own commands. Fingerprint barriers keep the copies in step. After its command the
    holder sends its fingerprint and runs its own commands, and the follower's wait for that fingerprint ends once the
    holder's frames have merged; the holder's new chain goes out within 0.25 s of the change, so it has arrived by
    then. After its commands the follower sends its fingerprint, and the holder waits for it before its next command:
    the follower shows every chain, and its shots, click and key tests run on a screen the holder leaves alone."""
    holder, follower = [], []
    for cmd, top, *extra in steps:
        holder += [f"0.5|@{cmd}", "0.5|@sendfp", *(extra[1] if len(extra) > 1 else []), "0.2|@waitfp"]
        follower += ["0.2|@waitfp", f"1|@waitfollow {top}", *(extra[0] if extra else []), "0.2|@sendfp"]
    return holder, follower


FOLLOW_FRAMES = ["1|@followframes"]
# each test logs its line 1 s after its input; the follower's fingerprint goes out after both lines
LOCK_TESTS = ["1|@followclick", "2|@followkey", "2|@followframes"]
# a click on a research row changes nothing on the follower even without the input lock, so the research list gets the
# key test only
KEY_TEST = ["1|@followkey", "2|@followframes"]
# both copies' screenshots of the same moment (shot_problems), at SHOTS: the screen class and its key controls (and
# the holder's screen class when it differs)
SHOT = ["1|@shot"]
# OTHER_SOLDIER is a SPARK: customization opens UICustomize_SparkMenu
SHOTS = [("UIChooseResearch", ["SelectedItem"]), ("UIFacility_Labs", []), ("UIArmory_MainMenu", ["SoldierHeader"]),
         ("UIArmory_Loadout", ["SelectedItem", "SoldierHeader"]), ("UIArmory_MainMenu", [], "UICustomize_SparkMenu"),
         ("UIInventory_BuildItems", ["SelectedItem"])]
# the guest's chat with the H key while it follows, on the Avenger (the chat window hides over game screens)
# (chat_problems)
CHAT = ["1|@input KEY_H", "1|@followinput", f"1|@chatsend {CHAT_LINE}"]


def screen(key: str, top: str, *changes: str) -> list[tuple]:
    """The holder opens a screen from the Avenger (@fopen key), makes each change (@fselect, @ftab, @closescreen of a
    popup over it) and closes it."""
    return [(f"fopen {key}", top), *((change, top) for change in changes), (f"closescreen {top}", "base", FOLLOW_FRAMES)]


# the research list on top of the Laboratory, whose staff slot list is open beneath it, three more rooms with a staff
# slot list (CoopFollowRooms: fselect n opens slot n's list, fselect -1 closes it), and the Hangar, whose screen class
# with the Alien Hunters DLC is UIFacility_HuntersLodge. The Psi Lab's first visit shows its intro alert over the room.
# The guest's dialog box (@dialog in its setup) stays above the Laboratory and the research list while they open
# (UIScreenStack.ForceStackOrder), then closes.
ROOMS = [("fopen room Laboratory", "UIFacility_Labs"), ("fselect 0", "UIFacility_Labs"),
         ("fopen research", "UIChooseResearch", ["1|@dialogcancel"]), ("fselect 1", "UIChooseResearch"),
         ("fselect 2", "UIChooseResearch", SHOT + KEY_TEST, SHOT),
         ("closescreen UIChooseResearch", "UIFacility_Labs", SHOT, SHOT),
         ("fselect -1", "UIFacility_Labs"), ("closescreen UIFacility_Labs", "base", FOLLOW_FRAMES)] \
    + screen("room Workshop", "UIFacility_Workshop", "fselect 0") \
    + screen("room ProvingGround", "UIFacility_ProvingGround", "fselect 0") \
    + screen("room PsiChamber", "UIFacility_PsiLab", "closescreen UIAlert", "fselect 0") \
    + screen("room Hangar", "UIFacility_HuntersLodge")
# a soldier change on the main menu; the loadout's primary weapon list (ftab 1), where the equip makes a merge for
# the redraw; customization, which no family mirrors, over the main menu: the guest's bar names it after the host's
# long name; the guest chats once the Armory is closed (the chat window hides over it)
ARMORY = [(f"fopen armory {SOLDIER}", "UIArmory_MainMenu"),
          (f"fselect {OTHER_SOLDIER}", "UIArmory_MainMenu", SHOT, SHOT),
          ("fopen loadout", "UIArmory_Loadout"), ("ftab 1", "UIArmory_Loadout"),
          ("fequip", "UIArmory_Loadout", SHOT + FOLLOW_FRAMES + LOCK_TESTS, SHOT),
          ("closescreen UIArmory_Loadout", "UIArmory_MainMenu"),
          ("fopen promotion", "UIArmory_Promotion"), ("fselect 0", "UIArmory_Promotion"),
          ("fselect 1", "UIArmory_Promotion"), ("closescreen UIArmory_Promotion", "UIArmory_MainMenu"),
          ("fopen implants", "UIInventory_Implants"), ("closescreen UIInventory_Implants", "UIArmory_MainMenu"),
          ("fopen weaponupgrade", "UIArmory_WeaponUpgrade"),
          ("closescreen UIArmory_WeaponUpgrade", "UIArmory_MainMenu"),
          ("fopen customize", "UIArmory_MainMenu",
           SHOT + [f"0.2|@mark {CUSTOMIZE_MARK}", "1|@followclick", "2|@followframes"], SHOT),
          (f"closescreen {CUSTOMIZE}", "UIArmory_MainMenu"),
          ("closescreen UIArmory_MainMenu", "base", FOLLOW_FRAMES + CHAT)]
# the facility upgrade list has one or two rows and the facility list one (the Power Relay); build mode's lists open
# on top of UIBuildFacilities
LISTS = screen("shadowchamber", "UIChooseResearch") \
    + screen("project", "UIChooseProject", "fselect 1", "fselect 2") \
    + screen("gts", "UIOfficerTrainingSchool", "fselect 1", "fselect 2") \
    + screen("chooseclass", "UIChooseClass", "fselect 1", "fselect 2") \
    + screen("psi", "UIChoosePsiAbility", "fselect 1") \
    + [("fopen builditems", "UIInventory_BuildItems"), ("fselect 2", "UIInventory_BuildItems"),
       ("ftab 1", "UIInventory_BuildItems"), ("fselect 1", "UIInventory_BuildItems", SHOT, SHOT),
       ("closescreen UIInventory_BuildItems", "base", FOLLOW_FRAMES)] \
    + [("fopen buildfacilities", "UIBuildFacilities"), ("fopen choosefacility", "UIChooseFacility"),
       ("closescreen UIChooseFacility", "UIBuildFacilities"), ("fopen upgradefacility", "UIChooseUpgrade"),
       ("fselect 0", "UIChooseUpgrade"), ("closescreen UIChooseUpgrade", "UIBuildFacilities"),
       ("closescreen UIBuildFacilities", "base", FOLLOW_FRAMES)] \
    + screen("storage", "UIInventory_Storage", "fselect 1", "fselect 2") \
    + screen("recruit", "UIRecruitSoldiers", "fselect 1", "fselect 2") \
    + screen("personnel", "UIPersonnel_Armory", "fselect 1", "fselect 2") \
    + screen("personnel all", "UIPersonnel", "fselect 1", "ftab 1", "ftab 2")
# the guest stops following from the bar while the main menu is mirrored (and locked), and follows again
STOP_AGAIN = [(f"fopen armory {SOLDIER}", "UIArmory_MainMenu",
               ["1|@followbar stop", "2|@follow on", "1|@waitfollow UIArmory_MainMenu", "1|@followframes"]),
              ("closescreen UIArmory_MainMenu", "base", FOLLOW_FRAMES)]
# the guest in control, the host following
GUEST_ARMORY = [(f"fopen armory {SOLDIER}", "UIArmory_MainMenu"), ("fopen loadout", "UIArmory_Loadout"),
                ("ftab 1", "UIArmory_Loadout"), ("fequip", "UIArmory_Loadout", FOLLOW_FRAMES),
                ("closescreen UIArmory_Loadout", "UIArmory_MainMenu"),
                ("closescreen UIArmory_MainMenu", "base", FOLLOW_FRAMES)]


def follow_problems(logs: dict[str, str]) -> list[str]:
    """What test_follow's run did wrong, read from the logs of its four parts: 0 setup (the host frees a room for
    choosefacility, the guest starts following), 1 the host's sweep and the guest's stop, 2 the guest takes control and
    the host starts following, 3 the guest's Armory visit."""
    a, b = logs["A"], logs["B"]
    setup, sweep, _, visit = split_parts(logs, 4)
    before_visit = b[:len(b) - len(visit["B"])]
    return (order_problems(setup["A"], sweep["A"], b, "A", "B")
            + order_problems(before_visit, visit["B"], a, "B", "A")
            + frame_problems(b, "B") + frame_problems(a, "A")
            + lock_problems(b, "B", ["UIArmory_Loadout", "UIArmory_MainMenu"], ["UIChooseResearch", "UIArmory_Loadout"])
            + redraw_problems(sweep["A"], b, "A", "B") + redraw_problems(visit["B"], a, "B", "A")
            + editing_problems(sweep["A"], "A", GUEST_SLOT) + editing_problems(visit["B"], "B", HOST_SLOT)
            + stop_problems(b, "B") + stop_problems(a, "A")
            + prefix_problems(sweep["A"], b, "A", "B")
            + failure_problems(a, "A") + failure_problems(b, "B"))


DROPPED = re.compile(r"CoopFollow: follow: frames history=\d+ remote=\d+ local=-?\d+ dropped=(\d+)")


def dropped_by_screen(log: str) -> list[tuple[str, int]]:
    """The frames the copy's mirrored screens tried to write, by screen: for each "follow: frames" line, the dropped
    frames since the copy's previous one, named by the last screen it showed on top before it (dropped counts restart
    at each "follow: started")."""
    found, top, last = [], "base", 0
    for line in log.splitlines():
        if STARTED in line:
            last = 0
        elif shown := SHOWN.search(line):
            top = top_class(shown[1]) or top
        elif counted := DROPPED.search(line):
            found.append((top, int(counted[1]) - last))
            last = int(counted[1])
    return found


def test_follow(play):
    host_sweep, guest_sweep = lockstep(ROOMS + ARMORY + LISTS + STOP_AGAIN)
    guest_holds, host_follows = lockstep(GUEST_ARMORY)
    result = play(Scenario({
        "A": BATON_RULES + HOST + ["1|@hud", "1|@clearroom 12", "1|@screens", f"1|@playername {LONG_NAME}", "1|@sendfp",
                                   "1|@waitfp", NEXT_PART]
             + host_sweep + [NEXT_PART, "1|@waitprompt", "1|@batonanswer no", "1|@waitprompt", "1|@batonanswer yes",
                             "1|@follow on", "1|@followframes", "1|@sendfp", NEXT_PART]
             + host_follows + ["1|@follow off", "1|@waitfp", "1|@histinfo"],
        "B": BATON_RULES + GUEST + ["1|@hud", "1|@waitfp", "1|@follow on", "1|@followframes", "1|@dialog", "1|@sendfp",
                                    NEXT_PART]
             + guest_sweep + [NEXT_PART, "2|@followbar take", "1|@waittoast kept command", "1|@followbar take",
                              "1|@waitbaton", "1|@roomclick Laboratory", "1|@closescreen UIFacility_Labs", "1|@waitfp",
                              NEXT_PART]
             + guest_holds + ["1|@sendfp", "1|@histinfo"],
    # normal graphics: the lab's low graphics leave out the 3D movie's screens (the Armory and the lists) in the shots
    }, normal_graphics=True, timeout=1200))
    for tag in ("B", "A"):
        for top, dropped in dropped_by_screen(result.logs[tag]):
            print(f"{tag} dropped {dropped} frames on {top}")
    # one line of each kind the checks read, so the scenario lint holds them against the mod's log formats
    result.check(expect={
        "A": [PART_LINE, "follow: sent want=", EQUIP, f"{STARTED}{GUEST_SLOT}", "follow: shown ",
              "follow: frames history=", "follow: redraw UIArmory_Loadout objects=", STOPPED],
        "B": [PART_LINE, "follow: sent want=", EQUIP, f"{STARTED}{HOST_SLOT}", "follow: shown ",
              "follow: frames history=", "follow: redraw UIArmory_Loadout objects=", STOPPED,
              "follow: click test top=UIArmory_Loadout before=", "follow: key test top=UIChooseResearch before=",
              f"CoopContent: mark {CUSTOMIZE_MARK}", "CoopContent: shot: drawn CoopFollowStop on CoopHUDScreen: ",
              "CoopFollow: follow: chat input open=", "CoopFollow: roomclick Laboratory top=",
              "CoopFollow: followbar take clicked following=", "CoopCampaign: baton request: the holder said no"],
    }, also=follow_problems(result.logs) + control_problems(result.logs)
            + shot_problems(result.logs["A"], result.logs["B"], "A", "B"))
