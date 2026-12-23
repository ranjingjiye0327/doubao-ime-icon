@echo off
setlocal
set "IMG=%~1"
if "%IMG%"=="" (
  echo.
  echo   Drag your image file onto this .bat file.
  echo   Or run: Replace-DoubaoIcon.bat "C:\path\to\avatar.png"
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Replace-DoubaoIcon.ps1" -Image "%IMG%" -KeepWindowOpen
exit /b %errorlevel%
