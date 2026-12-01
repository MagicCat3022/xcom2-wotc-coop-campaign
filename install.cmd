@echo off
rem Installs WOTC Co-op Campaign: the WOTCCoopCampaign folder next to this file, or the newest release.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
pause
