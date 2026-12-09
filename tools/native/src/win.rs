//! The Windows calls the player build makes. Each one is safe under the loader lock (the DLL may start inside
//! DllMain): kernel32 and the registry, no window, no COM, no LoadLibrary.
use std::ffi::c_void;
use std::os::windows::ffi::OsStringExt;
use std::path::PathBuf;

#[repr(C)]
#[derive(Default)]
pub struct SystemTime {
    year: u16,
    month: u16,
    weekday: u16,
    day: u16,
    hour: u16,
    minute: u16,
    second: u16,
    ms: u16,
}

impl SystemTime {
    /// 2026-12-08 10:10:10.123
    pub fn stamp(&self) -> String {
        format!("{:04}-{:02}-{:02} {:02}:{:02}:{:02}.{:03}", self.year, self.month, self.day, self.hour, self.minute,
            self.second, self.ms)
    }

    /// 20261208-101010, for file names
    pub fn file_stamp(&self) -> String {
        format!("{:04}{:02}{:02}-{:02}{:02}{:02}", self.year, self.month, self.day, self.hour, self.minute, self.second)
    }
}

pub type Filter = unsafe extern "system" fn(*mut c_void) -> i32;

#[link(name = "kernel32")]
extern "system" {
    fn GetModuleHandleW(name: *const u16) -> usize;
    fn GetModuleHandleExW(flags: u32, addr: usize, out: *mut usize) -> i32;
    fn GetModuleFileNameW(module: usize, buf: *mut u16, n: u32) -> u32;
    fn GetProcAddress(module: usize, name: *const u8) -> usize;
    fn VirtualProtect(addr: usize, size: usize, prot: u32, old: *mut u32) -> i32;
    fn GetLocalTime(t: *mut SystemTime);
    fn GetCommandLineW() -> *const u16;
    fn ExpandEnvironmentStringsW(src: *const u16, dst: *mut u16, n: u32) -> u32;
    fn GetTickCount64() -> u64;
    fn FlushInstructionCache(process: isize, addr: usize, size: usize) -> i32;
    pub fn GetCurrentProcessId() -> u32;
    pub fn GetCurrentThreadId() -> u32;
    pub fn GetCurrentProcess() -> isize;
    pub fn SetUnhandledExceptionFilter(filter: Option<Filter>) -> Option<Filter>;
}

#[link(name = "advapi32")]
extern "system" {
    fn RegGetValueW(key: isize, sub: *const u16, value: *const u16, flags: u32, kind: *mut u32, data: *mut c_void,
        size: *mut u32) -> i32;
}

const HKEY_CURRENT_USER: isize = 0x8000_0001u32 as i32 as isize;
const RRF_RT_REG_SZ: u32 = 0x2;
const RRF_RT_REG_EXPAND_SZ: u32 = 0x4;
const RRF_NOEXPAND: u32 = 0x1000_0000;
const FROM_ADDRESS: u32 = 0x4;
const UNCHANGED_REFCOUNT: u32 = 0x2;
const PAGE_READWRITE: u32 = 0x04;
const PAGE_EXECUTE_READWRITE: u32 = 0x40;

pub fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

pub fn local_time() -> SystemTime {
    let mut t = SystemTime::default();
    unsafe { GetLocalTime(&mut t) };
    t
}

/// Milliseconds since Windows started.
pub fn tick_ms() -> u64 {
    unsafe { GetTickCount64() }
}

/// The main module's base address (XCom2.exe).
pub fn main_module() -> usize {
    unsafe { GetModuleHandleW(std::ptr::null()) }
}

pub fn module_by_name(name: &str) -> usize {
    unsafe { GetModuleHandleW(wide(name).as_ptr()) }
}

pub fn proc_address(module: usize, name: &str) -> usize {
    let name: Vec<u8> = name.bytes().chain(std::iter::once(0)).collect();
    if module == 0 { 0 } else { unsafe { GetProcAddress(module, name.as_ptr()) } }
}

/// The module that holds addr, without a reference count (0: none).
pub fn module_at(addr: usize) -> usize {
    let mut module = 0usize;
    if unsafe { GetModuleHandleExW(FROM_ADDRESS | UNCHANGED_REFCOUNT, addr, &mut module) } == 0 {
        return 0;
    }
    module
}

pub fn module_path(module: usize) -> Option<PathBuf> {
    let mut buf = vec![0u16; 1024];
    let n = unsafe { GetModuleFileNameW(module, buf.as_mut_ptr(), buf.len() as u32) } as usize;
    (n > 0 && n < buf.len()).then(|| PathBuf::from(std::ffi::OsString::from_wide(&buf[..n])))
}

/// "XCom2.exe+0x6d0695" for an address inside a module, else the address.
pub fn module_offset(addr: usize) -> String {
    let module = module_at(addr);
    match module_path(module).filter(|_| module != 0) {
        Some(path) => format!("{}+{:#x}", path.file_name().map_or("?".into(), |n| n.to_string_lossy()),
            addr.wrapping_sub(module)),
        None => format!("{addr:#x}"),
    }
}

pub fn command_line() -> String {
    unsafe {
        let p = GetCommandLineW();
        if p.is_null() {
            return String::new();
        }
        let mut len = 0;
        while *p.add(len) != 0 {
            len += 1;
        }
        String::from_utf16_lossy(std::slice::from_raw_parts(p, len))
    }
}

/// The user's Documents folder as Windows records it (HKCU ...\Explorer\User Shell Folders\Personal, which a OneDrive
/// or other move of the folder changes): the value SHGetFolderPath(CSIDL_PERSONAL) returns, read without shell32,
/// which the loader lock forbids. Falls back to %USERPROFILE%\Documents.
pub fn documents() -> Option<PathBuf> {
    let read = || -> Option<PathBuf> {
        let sub = wide(r"Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders");
        let value = wide("Personal");
        let mut buf = vec![0u16; 1024];
        let mut size = (buf.len() * 2) as u32;
        let flags = RRF_RT_REG_SZ | RRF_RT_REG_EXPAND_SZ | RRF_NOEXPAND;
        let status = unsafe {
            RegGetValueW(HKEY_CURRENT_USER, sub.as_ptr(), value.as_ptr(), flags, std::ptr::null_mut(),
                buf.as_mut_ptr().cast(), &mut size)
        };
        if status != 0 {
            return None;
        }
        let mut out = vec![0u16; 1024];
        let n = unsafe { ExpandEnvironmentStringsW(buf.as_ptr(), out.as_mut_ptr(), out.len() as u32) } as usize;
        (n > 1 && n <= out.len()).then(|| PathBuf::from(std::ffi::OsString::from_wide(&out[..n - 1])))
    };
    read().or_else(|| std::env::var_os("USERPROFILE").map(|p| PathBuf::from(p).join("Documents")))
}

/// Writes one pointer into read-only memory (a vtable slot), as one aligned 8-byte store.
pub unsafe fn write_pointer(slot: usize, value: usize) -> bool {
    let mut old = 0u32;
    if VirtualProtect(slot, 8, PAGE_READWRITE, &mut old) == 0 {
        return false;
    }
    std::ptr::write_volatile(slot as *mut usize, value);
    VirtualProtect(slot, 8, old, &mut old);
    true
}

/// Writes bytes into code (a call's or a jump's target, a cave in padding) and flushes the instruction cache.
pub unsafe fn write_code(at: usize, bytes: &[u8]) -> bool {
    let mut old = 0u32;
    if VirtualProtect(at, bytes.len(), PAGE_EXECUTE_READWRITE, &mut old) == 0 {
        return false;
    }
    std::ptr::copy_nonoverlapping(bytes.as_ptr(), at as *mut u8, bytes.len());
    VirtualProtect(at, bytes.len(), old, &mut old);
    FlushInstructionCache(GetCurrentProcess(), at, bytes.len());
    true
}
