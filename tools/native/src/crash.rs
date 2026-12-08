//! The crash record. An unhandled exception filter writes a minidump through the game's own dbghelp.dll (XCom2.exe
//! imports MiniDumpWriteDump from it, so it is loaded from Binaries\Win64 before the DLL starts), a log line with the
//! faulting address as module+offset and the exe's row, and an event the next start reports to script
//! (`crash rva=XCom2.exe+0x6d0695 code=0xc0000005 exe=steam-8270065 dump=crash-20261208-101010.dmp`).
//! The filter then calls the filter it replaced, or lets Windows go on (Windows Error Reporting, the lab's
//! LocalDumps). XCom2.exe itself calls SetUnhandledExceptionFilter only in the C runtime's fast-fail paths
//! (+0x10a3b37, +0x10a4ba9), which clear every filter before they raise. Crashes the engine catches itself (its
//! game-thread guard writes XComGame\Logs\XCom-*-Crash) never reach the filter.
use crate::win;
use std::ffi::c_void;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering::Relaxed};
use std::sync::OnceLock;

#[repr(C)]
struct ExceptionRecord {
    code: u32,
    flags: u32,
    record: *mut ExceptionRecord,
    address: usize,
}

#[repr(C)]
struct ExceptionPointers {
    record: *mut ExceptionRecord,
    context: *mut c_void,
}

// dbghelp.h packs MINIDUMP_EXCEPTION_INFORMATION to 4 bytes
#[repr(C, packed(4))]
struct MinidumpExceptionInformation {
    thread_id: u32,
    pointers: *mut ExceptionPointers,
    client_pointers: i32,
}

type WriteDump = unsafe extern "system" fn(isize, u32, isize, u32, *const MinidumpExceptionInformation, *const c_void,
    *const c_void) -> i32;

/// MiniDumpWithDataSegs (the modules' globals: GWorld, GEngine), MiniDumpWithUnloadedModules,
/// MiniDumpWithIndirectlyReferencedMemory (what the stacks point at), MiniDumpWithThreadInfo
const DUMP_KIND: u32 = 0x1 | 0x20 | 0x40 | 0x1000;
/// Dumps a start keeps; older ones go
pub const KEEP_DUMPS: usize = 3;
const CONTINUE_SEARCH: i32 = 0;

struct Setup {
    dir: PathBuf,
    exe: &'static str,
    marker: Option<PathBuf>,
}

static SETUP: OnceLock<Setup> = OnceLock::new();
static PREVIOUS: AtomicUsize = AtomicUsize::new(0);
static WRITE_DUMP: AtomicUsize = AtomicUsize::new(0);
static INSIDE: AtomicBool = AtomicBool::new(false);

/// The event line a crash leaves for the next start.
pub fn event(at: &str, code: u32, exe: &str, dump: Option<&str>) -> String {
    format!("crash rva={at} code={code:#010x} exe={exe} dump={}", dump.unwrap_or("none"))
}

/// The dump files to delete so that `keep` stay: the oldest by name (crash-<yyyymmdd-hhmmss>.dmp sorts by time).
pub fn dumps_to_delete(mut names: Vec<String>, keep: usize) -> Vec<String> {
    names.retain(|n| n.starts_with("crash-") && n.ends_with(".dmp"));
    names.sort();
    let extra = names.len().saturating_sub(keep);
    names.truncate(extra);
    names
}

pub fn install(dir: PathBuf, exe: &'static str, marker: Option<PathBuf>) {
    if let Ok(entries) = std::fs::read_dir(&dir) {
        let names = entries.filter_map(|e| e.ok()?.file_name().into_string().ok()).collect();
        for name in dumps_to_delete(names, KEEP_DUMPS) {
            let _ = std::fs::remove_file(dir.join(name));
        }
    }
    let _ = SETUP.set(Setup { dir, exe, marker });
    find_writer();
    claim();
}

/// MiniDumpWriteDump of the dbghelp.dll the game loaded.
fn find_writer() {
    if WRITE_DUMP.load(Relaxed) == 0 {
        WRITE_DUMP.store(win::proc_address(win::module_by_name("dbghelp.dll"), "MiniDumpWriteDump"), Relaxed);
    }
}

/// Puts the filter in place, the one it replaces kept for the chain. The first bridge call runs it again, in case a
/// module that started after the DLL took the filter.
pub fn claim() {
    if SETUP.get().is_none() {
        return;
    }
    find_writer();
    let previous = unsafe { win::SetUnhandledExceptionFilter(Some(filter)) };
    let previous = previous.map_or(0, |f| f as usize);
    if previous != filter as win::Filter as usize {
        PREVIOUS.store(previous, Relaxed);
        if previous != 0 {
            crate::nlog::line(&format!("crash record: chained to the filter at {}", win::module_offset(previous)));
        }
    }
}

unsafe extern "system" fn filter(info: *mut c_void) -> i32 {
    // a filter that chains back to this one ends here
    if INSIDE.swap(true, Relaxed) {
        return CONTINUE_SEARCH;
    }
    crate::shield("the crash record", || record(info as *mut ExceptionPointers));
    let previous = PREVIOUS.load(Relaxed);
    let result = if previous != 0 {
        let previous: win::Filter = std::mem::transmute(previous);
        previous(info)
    } else {
        CONTINUE_SEARCH
    };
    INSIDE.store(false, Relaxed);
    result
}

unsafe fn record(info: *mut ExceptionPointers) {
    let Some(setup) = SETUP.get() else { return };
    let record = if info.is_null() { std::ptr::null_mut() } else { (*info).record };
    let (code, address) = if record.is_null() { (0, 0) } else { ((*record).code, (*record).address) };
    let at = win::module_offset(address);
    let name = format!("crash-{}.dmp", win::local_time().file_stamp());
    let dump = write_dump(&setup.dir.join(&name), info);
    let written = dump.is_ok().then_some(name.as_str());
    crate::nlog::line(&format!("crash: rva={at} code={code:#010x} thread={} exe={} dump={}", win::GetCurrentThreadId(),
        setup.exe, match &dump {
            Ok(()) => setup.dir.join(&name).display().to_string(),
            Err(why) => format!("none ({why})"),
        }));
    if let Some(path) = &setup.marker {
        let mut marker = crate::state::read_marker(path).unwrap_or_default();
        marker.push_event(event(&at, code, setup.exe, written));
        crate::state::write_marker(path, &marker);
    }
}

unsafe fn write_dump(path: &std::path::Path, info: *mut ExceptionPointers) -> Result<(), String> {
    use std::os::windows::io::AsRawHandle;
    let writer = WRITE_DUMP.load(Relaxed);
    if writer == 0 {
        return Err("dbghelp.dll has no MiniDumpWriteDump in this process".into());
    }
    let file = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let exception = MinidumpExceptionInformation { thread_id: win::GetCurrentThreadId(), pointers: info, client_pointers: 0 };
    let writer: WriteDump = std::mem::transmute(writer);
    let ok = writer(win::GetCurrentProcess(), win::GetCurrentProcessId(), file.as_raw_handle() as isize, DUMP_KIND,
        if info.is_null() { std::ptr::null() } else { &exception }, std::ptr::null(), std::ptr::null());
    if ok == 0 {
        drop(file);
        let _ = std::fs::remove_file(path);
        return Err(format!("MiniDumpWriteDump failed: {}", std::io::Error::last_os_error()));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn event_names_the_address_the_exe_and_the_dump() {
        // break: another field name, or the code not as 8 hex digits
        assert_eq!(event("XCom2.exe+0x6d0695", 0xc000_0005, "steam-8270065", Some("crash-20261208-101010.dmp")),
            "crash rva=XCom2.exe+0x6d0695 code=0xc0000005 exe=steam-8270065 dump=crash-20261208-101010.dmp");
        assert!(event("0x1234", 0x80000003, "unknown", None).ends_with("dump=none"));
    }

    #[test]
    fn only_the_newest_dumps_stay() {
        // break: delete the newest, or a file that is no crash dump
        let names = ["crash-20261208-101010.dmp", "start.txt", "crash-20261101-000000.dmp", "crash-20261207-235959.dmp",
            "crash-20261205-120000.dmp", "WOTCCoopNative.log"].map(String::from).to_vec();
        assert_eq!(dumps_to_delete(names, 3), ["crash-20261101-000000.dmp"]);
        assert!(dumps_to_delete(vec!["crash-1.dmp".into()], 3).is_empty());
    }
}
