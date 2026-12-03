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
from tests.test_guide import CLOSE_ALERTS, PLAYER_VIEW, first_pair, png  # noqa: F401 (first_pair: an autouse fixture)
from tests.test_mission import LAUNCH, NAME_STEP, SQUAD
from tests.test_shared import run_shared_turn
from tests.test_strategy import GUEST, HOST, rows_problems

pytestmark = pytest.mark.guide

# a log line and its time stamp (seconds since the process started)
STAMPED = re.compile(r"^\[(\d+\.\d+)\] (.*?)\r?$", re.M)
# a line that stands for one screenshot file: a @shot, or a film's shot with the film's number in its process
SHOT = re.compile(r"CoopContent: shot taken|CoopFilm: film (\d+) shot \d+")
BEGINS = re.compile(r"CoopFilm: film (\d+) begins")
# the longest a frame stays in a GIF before its last: a film takes no shots while the game loads a map or plays a movie
MAX_FRAME_SECONDS = 0.4
# the README shows a GIF at most this wide
WIDTH = 880
MAX_GIF_BYTES = 4 * 2**20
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
    """The frames of a film from `start` to `end`: each a (text, seconds) mark of Film.time, or None for the film's
    first or last frame. speed: how much faster than real time the GIF plays them; fps: at most this many of them a
    second of the GIF (None: every one)."""
    film: str
    start: tuple[str, float] | None = None
    end: tuple[str, float] | None = None
    speed: float = 1.0
    fps: float | None = None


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
        each process numbers its films from 1."""
        found: dict[str, Film] = {}
        problems = []
        for tag, labels in self.labels.items():
            files = [result.outdir / name for name in result.shots if name.startswith(f"{tag}-")]
            queue = iter(labels)
            taken = 0
            for key in (f"{tag}1", tag):
                text = result.logs.get(key, "")
                numbered: dict[str, str] = {}
                for m in STAMPED.finditer(text):
                    if begins := BEGINS.search(m[2]):
                        if (label := next(queue, None)) is not None:
                            numbered[begins[1]] = label
                            found[label] = Film(text, m.start())
                    elif shot := SHOT.search(m[2]):
                        if taken < len(files) and shot[1] in numbered:
                            found[numbered[shot[1]]].frames.append((float(m[1]), files[taken]))
                        taken += 1
            # the runner reads a log before it ends its game: a film still running then leaves more files
            if taken > len(files):
                problems.append(f"{tag}: {len(files)} screenshot files for {taken} logged shots")
            problems += [f"{tag}: film {label} never began" for label in labels if label not in found]
        return found, problems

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
                at = due = 0.0
                for (_, path), gap in zip(shots, gaps + [typical]):
                    seconds = min(gap, MAX_FRAME_SECONDS * cut.speed) / cut.speed
                    if cut.fps and at > 0 and at < due - 0.005:
                        # a frame shows on until the next one kept
                        frames[-1] = (frames[-1][0], frames[-1][1] + seconds)
                    else:
                        frames.append((path, seconds))
                        due = max(due + 1 / cut.fps, at) if cut.fps else 0.0
                    at += seconds
            if not frames:
                continue
            frames[-1] = (frames[-1][0], frames[-1][1] + gif.hold)
            out = folder / f"{gif.label}.gif"
            problems += write_gif(frames, gif, out)
            if out.exists():
                size = out.stat().st_size
                print(f"{gif.label}: {out}: {len(frames)} frames, {sum(s for _, s in frames):.1f} s, "
                      f"{size / 2**20:.2f} MB")
                if size > MAX_GIF_BYTES:
                    problems.append(f"{gif.label}: {size / 2**20:.2f} MB, more than {MAX_GIF_BYTES / 2**20:.0f} MB")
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


def test_clips_control(play):
    # On the Avenger Bob asks for control (the Control box's Ask for control button, which then reads Asked...); Ann's
    # game asks her (Hand over control?) and she hands it over; Bob's toast says he has control. Both copies film; the
    # GIF cuts from Bob's screen to Ann's and back. Bob asks once his toast "Connected to Ann's game" has gone. On both
    # copies the player panel's rows say who has control as the Control box changes (rows_problems).
    film = Films()
    host = ([NAME_STEP["A"], "2|@newcampaign", "1|@waitstrategy"] + CLOSE_ALERTS
            + ["2|@hud", "1|@hostcoop {port}", "1|@waitconn", "1|@waitloaded 1", film("A", "control-host", 20),
               "1|@waitprompt", "2|@batonanswer yes", "1|@waitnobaton", "1|@sendfp", "1|@histinfo"])
    guest = [NAME_STEP["B"]] + GUEST + [film("B", "control-guest", 20), "10|@ask", "1|@waitbaton", "1|@waitfp",
                                        "1|@histinfo"]
    result = play(Scenario({"A": host, "B": guest}, timeout=900, **PLAYER_VIEW))
    result.check({"A": ["baton prompt: player 1 asks for control", "baton prompt answered: hand it over"],
                  "B": ["toast shown: You have control"]},
                 also=film.save(result, [Gif("ask-control", (
                     Cut("control-guest", ("cmd=@ask", -1.2), ("cmd=@ask", 1.0)),
                     Cut("control-host", ("baton prompt: player 1 asks for control", 0),
                         ("baton prompt answered: hand it over", 0.3)),
                     Cut("control-guest", ("toast shown: You have control", -0.2),
                         ("toast shown: You have control", 2.0))),
                     # the right of the Avenger: the Control box, the toast, the player panel and the dialog
                     crop=(300, 0, 980, 551), hold=1.0)])
                 + rows_problems("A", result.logs.get("A", "")) + rows_problems("B", result.logs.get("B", "")))


def test_clips_mission(play):
    # Bob films his launch screen from the Avenger to the mission. In the mission Ann films her own screen: she ends
    # her turn and watches Bob's (his banner, the soldier he selected); Bob pings one of Ann's soldiers and sends a chat
    # line. Then Bob's game dies in his turn: Ann's game waits for him with Take over now, she presses it and moves
    # one of his soldiers. Bob's game starts again and stays on the main menu.
    film = Films()
    host = [NAME_STEP["A"]] + HOST + SQUAD + LAUNCH + [
        "1|@waitmyturn", "1|@waitloaded 2", film("A", "mission-host", 45), "3|@endturn",
        "1|@waittoast dropped", "2.5|@clickui CoopTakeOverButton", "1|@waitmyturn",
        "0.5|@move owner:1 4", "6|@endturn", "1|@histinfo"]
    guest = [NAME_STEP["B"]] + GUEST + [
        film("B", "launch-guest", 60, fps=4, delay=0.5), "1|@waittactical", "1|@waitmyturn", "3|@pingat owner:0",
        "2.5|@presskey H", f"0.5|@inputaccept {CHAT}", "4|@groups"]
    result = play(Scenario({"A": host, "B": guest}, rejoin={"B": [NAME_STEP["B"]]}, apart=("B",), timeout=1500,
                           **PLAYER_VIEW))
    result.check({"A": ["ping from player 1 (Ping: Bob)", f"chat Player 2: {CHAT}", "Take over now pressed"]},
                 also=film.save(result, [
                     Gif("launch-loading", (
                         # the guest's map shows once it watches the mission
                         Cut("launch-guest", ("mission loading: begin", -0.5), ("watching from frame", 0), speed=3),
                         Cut("launch-guest", ("watching from frame", 0), ("watching from frame", 2.5)))),
                     Gif("turn-handover", (
                         # Bob's turn up to his ping, which the next GIF shows
                         Cut("mission-host", ("cmd=@endturn", -1.0), ("ping from player 1", -0.3)),)),
                     Gif("ping-chat", (
                         # up to a second after the ping goes: the GIF holds its last frame, and a frame with the ping
                         # would show it longer than its six seconds
                         Cut("mission-host", ("ping from player 1", -1.0), ("taken down", 1.0)),),
                         # the banner, the soldiers and the chat line at the bottom right
                         crop=(360, 80, 920, 517)),
                     Gif("drop-takeover", (
                         Cut("mission-host", ("toast: Bob dropped", -0.5), ("Take over now pressed", 0.4)),
                         # the camera moves the whole time: its frames are the GIF's largest. The GIF ends on the
                         # take-over toast (4 s on screen), once Bob's soldier moves.
                         Cut("mission-host", ("Take over now pressed", 0.5),
                             ("toast shown: You play Bob's soldiers", 3.6), fps=5)),
                         # the toast, the banner and the wait box under it at the top, the soldiers in the middle;
                         # the objectives at the top left (up to x 333) stay out whole
                         crop=(340, 60, 600, 450), width=800)]))


SHARED_BANNER = "turn banner: SHARED TURN (player 0)"
QUEUED_LINE = "status line: Waiting for Ann to finish. Your action goes next."
GOES_OFF = "kept action re-issued"
READY = "Anyone may act. End Turn when you are done. Ready: Ann."
SHARED_GIF = Gif("shared-turn", (
    # the banner and the line "anyone may act"
    Cut("shared-start", (SHARED_BANNER, 0.2), (SHARED_BANNER, 3.2), fps=3),
    # Bob confirms a shot while Ann holds the token: his line says that it waits
    Cut("shared-queued", ("commit held: player 1 waits for the token", -0.8), (QUEUED_LINE, 2.5), fps=4),
    # Ann's token comes back unused after TokenIdleSeconds
    Cut("shared-queued", (QUEUED_LINE, 2.5), (GOES_OFF, -1.0), speed=6, fps=5),
    # Bob's shot goes off; the camera moves, so these frames are the GIF's largest (the cut's length and rate keep the
    # GIF under MAX_GIF_BYTES: 5.5 MB at 4 shots a second for 4.5 s, run 20261202-200152-test_clips_shared_turn)
    Cut("shared-queued", (GOES_OFF, -1.0), (GOES_OFF, 2.0), fps=3),
    # Ann pressed End Turn
    Cut("shared-ready", (READY, -0.5), ("You act. End Turn when you are done. Ready: Ann.", 0.6), fps=4)),
    # the banner, the line and the player box at the top, the soldiers under them
    crop=(240, 10, 800, 450), width=800)
SHARED_STILLS = (Still("shared-turn-start", "shared-start", (SHARED_BANNER, 2.7)),
                 Still("shared-turn-queued", "shared-queued", (QUEUED_LINE, 1.5)))


def test_clips_shared_turn(play):
    # test_shared_turn's steps (run_shared_turn) with Bob's copy filming three moments, on the player's view. At the
    # turn's start Bob sees the SHARED TURN banner and the line "Anyone may act. End Turn when you are done." While
    # Ann holds the token Bob confirms a shot: his line says that Ann has to finish and that his action goes next, and
    # it goes off once Ann gives the token back. After Ann presses End Turn, Bob's line says that she is ready. The GIF
    # holds all three; the guide gets two stills.
    film = Films()
    run_shared_turn(play, film, lambda result: film.save(result, [SHARED_GIF], SHARED_STILLS), **PLAYER_VIEW)
