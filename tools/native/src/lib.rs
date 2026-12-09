//! WOTCCoopNative.asi: the native part of the WOTC Co-op Campaign mod, for XCom2.exe of War of the Chosen.
//!
//! Players get it from install.ps1: Ultimate ASI Loader (UAL, as Binaries\Win64\dinput8.dll or any other host name it
//! takes) loads Binaries\Win64\scripts\WOTCCoopNative.asi and calls InitializeASI. Without UAL, DllMain starts it (an
//! older loader that only calls LoadLibrary). Either way the start runs once and does only what the loader lock allows,
//! so it may run before the engine starts: it reads its ini and start marker, pins the exe and swaps pointers. It
//! touches no engine object.
//!
//! At its start the DLL:
//! - reads WOTCCoopNative.ini beside itself (config.rs);
//! - with KeepLogs=1, keeps the game before it in <XComGame>\CoopLogs when that game took part in a co-op session
//!   (archive.rs), before the engine copies Launch.log to a backup and before this start writes its own files;
//! - reads and rewrites the start marker in <Logs>\WOTCCoopNative (marker.rs): two unclean exits in a row start safe
//!   mode, which patches nothing but the bridge;
//! - pins the exe by its PE header and checks the bytes at every site before it patches (pin.rs);
//! - swaps UXComEngine's Exec pointer to the bridge (bridge.rs), whatever the ini and safe mode say;
//! - with CrashRecord=1, puts its crash filter in place (crash.rs);
//! - on a pinned exe outside safe mode, puts the link's parts the ini turns on in place (link/): a NAK that waits,
//!   the resend timer, no ack for a packet it could not read, and the counts of "coopnative netstat";
//! - in a lab build (feature "lab"), starts the heap check and the net probe when the lab asks (lab/).
//! One line in <Logs>\WOTCCoopNative\WOTCCoopNative.log says what it did.
//!
//! Every function the game calls (DllMain, InitializeASI, the bridge, the crash filter, the lab's hooks) runs its body
//! inside `shield`: a panic is logged and the game's own path runs on, instead of the panic ending the game.
#![allow(non_snake_case)]

mod archive;
mod bridge;
mod config;
mod crash;
mod link;
mod marker;
mod nlog;
mod paths;
mod pin;
mod state;
mod win;
#[cfg(feature = "lab")]
mod lab;

use state::State;
use std::ffi::c_void;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{Mutex, MutexGuard, Once};

static START: Once = Once::new();
static STATE: Mutex<State> = Mutex::new(State {
    exe: None,
    safe: false,
    features: Vec::new(),
    marker: marker::Marker { running: false, unclean: 0, events: Vec::new() },
    marker_path: None,
});
static FIRST_CALL: Once = Once::new();

/// The DLL's state; a lock a panic left behind is taken over.
pub(crate) fn state() -> MutexGuard<'static, State> {
    STATE.lock().unwrap_or_else(|e| e.into_inner())
}

/// Runs f; a panic inside it is logged and yields None.
pub(crate) fn shield<R>(what: &str, f: impl FnOnce() -> R) -> Option<R> {
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(r) => Some(r),
        Err(_) => {
            let _ = catch_unwind(|| nlog::line(&format!("panic in {what}: the game's own code runs on")));
            None
        }
    }
}

pub(crate) unsafe fn write_pointer(slot: usize, value: usize) {
    if !win::write_pointer(slot, value) {
        nlog::line(&format!("could not write the pointer at {}", win::module_offset(slot)));
    }
}

/// The first bridge call (the game thread, the engine running): the crash filter is claimed again, in case a module
/// that started after the DLL took it.
pub(crate) fn first_bridge_call() {
    FIRST_CALL.call_once(|| {
        nlog::line(&format!("bridge: first call, thread {}", unsafe { win::GetCurrentThreadId() }));
        if state().features.contains(&"crash") {
            crash::claim();
        }
    });
}

/// The main module, read by RVA within its SizeOfImage.
struct Loaded {
    base: usize,
    size: usize,
}

impl pin::Image for Loaded {
    fn base(&self) -> usize {
        self.base
    }
    fn read(&self, rva: usize, out: &mut [u8]) -> bool {
        if rva.checked_add(out.len()).is_none_or(|end| end > self.size) {
            return false;
        }
        unsafe { std::ptr::copy_nonoverlapping((self.base + rva) as *const u8, out.as_mut_ptr(), out.len()) };
        true
    }
}

fn start() {
    std::panic::set_hook(Box::new(|info| nlog::line(&format!("panic: {info}"))));
    let module = win::module_at(start as fn() as usize);
    let (config, notes) = match win::module_path(module).map(|p| p.with_extension("ini")) {
        Some(ini) => match std::fs::read_to_string(&ini) {
            Ok(text) => config::parse(&text),
            Err(_) => (config::Config::default(), vec![format!("no {}: defaults", ini.display())]),
        },
        None => (config::Config::default(), vec!["no module path: defaults".into()]),
    };
    let exe = win::module_path(0);
    let logs = exe.as_deref().and_then(|e| paths::logs_dir(&win::command_line(), e, win::documents().as_deref()));
    let dir = logs.as_ref().map(|logs| logs.join(paths::FOLDER));
    // before nlog::init, which may move the DLL's log aside, and before the start marker is rewritten
    let kept = shield("the co-op log archive", || {
        archive::at_start(logs.as_deref(), config.keep_logs(), &win::local_time().file_stamp())
    })
    .unwrap_or_else(|| vec!["co-op logs: a panic stopped the archive".into()]);
    if let Some(dir) = &dir {
        let _ = std::fs::create_dir_all(dir);
        nlog::init(dir);
    }
    let marker_path = dir.as_ref().map(|d| d.join("start.txt"));
    let (marker, safe) = marker::Marker::at_start(marker_path.as_deref().and_then(state::read_marker));

    let base = win::main_module();
    let header = unsafe { pin::read_header(std::slice::from_raw_parts(base as *const u8, 0x400)) };
    let image = Loaded { base, size: header.map_or(0, |h| h.size_of_image as usize) };
    let pin = pin::decide(header, &image);
    let exe_name = pin.build.map(|b| b.name);
    if let Some(slot) = pin.bridge {
        unsafe { bridge::install(base + slot.rva) };
    }

    let mut features = Vec::new();
    if config.crash_record() {
        if let Some(dir) = &dir {
            crash::install(dir.clone(), exe_name.unwrap_or("unknown"), marker_path.clone());
            features.push("crash");
        }
    }
    if let Some(build) = pin.build.filter(|_| !safe) {
        features.extend(unsafe { link::install(base, &build.link, config.link()) });
    }
    #[cfg(feature = "lab")]
    features.extend(lab::start(exe_name.is_some() && !safe));

    nlog::line(&format!("WOTCCoopNative {} pid {}: exe {} ({}), bridge {}, safe mode {} (unclean exits {}), features {}",
        state::VERSION, unsafe { win::GetCurrentProcessId() },
        exe_name.unwrap_or("unknown"), header.map_or("no header".into(), |h| h.to_string()),
        if pin.bridge.is_some() { "on" } else { "off" }, if safe { "on" } else { "off" }, marker.unclean,
        if features.is_empty() { "none".to_string() } else { features.join(",") }));
    for note in notes.iter().chain(&pin.notes).chain(&kept) {
        nlog::line(note);
    }
    let mut s = state();
    *s = State { exe: exe_name, safe, features, marker, marker_path };
    s.save();
}

/// Ultimate ASI Loader calls this right after LoadLibrary, outside the loader lock.
#[no_mangle]
pub extern "C" fn InitializeASI() {
    START.call_once(|| {
        shield("the start", start);
    });
}

#[no_mangle]
pub extern "system" fn DllMain(_module: *mut c_void, reason: u32, reserved: *mut c_void) -> i32 {
    const PROCESS_ATTACH: u32 = 1;
    const PROCESS_DETACH: u32 = 0;
    match reason {
        // the start is safe under the loader lock, so it runs here too: UAL calls InitializeASI later, which then
        // finds it done; a loader that only calls LoadLibrary (the lab's injection, an older UAL) gets the same start
        PROCESS_ATTACH => START.call_once(|| {
            shield("the start", start);
        }),
        // the process exits (ExitProcess: the other threads are gone): a normal exit, so the marker reads clean. No
        // lock a dead thread may hold is waited for.
        PROCESS_DETACH if !reserved.is_null() => {
            shield("the exit", || {
                if let Ok(mut s) = STATE.try_lock() {
                    s.set_clean();
                }
                nlog::line("exit: the game ended normally");
            });
        }
        // FreeLibrary while the game runs on: the game's Exec goes back in its slot
        PROCESS_DETACH => {
            shield("the unload", || unsafe {
                link::uninstall();
                bridge::uninstall();
            });
        }
        _ => {}
    }
    1
}
