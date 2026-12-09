//! Net probe: the state of each XCom channel (UFxsChannel, the channel of every remote command and history piece) of
//! XCom2.exe, written to <COOPHOOK_DIR>\<pid>.net once a second while something waits, and every 10 s otherwise.
//! Lab diagnostics only (feature "lab"), and only with COOPHOOK_NET=1, which coopkit.game.start sets for
//! COOP_NET_PROBE=1, Scenario.net_probe, Scenario.packet_sim and Scenario.lost_handshake, and only on the exe row the
//! pin selected, outside safe mode. Each wrapper's own reading and counting runs inside crate::shield: a panic there
//! is logged, and the game's function still runs once.
//!
//! It patches four slots of the UFxsChannel vtable (XCom2.exe buildid 8270065; another build leaves them alone and
//! logs so): SendBunch, ReceivedBunch, ReceivedNak and Tick. Each wrapper calls the game's function first and counts
//! after it, so no lock is held while the game runs script (a remote command's delegates send from inside
//! ReceivedBunch). A line names, per channel:
//!   st       the connection's state (1 closed, 2 pending, 3 open). At 1 the channel reads no more bunches, while
//!            the connection still sends and acks
//!   out      reliable bunches sent and not released yet (NumOutRec; the channel queues new messages at 127)
//!   unacked  of those, the ones without an ack; oldest: the first one's sequence:packet:age in seconds
//!   q        messages the channel queued (its own queue of 1024, sent once NumOutRec is under 127 again)
//!   in       reliable bunches received ahead of a missing one (NumInRec); inhead: the first one's sequence
//!   inrel    the sequence of the last reliable bunch read in order (UNetConnection.InReliable[ChIndex]);
//!   outrel   the last one this side numbered (OutReliable[ChIndex])
//!   pkt      the connection's last packet in, last packet out, and last packet the partner acked
//!   max      the connection's MaxPacket (bytes; a bunch's size field is as wide as MaxPacket*8 needs)
//!   rtt      the round trip this engine measures (UNetConnection.AvgLag: from a packet's send to its ack, averaged
//!            each StatPeriod), in ms
//!   delayed  packets the packet simulation holds back (PktLag or PktOrder)
//!   ind, inhead, outd: the network manager's received pieces (InGameData), its first one as
//!            type:history:order/pieces:held (TickInData puts that history together only once it holds all its
//!            pieces, and nothing after it before that), and the pieces waiting to go out (OutGameData)
//!   +send, +queued, +recv, +nak, +resent: counts since the line before (sends handed to the channel, the ones it
//!            queued, bunches it read, NAKs of a packet that held its bunches, bunches it sent again; with the link
//!            part's wrapper in the NAK slot, the bunches that part sent again, after a NAK's wait or by its timer)
//!   +data, +dropped: history pieces ReceiveData read, and the ones it removed again
//! A "link" line once per channel names the packet simulation its connection applies (FPacketSimulationSettings, from
//! the command line: loss, lag, lag variance, order, dup). A "state" line names each change of the connection's state.
//! It also wraps the call of UNetConnection::ReceivedPacket in ReceivedRawPacket (+0x94370a, through 12 bytes of
//! padding at +0x943684), or reads each packet through the link part (link/mod.rs) when that part wraps the call.
//! The link part's wrappers in the ReceivedNak and Tick slots stay: this probe's wrappers call them.
//! Each packet whose read stopped before its end is a "packet cut" line. Two kinds:
//!   read 24 bits: the packet's 3-byte key (UIpConnection, 0x60a4) is not this side's: the packet is dropped unread
//!            and unacked. Before the handshake set the key (0x6098 = 0) only a key of 0 passes.
//!   later:   ReceivedPacket acks every packet, also one whose read stopped early: a bunch header or size past the
//!            packet's end, a channel it cannot open, or a connection marked closed. The bunches after that point are
//!            lost with their ack, so the partner never sends them again.
//! The engine marks a connection closed (State 1) without closing it in two places: SendBunch when the channel's queue
//! is full (QueueMessage +0x9b4a60, "Overflowed XCom Channel message queue"), and on the server ReceivedPacket after a
//! bunch whose read failed critically (+0x94335d). The host's next TickDispatch closes such a connection (+0x94e577,
//! CleanUp: a "NetComeGo: Close" log line). Each is a "marked closed" line, and a bunch whose read failed is a "bunch
//! read error" line with its first bytes. A close the engine makes (UNetConnection::Close, about +0x929cb3, closes the
//! control channel, Channels[0], first; a connection whose control channel is gone is closed in its tick, +0x94dec6)
//! is a "closed" line: the other side hears of it.
//! Two paths of XComGameStateNetworkManager lose history pieces for good; each is a line:
//!   data removed  ReceiveData (+0xdf8e20, wrapped at HandleMessage's call +0xddb4e1 through +0xddb324) removes a
//!            piece that repeats one it holds, or whose order is not one past the piece before it: the piece's
//!            type, history, order/pieces, offset and size, and the piece before it.
//!   tickout drop  TickOutData (+0xe05fa0, wrapped at Tick's tail jump +0xe05a32 through +0xe05224) removes the
//!            piece it did not hand to a channel whose queue is full (1023), and every piece when there is no
//!            connection.
//! COOPHOOK_LOSE_HANDSHAKE=1 (with COOPHOOK_NET=1) loses one packet on purpose, as the network would: the host's first
//! answer to a guest's hello (lose_handshake).
//! Offsets: UChannel (Connection 0x68, flags 0x70: 1 OpenAcked, 2 Closing; ChIndex 0x74, NumInRec 0x84,
//! NumOutRec 0x88, InRec 0x90, OutRec 0x98), UFxsChannel's queue count 0xac, FOutBunch (Next 0xa8, Time 0xb8,
//! ReceivedAck 0xc0, ChSequence 0xcc, PacketId 0xd0), FInBunch (Next 0xac, ChSequence 0xc4), FBitReader (ArIsError
//! 0x38, ArIsCriticalError 0x3c, Buffer 0x90, Num 0xa0 and Pos 0xa4 in bits, LSB first), UNetConnection (Driver 0x8c,
//! State 0x94, MaxPacket 0x10c, AvgLag 0x2a8, InPacketId 0xf94, OutPacketId 0xf98, OutAckPacketId 0xf9c, its XCom
//! channel 0xfb0, OutReliable 0x2f98, InReliable 0x3f94, PktLoss 0x60a8, PktOrder 0x60ac, PktDup 0x60b0, PktLag
//! 0x60b4, PktLagVariance 0x60b8, Delayed's count 0x60c4), UNetDriver.Time 0x98, XComGameStateNetworkManager
//! (InGameData 0x68, OutGameData 0x78, counts 8 bytes on; Connections 0xb4, count 0xbc, 0x74 bytes each, the
//! connection first), PendingGameData (0x30 bytes: GameDataType byte 0xc, HistoryIndex 0x10, OrderIndex 0x14,
//! TotalBunches 0x18, BunchOffset 0x1c); read from XCom2.exe +0x9b4a60 to +0x9b7870 (UFxsChannel), +0x942d20
//! (UNetConnection::ReceivedPacket), +0x948270 (UChannel::SendBunch), +0x948d60 (SendRawBunch), +0x936510 (FlushNet),
//! +0x101330 (FBitReader::SerializeBits), +0xdf8e20 (ReceiveData), +0xe00f10 (SendData) and +0xe05fa0 (TickOutData).
use std::collections::HashMap;
use std::io::Write;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering::Relaxed};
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
static REAL_TICK_OUT: AtomicUsize = AtomicUsize::new(0);
static REAL_RECEIVE_DATA: AtomicUsize = AtomicUsize::new(0);
static PATH: OnceLock<String> = OnceLock::new();
// the network manager the wrapped data functions last ran for; every send handed to an XCom channel
static NET_MANAGER: AtomicUsize = AtomicUsize::new(0);
static SENDS: AtomicU64 = AtomicU64::new(0);
// the link part's wrapper is in the ReceivedNak slot after this probe's; it counts the bunches sent again
static LINK_NAK: AtomicBool = AtomicBool::new(false);
// the link part wraps the call of ReceivedPacket and hands each packet to packet_before and packet_after
static PACKET_VIA_LINK: AtomicBool = AtomicBool::new(false);

// a call or jump (E8 or E9 rel32), the game's function it leads to, and 12 bytes of padding near it
const RECEIVED_PACKET: (usize, usize, usize) = (0x94_370a, 0x94_2d20, 0x94_3684);
const TICK_OUT_DATA: (usize, usize, usize) = (0xe0_5a32, 0xe0_5fa0, 0xe0_5224);
const RECEIVE_DATA: (usize, usize, usize) = (0xdd_b4e1, 0xdf_8e20, 0xdd_b324);

// the channel's own queue holds 1024; TickOutData stops handing pieces on once it holds 1023
const QUEUE_FULL: i32 = 1023;
const PIECE: usize = 0x30;

const QUIET_MS: u64 = 10_000;
const BUSY_MS: u64 = 1_000;

#[derive(Default)]
struct Channel {
    sends: u64,
    queued: u64,
    recvs: u64,
    naks: u64,
    resent: u64,
    data: u64,
    dropped: u64,
    last_send_seq: i32,
    last_recv_seq: i32,
    logged_at: u64,
    was_waiting: bool,
    conn_state: Option<i32>,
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

unsafe fn conn_state(conn: usize) -> i32 {
    if conn != 0 { rd(conn + 0x94) } else { -1 }
}

/// "closed" when the engine closed the connection (its control channel, Channels[0], is closing or gone), else
/// "marked closed": the connection still sends and acks, and reads nothing more.
unsafe fn closed_how(conn: usize) -> &'static str {
    let control: usize = rd(conn + 0xfa0);
    if control == 0 || rd::<u32>(control + 0x70) & 2 != 0 { "closed" } else { "marked closed" }
}

/// A history piece (PendingGameData) as type:history:order/pieces.
unsafe fn piece(at: usize) -> String {
    format!("{}:{}:{}/{}", rd::<u8>(at + 0xc), rd::<i32>(at + 0x10), rd::<i32>(at + 0x14), rd::<i32>(at + 0x18))
}

/// The XCom channel of each connection of the network manager that has one.
unsafe fn xcom_channels(mgr: usize) -> Vec<usize> {
    let (data, count): (usize, i32) = (rd(mgr + 0xb4), rd(mgr + 0xbc));
    (0..count.clamp(0, 64) as usize)
        .filter_map(|i| {
            let conn: usize = rd(data + i * 0x74);
            let ch: usize = if conn != 0 { rd(conn + 0xfb0) } else { 0 };
            (ch != 0).then_some(ch)
        })
        .collect()
}

/// n bytes from a bit reader at its position, without moving it; None when fewer bits are left.
unsafe fn peek(reader: usize, from: i32, n: usize) -> Option<Vec<u8>> {
    let (buffer, num): (usize, i32) = (rd(reader + 0x90), rd(reader + 0xa0));
    if buffer == 0 || from < 0 || from as i64 + 8 * n as i64 > num as i64 {
        return None;
    }
    let mut out = vec![0u8; n];
    for i in 0..8 * n {
        let bit = from as usize + i;
        if rd::<u8>(buffer + bit / 8) >> (bit % 8) & 1 != 0 {
            out[i / 8] |= 1 << (i % 8);
        }
    }
    Some(out)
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
    rtt: f32,
    delayed: i32,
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
    let at = |offset: usize| if conn != 0 { rd::<i32>(conn + offset) } else { -1 };
    State {
        index,
        flags: rd(ch + 0x70),
        conn_state: conn_state(conn),
        out: rd(ch + 0x88),
        unacked,
        oldest,
        queued: rd(ch + 0xac),
        inrec: rd(ch + 0x84),
        inhead: if inrec != 0 { rd(inrec + 0xc4) } else { -1 },
        inrel: at(0x3f94 + 4 * idx),
        outrel: at(0x2f98 + 4 * idx),
        packet_in: at(0xf94),
        packet_out: at(0xf98),
        packet_acked: at(0xf9c),
        loss: at(0x60a8),
        max_packet: at(0x10c),
        rtt: if conn != 0 { rd::<f32>(conn + 0x2a8) * 1000.0 } else { -1.0 },
        delayed: at(0x60c4),
        oldest_age,
    }
}

/// The network manager's pieces: received ones (the first one, and how many pieces of its history it holds) and the
/// ones waiting to go out.
unsafe fn data_state() -> String {
    let mgr = NET_MANAGER.load(Relaxed);
    if mgr == 0 {
        return "ind=- inhead=- outd=-".to_string();
    }
    let (data, ind, outd): (usize, i32, i32) = (rd(mgr + 0x68), rd(mgr + 0x70), rd(mgr + 0x80));
    let head = if ind > 0 && data != 0 {
        let history: i32 = rd(data + 0x10);
        let held = (0..ind.min(8192) as usize).filter(|i| rd::<i32>(data + i * PIECE + 0x10) == history).count();
        format!("{}:{held}", piece(data))
    } else {
        "-".to_string()
    };
    format!("ind={ind} inhead={head} outd={outd}")
}

fn line(ch: usize, why: &str, s: &State, c: &mut Channel) -> String {
    let text = format!(
        "{} ch={}@{:x} {} st={} fl={} out={} unacked={} oldest={} q={} in={} inhead={} inrel={} outrel={} pkt in={} out={} acked={} max={} loss={} rtt={:.0} delayed={} {} +send={} +queued={} +recv={} +nak={} +resent={} +data={} +dropped={} lastsend={} lastrecv={}\n",
        clock(), s.index, ch & 0xffff_ffff, why, s.conn_state, s.flags, s.out, s.unacked, s.oldest, s.queued, s.inrec,
        s.inhead, s.inrel, s.outrel, s.packet_in, s.packet_out, s.packet_acked, s.max_packet, s.loss, s.rtt, s.delayed,
        unsafe { data_state() }, c.sends, c.queued, c.recvs, c.naks, c.resent, c.data, c.dropped, c.last_send_seq,
        c.last_recv_seq
    );
    c.sends = 0;
    c.queued = 0;
    c.recvs = 0;
    c.naks = 0;
    c.resent = 0;
    c.data = 0;
    c.dropped = 0;
    text
}

/// The packet simulation the channel's connection applies (FPacketSimulationSettings, copied from its driver).
unsafe fn link_line(ch: usize) -> String {
    let conn: usize = rd(ch + 0x68);
    let at = |offset: usize| if conn != 0 { rd::<i32>(conn + offset) } else { -1 };
    format!("{} link: ch={}@{:x} conn={:x} loss={} lag={} lagvariance={} order={} dup={}\n", clock(), rd::<i32>(ch + 0x74),
        ch & 0xffff_ffff, conn & 0xffff_ffff, at(0x60a8), at(0x60b4), at(0x60b8), at(0x60ac), at(0x60b0))
}

unsafe extern "system" fn tick(ch: usize) {
    let real: unsafe extern "system" fn(usize) = std::mem::transmute(REAL_TICK.load(Relaxed));
    real(ch);
    crate::shield("the net probe's tick", || after_tick(ch));
}

unsafe fn after_tick(ch: usize) {
    let now = GetTickCount64();
    let state = read_state(ch);
    let waiting = state.waiting();
    let mut out = Vec::new();
    {
        let mut map = channels();
        let c = map.entry(ch).or_default();
        if LINK_NAK.load(Relaxed) {
            c.resent += crate::link::take_probe_resent(ch);
        }
        if c.conn_state.is_none() {
            out.push(link_line(ch));
        }
        let changed = c.conn_state.filter(|&old| old != state.conn_state);
        c.conn_state = Some(state.conn_state);
        let busy = c.sends + c.recvs + c.naks + c.data > 0 || waiting;
        let since = now.saturating_sub(c.logged_at);
        let due = since >= if busy { BUSY_MS } else { QUIET_MS };
        // a wait that begins or ends is logged at once (at most 5 lines a second): the line names the frame
        let why = if let Some(old) = changed {
            format!("state {old}->{}", state.conn_state)
        } else if waiting && !c.was_waiting {
            "begins".to_string()
        } else if !waiting && c.was_waiting {
            "ends".to_string()
        } else {
            String::new()
        };
        if due || changed.is_some() || (!why.is_empty() && since >= 200) {
            c.logged_at = now;
            c.was_waiting = waiting;
            out.push(line(ch, if why.is_empty() { "-" } else { &why }, &state, c));
        }
    }
    for text in out {
        write(&text);
    }
}

unsafe extern "system" fn send_bunch(ch: usize, bunch: usize, merge: i32) -> i32 {
    let real: unsafe extern "system" fn(usize, usize, i32) -> i32 = std::mem::transmute(REAL_SEND_BUNCH.load(Relaxed));
    let seen = crate::shield("the net probe's send", || {
        let conn: usize = rd(ch + 0x68);
        (conn, rd::<i32>(ch + 0xac), conn_state(conn))
    });
    let result = real(ch, bunch, merge);
    let Some((conn, before, state)) = seen else { return result };
    crate::shield("the net probe's send", || {
        let after: i32 = rd(ch + 0xac);
        let seq: i32 = rd(bunch + 0xcc);
        SENDS.fetch_add(1, Relaxed);
        {
            let mut map = channels();
            let c = map.entry(ch).or_default();
            c.sends += 1;
            if after > before {
                c.queued += 1;
            } else {
                c.last_send_seq = seq;
            }
        }
        if state != 1 && conn_state(conn) == 1 {
            write(&format!("{} {}: ch={}@{:x} by SendBunch: its queue held {before} messages, now {after} (QueueMessage at 1024)\n",
                clock(), closed_how(conn), rd::<i32>(ch + 0x74), ch & 0xffff_ffff));
        }
    });
    result
}

unsafe extern "system" fn received_bunch(ch: usize, bunch: usize) {
    let real: unsafe extern "system" fn(usize, usize) = std::mem::transmute(REAL_RECEIVED_BUNCH.load(Relaxed));
    let seen = crate::shield("the net probe's receive", || {
        let conn: usize = rd(ch + 0x68);
        (rd::<i32>(bunch + 0xc4), conn, conn_state(conn))
    });
    real(ch, bunch);
    let Some((seq, conn, state)) = seen else { return };
    crate::shield("the net probe's receive", || {
        {
            let mut map = channels();
            let c = map.entry(ch).or_default();
            c.recvs += 1;
            c.last_recv_seq = seq;
        }
        let (error, critical): (i32, i32) = (rd(bunch + 0x38), rd(bunch + 0x3c));
        if error != 0 || critical != 0 {
            let num: i32 = rd(bunch + 0xa0);
            let head = peek(bunch, 0, (num.max(0) as usize / 8).min(48)).unwrap_or_default();
            write(&format!("{} bunch read error: ch={}@{:x} seq={seq} read {} of {num} bits error={error} critical={critical} st={} bytes={}\n",
                clock(), rd::<i32>(ch + 0x74), ch & 0xffff_ffff, rd::<i32>(bunch + 0xa4), conn_state(conn),
                head.iter().map(|b| format!("{b:02x}")).collect::<String>()));
        }
        if state != 1 && conn_state(conn) == 1 {
            write(&format!("{} {}: ch={}@{:x} in ReceivedBunch seq={seq}\n", clock(), closed_how(conn),
                rd::<i32>(ch + 0x74), ch & 0xffff_ffff));
        }
    });
}

unsafe extern "system" fn received_nak(ch: usize, packet: i32) {
    let real: unsafe extern "system" fn(usize, i32) = std::mem::transmute(REAL_RECEIVED_NAK.load(Relaxed));
    let resent = crate::shield("the net probe's nak", || {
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
        resent
    });
    real(ch, packet);
    if let Some(resent @ 1..) = resent {
        crate::shield("the net probe's nak", || {
            let mut map = channels();
            let c = map.entry(ch).or_default();
            c.naks += 1;
            if !LINK_NAK.load(Relaxed) {
                c.resent += resent;
            }
        });
    }
}

/// UNetConnection::ReceivedPacket(Reader), then a line when its read of the packet stopped before the end, and one
/// when the connection is marked closed in it.
unsafe extern "system" fn received_packet(conn: usize, reader: usize) {
    let real: unsafe extern "system" fn(usize, usize) = std::mem::transmute(REAL_RECEIVED_PACKET.load(Relaxed));
    let state = crate::shield("the net probe's packet", || conn_state(conn));
    real(conn, reader);
    packet_after(conn, reader, state);
}

/// What the probe reads before the link part calls ReceivedPacket: the connection's state, None while the probe does
/// not read packets through that part.
pub unsafe fn packet_before(conn: usize) -> Option<i32> {
    if !PACKET_VIA_LINK.load(Relaxed) {
        return None;
    }
    crate::shield("the net probe's packet", || conn_state(conn))
}

/// The probe's lines for a packet ReceivedPacket read; state is the connection's state before it.
pub unsafe fn packet_after(conn: usize, reader: usize, state: Option<i32>) {
    let Some(state) = state else { return };
    crate::shield("the net probe's packet", || {
        let (error, critical): (i32, i32) = (rd(reader + 0x38), rd(reader + 0x3c));
        let (num, pos): (i32, i32) = (rd(reader + 0xa0), rd(reader + 0xa4));
        if error != 0 || critical != 0 || pos < num {
            write(&format!("{} packet cut: conn={:x} st={} packet={} read {pos} of {num} bits error={error} critical={critical} max={}\n",
                clock(), conn & 0xffff_ffff, conn_state(conn), rd::<i32>(conn + 0xf94), rd::<i32>(conn + 0x10c)));
        }
        if state != 1 && conn_state(conn) == 1 {
            write(&format!("{} {}: conn={:x} in ReceivedPacket packet={}\n", clock(), closed_how(conn),
                conn & 0xffff_ffff, rd::<i32>(conn + 0xf94)));
        }
    });
}

/// XComGameStateNetworkManager::TickOutData(DeltaTime), then a line when it removed pieces it did not hand to every
/// XCom channel: each piece goes to each channel, so fewer sends than that mean its stop path ran.
unsafe extern "system" fn tick_out(mgr: usize, delta: f32) {
    let real: unsafe extern "system" fn(usize, f32) = std::mem::transmute(REAL_TICK_OUT.load(Relaxed));
    NET_MANAGER.store(mgr, Relaxed);
    let before: i32 = rd(mgr + 0x80);
    if before <= 0 {
        return real(mgr, delta);
    }
    let seen = crate::shield("the net probe's tickout", || {
        let chans = xcom_channels(mgr);
        // the pieces as they were, when a queue may fill in this call: the stop path removes one it did not send
        let pieces: Vec<String> = if chans.iter().any(|&ch| rd::<i32>(ch + 0xac) + before >= QUEUE_FULL) {
            let data: usize = rd(mgr + 0x78);
            (0..before.min(8192) as usize).map(|i| piece(data + i * PIECE)).collect()
        } else {
            Vec::new()
        };
        (chans, pieces, SENDS.load(Relaxed))
    });
    real(mgr, delta);
    let Some((chans, pieces, sends)) = seen else { return };
    crate::shield("the net probe's tickout", || {
        let removed = (before - rd::<i32>(mgr + 0x80)).max(0) as u64;
        let sent = SENDS.load(Relaxed) - sends;
        if removed > 0 && (chans.is_empty() || sent < removed * chans.len() as u64) {
            let last = pieces.get(removed as usize - 1).map_or("-", |p| p.as_str());
            let queues = chans.iter().map(|&ch| format!("{}", rd::<i32>(ch + 0xac))).collect::<Vec<_>>().join(",");
            write(&format!("{} tickout drop: {removed} of {before} pieces removed, {sent} sends to {} channels (q={queues}); the last removed: {last}\n",
                clock(), chans.len()));
        }
    });
}

/// XComGameStateNetworkManager::ReceiveData(Connection, Bunch) for a history piece (message 8: size, type, history,
/// order, pieces, offset, then the data), then a line when it removed the piece again.
unsafe extern "system" fn receive_data(mgr: usize, conn: usize, bunch: usize) -> usize {
    let real: unsafe extern "system" fn(usize, usize, usize) -> usize = std::mem::transmute(REAL_RECEIVE_DATA.load(Relaxed));
    NET_MANAGER.store(mgr, Relaxed);
    let seen = crate::shield("the net probe's data", || (peek(bunch, rd(bunch + 0xa4), 21), rd::<i32>(mgr + 0x70)));
    let result = real(mgr, conn, bunch);
    let Some((head, before)) = seen else { return result };
    crate::shield("the net probe's data", || {
        let after: i32 = rd(mgr + 0x70);
        let ch: usize = if conn != 0 { rd(conn + 0xfb0) } else { 0 };
        {
            let mut map = channels();
            let c = map.entry(ch).or_default();
            c.data += 1;
            if after <= before {
                c.dropped += 1;
            }
        }
        if after <= before {
            let got = head.map_or("? (fewer than 21 bytes left)".to_string(), |h| {
                let int = |at: usize| i32::from_le_bytes([h[at], h[at + 1], h[at + 2], h[at + 3]]);
                format!("{}:{}:{}/{} offset={} size={}", h[4], int(5), int(9), int(13), int(17), int(0))
            });
            let data: usize = rd(mgr + 0x68);
            let last = if after > 0 && data != 0 { piece(data + (after as usize - 1) * PIECE) } else { "-".to_string() };
            write(&format!("{} data removed: ch={:x} got {got}; InGameData holds {after}, the last {last}\n", clock(),
                ch & 0xffff_ffff));
        }
    });
    result
}

unsafe fn patch(addr: usize, bytes: &[u8]) {
    let mut old = 0u32;
    VirtualProtect(addr, bytes.len(), 0x40, &mut old);
    std::ptr::copy_nonoverlapping(bytes.as_ptr(), addr as *mut u8, bytes.len());
    VirtualProtect(addr, bytes.len(), old, &mut old);
    FlushInstructionCache(GetCurrentProcess(), addr, bytes.len());
}

/// Fills 12 bytes of padding with a jump to hook (mov rax, imm64; jmp rax), when they are padding.
unsafe fn fill_cave(cave: usize, rva: usize, hook: usize) -> Result<(), String> {
    if (0..12).any(|i| rd::<u8>(cave + i) != 0xcc) {
        return Err(format!("+{rva:#x} holds code, not 12 bytes of padding"));
    }
    let mut code = [0u8; 12];
    code[..2].copy_from_slice(&[0x48, 0xb8]);
    code[2..10].copy_from_slice(&hook.to_le_bytes());
    code[10..].copy_from_slice(&[0xff, 0xe0]);
    patch(cave, &code);
    Ok(())
}

/// Points a call or jump (rel32) that leads to the game's function at hook, through the padding, when the site and
/// the padding are the bytes this probe was written for; real gets the game's function.
unsafe fn redirect(base: usize, (site, func, cave): (usize, usize, usize), hook: usize, real: &AtomicUsize)
    -> Result<(), String> {
    let at = base + site;
    let target = (at + 5).wrapping_add(rd::<i32>(at + 1) as isize as usize);
    if !matches!(rd::<u8>(at), 0xe8 | 0xe9) || target != base + func {
        return Err(format!("+{site:#x} does not lead to +{func:#x}"));
    }
    real.store(target, Relaxed);
    fill_cave(base + cave, cave, hook)?;
    patch(at + 1, &((base + cave) as isize - (at + 5) as isize).to_le_bytes()[..4]);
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
    if (0..6).map(|i| rd::<u8>(call + i)).ne([0xff, 0x90, 0xd0, 0x02, 0x00, 0x00]) {
        return Err(format!("+{COOKIE_FLUSH_CALL:#x} is not the call of FlushNet"));
    }
    fill_cave(base + COOKIE_CAVE, COOKIE_CAVE, cookie_flush as *const () as usize)?;
    let mut call_code = [0xe8, 0, 0, 0, 0, 0x90];
    call_code[1..5].copy_from_slice(&((base + COOKIE_CAVE) as isize - (call + 5) as isize).to_le_bytes()[..4]);
    patch(call, &call_code);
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
        if held != base + func && !crate::link::wraps(base + slot, held) {
            write(&format!("{} net probe off: vtable slot +{slot:#x} holds +{:#x}, not +{func:#x} (another build)\n",
                clock(), held.wrapping_sub(base)));
            return;
        }
    }
    LINK_NAK.store(crate::link::wraps(base + SLOT_RECEIVED_NAK.0, rd(base + SLOT_RECEIVED_NAK.0)), Relaxed);
    for ((slot, _), real, hook) in &slots {
        real.store(rd(base + slot), Relaxed);
        let mut old = 0u32;
        VirtualProtect(base + slot, 8, 0x04, &mut old);
        *((base + slot) as *mut usize) = *hook;
        VirtualProtect(base + slot, 8, old, &mut old);
    }
    let on = |result: Result<(), String>| match result {
        Ok(()) => "on".to_string(),
        Err(why) => format!("off: {why}"),
    };
    let cut = if crate::link::owns_received_packet() {
        PACKET_VIA_LINK.store(true, Relaxed);
        "on (through the link part)".to_string()
    } else {
        on(redirect(base, RECEIVED_PACKET, received_packet as *const () as usize, &REAL_RECEIVED_PACKET))
    };
    let tickout = on(redirect(base, TICK_OUT_DATA, tick_out as *const () as usize, &REAL_TICK_OUT));
    let removed = on(redirect(base, RECEIVE_DATA, receive_data as *const () as usize, &REAL_RECEIVE_DATA));
    let lose = match std::env::var("COOPHOOK_LOSE_HANDSHAKE").as_deref() {
        Ok("1") => format!(" lose handshake {}", on(lose_handshake(base))),
        _ => String::new(),
    };
    write(&format!("{} net probe on: pid={pid} t={} packet cuts {cut} tickout drops {tickout} data removals {removed}{lose}\n",
        clock(), GetTickCount64()));
}
