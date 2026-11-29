"""What an UnrealScript source tree defines, read as text: the harness commands a scenario step can name, the log
lines the code can write, and the console commands (exec functions) a step can run.

A log line comes from a string expression: literals joined by @ (a space) and $ (nothing) with values in between
(`log("baton granted epoch=" $ Epoch,, 'CoopCampaign') writes "CoopCampaign: baton granted epoch=1"). Every such
expression in the code is a format, whether or not it is the log call's own argument, so text a helper passes to a
logging function counts too.
"""
import bisect
import os
import re
from dataclasses import dataclass
from functools import cache
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
MOD_CLASSES = REPO / "WOTCCoopCampaign" / "Src" / "WOTCCoopCampaign" / "Classes"
SDK_DEFAULT = Path(r"C:\Program Files (x86)\Steam\steamapps\common\XCOM 2 War of the Chosen SDK")

TOKEN = re.compile(r"""
    (?P<comment>//[^\n]*|/\*.*?\*/)
  | (?P<str>"(?:[^"\\\n]|\\.)*")
  | (?P<name>'[^'\n]*')
  | (?P<word>`?[A-Za-z_][A-Za-z_0-9]*|\d+(?:\.\d+)?f?)
  | (?P<op>\$=|@=|~=|==|!=|<=|>=|&&|\|\||[^\s\w"'`])
  | (?P<space>\s+)
""", re.S | re.X)
CONCAT = {"@": " ", "$": "", "@=": " ", "$=": ""}
CLOSERS = {"(": ")", "[": "]"}
# a dispatcher: the harness's own command function and each step class's Run(Cmd)
DISPATCHER = re.compile(r"\bfunction\s+(?:bool\s+)?(Run|RunHarnessCommand)\s*\(\s*string\s+Cmd\s*\)")


@dataclass(frozen=True)
class Token:
    kind: str
    text: str
    where: str  # File.uc:line


def tokens(path: Path) -> list[Token]:
    text = path.read_text(encoding="utf-8", errors="replace")
    lines = [m.start() for m in re.finditer(r"\n", text)]
    found = []
    for m in TOKEN.finditer(text):
        if m.lastgroup in ("comment", "space"):
            continue
        found.append(Token(m.lastgroup, m.group(), f"{path.name}:{bisect.bisect(lines, m.start()) + 1}"))
    return found


def unquote(literal: str) -> str:
    return re.sub(r"\\(.)", r"\1", literal[1:-1])


@dataclass(frozen=True)
class Format:
    """A string expression: literal text, and None for each value (adjacent values merged)."""
    parts: tuple[str | None, ...]
    where: str

    @property
    def literals(self) -> list[str]:
        return [p for p in self.parts if p]


def _normal(parts: list[str | None]) -> tuple[str | None, ...]:
    out: list[str | None] = []
    for p in parts:
        if p == "":
            continue
        if out and p is None and out[-1] is None:
            continue
        if out and p is not None and out[-1] is not None:
            out[-1] += p
            continue
        out.append(p)
    return tuple(out)


@dataclass
class _Arg:
    parts: tuple[str | None, ...] | None = None  # the argument is one string expression
    name: str | None = None                      # the argument is one name literal ('CoopHarness')


class _Parser:
    def __init__(self, toks: list[Token]):
        self.t = toks
        self.formats: list[Format] = []

    def group(self, i: int, closer: str | None) -> tuple[int, list[_Arg]]:
        """Parse up to `closer` at this depth; returns the index after it and each comma-separated argument."""
        args: list[_Arg] = []
        chain: list[str | None] = []   # parts of the expression being read
        segment: list = []             # operands since the last @ or $: ("lit", s) | ("var",) | ("group", parts)
        chains = 0                     # expressions closed in this argument
        broken = False                 # the argument holds more than one expression
        arg_tokens: list[Token] = []
        start = ""

        def close_segment():
            nonlocal segment
            if len(segment) == 1 and segment[0][0] == "lit":
                chain.append(segment[0][1])
            elif len(segment) == 1 and segment[0][0] == "group" and segment[0][1] is not None:
                chain.extend(segment[0][1])
            elif segment:
                chain.append(None)
            segment = []

        def close_chain():
            nonlocal chain, chains
            close_segment()
            if chain:
                chains += 1
                if any(p for p in chain if p is not None):
                    self.formats.append(Format(_normal(chain), start))
            parts = _normal(chain)
            chain = []
            return parts

        def close_arg():
            nonlocal chains, broken, arg_tokens
            parts = close_chain()
            arg = _Arg()
            if chains == 1 and not broken:
                arg.parts = parts
            if len(arg_tokens) == 1 and arg_tokens[0].kind == "name":
                arg.name = arg_tokens[0].text[1:-1]
            args.append(arg)
            chains, broken, arg_tokens = 0, False, []

        while i < len(self.t):
            tok = self.t[i]
            if not chain and not segment:
                start = tok.where
            if tok.kind == "op" and tok.text == closer:
                close_arg()
                return i + 1, args
            arg_tokens.append(tok)
            if tok.kind == "op" and tok.text in CLOSERS:
                j, inner = self.group(i + 1, CLOSERS[tok.text])
                if i > 0 and self.t[i - 1].text == "`log" and tok.text == "(":
                    self._log_call(inner, tok.where)
                segment.append(("group", inner[0].parts if len(inner) == 1 else None))
                i = j
                continue
            if tok.kind == "op" and tok.text in CONCAT:
                close_segment()
                chain.append(CONCAT[tok.text])
            elif tok.kind == "str":
                segment.append(("lit", unquote(tok.text)))
            elif tok.kind in ("word", "name") or tok.text == ".":
                segment.append(("var",))
            elif tok.kind == "op" and tok.text == "," and closer is not None:
                arg_tokens.pop()
                close_arg()
            else:
                close_chain()
                broken = True
            i += 1
        close_arg()
        return i, args

    def _log_call(self, args: list[_Arg], where: str) -> None:
        """`log(message, , 'Tag') writes "Tag: message" (ScriptLog without a tag)."""
        message = args[0].parts if args and args[0].parts is not None else (None,)
        tag = args[2].name if len(args) > 2 and args[2].name else "ScriptLog"
        self.formats.append(Format(_normal([f"{tag}: ", *message]), where))


def source_files(classes: Path = MOD_CLASSES) -> list[Path]:
    return sorted(classes.glob("*.uc"))


@cache
def log_formats(classes: Path = MOD_CLASSES) -> tuple[Format, ...]:
    found: list[Format] = []
    for path in source_files(classes):
        parser = _Parser(tokens(path))
        parser.group(0, None)
        found += parser.formats
    return tuple(found)


# --- matching a line against the formats -------------------------------------------------------------------------

def _suffixes(literal: str) -> str:
    return "(?:" + "|".join(re.escape(literal[k:]) for k in range(len(literal))) + ")?"


def _prefixes(literal: str) -> str:
    return "(?:" + "|".join(re.escape(literal[:k]) for k in range(len(literal), 0, -1)) + ")?"


@cache
def _window(parts: tuple[str | None, ...], first: int, last: int) -> re.Pattern:
    """A line holding the literals parts[first..last] whole: it may start inside the value (and the literal) before
    `first` and end inside the value (and the literal) after `last`. A value has no spaces, unless it is the format's
    first or last part (free text such as a chat line or a state summary); explains() also tries the pattern with
    values of any text."""
    free, word = "(?P<{}>.*?)", r"(?P<{}>\S*?)"
    pattern = ""
    if first > 0:
        lead = parts[first - 2] if first > 1 else None
        pattern += (_suffixes(lead) if lead else "") + (free if first == 1 else word).format("lead")
    n = 0
    for k in range(first, last + 1):
        if parts[k] is None:
            pattern += word.format(f"v{n}")
            n += 1
        else:
            pattern += re.escape(parts[k])
    if last < len(parts) - 1:
        tail = parts[last + 2] if last + 2 < len(parts) else None
        pattern += (free if last + 2 == len(parts) else word).format("tail") + (_prefixes(tail) if tail else "")
    return re.compile(pattern, re.S)


WORD = re.compile(r"[A-Za-z0-9]{4}")


def _format_text(m: re.Match, line: str) -> list[str]:
    """The pieces of the line the format's literals matched (the line without its values)."""
    pieces, pos = [], 0
    for a, b in sorted(m.span(g) for g, v in m.groupdict().items() if v):
        pieces.append(line[pos:a])
        pos = b
    return pieces + [line[pos:]]


def explains(fmt: Format, line: str) -> bool:
    """The line is text an instance of this format can hold, and the format's own text in it has a word of 4 letters
    or digits (and covers half of the line when a value inside the line has spaces where _window allows none): the
    line lies inside one literal; or it starts inside a literal and goes on into the value after it (and perhaps the
    start of the next literal); or it holds whole literals with values between them; or the format is a lone literal of
    8 characters or more (text a helper logs before a value) and the line is that literal and one value."""
    parts = fmt.parts
    if any(p is not None and line in p for p in parts):
        return True
    if len(parts) == 1 and len(parts[0]) >= 8 and re.fullmatch(re.escape(parts[0]) + r" \S+", line):
        return True
    for k, p in enumerate(parts[:-1]):
        start = next((p[j:] for j in range(1, len(p)) if line.startswith(p[j:])), None) if p is not None else None
        if start is None or len(start) >= len(line):
            continue
        rest, after = line[len(start):], (parts[k + 2] if k + 2 < len(parts) else "")
        end = next((after[:j] for j in range(len(after), 0, -1) if rest.endswith(after[:j]) and len(rest) > j), "")
        value = rest[:len(rest) - len(end)]
        spaced = " " in value  # free text only as the format's last part, and then the literals cover half the line
        if (WORD.search(start) or WORD.search(end)) and (not spaced or k + 2 == len(parts)
                                                          and 2 * (len(start) + len(end)) >= len(line)):
            return True
    literal_at = [k for k, p in enumerate(parts) if p is not None and p in line]
    for a, first in enumerate(literal_at):
        for last in literal_at[a:]:
            if any(parts[k] is not None and k not in literal_at for k in range(first, last + 1)):
                break
            m = _window(parts, first, last).fullmatch(line)
            if m and any(WORD.search(piece) for piece in _format_text(m, line)):
                return True
            loose = re.compile(_window(parts, first, last).pattern.replace(r"\S*?", ".*?"), re.S).fullmatch(line)
            if loose:
                pieces = _format_text(loose, line)
                if any(WORD.search(piece) for piece in pieces) and 2 * sum(map(len, pieces)) >= len(line):
                    return True
    return False


def find_format(line: str, formats: tuple[Format, ...] | None = None) -> Format | None:
    """A format of the mod's sources that explains the line, or None."""
    for fmt in formats if formats is not None else log_formats():
        if any(p is not None and (len(p) >= 3 and p in line or line in p or line[:4] in p) for p in fmt.parts) \
                and explains(fmt, line):
            return fmt
    return None


# --- harness commands ----------------------------------------------------------------------------------------------

@dataclass(frozen=True)
class Handler:
    """One branch of a dispatcher's if-chain: the commands its condition accepts."""
    where: str
    alternatives: tuple[tuple[tuple, ...], ...]  # OR of AND of atoms
    open_ended: bool  # a condition atom that is not about the command (the branch can fall through)

    def accepts(self, cmd: str) -> bool:
        return any(all(_atom(a, cmd) for a in conj) for conj in self.alternatives)

    def names(self) -> list[str]:
        return [a[-1] for conj in self.alternatives for a in conj if a[0] in ("exact", "left", "word")]


def _atom(atom: tuple, cmd: str) -> bool:
    words = cmd.split()
    kind = atom[0]
    if kind == "exact":
        return cmd.lower() == atom[1].lower()
    if kind == "left":
        return cmd[: atom[1]].lower() == atom[2].lower()
    if kind == "word":
        return bool(words) and words[0].lower() == atom[1].lower()
    if kind == "words>":
        return len(words) > atom[1]
    if kind == "or":
        return any(all(_atom(a, cmd) for a in conj) for conj in atom[1])
    return True


def _split(toks: list[Token], op: str) -> list[list[Token]]:
    out, depth, cur = [], 0, []
    for t in toks:
        if t.text in CLOSERS:
            depth += 1
        elif t.text in CLOSERS.values():
            depth -= 1
        if depth == 0 and t.text == op:
            out.append(cur)
            cur = []
        else:
            cur.append(t)
    out.append(cur)
    return out


def _condition(toks: list[Token]) -> tuple[tuple[tuple, ...], ...]:
    alternatives = []
    for alt in _split(toks, "||"):
        conj = []
        for c in _split(alt, "&&"):
            text = [t.text for t in c]
            if text[:1] == ["("] and text[-1:] == [")"] and len(_split(c[1:-1], "||")) + len(_split(c[1:-1], "&&")) > 2:
                conj.append(("or", _condition(c[1:-1])))
            elif len(text) == 3 and text[:2] == ["Cmd", "~="] and c[2].kind == "str":
                conj.append(("exact", unquote(text[2])))
            elif len(text) == 8 and text[:3] == ["Left", "(", "Cmd"] and text[5:7] == [")", "~="] and c[7].kind == "str":
                conj.append(("left", int(text[4]), unquote(text[7])))
            elif len(text) == 6 and text[:4] == ["Parts", "[", "0", "]"] and text[4] == "~=" and c[5].kind == "str":
                conj.append(("word", unquote(text[5])))
            elif len(text) == 5 and text[:3] == ["Parts", ".", "Length"] and text[3] == ">":
                conj.append(("words>", int(text[4])))
            else:
                conj.append(("other", " ".join(text)))
        alternatives.append(tuple(conj))
    return tuple(alternatives)


def _about_cmd(alternatives) -> bool:
    return any(a[0] in ("exact", "left", "word") or (a[0] == "or" and _about_cmd(a[1]))
               for conj in alternatives for a in conj)


def _open_ended(alternatives) -> bool:
    return any(a[0] == "other" or (a[0] == "or" and _open_ended(a[1])) for conj in alternatives for a in conj)


def _dispatcher_entries(toks: list[Token], body: int) -> list:
    """The branches of the if-chains at the top level of the function body that starts at toks[body] ("{"), in
    order, with the name of each class a condition hands the command to (class'X'.static.Run(Cmd)) at its place."""
    found, depth, i = [], 0, body
    while i < len(toks):
        t = toks[i]
        if t.text == "{":
            depth += 1
        elif t.text == "}":
            depth -= 1
            if depth == 0:
                break
        elif depth == 1 and t.text == "if" and toks[i + 1].text == "(":
            j, level = i + 1, 0
            while True:
                level += {"(": 1, ")": -1}.get(toks[j].text, 0)
                if level == 0:
                    break
                j += 1
            condition = toks[i + 2:j]
            for k, c in enumerate(condition[:-1]):
                if c.text == "class" and condition[k + 1].kind == "name":
                    found.append(condition[k + 1].text[1:-1])
            alternatives = _condition(condition)
            if _about_cmd(alternatives):
                found.append(Handler(t.where, alternatives, _open_ended(alternatives)))
            i = j
        i += 1
    return found


@cache
def _dispatchers(classes: Path) -> dict[str, list]:
    """Class name -> the entries of its Run(Cmd) (CoopHarness: RunHarnessCommand(Cmd))."""
    found = {}
    for path in source_files(classes):
        if not DISPATCHER.search(path.read_text(encoding="utf-8", errors="replace")):
            continue
        toks = tokens(path)
        for i in range(len(toks) - 6):
            name = i + 2 if toks[i + 1].text == "bool" else i + 1
            if toks[i].text == "function" and toks[name].text in ("Run", "RunHarnessCommand") \
                    and [t.text for t in toks[name + 1:name + 5]] == ["(", "string", "Cmd", ")"]:
                body = next(k for k in range(name, len(toks)) if toks[k].text == "{")
                found[path.stem] = _dispatcher_entries(toks, body)
    return found


@cache
def harness_handlers(classes: Path = MOD_CLASSES) -> tuple[Handler, ...]:
    """Every branch that can run a harness command, in the order the harness tries them: CoopHarness's own, then
    each class it hands the command to, where the hand-off stands."""
    dispatchers = _dispatchers(classes)

    def expand(cls: str) -> list[Handler]:
        out = []
        for entry in dispatchers.get(cls, []):
            out += expand(entry) if isinstance(entry, str) else [entry]
        return out

    return tuple(expand("CoopHarness"))


def unreached_dispatchers(classes: Path = MOD_CLASSES) -> list[str]:
    """Classes with a Run(Cmd) the harness never hands a command to: their steps are unknown commands."""
    dispatchers = _dispatchers(classes)
    reached, todo = set(), ["CoopHarness"]
    while todo:
        cls = todo.pop()
        if cls not in reached:
            reached.add(cls)
            todo += [e for e in dispatchers.get(cls, []) if isinstance(e, str)]
    return sorted(set(dispatchers) - reached)


def harness_handler(cmd: str) -> Handler | None:
    """The first branch that runs this harness command (without its "@"), or None: the harness logs it as unknown."""
    return next((h for h in harness_handlers() if h.accepts(cmd)), None)


def left_length_mismatches(classes: Path = MOD_CLASSES) -> list[str]:
    """Left(X, N) ~= "text" with N other than the text's length: the comparison never holds (N shorter: never for a
    longer command; N longer: only for the bare text)."""
    found = []
    for path in source_files(classes):
        toks = tokens(path)
        for i in range(len(toks) - 7):
            seq = toks[i:i + 8]
            if seq[0].text == "Left" and seq[1].text == "(" and seq[3].text == "," and seq[5].text == ")" \
                    and seq[6].text == "~=" and seq[7].kind == "str" and seq[4].text.isdigit():
                n, literal = int(seq[4].text), unquote(seq[7].text)
                if n != len(literal):
                    found.append(f"{seq[0].where}: Left({seq[2].text}, {n}) ~= \"{literal}\" ({len(literal)} characters)")
    return found


def overlapping_handlers(classes: Path = MOD_CLASSES) -> list[str]:
    """Commands two branches accept, where the first has no other condition: the second never runs for them."""
    handlers = harness_handlers(classes)
    found = []
    for h in handlers:
        for name in h.names():
            for probe in {name.strip(), name.strip() + " 1"}:
                takers = [x for x in handlers if x.accepts(probe)]
                if len(takers) > 1 and not takers[0].open_ended and takers[0] is not h and h in takers:
                    found.append(f"@{probe}: {takers[0].where} takes it before {h.where}")
    return sorted(set(found))


# --- console commands ----------------------------------------------------------------------------------------------

def sdk_root() -> Path | None:
    root = Path(os.environ.get("XCOM2_SDK") or SDK_DEFAULT) / "Development" / "SrcOrig"
    return root if root.is_dir() else None


EXEC = re.compile(r"\bexec\s+function\s+(?:\w+\s+)?(\w+)\s*\(", re.I)


@cache
def exec_functions(sdk: Path | None) -> frozenset[str]:
    """Names (lower case) of the exec functions in the mod and, when given, the SDK's original sources."""
    files = source_files() + (sorted(sdk.rglob("*.uc")) if sdk else [])
    names = set()
    for path in files:
        text = path.read_text(encoding="utf-8", errors="replace")
        if "exec" in text:
            names.update(n.lower() for n in EXEC.findall(text))
    return frozenset(names)
