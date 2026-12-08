//! What the DLL found at load and what the bridge answers from: the exe's row, safe mode, the features that are on,
//! and the start marker with its waiting events.
use crate::marker::{self, Marker};
use std::path::PathBuf;

pub const VERSION: &str = env!("CARGO_PKG_VERSION");
/// The protocol number after "coopnative" in every answer; a script that reads another number treats the DLL as absent.
pub const PROTOCOL: u32 = 1;

#[derive(Debug, Default)]
pub struct State {
    /// the row's name (pin.rs); None: unknown exe
    pub exe: Option<&'static str>,
    pub safe: bool,
    pub features: Vec<&'static str>,
    pub marker: Marker,
    /// start.txt; None: the marker lives in memory only (no Logs folder, or a test)
    pub marker_path: Option<PathBuf>,
}

impl State {
    /// `coopnative 1 version=0.3.0 exe=steam-8270065 safe=0 features=crash`
    pub fn status_line(&self) -> String {
        format!("coopnative {PROTOCOL} version={VERSION} exe={} safe={} features={}", self.exe.unwrap_or("unknown"),
            self.safe as u8, self.features.join(","))
    }

    /// The waiting events, oldest first; the marker keeps none after this.
    pub fn take_events(&mut self) -> Vec<String> {
        let events = std::mem::take(&mut self.marker.events);
        if !events.is_empty() {
            self.save();
        }
        events
    }

    pub fn set_clean(&mut self) {
        self.marker.set_clean();
        self.save();
    }

    pub fn set_running(&mut self) {
        self.marker.set_running();
        self.save();
    }

    /// Writes the marker: a new file moved over the old one, so a kill during the write leaves the old file whole.
    pub fn save(&self) {
        if let Some(path) = &self.marker_path {
            write_marker(path, &self.marker);
        }
    }
}

pub fn write_marker(path: &std::path::Path, marker: &Marker) {
    let next = path.with_extension("new");
    if std::fs::write(&next, marker::render(marker)).is_ok() && std::fs::rename(&next, path).is_err() {
        crate::nlog::line(&format!("start marker: could not replace {}", path.display()));
    }
}

pub fn read_marker(path: &std::path::Path) -> Option<Marker> {
    std::fs::read_to_string(path).ok().map(|text| marker::parse(&text))
}
