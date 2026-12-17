@echo off
rem Uebersicht der installierten Thin Clients (Ordner reports\) im Browser oeffnen.
rem Laeuft nur auf diesem PC. Dieses Fenster offen lassen - Schliessen beendet die Uebersicht.
rem Mehrere Sticks: reports-Ordner, diese Datei und payload\windows\ zusammen in einen Ordner kopieren.
setlocal
set "TCDIR=%~dp0"
title Thin-Client-Uebersicht
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%TCDIR%payload\windows\Thin-Clients-Uebersicht.ps1" -Reports "%TCDIR%reports"
if errorlevel 1 (
  echo.
  echo Die Uebersicht wurde mit einem Fehler beendet.
  echo Steht oben "nicht digital signiert", laesst eine Firmenrichtlinie nur signierte Skripte zu.
  pause
)
endlocal
