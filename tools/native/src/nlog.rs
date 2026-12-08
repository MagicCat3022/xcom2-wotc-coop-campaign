//! The DLL's own log, <Logs>\WOTCCoopNative\WOTCCoopNative.log: one line per load, per pin finding, per crash. A log
//! past 1 MB at load moves to WOTCCoopNative.old.log.
use std::io::Write;
use std::path::PathBuf;
use std::sync::OnceLock;

const ROTATE_BYTES: u64 = 1 << 20;

static PATH: OnceLock<PathBuf> = OnceLock::new();

pub fn init(dir: &std::path::Path) {
    let path = dir.join("WOTCCoopNative.log");
    if std::fs::metadata(&path).is_ok_and(|m| m.len() > ROTATE_BYTES) {
        let _ = std::fs::rename(&path, dir.join("WOTCCoopNative.old.log"));
    }
    let _ = PATH.set(path);
}

/// Appends "<date> <time> <text>" (local time). Without a folder (init not run) the line is lost.
pub fn line(text: &str) {
    let Some(path) = PATH.get() else { return };
    if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
        let _ = f.write_all(format!("{} {text}\r\n", crate::win::local_time().stamp()).as_bytes());
    }
}
