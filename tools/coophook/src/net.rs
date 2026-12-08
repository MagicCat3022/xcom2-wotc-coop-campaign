//! Net probe: the state of each XCom channel (UFxsChannel, the channel of every remote command and history piece) of
//! XCom2.exe, written to <COOPHOOK_DIR>\<pid>.net once a second while something waits, and every 10 s otherwise.
//! Lab diagnostics only, and only with COOPHOOK_NET=1, which coopkit.game.start sets for COOP_NET_PROBE=1,
//! Scenario.net_probe, Scenario.packet_loss and Scenario.lost_handshake.
//!
//! It patches four slots of the UFxsChannel vtable (XCom2.exe buildid 8270065; another build leaves them alone and
//! logs so): SendBunch, ReceivedBunch, ReceivedNak and Tick. Each wrapper calls the game's function first and counts
//! after it, so no lock is held while the game runs script (a remote command's delegates send from inside
//! ReceivedBunch). A line names, per channel:
//!   out      reliable bunches sent and not released yet (NumOutRec; the channel queues new messages at 127)
//!   unacked  of those, the ones without an ack; oldest: the first one's sequence:packet:age in seconds
//!   q        messages the channel queued (its own queue of 1024, sent once NumOutRec is under 127 again)
//!   in       reliable bunches received ahead of a missing one (NumInRec); inhead: the first one's sequence
//!   inrel    the sequence of the last reliable bunch read in order (UNetConnection.InReliable[ChIndex]);
//!   outrel   the last one this side numbered (OutReliable[ChIndex])
//!   pkt      the connection's last packet in, last packet out, and last packet the partner acked
//!   max      the connection's MaxPacket (bytes; a bunch's size field is as wide as MaxPacket*8 needs)
//!   +send, +queued, +recv, +nak, +resent: counts since the line before (sends handed to the channel, the ones it
//!            queued, bunches it read, NAKs of a packet that held its bunches, bunches it sent again)
//! It also wraps the call of UNetConnection::ReceivedPacket in ReceivedRawPacket (+0x94370a, through 12 bytes of
//! padding at +0x943684). Each packet whose read stopped before its end is a "packet cut" line. Two kinds:
//!   read 24 bits: the packet's 3-byte key (UIpConnection, 0x60a4) is not this side's: the packet is dropped unread
//!            and unacked. Before the handshake set the key (0x6098 = 0) only a key of 0 passes.
//!   later:   ReceivedPacket acks every packet, also one whose read stopped early: a bunch header or size past the
//!            packet's end, a channel it cannot open, or a connection marked closed. The bunches after that point are
//!            lost with their ack, so the partner never sends them again.
//! COOPHOOK_LOSE_HANDSHAKE=1 (with COOPHOOK_NET=1) loses one packet on purpose, as the network would: the host's first
//! answer to a guest's hello (lose_handshake).
//! Offsets: UChannel (Connection 0x68, flags 0x70: 1 OpenAcked, 2 Closing; ChIndex 0x74, NumInRec 0x84,
//! NumOutRec 0x88, InRec 0x90, OutRec 0x98), UFxsChannel's queue count 0xac, FOutBunch (Next 0xa8, Time 0xb8,
//! ReceivedAck 0xc0, ChSequence 0xcc, PacketId 0xd0), FInBunch (Next 0xac, ChSequence 0xc4), UNetConnection (Driver
//! 0x8c, State 0x94, InPacketId 0xf94, OutPacketId 0xf98, OutAckPacketId 0xf9c, OutReliable 0x2f98, InReliable
//! 0x3f94), UNetDriver.Time 0x98; read from XCom2.exe +0x9b4a60 to +0x9b7870 (UFxsChannel), +0x942d20
//! (UNetConnection::ReceivedPacket), +0x948270 (UChannel::SendBunch) and +0x948d60 (SendRawBunch).
use std::collections::HashMap;
use std::io::Write;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
use std::sync::{LazyLock, Mutex, OnceLock};

#[repr(C)]
#[derive(Default)]
struct SystemTime {
    year: u16,
    month: u16,
    weekday: u16,
    day: u16,
    hour: u16,
    minute: u16,
    second: u16,
    ms: u16,
}

#[link(name = "kernel32")]
extern "system" {
    fn GetModuleHandleW(name: *const u16) -> usize;
    fn VirtualProtect(addr: usize, size: usize, prot: u32, old: *mut u32) -> i32;
    fn GetLocalTime(t: *mut SystemTime);
    fn GetTickCount64() -> u64;
    fn GetCurrentProcess() -> isize;
    fn FlushInstructionCache(process: isize, addr: usize, size: usize) -> i32;
}

// the vtable slots (RVA of the slot) and the game's function each holds (RVA)
const SLOT_RECEIVED_BUNCH: (usize, usize) = (0x166_af28, 0x9b_4b80);
const SLOT_RECEIVED_NAK: (usize, usize) = (0x166_af30, 0x94_2990);
const SLOT_TICK: (usize, usize) = (0x166_af38, 0x9b_7870);
const SLOT_SEND_BUNCH: (usize, usize) = (0x166_af40, 0x9b_6ad0);

static REAL_RECEIVED_BUNCH: AtomicUsize = AtomicUsize::new(0);
static REAL_RECEIVED_NAK: AtomicUsize = AtomicUsize::new(0);
static REAL_TICK: AtomicUsize = AtomicUsize::new(0);
static REAL_SEND_BUNCH: AtomicUsize = AtomicUsize::new(0);
static REAL_RECEIVED_PACKET: AtomicUsize = AtomicUsize::new(0);
static PATH: OnceLock<String> = OnceLock::new();

// UNetConnection::ReceivedPacket, its one call (E8 rel32 in ReceivedRawPacket), and 12 int3 bytes near it
const RECEIVED_PACKET: usize = 0x94_2d20;
const RECEIVED_PACKET_CALL: usize = 0x94_370a;
const CAVE: usize = 0x94_3684;

const QUIET_MS: u64 = 10_000;
const BUSY_MS: u64 = 1_000;

#[derive(Default)]
struct Channel {
    sends: u64,
    queued: u64,
    recvs: u64,
    naks: u64,
    resent: u64,
    last_send_seq: i32,
    last_recv_seq: i32,
    logged_at: u64,
    was_waiting: bool,
}

static CHANNELS: LazyLock<Mutex<HashMap<usize, Channel>>> = LazyLock::new(|| Mutex::new(HashMap::new()));

fn channels() -> std::sync::MutexGuard<'static, HashMap<usize, Channel>> {
    CHANNELS.lock().unwrap_or_else(|e| e.into_inner())
}

fn write(line: &str) {
    if let Some(path) = PATH.get() {
        if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
            let _ = f.write_all(line.as_bytes());
        }
    }
}

fn clock() -> String {
    let mut t = SystemTime::default();
    unsafe { GetLocalTime(&mut t) };
    format!("{:02}:{:02}:{:02}.{:03}", t.hour, t.minute, t.second, t.ms)
}

unsafe fn rd<T: Copy>(addr: usize) -> T {
    std::ptr::read_unaligned(addr as *const T)
}

struct State {
    index: i32,
    flags: u32,
    conn_state: i32,
    out: i32,
    unacked: i32,
    oldest: String,
    queued: i32,
    inrec: i32,
    inhead: i32,
    inrel: i32,
    outrel: i32,
    packet_in: i32,
    packet_out: i32,
    packet_acked: i32,
    loss: i32,
    max_packet: i32,
    oldest_age: f64,
}

impl State {
    /// data held back: a reliable bunch without an ack for half a second, a queued message, or a bunch received
    /// ahead of a missing one
    fn waiting(&self) -> bool {
        self.oldest_age > 0.5 || self.queued > 0 || self.inrec > 0
    }
}

unsafe fn read_state(ch: usize) -> State {
    let conn: usize = rd(ch + 0x68);
    let index: i32 = rd(ch + 0x74);
    let driver: usize = if conn != 0 { rd(conn + 0x8c) } else { 0 };
    let time: f32 = if driver != 0 { rd(driver + 0x98) } else { 0.0 };
    let mut unacked = 0;
    let mut oldest = String::from("-");
    let mut oldest_age = 0.0;
    let mut out: usize = rd(ch + 0x98);
    let mut guard = 0;
    while out != 0 && guard < 4096 {
        if rd::<i32>(out + 0xc0) == 0 {
            if unacked == 0 {
                oldest_age = time as f64 - rd::<f64>(out + 0xb8);
                oldest = format!("{}:{}:{:.1}", rd::<i32>(out + 0xcc), rd::<i32>(out + 0xd0), oldest_age);
            }
            unacked += 1;
        }
        out = rd(out + 0xa8);
        guard += 1;
    }
    let inrec: usize = rd(ch + 0x90);
    let idx = index.clamp(0, 1022) as usize;
    State {
        index,
        flags: rd(ch + 0x70),
        conn_state: if conn != 0 { rd(conn + 0x94) } else { -1 },
        out: rd(ch + 0x88),
        unacked,
        oldest,
        queued: rd(ch + 0xac),
        inrec: rd(ch + 0x84),
        inhead: if inrec != 0 { rd(inrec + 0xc4) } else { -1 },
        inrel: if conn != 0 { rd(conn + 0x3f94 + 4 * idx) } else { -1 },
        outrel: if conn != 0 { rd(conn + 0x2f98 + 4 * idx) } else { -1 },
        packet_in: if conn != 0 { rd(conn + 0xf94) } else { -1 },
        packet_out: if conn != 0 { rd(conn + 0xf98) } else { -1 },
        packet_acked: if conn != 0 { rd(conn + 0xf9c) } else { -1 },
        loss: if conn != 0 { rd(conn + 0x60a8) } else { -1 },
        max_packet: if conn != 0 { rd(conn + 0x10c) } else { -1 },
        oldest_age,
    }
}

fn line(ch: usize, why: &str, s: &State, c: &mut Channel) -> String {
    let text = format!(
        "{} ch={}@{:x} {} st={} fl={} out={} unacked={} oldest={} q={} in={} inhead={} inrel={} outrel={} pkt in={} out={} acked={} max={} loss={} +send={} +queued={} +recv={} +nak={} +resent={} lastsend={} lastrecv={}\n",
        clock(), s.index, ch & 0xffff_ffff, why, s.conn_state, s.flags, s.out, s.unacked, s.oldest, s.queued, s.inrec,
        s.inhead, s.inrel, s.outrel, s.packet_in, s.packet_out, s.packet_acked, s.max_packet, s.loss, c.sends, c.queued,
        c.recvs, c.naks, c.resent, c.last_send_seq, c.last_recv_seq
    );
    c.sends = 0;
    c.queued = 0;
    c.recvs = 0;
    c.naks = 0;
    c.resent = 0;
    text
}

unsafe extern "system" fn tick(ch: usize) {
    let real: unsafe extern "system" fn(usize) = std::mem::transmute(REAL_TICK.load(Relaxed));
    real(ch);
    let now = GetTickCount64();
    let state = read_state(ch);
    let waiting = state.waiting();
    let mut out = None;
    {
        let mut map = channels();
        let c = map.entry(ch).or_default();
        let busy = c.sends + c.recvs + c.naks > 0 || waiting;
        let since = now.saturating_sub(c.logged_at);
        let due = since >= if busy { BUSY_MS } else { QUIET_MS };
        // a wait that begins or ends is logged at once (at most 5 lines a second): the line names the frame
        let why = if waiting && !c.was_waiting { "begins" } else if !waiting && c.was_waiting { "ends" } else { "" };
        if due || (!why.is_empty() && since >= 200) {
            c.logged_at = now;
            c.was_waiting = waiting;
            out = Some(line(ch, if why.is_empty() { "-" } else { why }, &state, c));
        }
    }
    if let Some(text) = out {
        write(&text);
    }
}

unsafe extern "system" fn send_bunch(ch: usize, bunch: usize, merge: i32) -> i32 {
    let real: unsafe extern "system" fn(usize, usize, i32) -> i32 = std::mem::transmute(REAL_SEND_BUNCH.load(Relaxed));
    let before: i32 = rd(ch + 0xac);
    let result = real(ch, bunch, merge);
    let after: i32 = rd(ch + 0xac);
    let seq: i32 = rd(bunch + 0xcc);
    let mut map = channels();
    let c = map.entry(ch).or_default();
    c.sends += 1;
    if after > before {
        c.queued += 1;
    } else {
        c.last_send_seq = seq;
    }
    result
}

unsafe extern "system" fn received_bunch(ch: usize, bunch: usize) {
    let real: unsafe extern "system" fn(usize, usize) = std::mem::transmute(REAL_RECEIVED_BUNCH.load(Relaxed));
    let seq: i32 = rd(bunch + 0xc4);
    real(ch, bunch);
    let mut map = channels();
    let c = map.entry(ch).or_default();
    c.recvs += 1;
    c.last_recv_seq = seq;
}

unsafe extern "system" fn received_nak(ch: usize, packet: i32) {
    let real: unsafe extern "system" fn(usize, i32) = std::mem::transmute(REAL_RECEIVED_NAK.load(Relaxed));
    let mut resent = 0u64;
    let mut out: usize = rd(ch + 0x98);
    let mut guard = 0;
    while out != 0 && guard < 4096 {
        if rd::<i32>(out + 0xd0) == packet && rd::<i32>(out + 0xc0) == 0 {
            resent += 1;
        }
        out = rd(out + 0xa8);
        guard += 1;
    }
    real(ch, packet);
    if resent > 0 {
        let mut map = channels();
        let c = map.entry(ch).or_default();
        c.naks += 1;
        c.resent += resent;
    }
}

/// UNetConnection::ReceivedPacket(Reader), then a line when its read of the packet stopped before the end (FBitReader:
/// ArIsError 0x38, ArIsCriticalError 0x3c, Num 0xa0 and Pos 0xa4 in bits).
unsafe extern "system" fn received_packet(conn: usize, reader: usize) {
    let real: unsafe extern "system" fn(usize, usize) = std::mem::transmute(REAL_RECEIVED_PACKET.load(Relaxed));
    real(conn, reader);
    let (error, critical): (i32, i32) = (rd(reader + 0x38), rd(reader + 0x3c));
    let (num, pos): (i32, i32) = (rd(reader + 0xa0), rd(reader + 0xa4));
    if error != 0 || critical != 0 || pos < num {
        write(&format!("{} packet cut: conn={:x} st={} packet={} read {pos} of {num} bits error={error} critical={critical} max={}\n",
            clock(), conn & 0xffff_ffff, rd::<i32>(conn + 0x94), rd::<i32>(conn + 0xf94), rd::<i32>(conn + 0x10c)));
    }
}

/// Points the call of ReceivedPacket at received_packet through the padding (mov rax, imm64; jmp rax), when the call
/// and the padding are the bytes this probe was written for.
unsafe fn wrap_received_packet(base: usize) -> Result<(), String> {
    let call = base + RECEIVED_PACKET_CALL;
    let cave = base + CAVE;
    let target = (call + 5).wrapping_add(rd::<i32>(call + 1) as isize as usize);
    if rd::<u8>(call) != 0xe8 || target != base + RECEIVED_PACKET {
        return Err(format!("+{RECEIVED_PACKET_CALL:#x} is not the call of +{RECEIVED_PACKET:#x}"));
    }
    if (0..12).any(|i| rd::<u8>(cave + i) != 0xcc) {
        return Err(format!("+{CAVE:#x} holds code, not 12 bytes of padding"));
    }
    REAL_RECEIVED_PACKET.store(target, Relaxed);
    let mut code = [0u8; 12];
    code[..2].copy_from_slice(&[0x48, 0xb8]);
    code[2..10].copy_from_slice(&(received_packet as *const () as usize).to_le_bytes());
    code[10..].copy_from_slice(&[0xff, 0xe0]);
    let mut old = 0u32;
    VirtualProtect(cave, 12, 0x40, &mut old);
    std::ptr::copy_nonoverlapping(code.as_ptr(), cave as *mut u8, 12);
    VirtualProtect(cave, 12, old, &mut old);
    VirtualProtect(call + 1, 4, 0x40, &mut old);
    std::ptr::write_unaligned((call + 1) as *mut i32, (cave as isize - (call + 5) as isize) as i32);
    VirtualProtect(call + 1, 4, old, &mut old);
    FlushInstructionCache(GetCurrentProcess(), base + CAVE, RECEIVED_PACKET_CALL + 5 - CAVE);
    Ok(())
}

// The host's answer to a guest's hello (UControlChannel::ReceivedBunch, NMT 0x1a, +0x9418b9): it draws a cookie,
// sends it, flushes the packet (the call of FlushNet at +0x941955), and only then sets the key each later packet
// starts with (bytes 3, 2 and 1 of the cookie). Those later packets carry the cookie again, but the guest drops every
// packet with a key until it has the cookie: when this one packet is lost, the handshake never ends.
const COOKIE_FLUSH_CALL: usize = 0x94_1955;
const COOKIE_CAVE: usize = 0x94_2c02;
const FLUSH_SLOT: usize = 0x2d0;    // UNetConnection's vtable: FlushNet
static COOKIE_FLUSHES: AtomicUsize = AtomicUsize::new(0);

/// FlushNet(conn, 0) in the host's answer to a hello. The first one in this process goes out with the connection's
/// PktLoss (0x60a8) at 1000, so FlushNet's packet simulation drops it.
unsafe extern "system" fn cookie_flush(conn: usize, ignore_lag: i32) {
    let flush: unsafe extern "system" fn(usize, i32) = std::mem::transmute(rd::<usize>(rd::<usize>(conn) + FLUSH_SLOT));
    if COOKIE_FLUSHES.fetch_add(1, Relaxed) > 0 {
        flush(conn, ignore_lag);
        return;
    }
    let loss: i32 = rd(conn + 0x60a8);
    std::ptr::write_unaligned((conn + 0x60a8) as *mut i32, 1000);
    flush(conn, ignore_lag);
    std::ptr::write_unaligned((conn + 0x60a8) as *mut i32, loss);
    write(&format!("{} lost handshake: conn={:x} the packet with the host's first answer to a hello was dropped\n",
        clock(), conn & 0xffff_ffff));
}

/// Points the call of FlushNet (FF 90 D0 02 00 00: call [rax+0x2d0]) at cookie_flush: a call rel32 to the padding,
/// which jumps on (mov rax, imm64; jmp rax), and a nop.
unsafe fn lose_handshake(base: usize) -> Result<(), String> {
    let call = base + COOKIE_FLUSH_CALL;
    let cave = base + COOKIE_CAVE;
    if (0..6).map(|i| rd::<u8>(call + i)).ne([0xff, 0x90, 0xd0, 0x02, 0x00, 0x00]) {
        return Err(format!("+{COOKIE_FLUSH_CALL:#x} is not the call of FlushNet"));
    }
    if (0..12).any(|i| rd::<u8>(cave + i) != 0xcc) {
        return Err(format!("+{COOKIE_CAVE:#x} holds code, not 12 bytes of padding"));
    }
    let mut code = [0u8; 12];
    code[..2].copy_from_slice(&[0x48, 0xb8]);
    code[2..10].copy_from_slice(&(cookie_flush as *const () as usize).to_le_bytes());
    code[10..].copy_from_slice(&[0xff, 0xe0]);
    let mut old = 0u32;
    VirtualProtect(cave, 12, 0x40, &mut old);
    std::ptr::copy_nonoverlapping(code.as_ptr(), cave as *mut u8, 12);
    VirtualProtect(cave, 12, old, &mut old);
    let mut call_code = [0xe8, 0, 0, 0, 0, 0x90];
    call_code[1..5].copy_from_slice(&((cave as isize - (call + 5) as isize) as i32).to_le_bytes());
    VirtualProtect(call, 6, 0x40, &mut old);
    std::ptr::copy_nonoverlapping(call_code.as_ptr(), call as *mut u8, 6);
    VirtualProtect(call, 6, old, &mut old);
    FlushInstructionCache(GetCurrentProcess(), call, COOKIE_CAVE + 12 - COOKIE_FLUSH_CALL);
    Ok(())
}

/// Patches the slots when each holds the game's function this probe was written for; logs what it did.
pub unsafe fn install(dir: &str, pid: u32) {
    let _ = PATH.set(format!(r"{dir}\{pid}.net"));
    let base = GetModuleHandleW(std::ptr::null());
    let slots: [((usize, usize), &AtomicUsize, usize); 4] = [
        (SLOT_RECEIVED_BUNCH, &REAL_RECEIVED_BUNCH, received_bunch as *const () as usize),
        (SLOT_RECEIVED_NAK, &REAL_RECEIVED_NAK, received_nak as *const () as usize),
        (SLOT_TICK, &REAL_TICK, tick as *const () as usize),
        (SLOT_SEND_BUNCH, &REAL_SEND_BUNCH, send_bunch as *const () as usize),
    ];
    for ((slot, func), _, _) in &slots {
        let held: usize = rd(base + slot);
        if held != base + func {
            write(&format!("{} net probe off: vtable slot +{slot:#x} holds +{:#x}, not +{func:#x} (another build)\n",
                clock(), held.wrapping_sub(base)));
            return;
        }
    }
    for ((slot, _), real, hook) in &slots {
        real.store(rd(base + slot), Relaxed);
        let mut old = 0u32;
        VirtualProtect(base + slot, 8, 0x04, &mut old);
        *((base + slot) as *mut usize) = *hook;
        VirtualProtect(base + slot, 8, old, &mut old);
    }
    let cut = match wrap_received_packet(base) {
        Ok(()) => "on".to_string(),
        Err(why) => format!("off: {why}"),
    };
    let lose = match std::env::var("COOPHOOK_LOSE_HANDSHAKE").as_deref() {
        Ok("1") => match lose_handshake(base) {
            Ok(()) => " lose handshake on".to_string(),
            Err(why) => format!(" lose handshake off: {why}"),
        },
        _ => String::new(),
    };
    write(&format!("{} net probe on: pid={pid} t={} packet cuts {cut}{lose}\n", clock(), GetTickCount64()));
}
