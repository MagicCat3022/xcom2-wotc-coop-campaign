//! Double-free detector for XCom2.exe's tbbmalloc allocator, in the lab build of WOTCCoopNative (feature "lab"), on
//! when the lab starts a copy with COOPHOOK_HEAP=1 (coopkit: Scenario.heap_check; build: coopkit.build.build_native).
//!
//! install patches the five tbbmalloc imports of the main module (scalable_malloc, scalable_free, scalable_realloc,
//! scalable_aligned_malloc, scalable_aligned_realloc). Every freed address goes into a set until the allocator hands
//! it out again. A free or realloc of an address already in the set is a double free: the hook logs it with the
//! thread's native stack to <COOPHOOK_DIR, default %TEMP%\coophook>\<pid>.log, raises exception E0C0DF01 unless
//! COOPHOOK_RAISE=0 so an attached ProcDump writes a full dump (a vectored handler continues execution afterwards),
//! and ends the process with exit code E0C0DF01. The allocator never gets the second free: tbbmalloc does not check
//! for one, and a block on its free list twice fails later in an unrelated place, or never. Every 2^26 frees the hook
//! logs a "stats" line.
//!
//! One double free does not end the game: the engine's own at exit (engine_exit_free). The hook logs it as "engine
//! exit double free", keeps it from the allocator, and lets the exit go on.
//!
//! The imports are patched by name, so the check works whenever the DLL starts: before the engine (UAL) or in a
//! running game (the lab's injection). Each hook calls the allocator also when its own bookkeeping panics.
use std::collections::HashSet;
use std::ffi::c_void;
use std::hash::{BuildHasherDefault, Hasher};
use std::io::Write;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::sync::{LazyLock, Mutex, OnceLock};

#[link(name = "kernel32")]
extern "system" {
    fn GetModuleHandleW(name: *const u16) -> usize;
    fn GetModuleHandleExW(flags: u32, addr: usize, out: *mut usize) -> i32;
    fn GetModuleFileNameW(module: usize, buf: *mut u16, n: u32) -> u32;
    fn VirtualProtect(addr: usize, size: usize, prot: u32, old: *mut u32) -> i32;
    fn RtlCaptureStackBackTrace(skip: u32, n: u32, frames: *mut usize, hash: *mut u32) -> u16;
    fn GetCurrentThreadId() -> u32;
    fn GetCurrentProcessId() -> u32;
    fn GetCurrentProcess() -> isize;
    fn ReadProcessMemory(proc: isize, addr: usize, buf: *mut u8, n: usize, read: *mut usize) -> i32;
    fn RaiseException(code: u32, flags: u32, nargs: u32, args: *const usize);
    fn AddVectoredExceptionHandler(first: u32, handler: unsafe extern "system" fn(*mut ExceptionPointers) -> i32) -> usize;
    fn GetTickCount64() -> u64;
    fn TerminateProcess(proc: isize, code: u32) -> i32;
}

#[repr(C)]
struct ExceptionRecord {
    code: u32,
}

#[repr(C)]
struct ExceptionPointers {
    record: *mut ExceptionRecord,
    context: *mut c_void,
}

const CODE: u32 = 0xE0C0_DF01;
const SHARDS: usize = 1024;

#[derive(Default)]
struct Mix(u64);
impl Hasher for Mix {
    fn finish(&self) -> u64 {
        self.0
    }
    fn write(&mut self, bytes: &[u8]) {
        for b in bytes {
            self.0 = (self.0 ^ *b as u64).wrapping_mul(0x100_0000_01b3);
        }
    }
    fn write_usize(&mut self, n: usize) {
        let mut x = n as u64;
        x ^= x >> 33;
        x = x.wrapping_mul(0xff51_afd7_ed55_8ccd);
        x ^= x >> 33;
        self.0 = x;
    }
}
type Set = HashSet<usize, BuildHasherDefault<Mix>>;

static FREED: LazyLock<Vec<Mutex<Set>>> = LazyLock::new(|| (0..SHARDS).map(|_| Mutex::new(Set::default())).collect());
static REAL: [AtomicUsize; 5] = [const { AtomicUsize::new(0) }; 5];
const MALLOC: usize = 0;
const FREE: usize = 1;
const REALLOC: usize = 2;
const AMALLOC: usize = 3;
const AREALLOC: usize = 4;
static FREES: AtomicU64 = AtomicU64::new(0);
static RAISE: AtomicBool = AtomicBool::new(true);
static LOG: OnceLock<String> = OnceLock::new();

fn shard(p: usize) -> &'static Mutex<Set> {
    let shards = &*FREED;
    &shards[((p >> 4) ^ (p >> 14)) % SHARDS]
}

fn lock(p: usize) -> std::sync::MutexGuard<'static, Set> {
    shard(p).lock().unwrap_or_else(|e| e.into_inner())
}

unsafe fn real<T: Copy>(i: usize) -> T {
    let f = REAL[i].load(Relaxed);
    std::mem::transmute_copy(&f)
}

fn log(line: &str) {
    if let Some(path) = LOG.get() {
        if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
            let _ = f.write_all(line.as_bytes());
        }
    }
}

fn module_of(addr: usize) -> String {
    let mut module = 0usize;
    // FROM_ADDRESS | UNCHANGED_REFCOUNT
    if unsafe { GetModuleHandleExW(0x4 | 0x2, addr, &mut module) } == 0 {
        return format!("{addr:#x}");
    }
    let mut buf = [0u16; 260];
    let n = unsafe { GetModuleFileNameW(module, buf.as_mut_ptr(), 260) } as usize;
    let path = String::from_utf16_lossy(&buf[..n]);
    let name = path.rsplit('\\').next().unwrap_or("?").to_string();
    format!("{name}+{:#x}", addr.wrapping_sub(module))
}

/// The thread's native stack from the caller of this function outwards, one "module+offset" per frame.
#[inline(never)]
unsafe fn stack() -> Vec<String> {
    let mut frames = [0usize; 62];
    let got = RtlCaptureStackBackTrace(1, 62, frames.as_mut_ptr(), std::ptr::null_mut()) as usize;
    frames[..got].iter().map(|f| module_of(*f)).collect()
}

/// The free of every X2EventManager's critical section (X2EventManager::BeginDestroy deletes it: the game's free at
/// XCom2.exe+0xb2d32 called from XCom2.exe+0xad5d54) inside UObject::StaticExit (XCom2.exe+0x178b8e), which destroys
/// every object at exit, class defaults included. An event manager built from the class default object, as each
/// network connection's mirror is, holds the default's section, so the engine frees that block once per such object
/// on every exit after a connection. No script reaches the pointer (CoopMirrorKeeper).
const SECTION_FREE: [&str; 2] = ["XCom2.exe+0xb2d32", "XCom2.exe+0xad5d54"];
const STATIC_EXIT: &str = "XCom2.exe+0x178b8e";

/// The stack (innermost frame first) is the engine's exit-time free of the event managers' shared critical section.
fn engine_exit_free(stack: &[String]) -> bool {
    stack
        .windows(2)
        .position(|w| w[0] == SECTION_FREE[0] && w[1] == SECTION_FREE[1])
        .is_some_and(|i| stack[i + 2..].iter().any(|f| f == STATIC_EXIT))
}

/// A report: its first line (kind, block, size of a realloc), the block's first 64 bytes, then the stack.
unsafe fn report(kind: &str, p: usize, n: usize, stack: &[String]) -> String {
    let mut bytes = [0u8; 64];
    let mut read = 0usize;
    ReadProcessMemory(GetCurrentProcess(), p, bytes.as_mut_ptr(), 64, &mut read);
    let hex: String = bytes[..read].iter().map(|b| format!("{b:02x}")).collect();
    let wide: Vec<u16> = bytes[..read].chunks(2).map(|c| u16::from_le_bytes([c[0], *c.get(1).unwrap_or(&0)])).collect();
    let text: String = String::from_utf16_lossy(&wide).chars().map(|c| if c.is_control() { '.' } else { c }).collect();
    let mut s = format!(
        "{kind} t={} tid={} p={p:#x} n={n} frees={}\n  bytes {hex}\n  utf16 {text}\n",
        GetTickCount64(),
        GetCurrentThreadId(),
        FREES.load(Relaxed)
    );
    for f in stack {
        s += &format!("  {f}\n");
    }
    s
}

/// Logs the report and ends the game: no code runs on after a block was freed twice.
unsafe fn fail(kind: &str, p: usize, n: usize, stack: &[String]) -> ! {
    log(&report(kind, p, n, stack));
    if RAISE.load(Relaxed) {
        RaiseException(CODE, 0, 1, &p);
    }
    // TerminateProcess, not ExitProcess: no DLL detach or exit handler runs on a heap in this state
    TerminateProcess(GetCurrentProcess(), CODE);
    std::process::abort()
}

unsafe extern "system" fn continue_ours(info: *mut ExceptionPointers) -> i32 {
    if (*(*info).record).code == CODE {
        -1 // EXCEPTION_CONTINUE_EXECUTION
    } else {
        0 // EXCEPTION_CONTINUE_SEARCH
    }
}

fn allocated(p: *mut c_void) {
    if !p.is_null() {
        lock(p as usize).remove(&(p as usize));
    }
}

unsafe extern "C" fn h_malloc(n: usize) -> *mut c_void {
    let p = real::<unsafe extern "C" fn(usize) -> *mut c_void>(MALLOC)(n);
    crate::shield("the heap check's malloc", || allocated(p));
    p
}

unsafe extern "C" fn h_aligned_malloc(n: usize, a: usize) -> *mut c_void {
    let p = real::<unsafe extern "C" fn(usize, usize) -> *mut c_void>(AMALLOC)(n, a);
    crate::shield("the heap check's aligned malloc", || allocated(p));
    p
}

unsafe extern "C" fn h_free(p: *mut c_void) {
    let free = real::<unsafe extern "C" fn(*mut c_void)>(FREE);
    if p.is_null() {
        return free(p);
    }
    // false: the engine's exit-time double free, kept from the allocator; a panic in the check frees as the game asked
    let pass = crate::shield("the heap check's free", || {
        let frees = FREES.fetch_add(1, Relaxed) + 1;
        if frees & 0x3FF_FFFF == 0 {
            log(&format!("stats t={} frees={frees}\n", GetTickCount64()));
        }
        if !lock(p as usize).insert(p as usize) {
            let stack = stack();
            if !engine_exit_free(&stack) {
                fail("double free", p as usize, 0, &stack);
            }
            log(&report("engine exit double free", p as usize, 0, &stack));
            return false;
        }
        true
    });
    if pass != Some(false) {
        free(p)
    }
}

// The allocator frees p when it moves the block (or n is 0); the shard lock is held across the call, so a thread
// that gets p from the allocator right away removes it from the set only after it went in. No shield: a retry after
// a panic would call the allocator twice. The body cannot panic: the set's operations end the process on a failed
// allocation (they do not unwind), and fail ends it on purpose.
unsafe fn realloc_with(p: *mut c_void, n: usize, call: impl FnOnce() -> *mut c_void) -> *mut c_void {
    if p.is_null() {
        let q = call();
        allocated(q);
        return q;
    }
    let mut set = lock(p as usize);
    if set.remove(&(p as usize)) {
        fail("realloc of a freed block", p as usize, n, &stack());
    }
    let q = call();
    if q != p && !(q.is_null() && n > 0) {
        set.insert(p as usize);
    }
    drop(set);
    if q != p {
        allocated(q);
    }
    q
}

unsafe extern "C" fn h_realloc(p: *mut c_void, n: usize) -> *mut c_void {
    realloc_with(p, n, || real::<unsafe extern "C" fn(*mut c_void, usize) -> *mut c_void>(REALLOC)(p, n))
}

unsafe extern "C" fn h_aligned_realloc(p: *mut c_void, n: usize, a: usize) -> *mut c_void {
    realloc_with(p, n, || real::<unsafe extern "C" fn(*mut c_void, usize, usize) -> *mut c_void>(AREALLOC)(p, n, a))
}

unsafe fn cstr(addr: usize) -> String {
    let mut out = String::new();
    let mut a = addr;
    while *(a as *const u8) != 0 && out.len() < 64 {
        out.push(*(a as *const u8) as char);
        a += 1;
    }
    out
}

unsafe fn patch() -> Vec<String> {
    let base = GetModuleHandleW(std::ptr::null());
    let nt = base + *((base + 0x3c) as *const u32) as usize;
    let imports = *((nt + 24 + 112 + 8) as *const u32) as usize;
    let mut found = Vec::new();
    let mut d = base + imports;
    while *((d + 12) as *const u32) != 0 {
        let name = cstr(base + *((d + 12) as *const u32) as usize);
        if name.eq_ignore_ascii_case("tbbmalloc.dll") {
            let names = base + *(d as *const u32) as usize;
            let slots = base + *((d + 16) as *const u32) as usize;
            let mut i = 0;
            loop {
                let entry = *((names + 8 * i) as *const u64);
                if entry == 0 {
                    break;
                }
                if entry >> 63 == 0 {
                    let func = cstr(base + entry as u32 as usize + 2);
                    let hook = match func.as_str() {
                        "scalable_malloc" => Some((MALLOC, h_malloc as *const () as usize)),
                        "scalable_free" => Some((FREE, h_free as *const () as usize)),
                        "scalable_realloc" => Some((REALLOC, h_realloc as *const () as usize)),
                        "scalable_aligned_malloc" => Some((AMALLOC, h_aligned_malloc as *const () as usize)),
                        "scalable_aligned_realloc" => Some((AREALLOC, h_aligned_realloc as *const () as usize)),
                        _ => None,
                    };
                    if let Some((index, hook)) = hook {
                        found.push((index, hook, slots + 8 * i, func));
                    }
                }
                i += 1;
            }
        }
        d += 20;
    }
    // free last: a block freed through the hook while the allocations still bypass it would stay in FREED after the
    // allocator hands it out again, and its next free would read as a double free
    found.sort_by_key(|&(index, ..)| index == FREE);
    let mut done = Vec::new();
    for (index, hook, slot, func) in found {
        REAL[index].store(*(slot as *const usize), Relaxed);
        let mut old = 0u32;
        VirtualProtect(slot, 8, 0x04, &mut old);
        *(slot as *mut usize) = hook;
        VirtualProtect(slot, 8, old, &mut old);
        done.push(func);
    }
    done
}

/// Patches the allocator imports; the log goes to <dir>\<pid>.log.
pub unsafe fn install(dir: &str) {
    let _ = LOG.set(format!(r"{dir}\{}.log", GetCurrentProcessId()));
    RAISE.store(std::env::var("COOPHOOK_RAISE").map_or(true, |v| v != "0"), Relaxed);
    LazyLock::force(&FREED);
    AddVectoredExceptionHandler(1, continue_ours);
    let done = patch();
    log(&format!(
        "coophook loaded t={} pid={} raise={} hooked={:?}\n",
        GetTickCount64(),
        GetCurrentProcessId(),
        RAISE.load(Relaxed),
        done
    ));
}

#[cfg(test)]
mod tests {
    use super::*;

    // data/heap-exit-A.log: run 20261129-203856-test_midsave[hostturn], the host's exit after its @quit
    const EXIT: &str = include_str!("../../../../tests/offline/data/heap-exit-A.log");
    // data/heap-doublefree-A.log: run 20261129-154936-test_soak2_heap, the garbage collector destroying a mirror
    // of a closed connection in the middle of the game
    const GC: &str = include_str!("../../../../tests/offline/data/heap-doublefree-A.log");

    /// The stack of the first report in a heap check's log.
    fn frames(log: &str) -> Vec<String> {
        log.lines()
            .skip_while(|l| !l.contains("double free"))
            .skip(1)
            .take_while(|l| l.starts_with("  "))
            .filter(|l| !l.starts_with("  bytes") && !l.starts_with("  utf16"))
            .map(|l| l.trim().to_string())
            .collect()
    }

    #[test]
    fn free_of_the_shared_section_in_static_exit_is_the_engine_exit_free() {
        // break: a wrong frame in SECTION_FREE or STATIC_EXIT
        assert!(engine_exit_free(&frames(EXIT)));
    }

    #[test]
    fn same_free_by_the_garbage_collector_still_ends_the_game() {
        // break: drop the StaticExit frame from the check
        assert!(!engine_exit_free(&frames(GC)));
    }

    #[test]
    fn another_free_inside_static_exit_still_ends_the_game() {
        // the exit stack without X2EventManager::BeginDestroy: a free StaticExit makes elsewhere. break: check the
        // game's free frame alone, not the BeginDestroy frame after it
        let stack: Vec<String> = frames(EXIT).into_iter().filter(|f| f != SECTION_FREE[1]).collect();
        assert!(!engine_exit_free(&stack));
    }
}
