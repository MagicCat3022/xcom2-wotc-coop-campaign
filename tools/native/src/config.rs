//! WOTCCoopNative.ini beside the .asi: `Enabled=` and one switch per feature (`CrashRecord=`, `KeepLogs=`). A missing
//! file or key keeps the default (on). The bridge stays with Enabled=0, so the mod can still read the status.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Config {
    /// 0: every feature off
    pub enabled: bool,
    /// a minidump and a log line when the game crashes (crash.rs)
    pub crash_record: bool,
    /// the last co-op game's logs, crash records and settings in CoopLogs at the next start (archive.rs)
    pub keep_logs: bool,
}

impl Default for Config {
    fn default() -> Self {
        Config { enabled: true, crash_record: true, keep_logs: true }
    }
}

impl Config {
    pub fn crash_record(&self) -> bool {
        self.enabled && self.crash_record
    }

    pub fn keep_logs(&self) -> bool {
        self.enabled && self.keep_logs
    }
}

/// The settings in an ini's text, and one note per line it could not use.
pub fn parse(text: &str) -> (Config, Vec<String>) {
    let mut config = Config::default();
    let mut notes = Vec::new();
    for (n, raw) in text.lines().enumerate() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with(';') || line.starts_with('#') || line.starts_with('[') {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            notes.push(format!("ini line {}: no '=' in \"{line}\"", n + 1));
            continue;
        };
        let target = match key.trim().to_ascii_lowercase().as_str() {
            "enabled" => &mut config.enabled,
            "crashrecord" => &mut config.crash_record,
            "keeplogs" => &mut config.keep_logs,
            other => {
                notes.push(format!("ini line {}: unknown key \"{other}\"", n + 1));
                continue;
            }
        };
        match value.trim().to_ascii_lowercase().as_str() {
            "1" | "true" | "yes" | "on" => *target = true,
            "0" | "false" | "no" | "off" => *target = false,
            other => notes.push(format!("ini line {}: \"{other}\" is no switch value (1 or 0)", n + 1)),
        }
    }
    (config, notes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shipped_ini_holds_the_defaults() {
        // break: the shipped file turns a feature off, or names a key parse does not know
        let (config, notes) = parse(include_str!("../WOTCCoopNative.ini"));
        assert_eq!(config, Config::default());
        assert!(notes.is_empty(), "{notes:?}");
    }

    #[test]
    fn enabled_zero_turns_the_crash_record_and_the_log_archive_off() {
        // break: crash_record() or keep_logs() reads only its own switch
        let (config, _) = parse("[WOTCCoopNative]\nEnabled=0\nCrashRecord=1\nKeepLogs=1\n");
        assert!(!config.crash_record() && !config.keep_logs());
        let (config, _) = parse("KeepLogs=0\n");
        assert!(config.crash_record() && !config.keep_logs());
        let (config, _) = parse("CrashRecord = False\n");
        assert!(config.enabled && !config.crash_record());
    }

    #[test]
    fn a_bad_line_keeps_the_default_and_says_so() {
        // break: a value that is no switch turns the feature off
        let (config, notes) = parse("Enabled=maybe\nSpeed=2\nnoequals\n");
        assert_eq!(config, Config::default());
        assert_eq!(notes.len(), 3, "{notes:?}");
    }
}
