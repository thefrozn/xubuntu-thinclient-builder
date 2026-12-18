@echo off
rem ThinClientManager starten (Doppelklick). Laeuft vom Netzlaufwerk (\\server\...), vom USB-Stick
rem oder als lokale Kopie - ohne Installation und ohne Adminrechte. Adminrechte fordert das Tool nur an,
rem wenn es auf einen Stick schreibt.
rem 1. Erlaubt eine Gruppenrichtlinie nur signierte Skripte ("AllSigned"), kommt eine verstaendliche
rem    Meldung. Diese Richtlinie wird bewusst NICHT umgangen.
rem 2. Dateien aus der ZIP tragen den Vermerk "aus dem Internet". Unblock-File entfernt ihn
rem    (nur in app\, dem Programmordner).
rem 3. Startet app\ThinClientManager.ps1 ohne Konsolenfenster im Vordergrund.
setlocal
rem Aus PowerShell 7 gestartet: dessen Modulpfad bricht Windows PowerShell 5.1 (Get-ExecutionPolicy fehlt) -> leeren
set "PSModulePath="
set "TCMROOT=%~dp0"
if not exist "%TCMROOT%app\ThinClientManager.ps1" goto missing
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$p = @((Get-ExecutionPolicy -Scope MachinePolicy), (Get-ExecutionPolicy -Scope UserPolicy) | ForEach-Object { [string]$_ }); if ($env:TCSTART_TEST_POLICY) { $p = @($env:TCSTART_TEST_POLICY) }; if ($p -contains 'AllSigned') { exit 3 }"
if errorlevel 3 goto allsigned
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath ($env:TCMROOT + 'app') -Recurse -File | Unblock-File"
if defined TCSTART_TEST_DRYRUN (
  echo START "%TCMROOT%app\ThinClientManager.ps1"
  endlocal
  exit /b 0
)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%TCMROOT%app\ThinClientManager.ps1"
endlocal
exit /b 0

:missing
echo.
echo Der Ordner app fehlt neben Start.cmd. Bitte die ZIP-Datei vollstaendig entpacken
echo (Ordner ThinClientManager mit Start.cmd, app, tools und data).
echo.
pause
endlocal
exit /b 2

:allsigned
echo.
echo Auf diesem PC duerfen per Gruppenrichtlinie nur DIGITAL SIGNIERTE PowerShell-Skripte laufen
echo (Ausfuehrungsrichtlinie "AllSigned"). Dieses Projekt ist nicht signiert.
echo.
echo Moeglichkeiten:
echo  - Den ThinClientManager an einem anderen Windows-PC ohne diese Richtlinie verwenden.
echo  - Die IT bitten, die Skripte freizugeben oder zu signieren.
echo.
echo Hilfe: docs\FEHLERBEHEBUNG.md
echo.
pause
endlocal
exit /b 3