"""The README's moving pictures (docs/media/*.gif): two copies as a player's PC shows the game (tests/test_guide.py's
PLAYER_VIEW, on the lab's first pair: first_pair), Ann hosting and Bob joining, play the moments the README shows,
and the copy that shows a moment films it (@film: the game's own screenshot at a fixed rate, taken before Steam's
overlay draws). Each GIF is cut from the films at lines the filming process logged (Cut). A run writes each GIF as
<run folder>\\clips\\<label>.gif with ffmpeg, which must be on PATH, and each still (a film's frame at such a line,
for the guide) as <run folder>\\guide\\<label>.png; look at a retaken picture before copying it to docs.

    uv run pytest -m guide -n 0 tests/test_clips.py
"""
import re
import shutil
import statistics
import subprocess
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

import pytest
from PIL import Image, ImageChops

from coopkit.runner import RunResult, Scenario
from tests.test_guide import PLAYER_VIEW, first_pair, png  # noqa: F401 (first_pair: an autouse fixture)
from tests.test_mission import LAUNCH, NAME_STEP, SQUAD
from tests.test_shared import run_shared_turn
from tests.test_strategy import GUEST, HOST

pytestmark = pytest.mark.guide

# a log line and its time stamp (seconds since the process started)
STAMPED = re.compile(r"^\[(\d+\.\d+)\] (.*?)\r?$", re.M)
# a line that stands for one screenshot file: a @shot, or a film's shot with the film's number in its process and the
# shot's number in the film
SHOT = re.compile(r"CoopContent: shot taken|CoopFilm: film (\d+) shot (\d+)")
BEGINS = re.compile(r"CoopFilm: film (\d+) begins")
# a film's shot that shows a red screen (CoopFilm.Tick): the shot has its file, but no GIF or still shows it
RED_SHOT = re.compile(r"CoopFilm: film (\d+): red screen on shot (\d+)")
# the longest a frame stays in a GIF before its last: a film takes no shots while the game loads a map or plays a movie
MAX_FRAME_SECONDS = 0.4
# the README shows a GIF at most this wide
WIDTH = 880
# GitHub shows a GIF of this size in a README; a longer one is split into one GIF a scene
MAX_GIF_BYTES = 10 * 2**20
MAX_GIF_SECONDS = 15
# a GIF's pixel keeps the colour it showed while no channel of the shot moves more than this many levels (of 255) from
# it: the game's frame-to-frame shimmer on a dark map then redraws no part of the GIF, which stays a fraction of the
# size it has with every shot's own colours (ping-chat of run 20261201-183802-test_clips_mission: 1.6 MB against 8.3 MB)
STILL_LEVELS = 6
CHAT = "Moving up on the left"


@dataclass
class Film:
    """One @film: the log of the process that filmed it, where the film begins in it, and its frames: (log time of
    the shot, its file)."""
    log: str
    begins: int
    frames: list[tuple[float, Path]] = field(default_factory=list)

    def time(self, mark: tuple[str, float]) -> float | None:
        """The time of the first line after the film's start that holds mark's text, plus mark's seconds."""
        text, seconds = mark
        at = self.log.find(text, self.begins)
        stamp = STAMPED.match(self.log, self.log.rfind("\n", 0, at) + 1) if at >= 0 else None
        return float(stamp[1]) + seconds if stamp else None


@dataclass(frozen=True)
class Cut:
    """The frames of a film from `start` to `end`, each shown as long as the film took to the next shot: each a (text,
    seconds) mark of Film.time, or None for the film's first or last frame. speed: how much faster than real time the
    GIF plays them (a long wait)."""
    film: str
    start: tuple[str, float] | None = None
    end: tuple[str, float] | None = None
    speed: float = 1.0


@dataclass(frozen=True)
class Gif:
    """A GIF of cuts, one after the other: the shots' `crop` (x, y, width, height; None: the whole shot) scaled to
    `width`. Its last frame stays `hold` seconds more."""
    label: str
    cuts: tuple[Cut, ...]
    crop: tuple[int, int, int, int] | None = None
    width: int = WIDTH
    hold: float = 1.5


@dataclass(frozen=True)
class Still:
    """The frame of a film nearest to a (text, seconds) mark of Film.time."""
    label: str
    film: str
    mark: tuple[str, float]


class Films:
    """The label of each @film step of a scenario, per copy, in the order the copy runs them."""

    def __init__(self):
        self.labels: dict[str, list[str]] = {}

    def __call__(self, tag: str, label: str, seconds: float, fps: float = 10, delay: float = 1) -> str:
        """The @film step: fps shots a second for `seconds`, while the copy's next steps run."""
        self.labels.setdefault(tag, []).append(label)
        return f"{delay}|@film {seconds} {fps}"

    def films(self, result: RunResult) -> tuple[dict[str, Film], list[str]]:
        """Each film by label, and the problems: a copy with fewer screenshot files than logged shots, a
        film that never began. A restarted or rejoined copy's first process ("B1") filmed before its second ("B");
        each process numbers its films from 1. A shot that shows a red screen is not one of the film's frames."""
        found: dict[str, Film] = {}
        problems = []
        for tag, labels in self.labels.items():
            files = [result.outdir / name for name in result.shots if name.startswith(f"{tag}-")]
            queue = iter(labels)
            taken = 0
            logged = sum(len(SHOT.findall(result.logs.get(key, ""))) for key in (f"{tag}1", tag))
            # a copy the test killed mid-film (its first process: it logged no end for its last film) logged a shot
            # whose file the game had not written yet: that one shot has no file
            lost = logged - len(files) == 1 and self.killed(result.logs.get(f"{tag}1", ""))
            for key in (f"{tag}1", tag):
                text = result.logs.get(key, "")
                numbered: dict[str, str] = {}
                last_frame: dict[str, str] = {}   # film number -> the shot number of its last frame
                matches = list(STAMPED.finditer(text))
                last_shot = max((n for n, m in enumerate(matches) if SHOT.search(m[2])), default=-1)
                for n, m in enumerate(matches):
                    if begins := BEGINS.search(m[2]):
                        if (label := next(queue, None)) is not None:
                            numbered[begins[1]] = label
                            found[label] = Film(text, m.start())
                    elif shot := SHOT.search(m[2]):
                        if lost and key == f"{tag}1" and n == last_shot:
                            continue
                        if taken < len(files) and shot[1] in numbered:
                            found[numbered[shot[1]]].frames.append((float(m[1]), files[taken]))
                            last_frame[shot[1]] = shot[2]
                        taken += 1
                    elif (red := RED_SHOT.search(m[2])) and last_frame.get(red[1]) == red[2]:
                        found[numbered[red[1]]].frames.pop()
                        del last_frame[red[1]]
            # the runner reads a log before it ends its game: a film still running then leaves more files
            if taken > len(files):
                problems.append(f"{tag}: {len(files)} screenshot files for {logged} logged shots")
            problems += [f"{tag}: film {label} never began" for label in labels if label not in found]
        return found, problems

    @staticmethod
    def killed(text: str) -> bool:
        """Whether a process's log ends in a film that began and logged no end: its game was killed in the film."""
        last = list(re.finditer(r"CoopFilm: film \d+ (begins|ends)", text))
        return bool(last) and last[-1][1] == "begins"

    def save(self, result: RunResult, gifs: list[Gif], stills: tuple[Still, ...] = ()) -> list[str]:
        """Writes each GIF as <outdir>\\clips\\<label>.gif and each still as <outdir>\\guide\\<label>.png. Returns the
        problems: those of films(), a mark no line matches, an empty cut, a GIF larger than MAX_GIF_BYTES, an ffmpeg
        failure."""
        films, problems = self.films(result)
        folder = result.outdir / "clips"
        folder.mkdir(exist_ok=True)
        for gif in gifs:
            frames: list[tuple[Path, float]] = []
            for cut in gif.cuts:
                film = films.get(cut.film)
                if film is None or not film.frames:
                    problems.append(f"{gif.label}: film {cut.film} has no frames")
                    continue
                start = film.time(cut.start) if cut.start else film.frames[0][0]
                end = film.time(cut.end) if cut.end else film.frames[-1][0]
                if start is None or end is None:
                    missing = cut.start if start is None else cut.end
                    problems.append(f"{gif.label}: no line in film {cut.film} holds {missing[0]!r}")
                    continue
                shots = [(t, path) for t, path in film.frames if start <= t <= end]
                if not shots:
                    problems.append(f"{gif.label}: film {cut.film} has no frames from {start} s to {end} s")
                    continue
                gaps = [b - a for (a, _), (b, _) in zip(shots, shots[1:])]
                typical = statistics.median(gaps) if gaps else 0.1
                for (_, path), gap in zip(shots, gaps + [typical]):
                    frames.append((path, min(gap, MAX_FRAME_SECONDS * cut.speed) / cut.speed))
            if not frames:
                continue
            frames[-1] = (frames[-1][0], frames[-1][1] + gif.hold)
            out = folder / f"{gif.label}.gif"
            problems += write_gif(frames, gif, out)
            if out.exists():
                size = out.stat().st_size
                length = sum(s for _, s in frames)
                print(f"{gif.label}: {out}: {len(frames)} frames, {length:.1f} s, {len(frames) / length:.1f} fps, "
                      f"{size / 2**20:.2f} MB")
                if size > MAX_GIF_BYTES:
                    problems.append(f"{gif.label}: {size / 2**20:.2f} MB, more than {MAX_GIF_BYTES / 2**20:.0f} MB")
                if length > MAX_GIF_SECONDS:
                    problems.append(f"{gif.label}: {length:.1f} s, more than {MAX_GIF_SECONDS:.0f} s: split it")
        guide = result.outdir / "guide"
        guide.mkdir(exist_ok=True)
        for still in stills:
            film = films.get(still.film)
            at = film.time(still.mark) if film else None
            if at is None or not film.frames:
                problems.append(f"{still.label}: no frame of film {still.film} at {still.mark[0]!r}")
                continue
            _, path = min(film.frames, key=lambda frame: abs(frame[0] - at))
            (guide / f"{still.label}.png").write_bytes(png(path.read_bytes()))
        return problems


def write_gif(frames: list[tuple[Path, float]], gif: Gif, out: Path) -> list[str]:
    """A looping GIF of the frames (each a screenshot file and the seconds it shows): gif's crop of each, scaled to
    its width (Lanczos), each pixel held within STILL_LEVELS, with one palette for the whole GIF. Returns ffmpeg's
    failure, if any."""
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg is None:
        return [f"{out.name}: ffmpeg is not on PATH"]
    with tempfile.TemporaryDirectory() as temp:
        lines = ["ffconcat version 1.0"]
        shown = None
        for n, (path, seconds) in enumerate(frames):
            with Image.open(path) as shot:
                image = shot.convert("RGB")
            if gif.crop:
                x, y, width, height = gif.crop
                image = image.crop((x, y, x + width, y + height))
            image = image.resize((gif.width, round(image.height * gif.width / image.width)), Image.Resampling.LANCZOS)
            if shown is not None:
                red, green, blue = ImageChops.difference(image, shown).split()
                moved = ImageChops.lighter(ImageChops.lighter(red, green), blue).point(
                    lambda level: 255 if level > STILL_LEVELS else 0)
                image = Image.composite(image, shown, moved)
            shown = image
            frame = Path(temp) / f"{n:04d}.png"
            image.save(frame, compress_level=1)
            lines += [f"file '{frame.as_posix()}'", f"duration {seconds:.3f}"]
        # the concat demuxer takes the last entry's duration only when a file follows it
        lines.append(f"file '{frame.as_posix()}'")
        listing = Path(temp) / "frames.ffconcat"
        listing.write_text("\n".join(lines) + "\n", encoding="utf-8")
        graph = ("split[a][b];[a]palettegen=stats_mode=diff[p];"
                 "[b][p]paletteuse=dither=bayer:bayer_scale=5:diff_mode=rectangle")
        done = subprocess.run([ffmpeg, "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", str(listing), "-vf",
                               graph, "-loop", "0", str(out)], capture_output=True, text=True)
    return [f"{out.name}: ffmpeg failed: {done.stderr.strip()}"] if done.returncode else []


# the ask-control GIF: test_guide_avenger_hud (tests/test_guide.py) films it as control-host and control-guest, in the
# session that takes the guide's Avenger shots, and writes it with Films.save
CONTROL_GIFS = (Gif("ask-control", (
    Cut("control-guest", ("cmd=@ask", -1.2), ("cmd=@ask", 1.0)),
    Cut("control-host", ("baton prompt: player 1 asks for control", 0), ("baton prompt answered: hand it over", 0.3)),
    Cut("control-guest", ("toast shown: You have command", -0.2), ("toast shown: You have command", 2.0))),
    # the whole Avenger: the co-op tag at the top right, the dialog in the middle and the notice at the bottom left
    hold=1.0),)


MISSION_GIFS = (
    Gif("launch-loading", (
        # the guest's map shows once it watches the mission
        Cut("launch-guest", ("mission loading: begin", -0.5), ("watching from frame", 0), speed=3),
        Cut("launch-guest", ("watching from frame", 0), ("watching from frame", 2.5)))),
    Gif("turn-handover", (
        # Bob's turn up to his ping, which the next GIF shows
        Cut("mission-host", ("cmd=@endturn", -1.0), ("ping from player 1", -0.3)),)),
    Gif("ping-chat", (
        # up to a second after the ping goes: the GIF holds its last frame, and a frame with the ping would show it
        # longer than its six seconds
        Cut("mission-host", ("ping from player 1", -1.0), ("taken down", 1.0)),),
        # the chat line at the left edge, the soldiers, the ping and the turn banner at the bottom, under the
        # objectives and left of the objective timer and the turn counter at the right (run
        # 20261208-003748-test_clips_mission). The map changes from run to run: set the crop from the frames
        crop=(0, 116, 1040, 585)),
    # the turn counter and the wait box under it, at the top right
    Gif("drop-wait", (Cut("mission-host", ("status line: Bob dropped ", -0.5), ("Take over now pressed", 0.4)),),
        crop=(640, 90, 640, 360)),
    # the camera moves the whole time: its frames are the largest. The GIF ends on the take-over notice (10 s on
    # screen, bottom right), once Bob's soldier moves.
    Gif("drop-takeover", (
        Cut("mission-host", ("Take over now pressed", 0.5), ("toast shown: Bob is away: you play for them", 3.6)),),
        crop=(340, 90, 940, 529)))


def test_clips_mission(play):
    # Bob films his launch screen from the Avenger to the mission. In the mission Ann films her own screen: she ends
    # her turn and watches Bob's (his banner, the soldier he selected); Bob pings one of Ann's soldiers and sends a chat
    # line. Then Bob's game dies in his turn: Ann's game waits for him with Take over now, she presses it and moves
    # one of his soldiers. Bob's game starts again and stays on the main menu.
    film = Films()
    host = [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
        "1|@waitmyturn", "1|@waitloaded 2", film("A", "mission-host", 45), "3|@endturn",
        "1|@waitline ago. Their soldiers wait", "2.5|@clickui CoopTakeOverButton", "1|@waitmyturn",
        # the film shows the soldier's walk before the turn ends
        "0.5|@move owner:1 4", "6|@endturn", "1|@histinfo"]
    guest = [NAME_STEP["B"]] + GUEST + [
        film("B", "launch-guest", 60, delay=0.5), "1|@waittactical", "1|@waitmyturn", "3|@pingat owner:0",
        "2.5|@presskey H", f"0.5|@chatsend {CHAT}", "4|@groups"]
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": [NAME_STEP["B"]]}, apart=("B",), timeout=1500,
                           **PLAYER_VIEW))
    result.check({"A": ["ping from player 1 (Bob)", f"chat Player 2: {CHAT}", "Take over now pressed"]},
                 also=film.save(result, list(MISSION_GIFS)))


SHARED_BANNER = "turn banner: SHARED TURN (player 0)"
QUEUED_LINE = "turn counter: SHARED TURN / You're next after Ann / "
GOES_OFF = "kept action re-issued"
# Ann pressed End Turn: the dial counts one player less; then Bob holds the token
READY = "turn counter: SHARED TURN / Players not ready / 1"
READY_ACTS = "turn counter: SHARED TURN / You are acting / 1"
# the turn bar low in the middle, the turn counter at the top right, the soldiers between them
SHARED_CROP = (240, 20, 1040, 650)
SHARED_GIFS = (
    # the turn bar and the turn counter's "Players not ready"
    Gif("shared-start", (Cut("shared-start", (SHARED_BANNER, 0.2), (SHARED_BANNER, 3.2)),), crop=SHARED_CROP),
    Gif("shared-queued", (
        # Bob confirms a shot while Ann holds the token: his line says that it waits
        Cut("shared-queued", ("commit held: player 1 waits for the token", -0.8), (QUEUED_LINE, 2.5)),
        # Ann's token comes back unused after TokenIdleSeconds
        Cut("shared-queued", (QUEUED_LINE, 2.5), (GOES_OFF, -1.0), speed=6),
        # Bob's shot goes off; the camera moves, so these frames are the GIF's largest
        Cut("shared-queued", (GOES_OFF, -1.0), (GOES_OFF, 2.0))), crop=SHARED_CROP),
    # Ann pressed End Turn
    Gif("shared-ready", (
        Cut("shared-ready", (READY, -0.5), (READY_ACTS, 0.6)),),
        crop=SHARED_CROP))
SHARED_STILLS = (Still("shared-turn-start", "shared-start", (SHARED_BANNER, 2.7)),
                 Still("shared-turn-queued", "shared-queued", (QUEUED_LINE, 1.5)))
# The mission and map of the README's shared-turn GIFs (run 20261204-224417-test_clips_shared_turn-sgns2g48, 6.5 MB). On a
# random map a GIF's size follows what moves in view: run 20261206-030154-test_clips_shared_turn-vd8tkr0s drew the
# Abandoned City (Plot_ABN_Sabotage_Waterfront), whose plot type brings the Lost, and a horde shambling in view made
# shared-queued 11.8 MB, past GitHub's limit (MAX_GIF_BYTES). The steps of SQUAD6 (tests/test_tactical.py) with the
# mission's type and plot forced.
SHARED_PLOT = "Plot_TUN_SubwayExit_Guerilla_TLE"
SHARED_SQUAD = ["1|@squad 6", "1|@tagsquad", "1|@forcemission ProtectDevice",
                "1|@spawnmission MissionSource_GuerillaOp Reward_Supplies", f"1|@forceplot {SHARED_PLOT}"]


def test_clips_shared_turn(play):
    # test_shared_turn's steps (run_shared_turn) with Bob's copy filming three moments, on the player's view, on the
    # map of SHARED_SQUAD. At the turn's start Bob sees the SHARED TURN banner and the counter's "Players not ready".
    # While Ann holds the token Bob confirms a shot: the counter says that his action goes next after Ann's, and
    # it goes off once Ann gives the token back. After Ann presses End Turn, the counter's dial counts one player less. Each
    # moment is a GIF; the guide gets two stills.
    film = Films()

    def after(result: RunResult) -> list[str]:
        a = result.logs.get("A", "")
        pinned = [] if f"forceplot {SHARED_PLOT} mission=" in a and "type=ProtectDevice" in a else [
            f"A: the mission was not pinned to ProtectDevice on {SHARED_PLOT}"]
        return pinned + film.save(result, list(SHARED_GIFS), SHARED_STILLS)

    run_shared_turn(play, film, after, squad=SHARED_SQUAD, **PLAYER_VIEW)
