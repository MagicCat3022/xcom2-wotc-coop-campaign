//! The start marker, <Logs>\WOTCCoopNative\start.txt. The DLL writes `running` at load. It writes `clean` when the
//! game exits normally (DLL_PROCESS_DETACH at ExitProcess) and when the script reports the main menu
//! (`coopnative menu`), and `running` again when the script reports another map (`coopnative play`). A start that
//! finds `running` counts the exit before it as unclean (a crash, a kill, a hang ended by hand). Two unclean exits in a
//! row start the DLL in safe mode: no patch but the bridge, and `safe=1` in the status. A clean exit or a visit to the
//! main menu sets the count back to 0, so the start after a clean safe-mode run patches again.
//! The file also keeps native events (a crash record's line, the unclean count) until the script reads them with
//! `coopnative events`, so a game that crashes before the script asks loses none.

/// Unclean exits in a row that start the DLL in safe mode.
pub const SAFE_AFTER: u32 = 2;
/// Events the file keeps; the oldest go first.
pub const MAX_EVENTS: usize = 20;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Marker {
    pub running: bool,
    pub unclean: u32,
    pub events: Vec<String>,
}

pub fn parse(text: &str) -> Marker {
    let mut marker = Marker::default();
    for line in text.lines().map(str::trim).filter(|l| !l.is_empty()) {
        if let Some(state) = line.strip_prefix("state=") {
            marker.running = state == "running";
        } else if let Some(n) = line.strip_prefix("unclean=") {
            marker.unclean = n.parse().unwrap_or(0);
        } else if let Some(event) = line.strip_prefix("event ") {
            marker.events.push(event.to_string());
        }
    }
    marker
}

pub fn render(marker: &Marker) -> String {
    let mut text = format!("state={}\r\nunclean={}\r\n", if marker.running { "running" } else { "clean" }, marker.unclean);
    for event in &marker.events {
        text += &format!("event {event}\r\n");
    }
    text
}

impl Marker {
    /// The marker a new start writes over the one it found (None: no file), and whether this start runs in safe mode.
    pub fn at_start(found: Option<Marker>) -> (Marker, bool) {
        let found = found.unwrap_or_default();
        let unclean = if found.running { found.unclean.saturating_add(1) } else { 0 };
        let mut events = found.events;
        if found.running {
            events.push(format!("unclean exits={unclean}"));
        }
        let mut next = Marker { running: true, unclean, events };
        next.trim();
        (next, unclean >= SAFE_AFTER)
    }

    /// The main menu or a normal exit: this run ended nothing badly so far.
    pub fn set_clean(&mut self) {
        self.running = false;
        self.unclean = 0;
    }

    /// A map other than the main menu: an exit from here on without set_clean is unclean.
    pub fn set_running(&mut self) {
        self.running = true;
    }

    pub fn push_event(&mut self, event: String) {
        self.events.push(event);
        self.trim();
    }

    fn trim(&mut self) {
        if self.events.len() > MAX_EVENTS {
            self.events.drain(..self.events.len() - MAX_EVENTS);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn start(found: Option<&Marker>) -> (Marker, bool) {
        Marker::at_start(found.map(|m| parse(&render(m))))
    }

    #[test]
    fn two_unclean_exits_in_a_row_start_safe_mode() {
        // break: safe mode after the first unclean exit, or a count that a running start does not raise
        let (first, safe) = start(None);
        assert!(first.running && !safe);
        let (second, safe) = start(Some(&first));
        assert_eq!((second.unclean, safe), (1, false));
        let (third, safe) = start(Some(&second));
        assert_eq!((third.unclean, safe), (2, true));
        assert_eq!(third.events, ["unclean exits=1", "unclean exits=2"]);
    }

    #[test]
    fn a_clean_exit_or_the_main_menu_ends_the_count() {
        // break: set_clean keeps the count, so a later single crash still starts safe mode
        let (mut run, _) = start(Some(&Marker { running: true, unclean: 1, events: vec![] }));
        assert_eq!(run.unclean, 2);
        run.set_clean();
        let (next, safe) = start(Some(&run));
        assert_eq!((next.unclean, safe), (0, false));
        // the main menu, then a mission that crashes: one unclean exit, no safe mode
        let (mut run, _) = start(Some(&run));
        run.set_clean();
        run.set_running();
        let (next, safe) = start(Some(&run));
        assert_eq!((next.unclean, safe), (1, false));
    }

    #[test]
    fn events_wait_in_the_file_until_read_and_keep_the_newest() {
        // break: a start drops the events it found, or the trim keeps the oldest
        let mut run = Marker { running: true, unclean: 0, events: vec![] };
        run.push_event("crash rva=XCom2.exe+0x6d0695 code=0xc0000005 exe=steam-8270065 dump=crash-20261208-101010.dmp".into());
        let (next, _) = start(Some(&run));
        assert_eq!(next.events[0], run.events[0]);
        assert_eq!(next.events[1], "unclean exits=1");
        let mut full = next.clone();
        for i in 0..MAX_EVENTS {
            full.push_event(format!("e{i}"));
        }
        assert_eq!(full.events.len(), MAX_EVENTS);
        assert_eq!(full.events.last().map(String::as_str), Some("e19"));
    }

    #[test]
    fn a_broken_file_reads_as_clean() {
        // break: a cut file reads as running and pushes a player towards safe mode
        assert_eq!(parse("stat"), Marker::default());
        assert_eq!(parse("state=running\r\nunclean=x\r\n"), Marker { running: true, unclean: 0, events: vec![] });
    }
}
