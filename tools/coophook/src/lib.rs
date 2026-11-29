//! Double-free detector for XCom2.exe's tbbmalloc allocator, loaded into a running game (coopkit: Scenario.heap_check;
//! build: coopkit.build.build_heap_hook).
//!
//! DllMain patches the five tbbmalloc imports of the main module (scalable_malloc, scalable_free, scalable_realloc,
//! scalable_aligned_malloc, scalable_aligned_realloc). Every freed address goes into a set until the allocator hands
//! it out again. A free or realloc of an address already in the set is a double free: the hook logs it with the
//! thread's native stack to <COOPHOOK_DIR, default %TEMP%\coophook>\<pid>.log, raises exception E0C0DF01 for the first
//! COOPHOOK_RAISE (default 1) of them so an attached ProcDump writes a full dump (a vectored handler continues
//! execution afterwards), and drops the second free unless COOPHOOK_PASS=1 (then the allocator gets it, as without the
//! hook). Every 2^26 frees it logs a "stats" line.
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
static FOUND: AtomicU64 = AtomicU64::new(0);
static FREES: AtomicU64 = AtomicU64::new(0);
static PASS: AtomicBool = AtomicBool::new(false);
static RAISE: AtomicU64 = AtomicU64::new(1);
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
    format!("{name}+{:#x}", addr - module)
}

unsafe fn report(kind: &str, p: usize, n: usize) {
    let count = FOUND.fetch_add(1, Relaxed) + 1;
    let mut frames = [0usize; 62];
    let got = RtlCaptureStackBackTrace(1, 62, frames.as_mut_ptr(), std::ptr::null_mut()) as usize;
    let mut bytes = [0u8; 64];
    let mut read = 0usize;
    ReadProcessMemory(GetCurrentProcess(), p, bytes.as_mut_ptr(), 64, &mut read);
    let hex: String = bytes[..read].iter().map(|b| format!("{b:02x}")).collect();
    let wide: Vec<u16> = bytes[..read].chunks(2).map(|c| u16::from_le_bytes([c[0], *c.get(1).unwrap_or(&0)])).collect();
    let text: String = String::from_utf16_lossy(&wide).chars().map(|c| if c.is_control() { '.' } else { c }).collect();
    let mut s = format!(
        "{kind} #{count} t={} tid={} p={p:#x} n={n} frees={}\n  bytes {hex}\n  utf16 {text}\n",
        GetTickCount64(),
        GetCurrentThreadId(),
        FREES.load(Relaxed)
    );
    for f in &frames[..got] {
        s += &format!("  {}\n", module_of(*f));
    }
    log(&s);
    if count <= RAISE.load(Relaxed) {
        RaiseException(CODE, 0, 1, &p);
    }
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
    allocated(p);
    p
}

unsafe extern "C" fn h_aligned_malloc(n: usize, a: usize) -> *mut c_void {
    let p = real::<unsafe extern "C" fn(usize, usize) -> *mut c_void>(AMALLOC)(n, a);
    allocated(p);
    p
}

unsafe extern "C" fn h_free(p: *mut c_void) {
    let free = real::<unsafe extern "C" fn(*mut c_void)>(FREE);
    if p.is_null() {
        return free(p);
    }
    let frees = FREES.fetch_add(1, Relaxed) + 1;
    if frees & 0x3FF_FFFF == 0 {
        log(&format!("stats t={} frees={frees} found={}\n", GetTickCount64(), FOUND.load(Relaxed)));
    }
    let fresh = lock(p as usize).insert(p as usize);
    if !fresh {
        report("double free", p as usize, 0);
        if !PASS.load(Relaxed) {
            return;
        }
    }
    free(p)
}

// The allocator frees p when it moves the block (or n is 0); the shard lock is held across the call, so a thread
// that gets p from the allocator right away removes it from the set only after it went in.
unsafe fn realloc_with(p: *mut c_void, n: usize, call: impl FnOnce() -> *mut c_void) -> *mut c_void {
    if p.is_null() {
        let q = call();
        allocated(q);
        return q;
    }
    let mut set = lock(p as usize);
    let was_freed = set.remove(&(p as usize));
    let q = call();
    if q != p && !(q.is_null() && n > 0) {
        set.insert(p as usize);
    }
    drop(set);
    if was_freed {
        report("realloc of a freed block", p as usize, n);
    }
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

#[no_mangle]
pub extern "system" fn DllMain(_module: *mut c_void, reason: u32, _reserved: *mut c_void) -> i32 {
    if reason != 1 {
        return 1;
    }
    let dir = std::env::var("COOPHOOK_DIR")
        .unwrap_or_else(|_| std::env::temp_dir().join("coophook").to_string_lossy().into_owned());
    let _ = std::fs::create_dir_all(&dir);
    let _ = LOG.set(format!(r"{dir}\{}.log", unsafe { GetCurrentProcessId() }));
    PASS.store(std::env::var("COOPHOOK_PASS").map(|v| v == "1").unwrap_or(false), Relaxed);
    RAISE.store(std::env::var("COOPHOOK_RAISE").ok().and_then(|v| v.parse().ok()).unwrap_or(1), Relaxed);
    LazyLock::force(&FREED);
    unsafe {
        AddVectoredExceptionHandler(1, continue_ours);
        let done = patch();
        log(&format!(
            "coophook loaded t={} pid={} pass={} raise={} hooked={:?}\n",
            GetTickCount64(),
            GetCurrentProcessId(),
            PASS.load(Relaxed),
            RAISE.load(Relaxed),
            done
        ));
    }
    1
}
