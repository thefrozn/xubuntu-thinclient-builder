@echo off
rem Stick verwalten: Einstellungen aendern, nach Updates suchen, Sichern, Wiederherstellen, Neu bauen.
rem Startet die Kopie des Builders auf diesem Stick (Ordner builder\); fordert selbst Adminrechte an.
rem Aenderungen gelten nur fuer kuenftige Installationen - installierte Thin Clients bleiben, wie sie sind.
rem Erlaubt eine Gruppenrichtlinie nur signierte Skripte ("AllSigned"), kommt eine Meldung; die Richtlinie
rem wird bewusst NICHT umgangen.
setlocal
set "TCDIR=%~dp0"
if not exist "%TCDIR%builder\Build-ThinClientStick.ps1" goto nobuilder
echo Thin-Client-Stick verwalten - bitte warten ...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$p = @((Get-ExecutionPolicy -Scope MachinePolicy), (Get-ExecutionPolicy -Scope UserPolicy) | ForEach-Object { [string]$_ }); if ($env:TCSTART_TEST_POLICY) { $p = @($env:TCSTART_TEST_POLICY) }; if ($p -contains 'AllSigned') { exit 3 }"
if errorlevel 3 goto allsigned
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%TCDIR%builder\Build-ThinClientStick.ps1" -Manage -DataRoot "%TCDIR%."
if errorlevel 1 (
  echo.
  echo Das Skript wurde nicht gestartet oder mit einem Fehler beendet.
  echo Hilfe: docs\HANDBUCH.md, Abschnitt "Stick verwalten".
  echo.
  pause
)
endlocal
exit /b 0

:nobuilder
echo.
echo Auf diesem Stick fehlt der Ordner builder\ (Stick aus einer aelteren Version?).
echo Die neueste Version herunterladen, Stick-erstellen.cmd starten und dort
echo "Vorhandenen Stick verwalten ..." waehlen.
echo.
pause
endlocal
exit /b 2

:allsigned
echo.
echo Auf diesem PC duerfen per Gruppenrichtlinie nur DIGITAL SIGNIERTE PowerShell-Skripte laufen
echo (Ausfuehrungsrichtlinie "AllSigned"). Dieses Projekt ist nicht signiert.
echo Den Stick an einem anderen Windows-PC ohne diese Richtlinie verwalten.
echo.
pause
endlocal
exit /b 3