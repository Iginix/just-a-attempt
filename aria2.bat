@echo off
setlocal
cd /d "%~dp0"
title Aria2 All-in-One Portable Suite

if "%~1"=="" goto start_click
if /i "%~1"=="start"        goto start
if /i "%~1"=="stop"         goto stop
if /i "%~1"=="restart"      goto restart
if /i "%~1"=="status"       goto status
if /i "%~1"=="watch"        goto watch
if /i "%~1"=="ui"           goto ui
if /i "%~1"=="diag"         goto diag
if /i "%~1"=="troubleshoot" goto diag
if /i "%~1"=="boost"        goto boost
if /i "%~1"=="turbo"        goto turbo
if /i "%~1"=="trackers"     goto trackers
if /i "%~1"=="startup"      goto startup
if /i "%~1"=="menu"         goto menu
goto unknown

:start_click
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Start
exit /b

:menu
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Menu
exit /b

:start
shift
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Start %1 %2 %3 %4 %5 %6 %7 %8 %9
exit /b

:turbo
shift
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Start -Turbo %1 %2 %3 %4 %5 %6 %7 %8 %9
exit /b

:stop
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Stop
exit /b

:restart
shift
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Restart %1 %2 %3 %4 %5 %6 %7 %8 %9
exit /b

:status
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Status
exit /b

:watch
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Status -Watch
exit /b

:ui
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action OpenUI
exit /b

:diag
:troubleshoot
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action Troubleshoot
exit /b

:boost
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action OptimizeNetwork
exit /b

:trackers
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0aria2.ps1" -Action UpdateTrackers
exit /b

:startup
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$sc=[System.IO.Path]::Combine([Environment]::GetFolderPath('Startup'),'Aria2_Portable_Daemon.lnk'); $a=if(Test-Path $sc){'DisableStartup'}else{'EnableStartup'}; & '%~dp0aria2.ps1' -Action $a"
exit /b

:unknown
echo.
echo  [!] Unknown command: "%~1"
echo.
echo  Usage: aria2.bat [command]
echo.
echo  Commands:
echo    start       Start daemon and open Web UI
echo    turbo       Start in Turbo 1-by-1 Queue mode (128 streams on 1 file)
echo    stop        Gracefully stop daemon and save session
echo    restart     Restart daemon (reload config)
echo    status      Show live status (speed, tasks, memory)
echo    watch       Continuous real-time speed monitor
echo    ui          Open AriaNg Web UI in browser
echo    diag        Run 7-point diagnostic health scan
echo    boost       Tune Windows TCP network stack (needs Admin)
echo    trackers    Refresh BitTorrent public trackers list
echo    startup     Enable/toggle auto-start on Windows login
echo    menu        Open interactive control center (default)
echo.
exit /b 1