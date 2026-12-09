//! The script-native bridge. Script calls `WorldInfo.ConsoleCommand("coopnative <command>", false)`.
//! AActor::ConsoleCommand (+0x5c9ee0, the Actor vtable's slot 0x298) makes an FStringOutputDevice, calls
//! [[GEngine+0x60]](Line, StrOut) for each '|'-separated line (+0x5ca064), and returns the device's text when
//! bWriteToLog is false; with true it passes GLog and returns "". Its first check returns "" for any command that
//! holds "XComShell_Multiplayer" (wcsstr at +0x5c9f38). [GEngine+0x60] is UXComEngine's FExec vtable, whose slot 0
//! (0x17dfb88) holds UXComEngine::Exec (+0xb92120). The DLL swaps that one pointer: a line that starts with
//! `coopnative` gets its answer written to the output device, every other line goes to the game's Exec.
//! The device appends each Serialize call's text with no line end (its bAutoEmitLineTerminator, +0x10, is 0), so a
//! multi-line answer carries its own "\n".
//!
//! Commands (every answer starts with "coopnative"):
//!   status   `coopnative 1 version=<x.y.z> exe=<row|unknown> safe=<0|1> features=<comma list>`
//!   events   `coopnative events n=<count>`, then one line per event, oldest first; the events are gone after
//!   menu     the script is on the main menu: the start marker reads clean (`coopnative ok`)
//!   play     the script is on another map: the start marker reads running (`coopnative ok`)
//!   netstat  the link's counts (link/logic.rs netstat): `coopnative netstat on=<parts> n=<channels> waiting=<n>
//!            readfail=<n>`, then one line per XCom channel
//! Anything else after `coopnative` answers `coopnative error ...`.
use crate::state::State;
use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};

#[derive(Debug, PartialEq, Eq)]
pub enum Command {
    Status,
    Events,
    Menu,
    Play,
    NetStat,
    Unknown(String),
}

/// The bridge command in a console line, None for a line that is not the bridge's (it goes to the game's Exec).
pub fn parse(line: &str) -> Option<Command> {
    let mut words = line.split_whitespace();
    if !words.next()?.eq_ignore_ascii_case("coopnative") {
        return None;
    }
    let rest: Vec<&str> = words.collect();
    Some(match rest.as_slice() {
        [one] if one.eq_ignore_ascii_case("status") => Command::Status,
        [one] if one.eq_ignore_ascii_case("events") => Command::Events,
        [one] if one.eq_ignore_ascii_case("menu") => Command::Menu,
        [one] if one.eq_ignore_ascii_case("play") => Command::Play,
        [one] if one.eq_ignore_ascii_case("netstat") => Command::NetStat,
        _ => Command::Unknown(rest.join(" ")),
    })
}

pub fn respond(command: Command, state: &mut State) -> String {
    match command {
        Command::Status => state.status_line(),
        Command::Events => {
            let events = state.take_events();
            let mut text = format!("coopnative events n={}", events.len());
            for event in events {
                text.push('\n');
                text += &event;
            }
            text
        }
        Command::Menu => {
            state.set_clean();
            "coopnative ok".to_string()
        }
        Command::Play => {
            state.set_running();
            "coopnative ok".to_string()
        }
        Command::NetStat => crate::link::netstat(),
        Command::Unknown(what) => {
            format!("coopnative error unknown command \"{what}\" (status, events, menu, play, netstat)")
        }
    }
}

/// UXComEngine::Exec, which the swapped slot held.
static ORIGINAL: AtomicUsize = AtomicUsize::new(0);
static SLOT: AtomicUsize = AtomicUsize::new(0);
/// FOutputDevice::Logf's event name (NAME_Log) in its call of Serialize (+0x164928)
const NAME_LOG: u32 = 0x2f8;
/// The longest console line the bridge reads; a longer one is not the bridge's.
const MAX_LINE: usize = 1024;

type ExecFn = unsafe extern "system" fn(usize, *const u16, usize) -> u32;
type SerializeFn = unsafe extern "system" fn(usize, *const u16, u32);

unsafe fn line_of(cmd: *const u16) -> Option<String> {
    if cmd.is_null() {
        return None;
    }
    let mut len = 0;
    while *cmd.add(len) != 0 {
        len += 1;
        if len > MAX_LINE {
            return None;
        }
    }
    Some(String::from_utf16_lossy(std::slice::from_raw_parts(cmd, len)))
}

/// Ar.Serialize(text, NAME_Log): slot 1 of every FOutputDevice vtable (slot 0 is the destructor).
unsafe fn write(ar: usize, text: &str) {
    if ar == 0 {
        return;
    }
    let wide: Vec<u16> = text.encode_utf16().chain(std::iter::once(0)).collect();
    let vtable = *(ar as *const usize);
    let serialize: SerializeFn = std::mem::transmute(*((vtable + 8) as *const usize));
    serialize(ar, wide.as_ptr(), NAME_LOG);
}

/// The game's Exec, with the bridge in front. The game thread runs it.
unsafe extern "system" fn exec(this: usize, cmd: *const u16, ar: usize) -> u32 {
    let answer = crate::shield("the bridge", || {
        let command = parse(&line_of(cmd)?)?;
        crate::first_bridge_call();
        Some(respond(command, &mut crate::state()))
    });
    if let Some(Some(text)) = answer {
        crate::shield("the bridge's answer", || write(ar, &text));
        return 1;
    }
    let original: ExecFn = std::mem::transmute(ORIGINAL.load(Relaxed));
    original(this, cmd, ar)
}

/// Swaps the slot (already checked by pin::check_slot) to the bridge.
pub unsafe fn install(slot: usize) {
    ORIGINAL.store(*(slot as *const usize), Relaxed);
    SLOT.store(slot, Relaxed);
    crate::write_pointer(slot, exec as ExecFn as usize);
}

/// Puts the game's pointer back (the DLL unloads while the game runs on).
pub unsafe fn uninstall() {
    let slot = SLOT.swap(0, Relaxed);
    if slot != 0 {
        crate::write_pointer(slot, ORIGINAL.load(Relaxed));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::marker::Marker;

    fn state() -> State {
        State { exe: Some("steam-8270065"), features: vec!["crash"], ..State::default() }
    }

    #[test]
    fn status_answers_in_the_shared_format() {
        // break: another field order, or exe=None printed as anything but "unknown"
        let mut s = state();
        assert_eq!(respond(Command::Status, &mut s),
            format!("coopnative 1 version={} exe=steam-8270065 safe=0 features=crash", crate::state::VERSION));
        let mut unknown = State { safe: true, ..State::default() };
        assert!(respond(Command::Status, &mut unknown).ends_with(" exe=unknown safe=1 features="));
    }

    #[test]
    fn only_lines_that_start_with_coopnative_are_the_bridges() {
        // break: match "coopnative" anywhere in the line, or case-sensitively
        assert_eq!(parse("coopnative status"), Some(Command::Status));
        assert_eq!(parse("  CoopNative   STATUS "), Some(Command::Status));
        assert_eq!(parse("coopnative events"), Some(Command::Events));
        assert_eq!(parse("coopnative menu"), Some(Command::Menu));
        assert_eq!(parse("coopnative play"), Some(Command::Play));
        assert_eq!(parse("open coopnative status"), None);
        assert_eq!(parse("coopnativestatus"), None);
        assert_eq!(parse(""), None);
        assert_eq!(parse("coopnative"), Some(Command::Unknown(String::new())));
        assert_eq!(parse("coopnative status now"), Some(Command::Unknown("status now".into())));
    }

    #[test]
    fn events_come_once_with_their_count() {
        // break: events stay in the marker after a read, or the count line is missing
        let mut s = state();
        s.marker = Marker { running: true, unclean: 1, events: vec!["unclean exits=1".into(), "crash rva=x".into()] };
        assert_eq!(respond(Command::Events, &mut s), "coopnative events n=2\nunclean exits=1\ncrash rva=x");
        assert_eq!(respond(Command::Events, &mut s), "coopnative events n=0");
    }

    #[test]
    fn menu_and_play_move_the_start_marker() {
        // break: menu leaves the marker running, so a kill on the main menu counts as unclean
        let mut s = state();
        s.marker = Marker { running: true, unclean: 1, events: vec![] };
        assert_eq!(respond(Command::Menu, &mut s), "coopnative ok");
        assert_eq!((s.marker.running, s.marker.unclean), (false, 0));
        respond(Command::Play, &mut s);
        assert!(s.marker.running);
    }

    #[test]
    fn an_unknown_command_answers_with_an_error() {
        // break: an unknown command falls through to the game's Exec ("Command not recognized")
        assert!(respond(Command::Unknown("linkstat".into()), &mut state())
            .starts_with("coopnative error unknown command \"linkstat\""));
    }

    #[test]
    fn netstat_answers_the_links_counts_with_nothing_patched() {
        // break: parse leaves "netstat" an unknown command, or the answer drops its head line when no channel ran
        assert_eq!(parse("coopnative NetStat"), Some(Command::NetStat));
        assert_eq!(respond(Command::NetStat, &mut state()), "coopnative netstat on=- n=0 waiting=0 readfail=0");
    }
}
