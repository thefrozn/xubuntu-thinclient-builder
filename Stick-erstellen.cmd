@echo off
rem Startet den Stick-Bau (Xubuntu Thin-Client-Stick erstellen).
rem Doppelklick oder in PowerShell im entpackten Ordner:  .\Stick-erstellen.cmd
rem Eine .cmd-Datei unterliegt nicht der PowerShell-Ausfuehrungsrichtlinie. Ablauf:
rem 1. Erlaubt eine Gruppenrichtlinie nur signierte Skripte ("AllSigned"), kommt eine verstaendliche
rem    Meldung statt des roten PowerShell-Fehlers. Diese Richtlinie wird bewusst NICHT umgangen.
rem 2. Dateien aus der ZIP tragen den Vermerk "aus dem Internet". Unblock-File entfernt ihn;
rem    das ist der von Microsoft vorgesehene Weg bei der Richtlinie RemoteSigned.
rem 3. Startet Build-ThinClientStick.ps1. Adminrechte fordert es erst beim Schreiben auf den Stick an.
setlocal
rem Aus PowerShell 7 gestartet: dessen Modulpfad bricht Windows PowerShell 5.1 (Get-ExecutionPolicy fehlt) -> leeren
set "PSModulePath="
set "TCDIR=%~dp0"
echo Xubuntu Thin-Client-Stick erstellen - bitte warten ...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$p = @((Get-ExecutionPolicy -Scope MachinePolicy), (Get-ExecutionPolicy -Scope UserPolicy) | ForEach-Object { [string]$_ }); if ($env:TCSTART_TEST_POLICY) { $p = @($env:TCSTART_TEST_POLICY) }; if ($p -contains 'AllSigned') { exit 3 }"
if errorlevel 3 goto allsigned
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
exit /b 0

:allsigned
echo.
echo Auf diesem PC duerfen per Gruppenrichtlinie nur DIGITAL SIGNIERTE PowerShell-Skripte laufen
echo (Ausfuehrungsrichtlinie "AllSigned"). Dieses Projekt ist nicht signiert.
echo.
echo Moeglichkeiten:
echo  - Den Stick an einem anderen Windows-PC ohne diese Richtlinie erstellen.
echo    Der fertige Stick funktioniert an jedem Thin Client.
echo  - Die IT bitten, Build-ThinClientStick.ps1 freizugeben oder zu signieren.
echo.
echo Hilfe: docs\INSTALLATION.md, Abschnitt "Windows blockiert das Skript".
echo.
pause
endlocal
exit /b 3