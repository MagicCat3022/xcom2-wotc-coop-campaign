"""Keep the PC awake and unlocked while test copies run.

With a secure screen saver (ScreenSaverIsSecure), Windows locks the session after the screen saver's idle
time, and the game copies stop rendering and taking input. While a run holds the lab, a thread asks Windows to
keep the system and the display on, and taps F15 (a key no keyboard has) whenever the user has been idle for
COOP_KEEP_AWAKE_SECONDS (default 60). SetThreadExecutionState alone does not stop the screen saver; the key does.
COOP_KEEP_AWAKE=0 turns it off.

By hand: `uv run python -m coopkit.awake [minutes]` holds it until Ctrl+C or for the given minutes.
"""
import contextlib
import ctypes
import os
import sys
import threading
import time
from ctypes import wintypes as w

from coopkit.desktop import tap_key

_u32 = ctypes.WinDLL("user32", use_last_error=True)
_k32 = ctypes.WinDLL("kernel32", use_last_error=True)
_k32.SetThreadExecutionState.argtypes = [w.DWORD]
_k32.SetThreadExecutionState.restype = w.DWORD
_k32.GetTickCount.restype = w.DWORD

ES_CONTINUOUS, ES_SYSTEM_REQUIRED, ES_DISPLAY_REQUIRED = 0x80000000, 0x1, 0x2
VK_F15 = 0x7E


class _LastInput(ctypes.Structure):
    _fields_ = [("cbSize", w.UINT), ("dwTime", w.DWORD)]


def idle_seconds() -> float:
    """Seconds since the last keyboard or mouse input in this session, injected input included."""
    info = _LastInput(ctypes.sizeof(_LastInput), 0)
    _u32.GetLastInputInfo(ctypes.byref(info))
    return ((_k32.GetTickCount() - info.dwTime) & 0xFFFFFFFF) / 1000


def _hold(stop: threading.Event, interval: float) -> None:
    # the execution state belongs to the thread that set it
    _k32.SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)
    try:
        while not stop.wait(interval / 2):
            if idle_seconds() >= interval:
                tap_key(VK_F15)
    finally:
        _k32.SetThreadExecutionState(ES_CONTINUOUS)


@contextlib.contextmanager
def keep_awake():
    if os.environ.get("COOP_KEEP_AWAKE", "1") == "0":
        yield
        return
    stop = threading.Event()
    holder = threading.Thread(target=_hold, args=(stop, float(os.environ.get("COOP_KEEP_AWAKE_SECONDS", "60"))),
                              name="keep-awake", daemon=True)
    holder.start()
    try:
        yield
    finally:
        stop.set()
        holder.join()


if __name__ == "__main__":
    minutes = float(sys.argv[1]) if len(sys.argv) > 1 else None
    print(f"keeping the PC awake {'for ' + sys.argv[1] + ' min' if minutes else 'until Ctrl+C'}", flush=True)
    with keep_awake():
        try:
            time.sleep(minutes * 60) if minutes else threading.Event().wait()
        except KeyboardInterrupt:
            pass
