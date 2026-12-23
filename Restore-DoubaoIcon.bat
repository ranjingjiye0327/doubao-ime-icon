@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Restore-DoubaoIcon.ps1" -KeepWindowOpen
exit /b %errorlevel%
