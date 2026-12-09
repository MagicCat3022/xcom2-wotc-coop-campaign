//! WOTCCoopNative.ini beside the .asi: `Enabled=` and one switch per feature (`CrashRecord=`, `KeepLogs=`, the link's
//! `DelayedNak=`, `ResendTimer=`, `NoAckBadPacket=`, `NetStat=`). A missing file or key keeps the default (on). The
//! bridge stays with Enabled=0, so the mod can still read the status.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Config {
    /// 0: every feature off
    pub enabled: bool,
    /// a minidump and a log line when the game crashes (crash.rs)
    pub crash_record: bool,
    /// the last co-op game's logs, crash records and settings in CoopLogs at the next start (archive.rs)
    pub keep_logs: bool,
    /// the link (link/mod.rs): a NAK resends its packet's bunches only when their ack has not come 100 ms later
    pub delayed_nak: bool,
    /// the link: a bunch the partner has not acked for 1 s goes out again after the channel's open
    pub resend_timer: bool,
    /// the link: a packet the game could not read gets no ack, so the partner sends its bunches again
    pub no_ack_bad_packet: bool,
    /// the link: the counts of "coopnative netstat"
    pub net_stat: bool,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            enabled: true,
            crash_record: true,
            keep_logs: true,
            delayed_nak: true,
            resend_timer: true,
            no_ack_bad_packet: true,
            net_stat: true,
        }
    }
}

impl Config {
    pub fn crash_record(&self) -> bool {
        self.enabled && self.crash_record
    }

    pub fn keep_logs(&self) -> bool {
        self.enabled && self.keep_logs
    }

    /// The link's parts that are on (each also needs Enabled=1).
    pub fn link(&self) -> crate::link::Parts {
        crate::link::Parts {
            delayed_nak: self.enabled && self.delayed_nak,
            resend_timer: self.enabled && self.resend_timer,
            no_ack_bad_packet: self.enabled && self.no_ack_bad_packet,
            net_stat: self.enabled && self.net_stat,
        }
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
            "delayednak" => &mut config.delayed_nak,
            "resendtimer" => &mut config.resend_timer,
            "noackbadpacket" => &mut config.no_ack_bad_packet,
            "netstat" => &mut config.net_stat,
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
    fn each_link_part_has_its_own_switch_and_enabled_zero_turns_all_off() {
        // break: a link key sets another part's switch, or link() reads the switches without Enabled
        let (config, notes) = parse("DelayedNak=0\nNoAckBadPacket=off\n");
        assert!(notes.is_empty(), "{notes:?}");
        let parts = config.link();
        assert!(!parts.delayed_nak && parts.resend_timer && !parts.no_ack_bad_packet && parts.net_stat);
        let (config, _) = parse("Enabled=0\nResendTimer=1\nNetStat=1\n");
        assert_eq!(config.link(), crate::link::Parts::default());
    }

    #[test]
    fn a_bad_line_keeps_the_default_and_says_so() {
        // break: a value that is no switch turns the feature off
        let (config, notes) = parse("Enabled=maybe\nSpeed=2\nnoequals\n");
        assert_eq!(config, Config::default());
        assert_eq!(notes.len(), 3, "{notes:?}");
    }
}
