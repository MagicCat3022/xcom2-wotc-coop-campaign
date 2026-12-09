//! The co-op log archive: each game that took part in a co-op session is kept for a bug report, with no step by the
//! player. At its start the DLL reads the Launch.log the game before it left, before the engine copies that file to
//! Launch-backup-<yyyy.mm.dd-hh.mm.ss>.log and starts it anew (the engine names the backup by the time of the new
//! start and never deletes one). A Launch.log with one of COOP_LINES (CoopLink.uc) is kept in
//! <XComGame>\CoopLogs\<yyyymmdd-hhmmss>, named by the time that game opened its log ("Log: Log file open, 12/06/26
//! 22:52:58"):
//! - Launch.log, WOTCCoopNative.log, and start.txt with the events the script has not read (a crash record);
//! - the DLL's crash dumps and the engine's crash folders (<Logs>\XCom-*-<yyyy.mm.dd-hh.mm.ss>-Crash) from that
//!   game, moved there;
//! - Config\XComModOptions.ini and Config\XComCoop*.ini;
//! - guest-<player>-<session>.log for each guest log a host received: the CoopGuestLog chunk lines of its Launch.log
//!   (CoopGuestLogLink.Received), decoded and put together by offset as tools/extract_guest_log.py does.
//! The newest KEEP folders stay; tools/collect_logs.ps1 zips them into one file for a bug report.
//! It runs inside the DLL's start, under the loader lock: kernel32 file calls only (std::fs, no CopyFileEx).
use std::collections::BTreeMap;
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::Path;

/// <XComGame>\CoopLogs, beside <XComGame>\Logs
pub const FOLDER: &str = "CoopLogs";
/// Session folders that stay; older ones go
pub const KEEP: usize = 10;
/// Lines only a game in a co-op session logs: the host's server, the guest's slot (CoopLink.uc)
pub const COOP_LINES: [&str; 2] = ["CoopLink: host: server opened on port", "CoopLink: guest: playing as player"];
const CHUNK: &str = "CoopGuestLog: player ";

/// One guest session in a host's log: who sent it and its chunks' text by offset (a chunk sent twice counts once).
#[derive(Debug, Default)]
pub struct GuestLog {
    pub player: u32,
    pub name: String,
    pub session: String,
    pub chunks: u32,
    pieces: BTreeMap<usize, String>,
}

impl GuestLog {
    pub fn file_name(&self) -> String {
        format!("guest-{}-{}.log", self.player, self.session)
    }

    /// The text from the first offset on, with "[... N characters missing ...]" where chunks never came, and the
    /// number of such holes.
    pub fn text(&self) -> (String, usize) {
        let mut out = String::new();
        let mut gaps = 0;
        let Some(&first) = self.pieces.keys().next() else { return (out, 0) };
        let mut pos = first;
        for (&offset, piece) in &self.pieces {
            let len = piece.chars().count();
            if offset > pos {
                gaps += 1;
                if !out.is_empty() && !out.ends_with('\n') {
                    out.push('\n');
                }
                out += &format!("[... {} characters missing ...]\n", offset - pos);
                out += piece;
            } else {
                out.extend(piece.chars().skip(pos - offset));
            }
            pos = pos.max(offset + len);
        }
        (out, gaps)
    }
}

/// What a Launch.log tells: when it was opened (as yyyymmdd-hhmmss), whether its game took part in a co-op session,
/// and the guest logs in it. error: the read error that stopped the scan, if one did; the fields hold what came before.
#[derive(Debug, Default)]
pub struct Scan {
    pub opened: Option<String>,
    pub coop: bool,
    pub guests: Vec<GuestLog>,
    pub error: Option<String>,
}

pub fn scan(mut reader: impl BufRead) -> Scan {
    let mut found = Scan::default();
    let mut sessions: BTreeMap<(u32, String), GuestLog> = BTreeMap::new();
    let mut buf = Vec::new();
    let mut first = true;
    loop {
        buf.clear();
        match reader.read_until(b'\n', &mut buf) {
            Ok(0) => break,
            Ok(_) => {}
            Err(e) => {
                found.error = Some(e.to_string());
                break;
            }
        }
        let line = String::from_utf8_lossy(&buf);
        if first {
            found.opened = opened_stamp(&line);
            first = false;
        }
        if !found.coop && COOP_LINES.iter().any(|l| line.contains(l)) {
            found.coop = true;
        }
        if let Some((player, name, session, offset, text)) = chunk(&line) {
            let guest = sessions.entry((player, session.clone()))
                .or_insert_with(|| GuestLog { player, session, ..GuestLog::default() });
            guest.name = name;
            guest.chunks += 1;
            guest.pieces.insert(offset, text);
        }
    }
    found.guests = sessions.into_values().collect();
    found
}

/// "Log: Log file open, 12/06/26 22:52:58" (the engine writes month/day/year) as "20261206-225258"
pub fn opened_stamp(line: &str) -> Option<String> {
    let rest = line.trim().trim_start_matches('\u{feff}').strip_prefix("Log: Log file open, ")?;
    let (date, time) = rest.split_once(' ')?;
    let d: Vec<&str> = date.split('/').collect();
    let t: Vec<&str> = time.split(':').collect();
    if d.len() != 3 || t.len() != 3 || d.iter().chain(&t).any(|p| p.len() != 2 || !p.bytes().all(|b| b.is_ascii_digit())) {
        return None;
    }
    Some(format!("20{}{}{}-{}{}{}", d[2], d[0], d[1], t[0], t[1], t[2]))
}

/// A chunk line of a host's log: "[12.34] CoopGuestLog: player 1 (Bob) session 20261206-225421 chunk 3/9 at 720
/// (360 characters): <base64 of the UTF-8 text>" as (player, name, session, offset, text). A name may hold spaces,
/// colons and parentheses.
pub fn chunk(line: &str) -> Option<(u32, String, String, usize, String)> {
    let rest = &line[line.find(CHUNK)? + CHUNK.len()..];
    let (player, rest) = rest.split_once(" (")?;
    let close = rest.rfind(") session ")?;
    let name = &rest[..close];
    let (session, rest) = rest[close + ") session ".len()..].split_once(" chunk ")?;
    let (_n_of_m, rest) = rest.split_once(" at ")?;
    let (offset, rest) = rest.split_once(" (")?;
    let (_count, encoded) = rest.split_once(" characters): ")?;
    let bytes = base64(encoded.trim_end())?;
    Some((player.parse().ok()?, name.to_string(), session.to_string(), offset.parse().ok()?,
        String::from_utf8_lossy(&bytes).into_owned()))
}

/// Standard base64 with '=' padding; None for any other character.
pub fn base64(text: &str) -> Option<Vec<u8>> {
    let mut out = Vec::with_capacity(text.len() * 3 / 4);
    let (mut acc, mut bits) = (0u32, 0u32);
    for c in text.bytes() {
        let v = match c {
            b'A'..=b'Z' => c - b'A',
            b'a'..=b'z' => c - b'a' + 26,
            b'0'..=b'9' => c - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            b'=' => break,
            _ => return None,
        };
        acc = (acc << 6) | v as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push((acc >> bits) as u8);
            acc &= (1 << bits) - 1;
        }
    }
    Some(out)
}

/// A session folder's name: yyyymmdd-hhmmss
pub fn is_stamp(name: &str) -> bool {
    name.len() == 15 && name.bytes().enumerate().all(|(i, b)| if i == 8 { b == b'-' } else { b.is_ascii_digit() })
}

/// The time in an engine crash folder's name, "XCom-PC-CL469133-2026.12.05-23.37.29-Crash", as "20261205-233729"
pub fn crash_dir_stamp(name: &str) -> Option<String> {
    let base = name.strip_prefix("XCom-")?.strip_suffix("-Crash")?;
    let at = base.len().checked_sub(19)?;
    let stamp: String = base.get(at..)?.chars().filter(|&c| c != '.').collect();
    is_stamp(&stamp).then_some(stamp)
}

/// The time in a crash record's dump name, "crash-20261208-101010.dmp", as "20261208-101010"
pub fn dump_stamp(name: &str) -> Option<String> {
    let stamp = name.strip_prefix("crash-")?.strip_suffix(".dmp")?;
    is_stamp(stamp).then(|| stamp.to_string())
}

/// The session folders of root to delete so that `keep` stay: the oldest by name. Other folders stay.
pub fn to_prune(mut names: Vec<String>, keep: usize) -> Vec<String> {
    names.retain(|n| is_stamp(n));
    names.sort();
    let extra = names.len().saturating_sub(keep);
    names.truncate(extra);
    names
}

/// The names of dir's folders (dirs) or files; a dir that cannot be listed gives none and a note.
fn names_in(dir: &Path, dirs: bool, notes: &mut Vec<String>) -> Vec<String> {
    let entries = match fs::read_dir(dir) {
        Ok(entries) => entries,
        Err(e) => {
            notes.push(format!("co-op logs: could not list {}: {e}", dir.display()));
            return Vec::new();
        }
    };
    entries.filter_map(|e| {
        let e = e.ok()?;
        (e.file_type().ok()?.is_dir() == dirs).then(|| e.file_name().into_string().ok()).flatten()
    }).collect()
}

fn copy(from: &Path, to: &Path) -> std::io::Result<u64> {
    let mut source = fs::File::open(from)?;
    let mut target = fs::File::create(to)?;
    std::io::copy(&mut source, &mut target)
}

/// The archive at the DLL's start: `keep` when the ini has it on and the game's Logs folder is known, else a note why
/// not. logs: <XComGame>\Logs (paths::logs_dir); on: Config::keep_logs.
pub fn at_start(logs: Option<&Path>, on: bool, fallback: &str) -> Vec<String> {
    match logs {
        _ if !on => vec!["co-op logs: off in WOTCCoopNative.ini (KeepLogs=0 or Enabled=0): nothing kept".into()],
        None => vec!["co-op logs: no Logs folder (no Documents folder and no -nohomedir): nothing kept".into()],
        Some(logs) => keep(logs, fallback),
    }
}

/// Keeps the game before this one when it took part in a co-op session (the module header). logs: <XComGame>\Logs;
/// fallback: the folder's name when Launch.log has no open line. One note per finding, for the DLL's log: every way
/// out says what it kept, or why it kept nothing.
pub fn keep(logs: &Path, fallback: &str) -> Vec<String> {
    let launch = logs.join("Launch.log");
    let file = match fs::File::open(&launch) {
        Ok(file) => file,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            return vec![format!("co-op logs: no {}: nothing kept", launch.display())];
        }
        Err(e) => return vec![format!("co-op logs: could not open {}: {e}: nothing kept", launch.display())],
    };
    let found = scan(BufReader::new(file));
    let mut notes = Vec::new();
    if let Some(e) = &found.error {
        notes.push(format!("co-op logs: the read of {} stopped at an error: {e}; what came before counts", launch.display()));
    }
    if !found.coop {
        notes.insert(0, "co-op logs: the last game took part in no co-op session: nothing kept".into());
        return notes;
    }
    let Some(xcomgame) = logs.parent() else {
        notes.insert(0, format!("co-op logs: {} has no parent folder for {FOLDER}: nothing kept", logs.display()));
        return notes;
    };
    let root = xcomgame.join(FOLDER);
    let dir = root.join(found.opened.as_deref().unwrap_or(fallback));
    if dir.exists() {
        notes.insert(0, format!("co-op logs: {} already holds the last game", dir.display()));
        return notes;
    }
    if let Err(e) = fs::create_dir_all(&dir) {
        notes.insert(0, format!("co-op logs: could not make {}: {e}", dir.display()));
        return notes;
    }
    let mut kept = 0;
    let native = logs.join(crate::paths::FOLDER);
    let config = xcomgame.join("Config");
    let mut copies = vec![(launch.clone(), dir.join("Launch.log"))];
    for name in ["WOTCCoopNative.log", "start.txt"] {
        copies.push((native.join(name), dir.join(name)));
    }
    for name in names_in(&config, false, &mut notes) {
        let lower = name.to_ascii_lowercase();
        if lower == "xcommodoptions.ini" || (lower.starts_with("xcomcoop") && lower.ends_with(".ini")) {
            copies.push((config.join(&name), dir.join("Config").join(&name)));
        }
    }
    let mut absent = Vec::new();
    for (from, to) in copies {
        if !from.exists() {
            absent.push(from.display().to_string());
            continue;
        }
        let made = to.parent().map_or(Ok(()), fs::create_dir_all);
        match made.and_then(|_| copy(&from, &to)) {
            Ok(_) => kept += 1,
            Err(e) => notes.push(format!("co-op logs: could not copy {}: {e}", from.display())),
        }
    }
    if !absent.is_empty() {
        notes.push(format!("co-op logs: not there, so not kept: {}", absent.join(", ")));
    }
    // the crash files of that game: the ones from the time its log opened on (all of them without that time)
    let since = found.opened.as_deref().unwrap_or("");
    let mut moves = Vec::new();
    for name in names_in(&native, false, &mut notes) {
        if dump_stamp(&name).is_some_and(|s| s.as_str() >= since) {
            moves.push((native.join(&name), dir.join(&name)));
        }
    }
    for name in names_in(logs, true, &mut notes) {
        if crash_dir_stamp(&name).is_some_and(|s| s.as_str() >= since) {
            moves.push((logs.join(&name), dir.join(&name)));
        }
    }
    let crashes = moves.len();
    for (from, to) in moves {
        if let Err(e) = fs::rename(&from, &to) {
            notes.push(format!("co-op logs: could not move {}: {e}", from.display()));
        }
    }
    for guest in &found.guests {
        let (text, _) = guest.text();
        if let Err(e) = fs::write(dir.join(guest.file_name()), text) {
            notes.push(format!("co-op logs: could not write {}: {e}", guest.file_name()));
        }
    }
    let gone = to_prune(names_in(&root, true, &mut notes), KEEP);
    for name in &gone {
        if let Err(e) = fs::remove_dir_all(root.join(name)) {
            notes.push(format!("co-op logs: could not delete the old session {name}: {e}"));
        }
    }
    notes.insert(0, format!("co-op logs: kept the last game in {}: {kept} file(s), {} guest log(s), {crashes} crash \
        record(s); {} older session(s) deleted, the newest {KEEP} stay", dir.display(), found.guests.len(), gone.len()));
    notes
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    /// A fresh folder under the system's temp folder, deleted when dropped
    struct Temp(PathBuf);

    impl Temp {
        fn new(name: &str) -> Temp {
            let dir = std::env::temp_dir().join(format!("wotc-coop-native-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&dir);
            fs::create_dir_all(&dir).unwrap();
            Temp(dir)
        }
    }

    impl Drop for Temp {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    // a host's CoopGuestLog lines with one guest's log in them (tests/offline/test_extract_guest_log.py reads it too)
    const EXCERPT: &str = include_str!("../../../tests/offline/data/guestlog-A.log");

    #[test]
    fn the_coop_lines_are_lines_coop_link_logs() {
        // break: CoopLink's log text changes and the archive no longer sees a co-op game
        let source = include_str!("../../../WOTCCoopCampaign/Src/WOTCCoopCampaign/Classes/CoopLink.uc");
        for line in COOP_LINES {
            let text = line.strip_prefix("CoopLink: ").unwrap();
            assert!(source.contains(&format!("`log(\"{text}")), "CoopLink.uc no longer logs \"{text}\"");
        }
    }

    #[test]
    fn rebuilds_a_guest_log_with_its_hole_as_the_python_tool_does() {
        // break: join the chunks in their order with no regard to their offsets
        let found = scan(EXCERPT.as_bytes());
        assert!(!found.coop && found.opened.is_none());
        let [guest] = &found.guests[..] else { panic!("{:?}", found.guests) };
        assert_eq!((guest.player, guest.name.as_str(), guest.session.as_str(), guest.chunks),
            (1, "Meowster's Kitten :3", "20261206-235054", 31));
        let (text, gaps) = guest.text();
        assert_eq!(gaps, 1);
        assert!(text.starts_with("--:--:--.--- CoopRules: aim calculations: 13 abilities now use the co-op version"));
        assert!(text.contains("[... 13572 characters missing ...]\n23:51:21.863 CoopGuestLog: guest: sending this session's log"));
        assert!(text.ends_with("23:52:03.646 CoopHarness: event RemoteCommand cmd=CoopGeoTime bytes=34\n"));
        assert_eq!(guest.file_name(), "guest-1-20261206-235054.log");
    }

    #[test]
    fn a_chunk_sent_twice_counts_once() {
        // break: append a second copy of a chunk's text
        let again = EXCERPT.lines().find(|l| l.contains(" chunk 5/28 at ")).unwrap();
        let (once, _) = scan(EXCERPT.as_bytes()).guests[0].text();
        let twice = scan(format!("{EXCERPT}\n{again}\n").as_bytes());
        assert_eq!(twice.guests[0].text().0, once);
        assert_eq!(twice.guests[0].chunks, 32);
    }

    #[test]
    fn a_chunk_line_names_its_player_whatever_the_name_holds() {
        // break: cut the name at its first ")", or read another line of the tag as a chunk
        let line = "[0037.40] CoopGuestLog: player 2 (Ann (2) :)) session 20261208-180611 chunk 1/43 at 360 (3 characters): YWJj\r\n";
        assert_eq!(chunk(line), Some((2, "Ann (2) :)".into(), "20261208-180611".into(), 360, "abc".into())));
        assert_eq!(chunk("[0037.40] CoopGuestLog: host: asked 1 guest(s) for their logs\r\n"), None);
    }

    #[test]
    fn base64_reads_utf8_and_refuses_other_text() {
        // break: decode the padding as data, or take a character outside the alphabet
        assert_eq!(base64("TcO8bGxlcgo=").unwrap(), "M\u{fc}ller\n".as_bytes());
        assert_eq!(base64("5Lit").unwrap(), "\u{4e2d}".as_bytes());
        assert_eq!(base64("YWI=").unwrap(), b"ab");
        assert!(base64("YW I=").is_none());
    }

    #[test]
    fn names_and_times() {
        // break: read the engine's date as day/month, or take a folder that is no session for one
        assert_eq!(opened_stamp("Log: Log file open, 12/06/26 22:52:58\r\n").as_deref(), Some("20261206-225258"));
        assert_eq!(opened_stamp("Init: Version: 8917"), None);
        assert_eq!(crash_dir_stamp("XCom-DESKTOP-5JIL0OA-CL469133-2026.12.05-23.37.29-Crash").as_deref(), Some("20261205-233729"));
        assert_eq!(crash_dir_stamp("XCom-Crash"), None);
        assert_eq!(dump_stamp("crash-20261208-101010.dmp").as_deref(), Some("20261208-101010"));
        assert_eq!(dump_stamp("start.txt"), None);
        let names = ["20261206-225258", "my notes", "20261101-000000", "20261207-010101"].map(String::from).to_vec();
        assert_eq!(to_prune(names.clone(), 2), ["20261101-000000"]);
        assert!(to_prune(names, 3).is_empty());
    }

    /// <root>\XComGame with a Logs folder that holds a Launch.log of `text`
    fn game(root: &Path, text: &str) -> PathBuf {
        let logs = root.join("XComGame").join("Logs");
        fs::create_dir_all(logs.join(crate::paths::FOLDER)).unwrap();
        fs::create_dir_all(root.join("XComGame").join("Config")).unwrap();
        fs::write(logs.join("Launch.log"), text).unwrap();
        logs
    }

    #[test]
    fn keeps_a_coop_game_with_its_guest_logs_crash_files_and_settings() {
        // break: copy no ini, move a crash file of an older game, or write the guest's chunks undecoded
        let temp = Temp::new("keep");
        let host = format!("Log: Log file open, 12/06/26 23:50:30\r\n[0023.04] CoopLink: host: server opened on port 7778\r\n{EXCERPT}");
        let logs = game(&temp.0, &host);
        let native = logs.join(crate::paths::FOLDER);
        fs::write(native.join("WOTCCoopNative.log"), "load\r\n").unwrap();
        fs::write(native.join("start.txt"), "state=running\r\nunclean=0\r\nevent crash rva=x\r\n").unwrap();
        fs::write(native.join("crash-20261206-235959.dmp"), "MDMP").unwrap();
        fs::write(native.join("crash-20261205-120000.dmp"), "MDMP old").unwrap();
        fs::create_dir(logs.join("XCom-PC-CL469133-2026.12.06-23.59.58-Crash")).unwrap();
        fs::create_dir(logs.join("XCom-PC-CL469133-2026.12.05-11.00.00-Crash")).unwrap();
        let config = temp.0.join("XComGame").join("Config");
        for name in ["XComCoopGuest.ini", "XComModOptions.ini", "XComEngine.ini"] {
            fs::write(config.join(name), name).unwrap();
        }
        let notes = keep(&logs, "20990101-000000");
        let dir = temp.0.join("XComGame").join(FOLDER).join("20261206-235030");
        assert!(notes[0].contains("5 file(s), 1 guest log(s), 2 crash record(s)"), "{notes:?}");
        assert_eq!(fs::read_to_string(dir.join("Launch.log")).unwrap(), host);
        assert!(fs::read_to_string(dir.join("start.txt")).unwrap().contains("event crash rva=x"));
        assert!(dir.join("Config").join("XComCoopGuest.ini").exists() && dir.join("Config").join("XComModOptions.ini").exists());
        assert!(!dir.join("Config").join("XComEngine.ini").exists());
        assert!(dir.join("crash-20261206-235959.dmp").exists() && !native.join("crash-20261206-235959.dmp").exists());
        assert!(native.join("crash-20261205-120000.dmp").exists());
        assert!(dir.join("XCom-PC-CL469133-2026.12.06-23.59.58-Crash").is_dir());
        assert!(logs.join("XCom-PC-CL469133-2026.12.05-11.00.00-Crash").is_dir());
        let guest = fs::read_to_string(dir.join("guest-1-20261206-235054.log")).unwrap();
        assert_eq!(guest, scan(EXCERPT.as_bytes()).guests[0].text().0);
        // the next start of the same game's log keeps nothing twice
        assert!(keep(&logs, "20990101-000000")[0].contains("already holds the last game"));
    }

    #[test]
    fn a_game_with_no_coop_session_is_not_kept() {
        // break: keep every game, so single-player games push the co-op sessions out
        let temp = Temp::new("solo");
        let logs = game(&temp.0, "Log: Log file open, 12/06/26 23:50:30\r\n[0001.00] CoopNative: status coopnative 1\r\n");
        assert!(keep(&logs, "20990101-000000")[0].contains("no co-op session"));
        assert!(!temp.0.join("XComGame").join(FOLDER).exists());
    }

    #[test]
    fn a_start_that_keeps_nothing_says_why() {
        // every start says what it kept or why it kept nothing: no Launch.log (a first start, or a start after
        // something removed it), the archive off in the ini, no Logs folder. break: return no note for one of them
        let temp = Temp::new("why");
        let logs = temp.0.join("XComGame").join("Logs");
        fs::create_dir_all(&logs).unwrap();
        let launch = logs.join("Launch.log");
        assert_eq!(keep(&logs, "20990101-000000"), [format!("co-op logs: no {}: nothing kept", launch.display())]);
        assert_eq!(at_start(Some(&logs), true, "20990101-000000"), keep(&logs, "20990101-000000"));
        assert_eq!(at_start(Some(&logs), false, "20990101-000000"),
            ["co-op logs: off in WOTCCoopNative.ini (KeepLogs=0 or Enabled=0): nothing kept"]);
        assert_eq!(at_start(None, true, "20990101-000000"),
            ["co-op logs: no Logs folder (no Documents folder and no -nohomedir): nothing kept"]);
        assert!(!temp.0.join("XComGame").join(FOLDER).exists());
    }

    /// Gives its bytes, then fails every read
    struct Broken<'a>(&'a [u8]);

    impl std::io::Read for Broken<'_> {
        fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
            if self.0.is_empty() {
                return Err(std::io::Error::other("the disk went away"));
            }
            let n = buf.len().min(self.0.len());
            buf[..n].copy_from_slice(&self.0[..n]);
            self.0 = &self.0[n..];
            Ok(n)
        }
    }

    #[test]
    fn a_read_error_stops_the_scan_and_is_kept_with_what_came_before() {
        // break: take a read error for the end of the log
        let found = scan(BufReader::new(Broken(b"Log: Log file open, 12/06/26 23:50:30\r\nCoopLink: guest: playing as player 1\r\n")));
        assert!(found.coop && found.opened.as_deref() == Some("20261206-235030"));
        assert_eq!(found.error.as_deref(), Some("the disk went away"));
        assert_eq!(scan(EXCERPT.as_bytes()).error, None);
    }

    #[test]
    fn files_that_are_not_there_are_named() {
        // the lab removes start.txt before each start. break: skip a missing file with no note
        let temp = Temp::new("absent");
        let logs = game(&temp.0, "Log: Log file open, 12/06/26 23:50:30\r\nCoopLink: guest: playing as player 1\r\n");
        let native = logs.join(crate::paths::FOLDER);
        fs::write(native.join("WOTCCoopNative.log"), "load\r\n").unwrap();
        let notes = keep(&logs, "20990101-000000");
        assert!(notes[0].contains(": 2 file(s), 0 guest log(s)"), "{notes:?}");
        assert_eq!(notes[1], format!("co-op logs: not there, so not kept: {}", native.join("start.txt").display()));
    }

    #[test]
    fn the_newest_sessions_stay() {
        // break: delete the newest, or a folder the player made
        let temp = Temp::new("prune");
        let root = temp.0.join("XComGame").join(FOLDER);
        for day in 1..=KEEP {
            fs::create_dir_all(root.join(format!("202611{day:02}-120000"))).unwrap();
        }
        fs::create_dir_all(root.join("sent to Ann")).unwrap();
        let logs = game(&temp.0, "Log: Log file open, 12/06/26 23:50:30\r\nCoopLink: guest: playing as player 1\r\n");
        let notes = keep(&logs, "20990101-000000");
        assert!(notes[0].contains("1 older session(s) deleted"), "{notes:?}");
        assert!(!root.join("20261101-120000").exists());
        assert!(root.join("20261102-120000").exists() && root.join("20261206-235030").exists());
        assert!(root.join("sent to Ann").exists());
    }

    #[test]
    fn a_log_with_no_open_line_takes_the_fallback_name() {
        // break: a cut first line keeps nothing
        let temp = Temp::new("fallback");
        let logs = game(&temp.0, "[0016.36] CoopLink: guest: playing as player 1\r\n");
        keep(&logs, "20261209-101010");
        assert!(temp.0.join("XComGame").join(FOLDER).join("20261209-101010").join("Launch.log").exists());
    }
}
