@echo off
rem Startet den Stick-Bau per Doppelklick (Xubuntu Thin-Client-Stick erstellen).
rem 1. Dateien aus der ZIP tragen den Vermerk "aus dem Internet". Unblock-File entfernt ihn;
rem    das ist der von Microsoft vorgesehene Weg bei der Richtlinie RemoteSigned.
rem 2. Startet Build-ThinClientStick.ps1 (fordert selbst Adminrechte an).
rem Eine Gruppenrichtlinie "AllSigned" laesst nur signierte Skripte zu; das umgeht diese Datei NICHT.
setlocal
set "TCDIR=%~dp0"
echo Xubuntu Thin-Client-Stick erstellen - bitte warten ...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath $env:TCDIR -Recurse -File | Unblock-File"
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%TCDIR%Build-ThinClientStick.ps1"
if errorlevel 1 (
  echo.
  echo Das Skript wurde nicht gestartet oder mit einem Fehler beendet.
  echo Steht oben "nicht digital signiert", laesst eine Firmenrichtlinie nur signierte Skripte zu.
  echo Hilfe: docs\INSTALLATION.md, Abschnitt "Windows blockiert das Skript".
  echo.
  pause
)
endlocal