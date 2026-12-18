# Schnellstart: laedt die neueste Version (Release-ZIP) von GitHub, prueft die Pruefsumme,
# entpackt sie in den Ordner "Downloads" und startet den ThinClientManager (ab v0.5.0, Start.cmd;
# aeltere Versionen: Stick-erstellen.cmd).
# Aufruf (in cmd oder PowerShell):
#   powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"
# Nur ASCII und OHNE BOM: Die Datei wird per Invoke-Expression ausgefuehrt. Ein BOM kaeme als Zeichen
# U+FEFF an, dann ist die erste Kommentarzeile kein Kommentar mehr (Fehler beim Auftraggeber 2026-12-10).
& {
    $ErrorActionPreference = 'Stop'
    # Aus PowerShell 7 gestartet (z. B. Windows-Terminal): Windows PowerShell 5.1 erbt dessen Modulpfad und findet
    # dann Module wie Microsoft.PowerShell.Utility nicht (Fehler bis v0.6.0). Modulpfad auf die Ordner von 5.1 setzen.
    if ($PSVersionTable.PSVersion.Major -le 5) {
        $env:PSModulePath = (@((Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\Modules'),
                (Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules'), (Join-Path $PSHOME 'Modules')) -join ';')
    }
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $repo = 'thefrozn/xubuntu-thinclient-builder'
    Write-Host 'Xubuntu Thin-Client-Stick: neueste Version wird gesucht ...'
    # Erst zuweisen: Invoke-RestMethod gibt das JSON-Array als EIN Objekt in die Pipeline
    $all = Invoke-RestMethod "https://api.github.com/repos/$repo/releases" -UseBasicParsing
    $rel = @($all | ForEach-Object { $_ } | Where-Object { -not $_.draft })
    if ($rel.Count -eq 0) { throw 'Keine Version auf GitHub gefunden.' }
    $r = $rel[0]
    $a = @($r.assets | Where-Object { $_.name -like 'xubuntu-thinclient-builder-*.zip' })
    if ($a.Count -eq 0) { throw "Version $($r.tag_name) hat keine ZIP-Datei." }
    $a = $a[0]
    $dl = Join-Path $env:USERPROFILE 'Downloads'
    if (-not (Test-Path -LiteralPath $dl)) { $dl = $env:TEMP }
    $zip = Join-Path $dl $a.name
    Write-Host "Lade $($a.name) ($($r.tag_name)) nach $dl ..."
    Invoke-WebRequest $a.browser_download_url -OutFile $zip -UseBasicParsing
    $digest = $null
    if ($a.PSObject.Properties['digest']) { $digest = [string]$a.digest }
    if ($digest -match '^sha256:([0-9a-fA-F]{64})$') {
        $fs = [IO.File]::OpenRead($zip)
        try { $h = -join ([Security.Cryptography.SHA256]::Create().ComputeHash($fs) | ForEach-Object { $_.ToString('X2') }) } finally { $fs.Dispose() }
        if ($h -ne $Matches[1].ToUpper()) {
            Remove-Item -LiteralPath $zip -Force
            throw 'Pruefsumme stimmt nicht - Download beschaedigt oder veraendert. Abbruch.'
        }
        Write-Host 'Pruefsumme (SHA-256) stimmt.'
    } else { Write-Host 'Hinweis: GitHub liefert keine Pruefsumme, Download nicht geprueft.' }
    # Eigener Ordner je Version (z. B. Downloads\xubuntu-thinclient-builder-v0.5.0): ein vorhandener
    # ThinClientManager mit Daten wird nie ueberschrieben.
    $dir = Join-Path $dl ([IO.Path]::GetFileNameWithoutExtension($a.name))
    Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
    Remove-Item -LiteralPath $zip -Force
    $mgr = Join-Path $dir 'ThinClientManager\Start.cmd'
    if (Test-Path -LiteralPath $mgr) {
        Write-Host "Entpackt nach $(Split-Path -Parent $mgr)"
        Write-Host 'Starte den ThinClientManager ...'
        & $mgr
        return
    }
    $cmd = @(Get-ChildItem -LiteralPath $dir -Recurse -Filter '*.cmd' | Where-Object { $_.Name -like 'Stick*erstellen.cmd' })
    if ($cmd.Count -eq 0) { throw "Startdatei in $dir nicht gefunden." }
    Write-Host "Entpackt nach $dir"
    Write-Host 'Starte den Stick-Bau ...'
    & $cmd[0].FullName
}