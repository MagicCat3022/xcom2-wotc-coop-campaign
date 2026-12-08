"""Keep test copies out of the way: muted, on their own monitor, never holding the keyboard focus.

A copy's window goes to its quadrant of the work area of COOP_MONITOR (a monitor index; default: the first
monitor that is not the primary one, else the primary). Muting uses the copy's Windows audio session, so the
game's sound engine runs as in normal play. The game takes the focus at start and at map loads, whatever the
launch flags say; the watcher hands it back unless the mouse cursor is on that copy's window, or
COOP_FOCUS_HANDBACK=0. Best effort: an Alt+Tab into a copy with the cursor elsewhere is handed back too.
"""
import ctypes
import os
import threading
import time
from ctypes import wintypes as w

import psutil

_u32 = ctypes.WinDLL("user32", use_last_error=True)
_u32.GetForegroundWindow.restype = w.HWND
_u32.GetWindowThreadProcessId.argtypes = [w.HWND, ctypes.POINTER(w.DWORD)]
_u32.IsWindowVisible.argtypes = [w.HWND]
_u32.GetWindowRect.argtypes = [w.HWND, ctypes.POINTER(w.RECT)]
_u32.SetWindowPos.argtypes = [w.HWND, w.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, w.UINT]
_u32.SetForegroundWindow.argtypes = [w.HWND]
_u32.PostMessageW.argtypes = [w.HWND, w.UINT, w.WPARAM, w.LPARAM]
_u32.MapVirtualKeyW.argtypes = [w.UINT, w.UINT]

SWP_NOSIZE, SWP_NOZORDER, SWP_NOACTIVATE = 0x1, 0x4, 0x10
VK_UNASSIGNED = 0x88
WM_KEYDOWN, WM_KEYUP = 0x100, 0x101
KEYS = {"escape": 0x1B, "space": 0x20, "enter": 0x0D}

_ENUM_WINDOWS = ctypes.WINFUNCTYPE(w.BOOL, w.HWND, w.LPARAM)
_ENUM_MONITORS = ctypes.WINFUNCTYPE(w.BOOL, w.HMONITOR, w.HDC, ctypes.POINTER(w.RECT), w.LPARAM)


class _KeyInput(ctypes.Structure):
    _fields_ = [("wVk", w.WORD), ("wScan", w.WORD), ("dwFlags", w.DWORD), ("time", w.DWORD),
                ("dwExtraInfo", ctypes.c_size_t)]


class _Input(ctypes.Structure):
    # INPUT's union is as large as MOUSEINPUT: 32 bytes on x64
    _fields_ = [("type", w.DWORD), ("ki", _KeyInput), ("_pad", ctypes.c_byte * 8)]


def tap_key(vk: int) -> None:
    """Sends a key press and release to whichever window holds the focus."""
    keys = (_Input * 2)(_Input(1, _KeyInput(vk, 0, 0, 0, 0)), _Input(1, _KeyInput(vk, 0, 2, 0, 0)))
    _u32.SendInput(2, keys, ctypes.sizeof(_Input))


def _give_focus(game, home) -> None:
    """Windows lets the process that sent the last input move the focus, so first send a key no keyboard has.
    SendInput goes to whichever window holds the focus: a switch by the user between the check and the call
    hands that window the key, which apps ignore."""
    if _u32.GetForegroundWindow() != game:
        return
    tap_key(VK_UNASSIGNED)
    _u32.SetForegroundWindow(home)


class _MonitorInfo(ctypes.Structure):
    _fields_ = [("cbSize", w.DWORD), ("rcMonitor", w.RECT), ("rcWork", w.RECT), ("dwFlags", w.DWORD)]


def work_area() -> tuple[int, int, int, int]:
    """(left, top, width, height) of the monitor the copies go to."""
    monitors = []

    def collect(hmon, _hdc, _rect, _data):
        info = _MonitorInfo(cbSize=ctypes.sizeof(_MonitorInfo))
        _u32.GetMonitorInfoW(hmon, ctypes.byref(info))
        r = info.rcWork
        monitors.append(((r.left, r.top, r.right - r.left, r.bottom - r.top), bool(info.dwFlags & 1)))
        return True

    _u32.EnumDisplayMonitors(None, None, _ENUM_MONITORS(collect), 0)
    if os.environ.get("COOP_MONITOR"):
        return monitors[int(os.environ["COOP_MONITOR"])][0]
    return next((area for area, primary in monitors if not primary), monitors[0][0])


def _windows_of(pid: int) -> list[int]:
    found = []

    def check(hwnd, _):
        owner = w.DWORD()
        _u32.GetWindowThreadProcessId(hwnd, ctypes.byref(owner))
        if owner.value == pid and _u32.IsWindowVisible(hwnd):
            found.append(hwnd)
        return True

    _u32.EnumWindows(_ENUM_WINDOWS(check), 0)
    return found


def post_key(pid: int, key: str) -> int:
    """Posts a press and release of `key` (a name of KEYS) to each visible window of the process, in the background:
    the focus and the user's own keys stay where they are. Returns the number of windows it went to."""
    vk = KEYS[key]
    scan = _u32.MapVirtualKeyW(vk, 0) << 16
    windows = _windows_of(pid)
    for hwnd in windows:
        _u32.PostMessageW(hwnd, WM_KEYDOWN, vk, scan | 1)
        _u32.PostMessageW(hwnd, WM_KEYUP, vk, scan | 1 | 0xC0000000)
    return len(windows)


def _mute(pid: int) -> None:
    """Mute every audio session of the copy. The game can open a new session after a map load or a device change,
    and a new session starts unmuted, so this runs for the copy's whole life."""
    from pycaw.pycaw import AudioUtilities

    for session in AudioUtilities.GetAllSessions():
        if session.ProcessId == pid and not session.SimpleAudioVolume.GetMute():
            session.SimpleAudioVolume.SetMute(1, None)


# the last foreground window that is not a test copy's: where the focus goes back to
_home = {"hwnd": None}


def _owner(hwnd) -> int:
    pid = w.DWORD()
    _u32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    return pid.value


def _is_copy(pid: int) -> bool:
    try:
        return psutil.Process(pid).name().lower() == "xcom2.exe"
    except psutil.Error:
        return False


def _tame(pid: int, slot: int) -> None:
    import comtypes

    comtypes.CoInitialize()
    try:
        left, top, width, height = work_area()
        handback = os.environ.get("COOP_FOCUS_HANDBACK", "1") != "0"
        x, y = left + (slot % 2) * width // 2, top + (slot // 2) * height // 2
        polls = 0
        previous = None
        while psutil.pid_exists(pid):
            front = _u32.GetForegroundWindow()
            if front and not _is_copy(_owner(front)):
                _home["hwnd"] = front
            for hwnd in _windows_of(pid):
                rect = w.RECT()
                _u32.GetWindowRect(hwnd, ctypes.byref(rect))
                if (rect.left, rect.top) != (x, y):
                    _u32.SetWindowPos(hwnd, None, x, y, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE)
                cursor = w.POINT()
                _u32.GetCursorPos(ctypes.byref(cursor))
                clicked = rect.left <= cursor.x < rect.right and rect.top <= cursor.y < rect.bottom
                # a copy the user clicked keeps the focus
                if handback and front == hwnd and front != previous and not clicked and _home["hwnd"]:
                    _give_focus(hwnd, _home["hwnd"])
            previous = front
            if polls % 4 == 0:
                _mute(pid)
            polls += 1
            time.sleep(0.25)
    finally:
        comtypes.CoUninitialize()


def tame(pid: int, slot: int) -> None:
    """Until the copy exits: keep it muted, keep its window in quadrant `slot` (0-3), hand back the focus."""
    front = _u32.GetForegroundWindow()
    if front and not _is_copy(_owner(front)):
        _home["hwnd"] = front
    threading.Thread(target=_tame, args=(pid, slot), daemon=True).start()
