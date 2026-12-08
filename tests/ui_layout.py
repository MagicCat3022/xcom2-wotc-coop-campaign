"""Layout and readability checks on the box lines of a screenshot (CoopContentTests.LogBoxes).

A box line is `CoopContent: shot: box coop|game NAME KIND x=L y=T w=W h=H [value=V] [html=TEXT]`: one drawn co-op
control or one part of the game's own screen, in UI units (the 1920x1080 stage). The line `shot: boxes layer=avenger|
mission|menu stage=WxH` opens each shot's lines. The checks look at overlap and readability, never at a position:

1. a co-op rectangle does not overlap another, unless one lies inside the other (a box and its own child); a text
   that crosses a box is check 4's;
2. a co-op rectangle does not overlap a part of the game's screen;
3. in a mission, a persistent co-op rectangle does not overlap the selected unit's box or flag;
4. a co-op text that meets a co-op box lies inside it;
5. on the Avenger and in a mission, a co-op text lies inside a co-op or game box;
6. a text's colours have 4.5:1 contrast against the panel colour (3:1 from 24 px up);
8. a co-op box that is not part of a modal screen does not show over its scrim: the screen's boxes are the ones logged
   from its scrim on (the lines come in the order the controls were made), so a co-op box logged before the scrim, such as
   the Avenger's player bar, is drawn over the dimmed screen. The co-op parts the game draws inside its own controls (an
   owner tag in a unit flag, the pause menu's Co-op row: FLAG_PARTS, MENU_PARTS) stay under the scrim with them;
9. each banner of the game's event notices (EventNotice, logged as the drawn banner, not its Flash clip) stays clear of every
   other part of the game's screen: the Armory's list and description, the resource bar, a mission's HUD (check 2 keeps the
   co-op boxes clear of it). In a mission its left side is also at UI x 1440 or more and its top below UI y 600: it stays at
   the right edge, in the bottom half.

A screen that dims the others (a box of kind scrim, as large as the stage) is modal: the game's parts under it are not
judged (checks 2, 3 and 5). The loading screen (CoopLoadingFill) is in the modal movie, above every other screen, so
it covers what was made before it and check 8 leaves it be.

Check 7, that the state was reached and nothing broke, belongs to the run (tests/test_gallery.py).
"""
import re
from dataclasses import dataclass, field

SLACK = 2                      # pixels: overlaps and gaps this small are rounding
PANEL = "000101"               # the colour of the co-op panels (sampled from the v0.2.1 mods screen)
BODY_RATIO = 4.5
HEADER_RATIO = 3.0
HEADER_SIZE = 24
TRANSIENT = ("CoopToast", "CoopTurnBanner")      # shown for seconds: not persistent (check 3)
UNIT_PARTS = ("SelectedUnitBox", "SelectedUnitFlag")
TOP_SCRIMS = {"CoopLoadingFill": "CoopLoading"}  # drawn in the modal movie: nothing is above them; the value is the prefix of the screen's own boxes, every other co-op box is under it, whenever it was made (the main menu's button, made after the loading screen on the main menu map)
FLAG_PARTS = ("CoopOwnerTag", "CoopOwnerTagBack")    # text and backing drawn into the game's own unit flag: judged as part of that flag, skipped by checks 1-6 and 8 (a modal screen's scrim covers the flags)
MENU_PARTS = ("CoopPauseItem",)    # a co-op row of a game menu's own list (the pause menu's Co-op item): the menu draws and places it over the map, so it is judged as part of the menu, skipped by checks 1-6 and 8
WORLD_LABELS = ("CoopPresenceName", "CoopPresenceNameBack")   # co-op labels over the 3D world: they move with the camera, so the overlap checks (1-3) skip them
NOTICE_LEFT = 1440     # a notice of the game's event notices in a mission stands at the right edge, in the bottom half (check 9)
NOTICE_TOP = 600

LAYER = re.compile(r"CoopContent: shot: boxes layer=(\w+) stage=(\d+)x(\d+)")
BOX = re.compile(r"CoopContent: shot: box (coop|game) (\S+) (box|text|button|row|scrim) "
                 r"x=(-?\d+) y=(-?\d+) w=(-?\d+) h=(-?\d+)(?: value=(.*?))?(?: html=(.*))?$")
COLOUR = re.compile(r"color=['\"]?(?:#|0x)([0-9a-fA-F]{6})", re.I)
SIZE = re.compile(r"size=['\"]?(\d+)", re.I)


@dataclass
class Box:
    origin: str
    name: str
    kind: str
    x: int
    y: int
    w: int
    h: int
    value: str = ""
    html: str = ""

    @property
    def right(self) -> int:
        return self.x + self.w

    @property
    def bottom(self) -> int:
        return self.y + self.h

    def overlaps(self, other: "Box") -> bool:
        return (min(self.right, other.right) - max(self.x, other.x) > SLACK
                and min(self.bottom, other.bottom) - max(self.y, other.y) > SLACK)

    def meets(self, other: "Box") -> bool:
        return min(self.right, other.right) > max(self.x, other.x) and min(self.bottom, other.bottom) > max(self.y, other.y)

    def inside(self, other: "Box") -> bool:
        return (self.x >= other.x - SLACK and self.y >= other.y - SLACK
                and self.right <= other.right + SLACK and self.bottom <= other.bottom + SLACK)

    def __str__(self) -> str:
        return f"{self.name} ({self.x},{self.y} {self.w}x{self.h})"


@dataclass
class Shot:
    layer: str
    boxes: list = field(default_factory=list)


@dataclass
class Problem:
    check: int
    text: str

    def __str__(self) -> str:
        return f"check {self.check}: {self.text}"


def parse(log: str) -> list:
    """The shots in a log's text, each with its layer and boxes, in log order. Lines before the first layer line belong
    to no shot."""
    shots = []
    for line in log.splitlines():
        found = LAYER.search(line)
        if found:
            shots.append(Shot(found.group(1)))
            continue
        found = BOX.search(line)
        if found and shots:
            origin, name, kind, x, y, w, h, value, html = found.groups()
            shots[-1].boxes.append(Box(origin, name, kind, int(x), int(y), int(w), int(h), value or "", html or ""))
    return shots


def luminance(hex_colour: str) -> float:
    parts = []
    for i in (0, 2, 4):
        value = int(hex_colour[i:i + 2], 16) / 255
        parts.append(value / 12.92 if value <= 0.03928 else ((value + 0.055) / 1.055) ** 2.4)
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]


def contrast(foreground: str, background: str) -> float:
    a, b = sorted((luminance(foreground), luminance(background)), reverse=True)
    return (a + 0.05) / (b + 0.05)


def persistent(box: Box) -> bool:
    return not box.name.startswith(TRANSIENT)


def transient(shot: Shot) -> list:
    """The co-op boxes of a shot that are shown for seconds only: the turn banner's and the toast's."""
    return [box for box in shot.boxes if box.origin == "coop" and not persistent(box)]


def check(shot: Shot) -> list:
    """The problems 1-6, 8 and 9 of one shot."""
    problems = []
    tops = tuple(TOP_SCRIMS[b.name] for b in shot.boxes if b.name in TOP_SCRIMS)
    coop = [b for b in shot.boxes if b.origin == "coop" and b.kind != "scrim" and b.w > 0 and b.h > 0
            and b.name not in FLAG_PARTS + MENU_PARTS and (not tops or b.name.startswith(tops))]
    modal = any(b.kind == "scrim" for b in shot.boxes)
    game = [] if modal else [b for b in shot.boxes if b.origin == "game" and b.name not in UNIT_PARTS]
    unit = [] if modal else [b for b in shot.boxes if b.origin == "game" and b.name in UNIT_PARTS]
    for i, a in enumerate(coop):
        if a.name in WORLD_LABELS:
            continue
        for b in coop[i + 1:]:
            if a.overlaps(b) and b.name not in WORLD_LABELS and not (a.inside(b) or b.inside(a)) and {a.kind, b.kind} != {"text", "box"}:
                problems.append(Problem(1, f"{a} overlaps {b}"))
        for b in game:
            if a.overlaps(b):
                problems.append(Problem(2, f"{a} overlaps the game's {b}"))
        if shot.layer == "mission" and persistent(a):
            for b in unit:
                if a.overlaps(b):
                    problems.append(Problem(3, f"{a} overlaps the selected unit's {b}"))
    backings = [b for b in coop if b.kind in ("box", "row")]
    for text in (b for b in coop if b.kind == "text"):
        home = [b for b in backings if text.inside(b) and b is not text]
        if not home:
            home = [b for b in game if text.inside(b)]
        met = [b for b in backings if text.meets(b) and b is not text]
        if home:
            problems += contrast_problems(text, home[0] if home[0].origin == "coop" else None)
        elif met:
            problems.append(Problem(4, f"text {text} sticks out of {met[0]}"))
        elif shot.layer in ("avenger", "mission") and not modal:
            problems.append(Problem(5, f"text {text} has no box behind it"))
    return problems + over_scrim(shot) + notice_problems(shot)


def notice_problems(shot: Shot) -> list:
    """Check 9 for one shot: a banner of the game's event notices over another part of the game's screen, and in a mission
    left of UI x 1440 or above UI y 600. The unit's box is the 3D world's, not a part of the screen; a modal screen
    hides the game's parts."""
    notices = [b for b in shot.boxes if b.origin == "game" and b.name == "EventNotice"]
    parts = [] if any(b.kind == "scrim" for b in shot.boxes) else [
        b for b in shot.boxes if b.origin == "game" and b.name not in UNIT_PARTS and b.name != "EventNotice"]
    problems = [Problem(9, f"{n} overlaps the game's {part}") for n in notices for part in parts if n.overlaps(part)]
    if shot.layer == "mission":
        problems += [Problem(9, f"{n} starts left of UI x {NOTICE_LEFT} or above UI y {NOTICE_TOP}") for n in notices
                     if n.x < NOTICE_LEFT or n.y < NOTICE_TOP]
    return problems


def over_scrim(shot: Shot) -> list:
    """Check 8 for one shot: the co-op boxes logged before the first scrim of a screen that is not in the modal movie. The
    game's own flags and menus are under the scrim with what they hold."""
    first = next((i for i, b in enumerate(shot.boxes) if b.kind == "scrim" and b.name not in TOP_SCRIMS), None)
    if first is None:
        return []
    return [Problem(8, f"{b} is drawn over the scrim {shot.boxes[first].name}") for b in shot.boxes[:first]
            if b.origin == "coop" and b.kind != "scrim" and b.w > 0 and b.h > 0 and b.name not in FLAG_PARTS + MENU_PARTS]


def contrast_problems(text: Box, backing) -> list:
    """Check 6 for one co-op text: each colour in its HTML against the panel colour. A text over a game part has an
    unknown backing and is not judged."""
    if backing is None:
        return []
    size = max([int(s) for s in SIZE.findall(text.html)] or [0])
    need = HEADER_RATIO if size >= HEADER_SIZE else BODY_RATIO
    found = []
    for colour in sorted(set(c.lower() for c in COLOUR.findall(text.html))):
        ratio = contrast(colour, PANEL)
        if ratio < need:
            found.append(Problem(6, f"text {text} in #{colour} has {ratio:.1f}:1 against #{PANEL}, needs {need}:1"))
    return found


def check_text(text: str, checks=(1, 2, 3, 4, 5, 6, 8, 9)) -> list:
    """The problems of the given checks in every shot of a log's text, in log order."""
    return [problem for shot in parse(text) for problem in check(shot) if problem.check in checks]
