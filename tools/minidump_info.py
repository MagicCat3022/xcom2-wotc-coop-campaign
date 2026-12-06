"""Exception code/address of a Windows minidump, mapped to module+offset.
Usage: minidump_info.py <file.dmp>. Also scans the crashing thread's stack for return
addresses inside loaded modules (heuristic: values that fall into a module's range), reads
the engine's GWorld when the dump holds it, and names a crash whose cause is known.
The lab runner (coopkit.runner) prints the same lines for a copy that crashed."""
import struct
import sys
from dataclasses import dataclass, field

GAME = 'XCom2.exe'
GWORLD_RVA = 0x1E27388      # the engine's GWorld (UWorld*) in XCom2.exe
STACK_CANDIDATES = 25


@dataclass
class Fault:
    code: int               # exception code (0xC0000005: access violation)
    address: int
    where: str              # "XCom2.exe+0x6d0695", or "?" outside every module
    thread: int
    params: list[int]       # for an access violation: [0 read / 1 write / 8 execute, the address]
    rip: str
    rsp: int
    gworld: int | None      # GWorld at the crash; None when the dump lacks that memory
    stack: list[str] = field(default_factory=list)    # "rsp+0x28: XCom2.exe+0x4e11b7" return-address candidates


def read_fault(path) -> Fault:
    with open(path, 'rb') as f:
        d = f.read()
    sig, ver, nstreams, dir_rva = struct.unpack_from('<4sIII', d, 0)
    if sig != b'MDMP':
        raise ValueError(f'{path}: not a minidump ({sig!r})')
    streams = {}
    for i in range(nstreams):
        st, size, rva = struct.unpack_from('<III', d, dir_rva + 12 * i)
        streams[st] = (size, rva)
    mods = []
    size, rva = streams[4]                      # ModuleListStream
    n, = struct.unpack_from('<I', d, rva)
    for i in range(n):
        o = rva + 4 + 108 * i
        base, msize = struct.unpack_from('<QI', d, o)
        name_rva, = struct.unpack_from('<I', d, o + 20)
        ln, = struct.unpack_from('<I', d, name_rva)
        name = d[name_rva + 4:name_rva + 4 + ln].decode('utf-16le').split(chr(92))[-1]
        mods.append((base, base + msize, name))

    def where(a):
        for b, e, nm in mods:
            if b <= a < e:
                return f'{nm}+0x{a - b:x}'
        return '?'
    size, rva = streams[6]                      # ExceptionStream
    tid, = struct.unpack_from('<I', d, rva)
    code, flags, rec, addr, nparams = struct.unpack_from('<IIQQI', d, rva + 8)
    params = list(struct.unpack_from('<15Q', d, rva + 8 + 32)[:nparams])
    ctx_size, ctx_rva = struct.unpack_from('<II', d, rva + 8 + 152)
    rsp, = struct.unpack_from('<Q', d, ctx_rva + 0x98)
    rip, = struct.unpack_from('<Q', d, ctx_rva + 0xF8)
    # captured process memory (MemoryListStream 5 or Memory64ListStream 9)
    mem = []
    if 5 in streams:
        size, rva = streams[5]
        n, = struct.unpack_from('<I', d, rva)
        for i in range(n):
            start, dsize, drva = struct.unpack_from('<QII', d, rva + 4 + 16 * i)
            mem.append((start, d[drva:drva + dsize]))
    if 9 in streams:
        size, rva = streams[9]
        n, base_rva = struct.unpack_from('<QQ', d, rva)
        off = base_rva
        for i in range(n):
            start, dsize = struct.unpack_from('<QQ', d, rva + 16 + 16 * i)
            mem.append((start, d[off:off + dsize]))
            off += dsize

    def qword(a):
        for start, blob in mem:
            if start <= a and a + 8 <= start + len(blob):
                return struct.unpack_from('<Q', blob, a - start)[0]
        return None
    game = next((b for b, e, nm in mods if nm.lower() == GAME.lower()), None)
    stack = []
    for start, blob in mem:
        if start <= rsp < start + len(blob):
            k = rsp - start
            while k + 8 <= len(blob) and len(stack) < STACK_CANDIDATES:
                v, = struct.unpack_from('<Q', blob, k)
                w = where(v)
                if w != '?' and (not w.startswith('ntdll') or len(stack) < 3):
                    stack.append(f'rsp+0x{k - (rsp - start):x}: {w}')
                k += 8
            break
    return Fault(code, addr, where(addr), tid, params, where(rip), rsp,
                 qword(game + GWORLD_RVA) if game is not None else None, stack)


def known(fault: Fault) -> str | None:
    """The cause of a crash already understood, or None."""
    if fault.where == f'{GAME}+0x6d0695' and fault.gworld == 0:
        return ('known race: a matinee sound\'s Wwise callback (XCom2.exe+0xa7d5b0, thread AK::EventManager) read '
                'GWorld while LoadMap had it null: a map change that left a running Avenger without pausing the '
                'world first (CoopDeparture)')
    return None


def describe(fault: Fault) -> list[str]:
    """The fault in a few lines: where, the access, GWorld, the cause when known, then the stack candidates."""
    lines = [f'thread {fault.thread} code 0x{fault.code:08x} at 0x{fault.address:x} = {fault.where}',
             'params ' + str([hex(p) for p in fault.params]),
             f'rip {fault.rip} rsp 0x{fault.rsp:x}',
             'GWorld ' + ('not in the dump' if fault.gworld is None else f'0x{fault.gworld:x}')]
    if cause := known(fault):
        lines.append(cause)
    if fault.stack:
        lines.append('stack candidates:')
        lines += [f'  {s}' for s in fault.stack]
    return lines


if __name__ == '__main__':
    print('\n'.join(describe(read_fault(sys.argv[1]))))
