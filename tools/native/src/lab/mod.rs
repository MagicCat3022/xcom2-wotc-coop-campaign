//! The lab's diagnostics, in the lab build only (feature "lab"; tools/build_native.ps1 -Lab, coopkit.build.build_native):
//! the heap check (heap.rs) with COOPHOOK_HEAP=1 and the net probe (net.rs) with COOPHOOK_NET=1, both logging into
//! COOPHOOK_DIR (default %TEMP%\coophook). coopkit.game.start sets these for each copy it starts.
mod heap;
mod net;

pub use net::{packet_after, packet_before};

fn asked(name: &str) -> bool {
    std::env::var(name).as_deref() == Ok("1")
}

/// Starts what the environment asks for; allowed is false in safe mode and on an unknown exe. Returns the features
/// that are on.
pub fn start(allowed: bool) -> Vec<&'static str> {
    let (heap, net) = (asked("COOPHOOK_HEAP"), asked("COOPHOOK_NET"));
    if !heap && !net {
        return Vec::new();
    }
    if !allowed {
        crate::nlog::line("lab: heap check and net probe stay off (safe mode or an unknown exe)");
        return Vec::new();
    }
    let dir = std::env::var("COOPHOOK_DIR")
        .unwrap_or_else(|_| std::env::temp_dir().join("coophook").to_string_lossy().into_owned());
    let _ = std::fs::create_dir_all(&dir);
    let mut on = Vec::new();
    unsafe {
        if heap {
            heap::install(&dir);
            on.push("heap");
        }
        if net {
            net::install(&dir, crate::win::GetCurrentProcessId());
            on.push("netprobe");
        }
    }
    on
}
