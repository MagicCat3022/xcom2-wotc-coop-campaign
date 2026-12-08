//! A stand-in for XCom2.exe in tests/offline/test_native.py: `host <dll> [dbghelp] [crash] -nohomedir` loads the DLL
//! as Ultimate ASI Loader does (LoadLibraryW, then its InitializeASI), then exits normally, or with "crash" writes to
//! address 8, an access violation no handler of its own catches. "dbghelp" loads dbghelp.dll first, as XCom2.exe
//! imports it. Windows shows no crash dialog (SetErrorMode).
#[link(name = "kernel32")]
extern "system" {
    fn LoadLibraryW(path: *const u16) -> usize;
    fn GetProcAddress(module: usize, name: *const u8) -> usize;
    fn SetErrorMode(mode: u32) -> u32;
}

fn wide(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    unsafe {
        // SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX
        SetErrorMode(0x1 | 0x2);
        if args.iter().any(|a| a == "dbghelp") {
            LoadLibraryW(wide("dbghelp.dll").as_ptr());
        }
        let module = LoadLibraryW(wide(&args[1]).as_ptr());
        assert!(module != 0, "LoadLibraryW({}) failed", args[1]);
        let init = GetProcAddress(module, b"InitializeASI\0".as_ptr());
        assert!(init != 0, "no InitializeASI export");
        let init: extern "C" fn() = std::mem::transmute(init);
        init();
        if args.iter().any(|a| a == "crash") {
            std::ptr::write_volatile(8usize as *mut u8, 1);
        }
    }
}
