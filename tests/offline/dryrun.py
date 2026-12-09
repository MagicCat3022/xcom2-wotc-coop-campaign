"""Records what every lab test would run, without the game.

Each test function that takes `play` is called with a play() that keeps the Scenario and returns a RunResult with
empty logs, whose problems() (and so check()) keeps its arguments instead of judging the logs; so does
runner.line_problems as the lab test modules call it. Run it with python -O: the tests' own asserts on the empty logs
then do not stop them before their checks.

    uv run python -O -m tests.offline.dryrun OUT.json

OUT.json: one record per test id (test_mission.py::test_mission, test_endgame.py::test_finaltransfer[host]) with
the scenarios it played, the arguments of each check, the log keys it read that its runs do not have, the
exception that ended it, if any, and the file of the test function.
"""
import contextlib
import dataclasses
import importlib
import inspect
import io
import itertools
import json
import os
import sys
import tempfile
import traceback
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def lab_modules() -> list[str]:
    return [f"tests.{p.stem}" for p in sorted((REPO / "tests").glob("test_*.py"))]


def variants(func) -> list[tuple[str, dict]]:
    """(id suffix, arguments) for each parametrized call of a test function, as pytest names them."""
    marks = [m for m in getattr(func, "pytestmark", []) if m.name == "parametrize"]
    axes = []
    for mark in reversed(marks):    # pytest applies the decorator nearest the function first
        names, values = mark.args[0], mark.args[1]
        names = [n.strip() for n in names.split(",")] if isinstance(names, str) else list(names)
        axis = []
        for v in values:
            # pytest.param(...) carries its values, marks and id
            vals = tuple(v.values) if hasattr(v, "marks") else tuple(v) if len(names) > 1 else (v,)
            axis.append((dict(zip(names, vals)), getattr(v, "id", None) or "-".join(str(x) for x in vals)))
        axes.append(axis)
    out = []
    for combo in itertools.product(*axes):
        args = {k: v for params, _ in combo for k, v in params.items()}
        out.append(("[" + "-".join(i for _, i in combo) + "]" if combo else "", args))
    return out


class _Logs(dict):
    """A run's logs; a key the run does not have is noted before the KeyError a real run would raise."""

    def __init__(self, keys, missing: list[str]):
        super().__init__({k: "" for k in keys})
        self.missing = missing

    def __missing__(self, key):
        self.missing.append(key)
        raise KeyError(key)


def record_test(func, args: dict, workdir: Path) -> dict:
    from coopkit import runner

    rec = {"scenarios": [], "checks": [], "missing_logs": [], "error": None, "played": False,
           "source": inspect.getsourcefile(func)}

    def line_problems(logs, expect=None, forbid=None, match=None):
        rec["checks"].append({"expect": expect or {}, "forbid": forbid or {}, "match": match or {}})
        return []

    class Recorded(runner.RunResult):
        def problems(self, expect=None, forbid=None, match=None):
            return line_problems(self.logs, expect, forbid, match)

    def play(scenario):
        rec["played"] = True
        rec["scenarios"].append(json.loads(json.dumps(dataclasses.asdict(scenario))))
        tags = sorted(scenario.steps)
        keys = tags + [f"{t}1" for t in sorted({*scenario.rejoin, *scenario.restart})]
        outdir = Path(tempfile.mkdtemp(dir=workdir))
        return Recorded(func.__name__, outdir, _Logs(keys, rec["missing_logs"]),
                        final=[t for t in tags if t not in scenario.apart],
                        games={t: outdir / t for t in tags})

    callers = [m for name, m in list(sys.modules.items())
               if name.startswith("tests.") and getattr(m, "line_problems", None) is runner.line_problems]
    for module in callers:
        module.line_problems = line_problems
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            func(play=play, **args)
    except KeyboardInterrupt:
        raise
    except BaseException as e:  # pytest.skip, pytest.fail and pytest.raises' "DID NOT RAISE" are BaseExceptions
        frame = traceback.extract_tb(e.__traceback__)[-1]
        rec["error"] = f"{type(e).__name__}: {str(e).splitlines()[0] if str(e) else ''} ({Path(frame.filename).name}:{frame.lineno})"
    finally:
        for module in callers:
            module.line_problems = runner.line_problems
    return rec


def record_all(workdir: Path) -> list[dict]:
    from coopkit import fixtures

    # test_fixture_join reads the fixture's fixture.json before its run; any fixture of the current format will do
    fixtures.load = lambda name: {"missions": 4, "fp": "dryrun", "fp_format": fixtures.fp_format(), "file": "dryrun"}
    records = []
    for name in lab_modules():
        module = importlib.import_module(name)
        for fname, func in inspect.getmembers(module, inspect.isfunction):
            if not fname.startswith("test_") or func.__module__ != name:
                continue
            params = set(inspect.signature(func).parameters)
            if "play" not in params:
                continue
            for suffix, args in variants(func):
                if params - {"play"} != set(args):
                    continue
                rec = record_test(func, args, workdir)
                rec["id"] = f"{name.split('.')[-1]}.py::{fname}{suffix}"
                rec["line"] = inspect.getsourcelines(func)[1]
                records.append(rec)
    return records


def main(argv: list[str]) -> None:
    if __debug__:
        raise SystemExit("run with python -O (see the module docstring)")
    with tempfile.TemporaryDirectory() as work:
        os.environ["COOP_WORKSPACE"] = work
        records = record_all(Path(work))
    Path(argv[0]).write_text(json.dumps(records, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main(sys.argv[1:])
