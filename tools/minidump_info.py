"""Exception code/address of a Windows minidump, mapped to module+offset.
Usage: minidump_info.py <file.dmp>. Also scans the crashing thread's stack for return
addresses inside loaded modules (heuristic: values that fall into a module's range), reads
the engine's GWorld when the dump holds it, reads the D3D11 texture request behind a failed
texture creation, and names a crash whose cause is known.
The lab runner (coopkit.runner) prints the same lines for a copy that crashed."""
import struct
import sys
from dataclasses import dataclass, field
from typing import NamedTuple

GAME = 'XCom2.exe'
GWORLD_RVA = 0x1E27388      # the engine's GWorld (UWorld*) in XCom2.exe
STACK_CANDIDATES = 25
# XCom2.exe+0xa8f1b0 reads the texture that ID3D11Device::CreateTexture2D (+0xa89e50) returned, with no check of the
# call's HRESULT: a failed call faults at +0xa8f1d4 on the null texture. Its only caller (+0xa8a27f) is the creating
# function +0xa89c10, whose RBP it keeps; that function's D3D11_TEXTURE2D_DESC is at RBP+0x20.
TEXTURE_FAULT = 0xa8f1d4
TEXTURE_DESC = 0x20


class TextureRequest(NamedTuple):
    """The first fields of the D3D11_TEXTURE2D_DESC the engine asked for."""
    width: int
    height: int
    mips: int
    slices: int             # ArraySize
    format: int             # DXGI_FORMAT (76: BC3_TYPELESS)

    def fitting_mips(self) -> int:
        """The most mips the size has room for: log2 of its larger side, plus one."""
        return max(self.width, self.height).bit_length()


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
    texture: TextureRequest | None = None   # the request of a failed texture creation (TEXTURE_FAULT), if in the dump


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
    rbp, = struct.unpack_from('<Q', d, ctx_rva + 0xA0)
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

    def read(a, n):
        for start, blob in mem:
            if start <= a and a + n <= start + len(blob):
                return blob[a - start:a - start + n]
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
    gworld = read(game + GWORLD_RVA, 8) if game is not None else None
    desc = read(rbp + TEXTURE_DESC, 20) if game is not None and addr == game + TEXTURE_FAULT else None
    return Fault(code, addr, where(addr), tid, params, where(rip), rsp,
                 struct.unpack('<Q', gworld)[0] if gworld else None, stack,
                 TextureRequest(*struct.unpack('<5I', desc)) if desc else None)


def known(fault: Fault) -> str | None:
    """The cause of a crash already understood, or None."""
    if fault.where == f'{GAME}+0x6d0695' and fault.gworld == 0:
        return ('known race: a matinee sound\'s Wwise callback (XCom2.exe+0xa7d5b0, thread AK::EventManager) read '
                'GWorld while LoadMap had it null: a map change that left a running Avenger without pausing the '
                'world first (CoopDeparture)')
    texture = fault.texture
    if texture and texture.mips > texture.fitting_mips():
        return (f'known race: the engine\'s texture array race: the render thread\'s InitRHI (XCom2.exe+0x349100) '
                f'read a texture array\'s size while UTexture2DArray::PostLoad (+0x350080) on the game thread lowered '
                f'it by the texture LOD bias, and asked D3D11 for {texture.width}x{texture.height} with '
                f'{texture.mips} mips, where {texture.fitting_mips()} fit; CreateTexture2D failed and the engine read '
                f'the null texture (base game, only with a texture LOD bias above 0)')
    return None


def describe(fault: Fault) -> list[str]:
    """The fault in a few lines: where, the access, GWorld, the cause when known, then the stack candidates."""
    lines = [f'thread {fault.thread} code 0x{fault.code:08x} at 0x{fault.address:x} = {fault.where}',
             'params ' + str([hex(p) for p in fault.params]),
             f'rip {fault.rip} rsp 0x{fault.rsp:x}',
             'GWorld ' + ('not in the dump' if fault.gworld is None else f'0x{fault.gworld:x}')]
    if texture := fault.texture:
        lines.append(f'texture request {texture.width}x{texture.height}, {texture.mips} mips, {texture.slices} '
                     f'slices, DXGI format {texture.format}')
    if cause := known(fault):
        lines.append(cause)
    if fault.stack:
        lines.append('stack candidates:')
        lines += [f'  {s}' for s in fault.stack]
    return lines


if __name__ == '__main__':
    print('\n'.join(describe(read_fault(sys.argv[1]))))
