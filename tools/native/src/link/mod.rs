//! The link part: the engine's reliable channel for co-op data (UFxsChannel, the XCom channel: every remote command and
//! history piece), with three fixes and the counts of "coopnative netstat". No byte on the wire changes; only when this
//! side sends again, and what it acks.
//!
//! - DelayedNak: UNetConnection::ReceivedPacket NAKs every packet id in a gap of the acks at once (+0x942f45), and
//!   UChannel::ReceivedNak sends each unacked bunch of that packet again under a new packet id. Under jitter the ack of
//!   the older packet comes a little later and then matches nothing, so the head of the window went out again at each
//!   out-of-order ack and stayed unacked: at 60 ms of lag, 40 ms of variance and 1 % loss a channel delivered about 35
//!   pieces a second.
//!   The wrapper of the channel's ReceivedNak slot holds the NAK for logic::NAK_DELAY; the channel's next tick after
//!   that calls the game's ReceivedNak, which sends only what is still unacked of that packet.
//! - ResendTimer: after its open the channel sent a bunch again only on a NAK. The wrapper of its Tick slot sends each
//!   of the first logic::RESEND_HEAD unacked bunches again through SendRawBunch once it waited logic::RESEND_AFTER, as
//!   the engine's own Tick does before the open.
//! - NoAckBadPacket: ReceivedPacket acked a packet whose read failed, so the partner freed bunches this side never read
//!   and the channel waited for their sequence for good. Six jumps from a failed read now go past the ack.
//! - NetStat: the counts per channel (logic::Channel), read failures from the call of ReceivedPacket in
//!   ReceivedRawPacket (+0x94370a), and the answer to "coopnative netstat".
//!
//! The game thread runs every wrapper. Each one calls the game's function (or holds a NAK) and reads the channel inside
//! crate::shield; a lock it cannot take (a wrapper entered again) or a panic leaves the game's own path.
//! The lab's net probe (lab/net.rs) chains in front of the two slots, takes the bunches this part sent again
//! (Channel.probe_resent), and reads each packet through this part when it wraps the call of ReceivedPacket.
//! Offsets as in lab/net.rs: UChannel (Connection 0x68, flags 0x70: 1 OpenAcked, 2 Closing; ChIndex 0x74, NumInRec
//! 0x84, NumOutRec 0x88, OutRec 0x98, queued messages 0xac), FOutBunch (Next 0xa8, Time 0xb8, ReceivedAck 0xc0,
//! ChSequence 0xcc, PacketId 0xd0), UNetConnection (Driver 0x8c, State 0x94, InPacketId 0xf94, LastReceiveTime 0x178,
//! AvgLag 0x2a8, its XCom channel 0xfb0, OutReliable 0x2f98, InReliable 0x3f94), UNetDriver.Time 0x98, FBitReader
//! (ArIsError 0x38, ArIsCriticalError 0x3c, Num 0xa0 and Pos 0xa4 in bits).
pub mod logic;

use crate::pin::LinkSites;
use logic::{Bunch, Channel};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::sync::{LazyLock, Mutex, MutexGuard, TryLockError};

/// The link's parts that are on (WOTCCoopNative.ini).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Parts {
    pub delayed_nak: bool,
    pub resend_timer: bool,
    pub no_ack_bad_packet: bool,
    pub net_stat: bool,
}

impl Parts {
    /// The names in the status line's features and in netstat's "on="
    pub fn names(&self) -> Vec<&'static str> {
        [(self.delayed_nak, "delayednak"), (self.resend_timer, "resendtimer"),
            (self.no_ack_bad_packet, "noackbadpacket"), (self.net_stat, "netstat")]
            .into_iter().filter_map(|(on, name)| on.then_some(name)).collect()
    }
}

static DELAYED_NAK: AtomicBool = AtomicBool::new(false);
static RESEND_TIMER: AtomicBool = AtomicBool::new(false);
static NO_ACK: AtomicBool = AtomicBool::new(false);
static NET_STAT: AtomicBool = AtomicBool::new(false);
static READ_FAILS: AtomicU64 = AtomicU64::new(0);

// the game's functions, and the slots and call this part changed (0: not changed)
static REAL_NAK: AtomicUsize = AtomicUsize::new(0);
static REAL_TICK: AtomicUsize = AtomicUsize::new(0);
static REAL_PACKET: AtomicUsize = AtomicUsize::new(0);
static SEND_RAW_BUNCH: AtomicUsize = AtomicUsize::new(0);
static NAK_SLOT: AtomicUsize = AtomicUsize::new(0);
static TICK_SLOT: AtomicUsize = AtomicUsize::new(0);
static PACKET_CALL: AtomicUsize = AtomicUsize::new(0);
static SITES: AtomicUsize = AtomicUsize::new(0);
static BASE: AtomicUsize = AtomicUsize::new(0);

type NakFn = unsafe extern "system" fn(usize, i32);
type TickFn = unsafe extern "system" fn(usize);
type PacketFn = unsafe extern "system" fn(usize, usize);
type SendRawBunchFn = unsafe extern "system" fn(usize, usize, i32) -> i32;

/// Every channel this part saw, by address, and the window read at each tick (kept to read the next one into).
#[derive(Default)]
struct Links {
    channels: HashMap<usize, Channel>,
    bunches: Vec<Bunch>,
    addresses: Vec<usize>,
}

static LINKS: LazyLock<Mutex<Links>> = LazyLock::new(|| Mutex::new(Links::default()));

/// The links, or None while a wrapper further up this thread's stack holds them.
fn links() -> Option<MutexGuard<'static, Links>> {
    match LINKS.try_lock() {
        Ok(guard) => Some(guard),
        Err(TryLockError::Poisoned(e)) => Some(e.into_inner()),
        Err(TryLockError::WouldBlock) => None,
    }
}

unsafe fn rd<T: Copy>(addr: usize) -> T {
    std::ptr::read_unaligned(addr as *const T)
}

/// The connection's driver clock (UNetDriver.Time), the clock of each bunch's send time.
unsafe fn driver_time(conn: usize) -> Option<f64> {
    let driver: usize = rd(conn + 0x8c);
    (driver != 0).then(|| rd::<f32>(driver + 0x98) as f64)
}

unsafe fn sequence_slot(ch: usize) -> usize {
    rd::<i32>(ch + 0x74).clamp(0, 1022) as usize * 4
}

/// Unacked bunches of the packet in the channel's window.
unsafe fn held(ch: usize, packet: i32) -> u64 {
    let mut count = 0;
    let mut out: usize = rd(ch + 0x98);
    let mut guard = 0;
    while out != 0 && guard < 4096 {
        if rd::<i32>(out + 0xd0) == packet && rd::<i32>(out + 0xc0) == 0 {
            count += 1;
        }
        out = rd(out + 0xa8);
        guard += 1;
    }
    count
}

unsafe fn bunch_at(out: usize) -> Bunch {
    Bunch { seq: rd(out + 0xcc), packet: rd(out + 0xd0), acked: rd::<i32>(out + 0xc0) != 0, sent_at: rd(out + 0xb8) }
}

/// The channel's window (OutRec, head first) into the two lists.
unsafe fn read_window(ch: usize, bunches: &mut Vec<Bunch>, addresses: &mut Vec<usize>) {
    bunches.clear();
    addresses.clear();
    let mut out: usize = rd(ch + 0x98);
    while out != 0 && bunches.len() < 4096 {
        bunches.push(bunch_at(out));
        addresses.push(out);
        out = rd(out + 0xa8);
    }
}

unsafe fn read(ch: usize, conn: usize, now: f64, bunches: &[Bunch]) -> logic::Reading {
    let slot = sequence_slot(ch);
    let head = bunches.iter().find(|b| !b.acked);
    logic::Reading {
        index: rd(ch + 0x74),
        conn,
        state: rd(conn + 0x94),
        open: rd::<u32>(ch + 0x70) & 1 != 0,
        out: rd(ch + 0x88),
        unacked: bunches.iter().filter(|b| !b.acked).count() as i32,
        head: head.map_or(-1, |b| b.seq),
        head_sent_at: head.map_or(now, |b| b.sent_at),
        queued: rd(ch + 0xac),
        held_in: rd(ch + 0x84),
        out_reliable: rd(conn + 0x2f98 + slot),
        in_reliable: rd(conn + 0x3f94 + slot),
        heard: now - rd::<f64>(conn + 0x178),
        rtt: rd::<f32>(conn + 0x2a8) as f64,
    }
}

/// The engine's channel for logic::tick: a NAK through the game's ReceivedNak, a send through SendRawBunch, and each
/// bunch read again after it went out.
struct Engine<'a> {
    ch: usize,
    conn: usize,
    bunches: &'a mut Vec<Bunch>,
    addresses: &'a [usize],
}

impl logic::Window for Engine<'_> {
    fn bunches(&self) -> &[Bunch] {
        self.bunches
    }
    fn nak(&mut self, packet: i32) {
        unsafe {
            let real: NakFn = std::mem::transmute(REAL_NAK.load(Relaxed));
            real(self.ch, packet);
            for (bunch, &out) in self.bunches.iter_mut().zip(self.addresses) {
                *bunch = bunch_at(out);
            }
        }
    }
    fn resend(&mut self, i: usize) {
        unsafe {
            let send: SendRawBunchFn = std::mem::transmute(SEND_RAW_BUNCH.load(Relaxed));
            send(self.conn, self.addresses[i], 0);
            self.bunches[i] = bunch_at(self.addresses[i]);
        }
    }
}

/// UFxsChannel::Tick, then the NAKs whose wait is over, the resend timer and the channel's counts.
unsafe extern "system" fn tick(ch: usize) {
    let real: TickFn = std::mem::transmute(REAL_TICK.load(Relaxed));
    real(ch);
    crate::shield("the link's tick", || after_tick(ch));
}

unsafe fn after_tick(ch: usize) {
    let conn: usize = rd(ch + 0x68);
    let Some(now) = (conn != 0).then(|| driver_time(conn)).flatten() else { return };
    let Some(mut links) = links() else { return };
    let now_ms = crate::win::tick_ms();
    let Links { channels, bunches, addresses } = &mut *links;
    if channels.len() > 32 {
        channels.retain(|_, c| now_ms.saturating_sub(c.seen_ms) <= logic::STALE_MS);
    }
    let channel = channels.entry(ch).or_default();
    channel.begin(conn, rd(conn + 0x2f98 + sequence_slot(ch)), now_ms);
    read_window(ch, bunches, addresses);
    let flags: u32 = rd(ch + 0x70);
    // open and not closing: before the open the game's own Tick sends again
    let timer = RESEND_TIMER.load(Relaxed) && flags & 3 == 1;
    let mut window = Engine { ch, conn, bunches, addresses };
    logic::tick(channel, &mut window, now, DELAYED_NAK.load(Relaxed), timer);
    let reading = read(ch, conn, now, bunches);
    channel.end(reading, now);
}

/// UChannel::ReceivedNak(this, NakPacketId), held back with DelayedNak.
unsafe extern "system" fn received_nak(ch: usize, packet: i32) {
    let real: NakFn = std::mem::transmute(REAL_NAK.load(Relaxed));
    if crate::shield("the link's NAK", || hold_nak(ch, packet)) != Some(true) {
        real(ch, packet);
    }
}

/// True when the game's ReceivedNak does not run now: the NAK waits, or no unacked bunch of this channel was in the
/// packet (the game's function would send nothing).
unsafe fn hold_nak(ch: usize, packet: i32) -> bool {
    let delayed = DELAYED_NAK.load(Relaxed);
    let conn: usize = rd(ch + 0x68);
    let Some(now) = (conn != 0).then(|| driver_time(conn)).flatten() else { return false };
    let n = held(ch, packet);
    if n == 0 {
        return delayed;
    }
    let Some(mut links) = links() else { return false };
    let channel = links.channels.entry(ch).or_default();
    channel.begin(conn, rd(conn + 0x2f98 + sequence_slot(ch)), crate::win::tick_ms());
    if delayed && channel.hold_nak(packet, now) {
        return true;
    }
    channel.counts.naks += 1;
    channel.counts.resent += n;
    channel.probe_resent += n;
    false
}

/// UNetConnection::ReceivedPacket(this, Reader), then a count and a log line for a packet whose read failed.
unsafe extern "system" fn received_packet(conn: usize, reader: usize) {
    let real: PacketFn = std::mem::transmute(REAL_PACKET.load(Relaxed));
    #[cfg(feature = "lab")]
    let probe = crate::lab::packet_before(conn);
    real(conn, reader);
    crate::shield("the link's packet read", || after_packet(conn, reader));
    #[cfg(feature = "lab")]
    crate::lab::packet_after(conn, reader, probe);
}

unsafe fn after_packet(conn: usize, reader: usize) {
    let (error, critical): (i32, i32) = (rd(reader + 0x38), rd(reader + 0x3c));
    if error == 0 && critical == 0 {
        return;
    }
    let total = READ_FAILS.fetch_add(1, Relaxed) + 1;
    let ch: usize = rd(conn + 0xfb0);
    if ch != 0 {
        if let Some(mut links) = links() {
            let channel = links.channels.entry(ch).or_default();
            if channel.conn == 0 {
                channel.conn = conn;
            }
            if channel.conn == conn {
                channel.counts.readfail += 1;
            }
        }
    }
    if total <= 20 || total.is_multiple_of(100) {
        crate::nlog::line(&format!("link: packet {} of the connection at {:x} failed its read at bit {} of {} (error {}, \
            critical {}): {}; read failures so far {total}", rd::<i32>(conn + 0xf94), conn & 0xffff_ffff,
            rd::<i32>(reader + 0xa4), rd::<i32>(reader + 0xa0), error, critical,
            if NO_ACK.load(Relaxed) { "no ack, so the other game sends its bunches again" } else { "acked, as the game does" }));
    }
}

/// Swaps the link's sites (pin::check_link checked their bytes) for the parts that are on; the names of those parts.
pub unsafe fn install(base: usize, sites: &'static LinkSites, parts: Parts) -> Vec<&'static str> {
    if parts == Parts::default() {
        return Vec::new();
    }
    BASE.store(base, Relaxed);
    SITES.store(sites as *const LinkSites as usize, Relaxed);
    DELAYED_NAK.store(parts.delayed_nak, Relaxed);
    RESEND_TIMER.store(parts.resend_timer, Relaxed);
    NET_STAT.store(parts.net_stat, Relaxed);
    if parts.delayed_nak || parts.resend_timer || parts.net_stat {
        SEND_RAW_BUNCH.store(base + sites.send_raw_bunch.rva, Relaxed);
        for (slot, hook, real, at) in [
            (&sites.received_nak, received_nak as NakFn as usize, &REAL_NAK, &NAK_SLOT),
            (&sites.tick, tick as TickFn as usize, &REAL_TICK, &TICK_SLOT),
        ] {
            real.store(rd(base + slot.rva), Relaxed);
            at.store(base + slot.rva, Relaxed);
            crate::write_pointer(base + slot.rva, hook);
        }
    }
    if parts.net_stat {
        let call = &sites.received_packet;
        REAL_PACKET.store(base + call.target.rva, Relaxed);
        let mut cave = [0u8; 12];
        cave[..2].copy_from_slice(&[0x48, 0xb8]);    // mov rax, imm64
        cave[2..10].copy_from_slice(&(received_packet as PacketFn as usize).to_le_bytes());
        cave[10..].copy_from_slice(&[0xff, 0xe0]);    // jmp rax
        write_code(base + call.cave, &cave);
        write_code(base + call.rva + 1, &rel32(call.rva + 5, call.cave));
        PACKET_CALL.store(base + call.rva, Relaxed);
    }
    if parts.no_ack_bad_packet {
        for jump in &sites.bad_read {
            write_code(base + jump.rva + 2, &rel32(jump.rva + 6, jump.to));
        }
        NO_ACK.store(true, Relaxed);
    }
    let on = parts.names();
    crate::nlog::line(&format!("link: {} (a NAK waits {} ms, the timer sends again after {} s, at most {} at a time)",
        on.join(", "), (logic::NAK_DELAY * 1000.0) as u32, logic::RESEND_AFTER, logic::RESEND_HEAD));
    on
}

/// The rel32 of a jump or call whose next instruction is at `from` to `to` (both RVAs in one image).
fn rel32(from: usize, to: usize) -> [u8; 4] {
    ((to as i64 - from as i64) as i32).to_le_bytes()
}

unsafe fn write_code(at: usize, bytes: &[u8]) {
    if !crate::win::write_code(at, bytes) {
        crate::nlog::line(&format!("link: could not write the code at {}", crate::win::module_offset(at)));
    }
}

/// Puts the game's pointers, call and jumps back (the DLL unloads while the game runs on). NAKs still waiting are
/// lost; the resend of a later packet's NAK or the partner's next ack sends those bunches again.
pub unsafe fn uninstall() {
    let (base, sites) = (BASE.load(Relaxed), SITES.load(Relaxed));
    if base == 0 || sites == 0 {
        return;
    }
    let sites = &*(sites as *const LinkSites);
    for (at, real) in [(&NAK_SLOT, &REAL_NAK), (&TICK_SLOT, &REAL_TICK)] {
        let slot = at.swap(0, Relaxed);
        if slot != 0 {
            crate::write_pointer(slot, real.load(Relaxed));
        }
    }
    if PACKET_CALL.swap(0, Relaxed) != 0 {
        let call = &sites.received_packet;
        write_code(base + call.rva + 1, &rel32(call.rva + 5, call.target.rva));
    }
    if NO_ACK.swap(false, Relaxed) {
        for jump in &sites.bad_read {
            write_code(base + jump.rva + 2, &jump.bytes[2..]);
        }
    }
}

/// The answer to "coopnative netstat" (logic::netstat): the channels a tick reached in the last logic::STALE_MS.
pub fn netstat() -> String {
    let on = Parts {
        delayed_nak: DELAYED_NAK.load(Relaxed),
        resend_timer: RESEND_TIMER.load(Relaxed),
        no_ack_bad_packet: NO_ACK.load(Relaxed),
        net_stat: NET_STAT.load(Relaxed),
    }.names();
    let readfail = READ_FAILS.load(Relaxed);
    let Some(mut links) = links() else { return logic::netstat(&on, &[], readfail) };
    let now_ms = crate::win::tick_ms();
    links.channels.retain(|_, c| c.seen_ms != 0 && now_ms.saturating_sub(c.seen_ms) <= logic::STALE_MS);
    let mut channels: Vec<&Channel> = links.channels.values().collect();
    channels.sort_by_key(|c| (c.reading.index, c.conn));
    logic::netstat(&on, &channels, readfail)
}

/// The lab's net probe chains in front of a slot that holds this part's wrapper.
#[cfg(feature = "lab")]
pub fn wraps(slot: usize, held: usize) -> bool {
    (slot == NAK_SLOT.load(Relaxed) && held == received_nak as NakFn as usize)
        || (slot == TICK_SLOT.load(Relaxed) && held == tick as TickFn as usize)
}

/// The call of ReceivedPacket leads here: the lab's net probe reads its packets through this part.
#[cfg(feature = "lab")]
pub fn owns_received_packet() -> bool {
    PACKET_CALL.load(Relaxed) != 0
}

/// The bunches this part sent again on the channel since the probe last asked.
#[cfg(feature = "lab")]
pub fn take_probe_resent(ch: usize) -> u64 {
    links().and_then(|mut l| l.channels.get_mut(&ch).map(|c| std::mem::take(&mut c.probe_resent))).unwrap_or(0)
}
