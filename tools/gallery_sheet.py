"""The contact sheet of a UI gallery folder (tests/test_gallery.py writes <state>-<copy>.png and boxes.json there).

    uv run python tools/gallery_sheet.py DIR --out sheet.png                   a labelled grid per run, 3 columns
    uv run python tools/gallery_sheet.py DIR --before BASE --out before.png    two columns per state: BASE left, DIR right
    uv run python tools/gallery_sheet.py DIR --boxes --out boxes.png           the logged rectangles on the tiles
    uv run python tools/gallery_sheet.py DIR --group armory --state tag-2p ...  only these groups and states

--boxes draws the co-op controls' rectangles in red and the game's parts in blue, as logged in UI units (the 1920x1080
stage), so a rectangle that misses its panel shows. --run avenger|turns|shared keeps one section (the campaign the
groups play in), --group one of the test groups (modals, avenger, chat, armory, presence, debrief, shared) and --state
one state; each can be given more than once. A folder from before the groups has only the sections.
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

STAGE = (1920, 1080)
RUNS = ("avenger", "turns", "shared")
GROUPS = ("modals", "avenger", "chat", "armory", "presence", "debrief", "shared")
COLUMNS = 3
MARGIN = 12
LABEL = 30
HEAD = 44
COOP = (230, 40, 40)
GAME = (50, 120, 255)
BACKGROUND = (24, 24, 28)
TEXT = (235, 235, 235)
BAD = (255, 170, 60)


def font(size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.load_default(size)


def load(folder: Path) -> dict:
    index = folder / "boxes.json"
    return json.loads(index.read_text(encoding="utf-8")) if index.exists() else {}


def tile(folder: Path, entry: dict | None, width: int, boxes: bool) -> Image.Image:
    """The image of one state scaled to `width`, with its rectangles when asked; a grey tile for a missing image."""
    height = width * STAGE[1] // STAGE[0]
    path = folder / entry["image"] if entry else None
    if path is None or not path.exists():
        image = Image.new("RGB", (width, height), (60, 60, 64))
        ImageDraw.Draw(image).text((12, 12), "no image", fill=TEXT, font=font(22))
        return image
    image = Image.open(path).convert("RGB").resize((width, height), Image.LANCZOS)
    if boxes:
        draw = ImageDraw.Draw(image)
        scale = width / STAGE[0]
        for box in entry["boxes"]:
            colour = COOP if box["origin"] == "coop" else GAME
            x0, y0 = box["x"] * scale, box["y"] * scale
            draw.rectangle([x0, y0, x0 + box["w"] * scale, y0 + box["h"] * scale], outline=colour, width=2)
            draw.text((x0 + 3, y0 + 2), box["name"], fill=colour, font=font(max(10, width // 70)))
    return image


def label(entry: dict | None, key: str, folder_name: str = "") -> tuple[str, tuple]:
    if entry is None:
        return f"{key} (not in {folder_name})", BAD
    problems = len(entry["problems"])
    text = f"{entry['state']} ({entry['copy']})"
    if not entry["reached"]:
        return text + "  NOT REACHED", BAD
    return (text + f"  {problems} layout problem(s)", BAD) if problems else (text, TEXT)


def sheet(folder: Path, before: Path | None, boxes: bool, width: int, runs: tuple, groups: tuple = (),
          states: tuple = ()) -> Image.Image:
    entries = {k: e for k, e in load(folder).items()
               if (not groups or e.get("group") in groups) and (not states or e["state"] in states)}
    old = load(before) if before else {}
    columns = 2 if before else COLUMNS
    tile_h = width * STAGE[1] // STAGE[0]
    cell_w, cell_h = width + MARGIN, tile_h + LABEL + MARGIN
    sections = []
    for run in runs:
        keys = sorted((k for k, e in entries.items() if e["run"] == run), key=lambda k: (entries[k]["order"], k))
        if keys:
            sections.append((run, keys))
    # a before sheet has one row per state (its two tiles), a plain sheet fills a grid of 3 columns
    per_row = 1 if before else COLUMNS
    total = HEAD * len(sections) + sum(-(-len(keys) // per_row) * cell_h * 1 for _, keys in sections)
    canvas = Image.new("RGB", (cell_w * columns + MARGIN, total + MARGIN), BACKGROUND)
    draw = ImageDraw.Draw(canvas)
    y = MARGIN
    for run, keys in sections:
        draw.text((MARGIN, y), f"{run}  -  {folder.name}" + (f"  against  {before.name}" if before else ""),
                  fill=TEXT, font=font(26))
        y += HEAD
        for i, key in enumerate(keys):
            entry = entries[key]
            if before:
                x, row_y = MARGIN, y + i * cell_h
                pairs = [(before, old.get(key), before.name), (folder, entry, folder.name)]
            else:
                x, row_y = MARGIN + (i % COLUMNS) * cell_w, y + (i // COLUMNS) * cell_h
                pairs = [(folder, entry, folder.name)]
            for k, (where, item, name) in enumerate(pairs):
                text, colour = label(item, key, name)
                draw.text((x + k * cell_w, row_y), text, fill=colour, font=font(20))
                canvas.paste(tile(where, item, width, boxes), (x + k * cell_w, row_y + LABEL))
        y += -(-len(keys) // per_row) * cell_h
    return canvas.crop((0, 0, canvas.width, y + MARGIN))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--before", type=Path, help="a gallery folder to show left of each state (v0.2.1)")
    parser.add_argument("--boxes", action="store_true", help="draw the logged rectangles")
    parser.add_argument("--tile", type=int, default=640, help="tile width in pixels (default 640)")
    parser.add_argument("--run", choices=RUNS, action="append", help="only this section (repeatable)")
    parser.add_argument("--group", choices=GROUPS, action="append", help="only this group's states (repeatable)")
    parser.add_argument("--state", action="append", help="only this state (repeatable)")
    args = parser.parse_args()
    image = sheet(args.folder, args.before, args.boxes, args.tile, tuple(args.run or RUNS), tuple(args.group or ()),
                  tuple(args.state or ()))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    image.save(args.out)
    print(f"{args.out}: {image.width}x{image.height}")


if __name__ == "__main__":
    main()
