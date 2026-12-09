//! The link's decisions, apart from the engine: when a NAK that waits is due, which bunches the resend timer sends
//! again, what each channel counts, and the text of "coopnative netstat". link/mod.rs reads the channel, acts through
//! the Window it hands to `tick`, and stores what it read; the tests below use a made-up channel and clock.
use std::collections::VecDeque;

/// A NAK waits this long (s) before it sends its packet's bunches again. Under jitter the ack of an older packet comes
/// after the ack of a newer one, which made the engine NAK the older packet at once; by the end of the wait that late
/// ack has marked its bunches acked, and nothing goes twice.
pub const NAK_DELAY: f64 = 0.1;
/// The resend timer sends a bunch again once it has gone this long (s) without an ack since it last went out: the
/// engine's own rule before the channel's open is acked (UFxsChannel::Tick, 1.0 at 0x137fdc8).
pub const RESEND_AFTER: f64 = 1.0;
/// The timer looks at this many unacked bunches from the head of the window. The engine frees bunches only from the
/// head, so the head is what holds the window; an ack of a later packet NAKs every older one anyway.
pub const RESEND_HEAD: usize = 8;
/// A channel's data waits once nothing at the head of its window was acked for this long (s), as the lab's net probe
/// counts it.
pub const WAITING_AGE: f64 = 0.5;
/// A channel no tick has reached for this long (ms) is gone; a new channel may take its address.
pub const STALE_MS: u64 = 2_000;
/// The most NAKs one channel holds back; another one goes out at once.
pub const MAX_PENDING: usize = 4096;

/// A reliable bunch of the channel's window (UChannel.OutRec), head first.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Bunch {
    pub seq: i32,
    pub packet: i32,
    pub acked: bool,
    /// the driver's time when it last went out (FOutBunch.Time)
    pub sent_at: f64,
}

/// The unacked bunches of the packet in the window: what the game's ReceivedNak sends again.
pub fn held(window: &[Bunch], packet: i32) -> usize {
    window.iter().filter(|b| !b.acked && b.packet == packet).count()
}

/// The channel as `tick` sees it; link/mod.rs reads and drives the engine's.
pub trait Window {
    fn bunches(&self) -> &[Bunch];
    /// The game's ReceivedNak: every unacked bunch of the packet goes out again with a new packet id and the time.
    fn nak(&mut self, packet: i32);
    /// SendRawBunch of bunch i: it goes out again with a new packet id and the time.
    fn resend(&mut self, i: usize);
}

/// What one tick read of the channel and its connection.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Reading {
    pub index: i32,
    pub conn: usize,
    /// the connection's state: 1 closed, 2 pending, 3 open
    pub state: i32,
    /// the partner acked the channel's open
    pub open: bool,
    /// reliable bunches sent and not freed yet (NumOutRec)
    pub out: i32,
    pub unacked: i32,
    /// the sequence of the first unacked bunch, -1 for none
    pub head: i32,
    /// that bunch's last send
    pub head_sent_at: f64,
    /// messages waiting in the channel's own queue (127 bunches are out)
    pub queued: i32,
    /// reliable bunches received ahead of a missing one (NumInRec)
    pub held_in: i32,
    /// the last reliable sequence this side numbered, and the last one it read in order
    pub out_reliable: i32,
    pub in_reliable: i32,
    /// seconds since the last packet from the partner
    pub heard: f64,
    /// the round trip the engine measures (UNetConnection.AvgLag), in seconds
    pub rtt: f64,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Counts {
    /// NAKs of a packet that held unacked bunches of this channel
    pub naks: u64,
    /// bunches sent again, after a NAK or by the timer
    pub resent: u64,
    /// NAKs whose bunches were acked while they waited, so nothing went again
    pub saved: u64,
    /// bunches the resend timer sent again (counted in resent too)
    pub timed: u64,
    /// packets of this channel's connection the game could not read
    pub readfail: u64,
    /// time (ms) the partner acked nothing at the head of the window while it had waited more than RESEND_AFTER
    pub deaf_ms: u64,
}

/// One XCom channel, keyed by its address in link/mod.rs.
#[derive(Debug, Default)]
pub struct Channel {
    pub conn: usize,
    /// GetTickCount64 at the last tick; 0 before the first
    pub seen_ms: u64,
    pub counts: Counts,
    pub reading: Reading,
    /// bunches link/mod.rs sent again itself, for the lab's net probe (taken by its lines)
    pub probe_resent: u64,
    pending: VecDeque<(i32, f64)>,
    base: Option<(i32, i32)>,
    last_tick: Option<f64>,
    /// when the head of the window last moved (an ack freed it, or data came after none)
    stuck_since: Option<f64>,
}

impl Channel {
    /// A tick's start: a channel at this address that belongs to another connection, that no tick reached for
    /// STALE_MS, or that numbers its bunches from below where it was, is a new one and starts over.
    pub fn begin(&mut self, conn: usize, out_reliable: i32, now_ms: u64) {
        let stale = self.seen_ms != 0 && now_ms.saturating_sub(self.seen_ms) > STALE_MS;
        let restarted = self.base.is_some() && out_reliable < self.reading.out_reliable;
        if self.conn != conn || stale || restarted {
            *self = Channel { conn, ..Channel::default() };
        }
        self.seen_ms = now_ms;
    }

    /// A NAK of the packet waits for NAK_DELAY; false when the channel holds MAX_PENDING already (it goes out now).
    pub fn hold_nak(&mut self, packet: i32, now: f64) -> bool {
        if self.pending.len() >= MAX_PENDING {
            return false;
        }
        self.pending.push_back((packet, now));
        self.counts.naks += 1;
        true
    }

    /// The oldest waiting NAK whose wait is over (or whose time is ahead of the clock: a driver that started again).
    fn next_due(&mut self, now: f64) -> Option<i32> {
        let &(packet, at) = self.pending.front()?;
        if now - at < NAK_DELAY && now >= at {
            return None;
        }
        self.pending.pop_front();
        Some(packet)
    }

    /// The tick's end: the reading, its counts since the first tick, and the deaf time. The time since the last tick
    /// counts as deaf for the part of it the head had waited past RESEND_AFTER, also when its ack came in that time.
    pub fn end(&mut self, reading: Reading, now: f64) {
        self.base.get_or_insert((reading.out_reliable, reading.in_reliable));
        if let Some(last) = self.last_tick {
            let stuck = self.stuck(now);
            if stuck > RESEND_AFTER {
                self.counts.deaf_ms += (1000.0 * (now - last).min(stuck - RESEND_AFTER).max(0.0)) as u64;
            }
        }
        if reading.unacked == 0 {
            self.stuck_since = None;
        } else if self.stuck_since.is_none() {
            self.stuck_since = Some(reading.head_sent_at.min(now));
        } else if reading.head != self.reading.head {
            self.stuck_since = Some(now);
        }
        self.last_tick = Some(now);
        self.reading = reading;
    }

    /// Seconds since the partner last acked the head of the window while data waited (0: nothing waits).
    pub fn stuck(&self, now: f64) -> f64 {
        self.stuck_since.map_or(0.0, |since| (now - since).max(0.0))
    }

    /// Data held back: nothing acked at the head for WAITING_AGE, a queued message, or a bunch received ahead of a
    /// missing one.
    pub fn waiting(&self) -> bool {
        let r = &self.reading;
        self.stuck(self.last_tick.unwrap_or(0.0)) > WAITING_AGE || r.queued > 0 || r.held_in > 0
    }

    /// The channel's line of "coopnative netstat".
    pub fn line(&self) -> String {
        let (r, c) = (&self.reading, &self.counts);
        let (base_out, base_in) = self.base.unwrap_or((r.out_reliable, r.in_reliable));
        format!("ch={} conn={:x} st={} open={} sent={} recv={} naks={} resent={} saved={} timed={} readfail={} out={} \
            unacked={} oldest={} q={} in={} deafms={} heard={} rtt={}",
            r.index, r.conn & 0xffff_ffff, r.state, r.open as u8, r.out_reliable.wrapping_sub(base_out),
            r.in_reliable.wrapping_sub(base_in), c.naks, c.resent, c.saved, c.timed, c.readfail, r.out, r.unacked,
            ms(self.stuck(self.last_tick.unwrap_or(0.0))), r.queued, r.held_in, c.deaf_ms, ms(r.heard), ms(r.rtt))
    }
}

fn ms(seconds: f64) -> i64 {
    (seconds * 1000.0).round().clamp(-1e12, 1e12) as i64
}

/// One tick of the channel after the game's own: the NAKs whose wait is over send what is still unacked of their
/// packet, then, once the channel is open, the timer sends again each of the first RESEND_HEAD unacked bunches that
/// waited RESEND_AFTER since it last went out.
pub fn tick(channel: &mut Channel, window: &mut dyn Window, now: f64, delayed_nak: bool, timer: bool) {
    if delayed_nak {
        while let Some(packet) = channel.next_due(now) {
            let n = held(window.bunches(), packet) as u64;
            if n == 0 {
                channel.counts.saved += 1;
                continue;
            }
            window.nak(packet);
            channel.counts.resent += n;
            channel.probe_resent += n;
        }
    }
    if timer {
        let mut picks = [0usize; RESEND_HEAD];
        let mut count = 0;
        for (i, bunch) in window.bunches().iter().enumerate().filter(|(_, b)| !b.acked).take(RESEND_HEAD) {
            if now - bunch.sent_at > RESEND_AFTER {
                picks[count] = i;
                count += 1;
            }
        }
        for &i in &picks[..count] {
            window.resend(i);
        }
        channel.counts.resent += count as u64;
        channel.counts.timed += count as u64;
        channel.probe_resent += count as u64;
    }
}

/// The answer to "coopnative netstat": a head line, then one line per channel.
///   `coopnative netstat on=<parts|-> n=<channels> waiting=<channels holding data back> readfail=<packets>`
pub fn netstat(on: &[&str], channels: &[&Channel], readfail: u64) -> String {
    let waiting = channels.iter().filter(|c| c.waiting()).count();
    let mut text = format!("coopnative netstat on={} n={} waiting={waiting} readfail={readfail}",
        if on.is_empty() { "-".to_string() } else { on.join(",") }, channels.len());
    for channel in channels {
        text.push('\n');
        text += &channel.line();
    }
    text
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A channel's window with a made-up packet counter: a send gives the bunch the next packet id and the time.
    struct Fake {
        bunches: Vec<Bunch>,
        next_packet: i32,
        now: f64,
        sends: Vec<i32>,
    }

    impl Fake {
        /// count bunches with sequences from 1, each in its own packet from 1, sent at the time `at`
        fn new(count: i32, at: f64) -> Fake {
            let bunches = (1..=count).map(|i| Bunch { seq: i, packet: i, acked: false, sent_at: at }).collect();
            Fake { bunches, next_packet: count + 1, now: at, sends: Vec::new() }
        }
        fn ack(&mut self, packet: i32) {
            self.bunches.iter_mut().filter(|b| b.packet == packet).for_each(|b| b.acked = true);
        }
    }

    impl Window for Fake {
        fn bunches(&self) -> &[Bunch] {
            &self.bunches
        }
        fn nak(&mut self, packet: i32) {
            for i in 0..self.bunches.len() {
                if !self.bunches[i].acked && self.bunches[i].packet == packet {
                    self.resend(i);
                }
            }
        }
        fn resend(&mut self, i: usize) {
            let bunch = &mut self.bunches[i];
            bunch.packet = self.next_packet;
            bunch.sent_at = self.now;
            self.next_packet += 1;
            self.sends.push(bunch.seq);
        }
    }

    /// The wrapper's path for a NAK: only a packet with unacked bunches of the channel waits.
    fn nak(channel: &mut Channel, window: &Fake, packet: i32) {
        if held(&window.bunches, packet) > 0 {
            assert!(channel.hold_nak(packet, window.now));
        }
    }

    fn at(window: &mut Fake, channel: &mut Channel, now: f64, open: bool) {
        window.now = now;
        tick(channel, window, now, true, open);
    }

    #[test]
    fn a_late_ack_within_the_delay_sends_nothing_again() {
        // break: NAK_DELAY 0 (the NAK goes out at the first tick, as the engine's own), or count no "saved"
        let (mut window, mut channel) = (Fake::new(2, 1.0), Channel::default());
        // packet 2's ack came first: the engine NAKs packet 1
        window.ack(2);
        window.now = 1.02;
        nak(&mut channel, &window, 1);
        at(&mut window, &mut channel, 1.05, true);
        at(&mut window, &mut channel, 1.10, true);
        assert!(window.sends.is_empty(), "{:?}", window.sends);
        // packet 1's ack, 60 ms after packet 2's
        window.ack(1);
        at(&mut window, &mut channel, 1.13, true);
        assert!(window.sends.is_empty(), "{:?}", window.sends);
        assert_eq!(channel.counts, Counts { naks: 1, saved: 1, ..Counts::default() });
        assert!(channel.pending.is_empty());
    }

    #[test]
    fn a_lost_packet_goes_again_once_the_delay_is_over() {
        // break: a due NAK is dropped, or sent before NAK_DELAY
        let (mut window, mut channel) = (Fake::new(3, 2.0), Channel::default());
        window.ack(3);
        window.now = 2.05;
        nak(&mut channel, &window, 1);
        nak(&mut channel, &window, 2);
        at(&mut window, &mut channel, 2.14, true);
        assert!(window.sends.is_empty());
        at(&mut window, &mut channel, 2.15, true);
        assert_eq!(window.sends, vec![1, 2]);
        assert_eq!((channel.counts.naks, channel.counts.resent, channel.counts.saved), (2, 2, 0));
        // the resent bunches carry new packet ids: the old ids' NAKs are spent
        assert_eq!((window.bunches[0].packet, window.bunches[1].packet), (4, 5));
        at(&mut window, &mut channel, 2.5, true);
        assert_eq!(window.sends.len(), 2);
    }

    #[test]
    fn a_clock_that_went_back_lets_a_waiting_nak_go() {
        // break: a NAK waits until the clock passes its time again
        let (mut window, mut channel) = (Fake::new(1, 50.0), Channel::default());
        window.now = 50.0;
        nak(&mut channel, &window, 1);
        at(&mut window, &mut channel, 0.02, false);
        assert_eq!(window.sends, vec![1]);
    }

    #[test]
    fn the_timer_sends_the_head_again_after_a_second_once_the_channel_is_open() {
        // break: no open check (the engine resends before the open itself), more than RESEND_HEAD bunches, or no age
        let (mut window, mut channel) = (Fake::new(10, 0.0), Channel::default());
        at(&mut window, &mut channel, 0.9, true);
        assert!(window.sends.is_empty());
        at(&mut window, &mut channel, 1.01, false);
        assert!(window.sends.is_empty());
        at(&mut window, &mut channel, 1.01, true);
        assert_eq!(window.sends, (1..=8).collect::<Vec<_>>());
        assert_eq!((channel.counts.timed, channel.counts.resent), (8, 8));
        // each went out again at 1.01; 9 and 10 stay behind the head of 8 until it moves
        at(&mut window, &mut channel, 1.5, true);
        assert_eq!(window.sends.len(), 8);
        for packet in 11..=14 {
            window.ack(packet);
        }
        at(&mut window, &mut channel, 1.6, true);
        assert_eq!(&window.sends[8..], &[9, 10]);
    }

    #[test]
    fn acked_bunches_do_not_hold_a_place_at_the_head() {
        // break: take the first RESEND_HEAD bunches of the window whether acked or not
        let mut window = Fake::new(12, 0.0);
        let mut channel = Channel::default();
        for packet in 1..=8 {
            window.ack(packet);
        }
        at(&mut window, &mut channel, 1.2, true);
        assert_eq!(window.sends, vec![9, 10, 11, 12]);
    }

    #[test]
    fn a_new_connection_or_a_silent_channel_starts_its_counts_over() {
        // break: keep the counts of the channel that had this address before
        let mut channel = Channel::default();
        channel.begin(0xa000, 100, 5_000);
        channel.counts.resent = 7;
        channel.end(Reading { out_reliable: 100, in_reliable: 40, ..Reading::default() }, 1.0);
        channel.begin(0xa000, 120, 6_000);
        assert_eq!(channel.counts.resent, 7);
        channel.begin(0xb000, 120, 6_100);
        assert_eq!(channel.counts.resent, 0);
        channel.counts.resent = 3;
        channel.end(Reading { out_reliable: 120, ..Reading::default() }, 2.0);
        channel.begin(0xb000, 121, 6_100 + STALE_MS + 1);
        assert_eq!(channel.counts.resent, 0);
        channel.counts.resent = 4;
        channel.end(Reading { out_reliable: 121, ..Reading::default() }, 3.0);
        channel.begin(0xb000, 2, 6_100 + STALE_MS + 2);
        assert_eq!(channel.counts.resent, 0);
    }

    #[test]
    fn deaf_time_counts_while_the_head_waits_past_a_second_and_resends_do_not_reset_it() {
        // break: measure the head's age from its last send (each resend would start the age over) or count the first
        // second
        let mut channel = Channel::default();
        let waiting = |head: i32, sent_at: f64| Reading { unacked: 3, head, head_sent_at: sent_at, ..Reading::default() };
        channel.end(waiting(5, 10.0), 10.0);
        for t in [10.5, 11.0, 11.5, 12.0] {
            // the timer sends the head again at 11.0 and 12.0; it stays the head
            channel.end(waiting(5, if t >= 12.0 { 12.0 } else if t >= 11.0 { 11.0 } else { 10.0 }), t);
        }
        assert_eq!(channel.counts.deaf_ms, 1000);
        assert!(channel.waiting());
        // the partner acked the head: the count stops and the age starts over
        channel.end(waiting(6, 12.0), 12.4);
        assert_eq!(channel.counts.deaf_ms, 1400);
        assert_eq!(ms(channel.stuck(12.4)), 0);
        channel.end(Reading::default(), 13.0);
        assert!(!channel.waiting());
    }

    #[test]
    fn netstat_names_each_channel_and_the_ones_that_hold_data_back() {
        // break: another field order or name than script and CONTRIBUTING read, or count a quiet channel as waiting
        let mut busy = Channel::default();
        busy.begin(0x1e37_4000, 2300, 1);
        busy.end(Reading { index: 2, conn: 0x1e37_4000, state: 2, open: true, out: 127, unacked: 75, head: 2319,
            head_sent_at: 9.9, queued: 270, out_reliable: 2300, in_reliable: 2290, heard: 0.012, rtt: 0.182,
            ..Reading::default() }, 10.0);
        busy.counts = Counts { naks: 12, resent: 9, saved: 3, timed: 1, readfail: 0, deaf_ms: 0 };
        busy.end(Reading { index: 2, conn: 0x1e37_4000, state: 2, open: true, out: 127, unacked: 75, head: 2319,
            head_sent_at: 9.9, queued: 270, out_reliable: 2444, in_reliable: 2316, heard: 0.012, rtt: 0.182,
            ..Reading::default() }, 10.5);
        let mut quiet = Channel::default();
        quiet.end(Reading { index: 2, conn: 0xa5ef_b500, state: 3, open: true, ..Reading::default() }, 3.0);
        assert_eq!(netstat(&["delayednak", "netstat"], &[&busy, &quiet], 1),
            "coopnative netstat on=delayednak,netstat n=2 waiting=1 readfail=1\n\
             ch=2 conn=1e374000 st=2 open=1 sent=144 recv=26 naks=12 resent=9 saved=3 timed=1 readfail=0 out=127 \
             unacked=75 oldest=600 q=270 in=0 deafms=0 heard=12 rtt=182\n\
             ch=2 conn=a5efb500 st=3 open=1 sent=0 recv=0 naks=0 resent=0 saved=0 timed=0 readfail=0 out=0 \
             unacked=0 oldest=0 q=0 in=0 deafms=0 heard=0 rtt=0");
        assert_eq!(netstat(&[], &[], 0), "coopnative netstat on=- n=0 waiting=0 readfail=0");
    }
}
