//! Where the DLL keeps its files: <Logs>\WOTCCoopNative, beside the game's Launch.log. The engine's Logs folder is
//! <game>\XComGame\Logs with -nohomedir (the lab), else Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs: the
//! engine (+0xc4750) tests NOHOMEDIR on the command line, asks SHGetFolderPath(CSIDL_PERSONAL) and appends "\My Games\"
//! and DefaultEngine.ini's MyDocumentsSubDirName ("XCOM2 War of the Chosen").
use std::path::{Path, PathBuf};

pub const MY_GAMES: &str = "XCOM2 War of the Chosen";
pub const FOLDER: &str = "WOTCCoopNative";

/// The command line holds -name or /name (case-insensitive) as a word of its own, as the engine's ParseParam reads it.
pub fn has_param(command_line: &str, name: &str) -> bool {
    command_line.split_whitespace().map(|w| w.trim_matches('"')).any(|w| {
        (w.starts_with('-') || w.starts_with('/')) && w[1..].eq_ignore_ascii_case(name)
    })
}

/// The engine's Logs folder for this command line, exe (<game>\Binaries\Win64\XCom2.exe) and Documents folder.
pub fn logs_dir(command_line: &str, exe: &Path, documents: Option<&Path>) -> Option<PathBuf> {
    if has_param(command_line, "nohomedir") {
        let game = exe.parent()?.parent()?.parent()?;
        return Some(game.join("XComGame").join("Logs"));
    }
    Some(documents?.join("My Games").join(MY_GAMES).join("XComGame").join("Logs"))
}

#[cfg(test)]
mod tests {
    use super::*;

    const EXE: &str = r"C:\Steam\steamapps\common\XCOM 2\XCom2-WarOfTheChosen\Binaries\Win64\XCom2.exe";

    #[test]
    fn nohomedir_puts_the_logs_in_the_game_folder() {
        // break: miss the flag in another case or after a quoted exe path
        let cmd = format!("\"{EXE}\" -allowconsole -NoHomeDir -windowed");
        assert_eq!(logs_dir(&cmd, Path::new(EXE), None),
            Some(PathBuf::from(r"C:\Steam\steamapps\common\XCOM 2\XCom2-WarOfTheChosen\XComGame\Logs")));
    }

    #[test]
    fn players_logs_are_under_my_games() {
        // break: a word that only holds "nohomedir" (a path) counts as the flag
        let docs = Path::new(r"D:\OneDrive\Documents");
        let cmd = format!("\"{EXE}\" -review -noRedScreens \"C:\\nohomedir\\x\"");
        assert_eq!(logs_dir(&cmd, Path::new(EXE), Some(docs)),
            Some(PathBuf::from(r"D:\OneDrive\Documents\My Games\XCOM2 War of the Chosen\XComGame\Logs")));
        assert_eq!(logs_dir("XCom2.exe", Path::new(EXE), None), None);
    }
}
