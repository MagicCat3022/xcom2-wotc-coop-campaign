@echo off
rem Installs WOTC Co-op Campaign: the release files next to this file (the mod, the native DLL and its loader), or the newest release.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
pause
