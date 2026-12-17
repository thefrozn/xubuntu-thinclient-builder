<#
.SYNOPSIS
    Tests fuer src\windows\Thin-Clients-Uebersicht.ps1 (Uebersicht der installierten Thin Clients).
    Legt einen Beispiel-Ordner reports\ an (nur Platzhalter), prueft Auswertung, Seiten, Schutz
    (Schluessel, Host, Zufallsschluessel, Pfade), Erreichbarkeit, Knoepfe (ohne echtes SSH) und den
    echten Server-Start. Keine Adminrechte, kein Netzwerk ausser 127.0.0.1.
    Aufruf:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Uebersicht.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$ue = Join-Path $root 'src\windows\Thin-Clients-Uebersicht.ps1'
$fail = 0
function Check($name, [bool]$cond, $detail = '') {
    if ($cond) { Write-Host "OK   $name" -ForegroundColor Green } else { Write-Host "FAIL $name $detail" -ForegroundColor Red; $script:fail++ }
}
. $ue      # nur Funktionen laden

$w = Join-Path ([IO.Path]::GetTempPath()) "tc-ue-test-$PID"
$rep = Join-Path $w 'reports'
$dry = Join-Path $w 'dryrun.txt'
$env:TC_UEBERSICHT_DRYRUN = $dry; $script:DryRun = $dry
$fakeKey = "-----BEGIN OPENSSH PRIVATE KEY-----`nGEHEIMERSCHLUESSELINHALT`n-----END OPENSSH PRIVATE KEY-----`n"
function New-Client($name, $status, $report, [switch]$Key, [hashtable]$Logs) {
    $d = Join-Path $rep $name; New-Item -ItemType Directory -Force $d | Out-Null
    if ($status) { [IO.File]::WriteAllText((Join-Path $d 'status.txt'), $status) }
    if ($report) { [IO.File]::WriteAllText((Join-Path $d 'report.txt'), ($report -replace "`r?`n", "`r`n"), (New-Object Text.UTF8Encoding($false))) }
    if ($Key) { [IO.File]::WriteAllText((Join-Path $d 'admin_ed25519'), $fakeKey); [IO.File]::WriteAllText((Join-Path $d 'known_hosts'), "$name ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPLATZHALTER`n") }
    if ($Logs) { foreach ($k in $Logs.Keys) { $f = Join-Path $d "logs\$k"; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null; [IO.File]::WriteAllText($f, $Logs[$k]) } }
}
function Report($name, $ip, $ro, $ver, $model = 'Dell Inc. Wyse 5070') {
    $bv = if ($ver) { " (Builder v$ver)" } else { '' }
@"
=================== THIN-CLIENT-INSTALLATIONSREPORT ===================
Datum             : 2026-12-14 09:41:07 CET
Hostname          : $name
IP-Adresse (LAN)  : $ip   (per DHCP - kann sich aendern)
Hersteller        : $($model.Split(' ')[0])
Modell            : $($model.Substring($model.IndexOf(' ') + 1))
Nur-Lesen-Modus   : $ro
Stick-Build       : 20261214-0800 vom 2026-12-14$bv
=======================================================================
"@
}
try {
    New-Client 'dell-n5105-8g-64g-a1b2' "ERFOLGREICH (2026-12-14 09:41:07)`r`nStick-Pruefung: OK`r`n" (Report 'dell-n5105-8g-64g-a1b2' '127.0.0.1' 'aus (einschalten: sudo thinclient-readonly on)' '0.3.9') -Key -Logs @{ 'skripte\late.log' = 'late ok'; 'system\journal.txt' = 'journal' }
    New-Client 'hp-t630-4g-16g-c3d4' "ERFOLGREICH MIT WARNUNGEN (2026-12-13 15:02:11) - siehe report.txt`r`n" (Report 'hp-t630-4g-16g-c3d4' '192.0.2.11' 'EIN (Wartung/Updates: sudo thinclient-readonly off, neu starten)' '0.3.8' 'HP <script>alert(1)</script>') -Key
    New-Client 'igel-ud3-alt-e5f6' "ERFOLGREICH (2026-11-02 10:00:00)`r`n" (Report 'igel-ud3-alt-e5f6' 'unbekannt' 'aus' '') -Key
    New-Client '_unbekannt-20261212-1010' "FEHLGESCHLAGEN (2026-12-12 10:10:10)`r`nGrund: Keine geeignete interne Platte`r`n" '' -Logs @{ 'FEHLER.txt' = 'Schritt: Zielplatte'; 'skripte\early.log' = 'early' }

    # --- 1. Auswertung ---
    $cl = Get-TcClients -Root $rep
    $by = @{}; foreach ($c in $cl) { $by[$c.Id] = $c }
    Check 'Alle Ordner gelesen (4)' ($cl.Count -eq 4) $cl.Count
    $d = $by['dell-n5105-8g-64g-a1b2']
    Check 'Erfolgreich, Login, Datum, Version, IP, Nur-Lesen aus' ($d.State -eq 'ok' -and $d.Login -and $d.Date -eq '14.12.2026 09:41' -and $d.Version -eq '0.3.9' -and $d.Ip -eq '127.0.0.1' -and -not $d.ReadOnly) ($d | Out-String)
    $h = $by['hp-t630-4g-16g-c3d4']
    Check 'Mit Warnungen, Nur-Lesen ein' ($h.State -eq 'warnung' -and $h.ReadOnly)
    $o = $by['igel-ud3-alt-e5f6']
    Check 'Alter Report: Version leer, IP "unbekannt" -> leer' ($o.Version -eq '' -and $o.Ip -eq '')
    $f = $by['_unbekannt-20261212-1010']
    Check 'Fehlgeschlagen ohne Login, FEHLER.txt erkannt' ($f.State -eq 'fehler' -and -not $f.Login -and $f.HasErrorLog)
    Check 'Leerer/fehlender Ordner -> leere Liste' ((Get-TcClients -Root (Join-Path $w 'gibtsnicht')).Count -eq 0)

    # --- 2. Anfragen (ohne Netzwerk) ---
    $tok = 'abc123'; $port = 50999; $st = @{ Reach = $null }
    $hd = @{ host = "127.0.0.1:$port" }
    function Req($m, $t, $hdrs = $hd) { $r = Invoke-TcRequest -Method $m -Target $t -Headers $hdrs -Root $rep -Token $tok -PortNo $port -State $st; $r.Text = [Text.Encoding]::UTF8.GetString($r.Body); $r }
    Check 'Falscher Host (DNS-Rebinding) -> 403' ((Req GET "/?t=$tok" @{ host = "evil.example.com:$port" }).Code -eq 403)
    Check 'Ohne Zufallsschluessel -> 403' ((Req GET '/').Code -eq 403)
    Check 'Falscher Zufallsschluessel -> 403' ((Req GET '/?t=falsch').Code -eq 403)
    $i = Req GET "/?t=$tok"
    Check 'Startseite 200, HTML' ($i.Code -eq 200 -and $i.Type -match 'text/html')
    Check 'Startseite: 3 Geraete mit Login' (([regex]::Matches($i.Text, '<tr data-id=')).Count -eq 3)
    Check 'Startseite: fehlgeschlagene Installation unter "Ohne Login"' ($i.Text -match 'Ohne Login[^<]*<a href="/log\?id=_unbekannt-20261212-1010')
    Check 'Startseite: kein Schluessel' ($i.Text -notmatch 'GEHEIMERSCHLUESSEL|PRIVATE KEY')
    Check 'Startseite: Text wird maskiert (kein fremdes Skript)' ($i.Text -notmatch '<script>alert' -and $i.Text -match '&lt;script&gt;alert')
    Check 'Startseite: Updates bei Nur-Lesen gesperrt' ($i.Text -match '(?s)data-id="hp-t630-4g-16g-c3d4".*?<button disabled[^>]*>Updates')
    Check 'Startseite: Updates sonst aktiv' ($i.Text -match 'data-a="update" data-id="dell-n5105-8g-64g-a1b2"')
    Check 'Startseite: Version und Datum' ($i.Text -match 'v0\.3\.9' -and $i.Text -match '14\.12\.2026 09:41')
    $l = Req GET "/log?id=dell-n5105-8g-64g-a1b2&t=$tok"
    Check 'Log-Seite: Report und Logliste' ($l.Code -eq 200 -and $l.Text -match 'THIN-CLIENT-INSTALLATIONSREPORT' -and $l.Text -match 'skripte\\late\.log')
    Check 'Log-Seite: kein Schluessel' ($l.Text -notmatch 'GEHEIMERSCHLUESSEL')
    $lf = Req GET "/log?id=_unbekannt-20261212-1010&t=$tok"
    Check 'Log-Seite (Fehler): FEHLER.txt zuerst' ($lf.Text -match '(?s)<ul class="files"><li><a [^>]*>FEHLER\.txt')
    Check 'Log-Seite: unbekanntes Geraet -> 404' ((Req GET "/log?id=..%5C..&t=$tok").Code -eq 404)
    $fl = Req GET "/file?id=dell-n5105-8g-64g-a1b2&p=skripte%5Clate.log&t=$tok"
    Check 'Logdatei ausgeliefert (text/plain)' ($fl.Code -eq 200 -and $fl.Text -eq 'late ok' -and $fl.Type -match '^text/plain')
    foreach ($p in '..%5Cadmin_ed25519', '../admin_ed25519', '..%2F..%2Fhp-t630-4g-16g-c3d4%2Fadmin_ed25519', 'C%3A%5CWindows%5Cwin.ini', '%5CWindows%5Cwin.ini', 'skripte%5C..%5C..%5Cadmin_ed25519', '') {
        $x = Req GET "/file?id=dell-n5105-8g-64g-a1b2&p=$p&t=$tok"
        Check "Datei ausserhalb logs\ verweigert ($([Uri]::UnescapeDataString($p)))" ($x.Code -eq 404 -and $x.Text -notmatch 'GEHEIM')
    }
    Check 'Aktion per GET -> 405' ((Req GET "/run?a=connect&id=dell-n5105-8g-64g-a1b2&t=$tok").Code -eq 405)
    Check 'Aktion ohne Kopf-Schluessel -> 403 (fremde Webseite)' ((Req POST "/run?a=connect&id=dell-n5105-8g-64g-a1b2&t=$tok").Code -eq 403)
    $ph = @{ host = "127.0.0.1:$port"; 'x-tc-token' = $tok }
    Check 'Unbekannte Aktion -> 400' ((Req POST '/run?a=rm&id=dell-n5105-8g-64g-a1b2' $ph).Code -eq 400)
    Check 'Aktion fuer Geraet ohne Login -> 404' ((Req POST '/run?a=connect&id=_unbekannt-20261212-1010' $ph).Code -eq 404)
    Check 'Updates bei Nur-Lesen -> 400' ((Req POST '/run?a=update&id=hp-t630-4g-16g-c3d4' $ph).Code -eq 400)
    if (Test-Path $dry) { Remove-Item $dry }
    $rc = Req POST '/run?a=connect&id=dell-n5105-8g-64g-a1b2' $ph
    $dl = if (Test-Path $dry) { Get-Content $dry -Raw } else { '' }
    Check 'Verbinden: Fenster mit SSH gestartet' ($rc.Code -eq 200 -and $dl -match '-Run connect -Dir ".*dell-n5105-8g-64g-a1b2" -Addr 127\.0\.0\.1') $dl
    Remove-Item $dry -ErrorAction SilentlyContinue
    $rc = Req POST '/run?a=update&id=igel-ud3-alt-e5f6' $ph
    $dl = if (Test-Path $dry) { Get-Content $dry -Raw } else { '' }
    Check 'Updates ohne bekannte IP: Geraetename als Adresse' ($rc.Code -eq 200 -and $dl -match '-Run update .* -Addr igel-ud3-alt-e5f6') $dl

    # --- 3. Erreichbarkeit (Listener auf 127.0.0.1 statt Port 22) ---
    $lis = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $lis.Start()
    $lp = ([Net.IPEndPoint]$lis.LocalEndpoint).Port
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $re = Test-TcReach -Clients @($cl | Where-Object Login) -SshPort $lp -TimeoutMs 800
    $sw.Stop(); $lis.Stop()
    Check 'Erreichbar: Geraet mit IP 127.0.0.1' ($re['dell-n5105-8g-64g-a1b2'].ok -and $re['dell-n5105-8g-64g-a1b2'].addr -eq '127.0.0.1')
    Check 'Nicht erreichbar: TEST-NET-IP und unbekannter Name' (-not $re['hp-t630-4g-16g-c3d4'].ok -and -not $re['igel-ud3-alt-e5f6'].ok)
    Check "Pruefung parallel (< 4 s, war $([int]$sw.Elapsed.TotalSeconds) s)" ($sw.Elapsed.TotalSeconds -lt 4)
    $st.Reach = @{ 'hp-t630-4g-16g-c3d4' = @{ ok = $true; addr = 'hp-t630-4g-16g-c3d4' } }
    Remove-Item $dry -ErrorAction SilentlyContinue
    $null = Req POST '/run?a=connect&id=hp-t630-4g-16g-c3d4' $ph
    Check 'Verbinden nimmt die erreichbare Adresse (Name statt alter IP)' ((Get-Content $dry -Raw) -match '-Addr hp-t630-4g-16g-c3d4')
    $js = Req POST '/status' $ph; $ja = ConvertFrom-Json $js.Text
    Check 'Status-Antwort ist JSON mit 3 Eintraegen' ($js.Code -eq 200 -and $ja.Count -eq 3 -and @($ja | Where-Object ok).Count -eq 1) $js.Text

    # --- 4. Fenster fuer SSH/Updates (ohne echtes SSH) ---
    Remove-Item $dry -ErrorAction SilentlyContinue
    $before = @(Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'tc-ssh-*' -ErrorAction SilentlyContinue).Count
    Invoke-TcRun -Action update -Dir (Join-Path $rep 'dell-n5105-8g-64g-a1b2') -Address '127.0.0.1' *> $null
    $after = @(Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'tc-ssh-*' -ErrorAction SilentlyContinue).Count
    $sl = Get-Content $dry -Raw
    Check 'SSH: Host-Schluessel per Geraetename geprueft' ($sl -match 'HostKeyAlias=dell-n5105-8g-64g-a1b2' -and $sl -match 'StrictHostKeyChecking=yes' -and $sl -match 'IdentitiesOnly=yes')
    Check 'SSH: Updates mit Terminal (-t) als admin' ($sl -match '\| -t \| admin@127\.0\.0\.1 \|')
    Check 'SSH: temporaerer Schluessel wieder geloescht' ($after -eq $before) "$before -> $after"
    $b64 = [regex]::Match($sl, 'echo ([A-Za-z0-9+/=]+) \| base64 -d').Groups[1].Value
    $us = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64))
    Check 'Update-Skript: verweigert im Nur-Lesen-Modus' ($us -match 'rd\\\.overlay' -and $us -match 'exit 3')
    Check 'Update-Skript: apt full-upgrade, wartet auf Sperre, fragt vor Neustart' ($us -match 'full-upgrade' -and $us -match 'DPkg::Lock::Timeout' -and $us -match 'Jetzt neu starten\?')
    Check 'Update-Skript: LF, kein Passwort im Skript' ($us -notmatch "`r" -and $us -notmatch 'PASSWORD|passwd')
    $bash = @('C:\Program Files\Git\bin\bash.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($bash) {
        $tf = Join-Path $w 'upd.sh'; [IO.File]::WriteAllText($tf, $us)
        & $bash -n ($tf -replace '\\', '/') 2>&1 | Out-Null
        Check 'Update-Skript: bash -n ohne Fehler' ($LASTEXITCODE -eq 0)
    }
    $bad = $false; try { Invoke-TcRun -Action connect -Dir (Join-Path $rep 'dell-n5105-8g-64g-a1b2') -Address 'x;rm -rf /' *> $null } catch { $bad = $true }
    Check 'SSH: Adresse mit Sonderzeichen abgelehnt' $bad

    # --- 5. Echter Start (eigener Prozess, nur 127.0.0.1) ---
    $urlf = Join-Path $w 'url.txt'
    $env:TC_UEBERSICHT_URLFILE = $urlf
    $pr = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$ue`" -Reports `"$rep`" -NoBrowser" -PassThru -WindowStyle Hidden
    try {
        for ($k = 0; $k -lt 100 -and -not (Test-Path $urlf); $k++) { Start-Sleep -Milliseconds 100 }
        $url = if (Test-Path $urlf) { [IO.File]::ReadAllText($urlf) } else { '' }
        Check 'Server gestartet, Adresse 127.0.0.1 mit Zufallsschluessel' ($url -match '^http://127\.0\.0\.1:\d+/\?t=[0-9a-f]{48}$') $url
        if ($url) {
            $resp = Invoke-WebRequest -UseBasicParsing -Uri $url
            Check 'HTTP: Startseite 200' ($resp.StatusCode -eq 200 -and $resp.Content -match 'dell-n5105-8g-64g-a1b2')
            Check 'HTTP: Schutz-Koepfe (CSP, nosniff, no-referrer)' ($resp.Headers['Content-Security-Policy'] -match "default-src 'none'" -and $resp.Headers['X-Content-Type-Options'] -eq 'nosniff' -and $resp.Headers['Referrer-Policy'] -eq 'no-referrer')
            $code = 0; try { Invoke-WebRequest -UseBasicParsing -Uri ($url -replace '\?t=.*$', '') | Out-Null } catch { $code = [int]$_.Exception.Response.StatusCode }
            Check 'HTTP: ohne Schluessel 403' ($code -eq 403)
            $pt = [int]([regex]::Match($url, ':(\d+)/').Groups[1].Value)
            $conn = @(Get-NetTCPConnection -State Listen -LocalPort $pt -ErrorAction SilentlyContinue)
            Check 'Lauscht nur auf 127.0.0.1' ($conn.Count -ge 1 -and @($conn | Where-Object { $_.LocalAddress -ne '127.0.0.1' }).Count -eq 0) (($conn | ForEach-Object LocalAddress) -join ',')
        }
    } finally { Stop-Process -Id $pr.Id -Force -ErrorAction SilentlyContinue; $env:TC_UEBERSICHT_URLFILE = $null }

    # --- 6. Dateien ---
    $raw = [IO.File]::ReadAllBytes($ue)
    $txt = [Text.Encoding]::UTF8.GetString($raw, 3, $raw.Length - 3)
    Check 'Uebersicht.ps1: nur ASCII (nach BOM)' ($txt -notmatch '[^\x00-\x7F]')
    Check 'Uebersicht.ps1: CRLF' (([regex]::Matches($txt, "(?<!`r)`n")).Count -eq 0)
    $cmd = [IO.File]::ReadAllText((Join-Path $root 'src\windows\Thin-Clients-Uebersicht.cmd'))
    Check 'Uebersicht.cmd: ASCII, CRLF' ($cmd -notmatch '[^\x00-\x7F]' -and ([regex]::Matches($cmd, "(?<!`r)`n")).Count -eq 0)
    Check 'Uebersicht.cmd: startet das Skript mit reports\ daneben' ($cmd -match [regex]::Escape('-File "%TCDIR%payload\windows\Thin-Clients-Uebersicht.ps1" -Reports "%TCDIR%reports"'))
    $b = [IO.File]::ReadAllText((Join-Path $root 'Build-ThinClientStick.ps1'))
    Check 'Stick-Bau kopiert .cmd nach TCDATA und .ps1 nach payload\windows' ($b -match [regex]::Escape("Copy-Item -LiteralPath (Join-Path `$src 'windows\Thin-Clients-Uebersicht.cmd') -Destination `$data") -and $b -match [regex]::Escape("(Join-Path `$data 'payload\windows\')"))
    $pe = $null; [void][Management.Automation.Language.Parser]::ParseFile($ue, [ref]$null, [ref]$pe)
    Check 'Uebersicht.ps1: ohne Syntaxfehler' ($pe.Count -eq 0)
} finally {
    $env:TC_UEBERSICHT_DRYRUN = $null
    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
if ($fail) { Write-Host "$fail Pruefung(en) fehlgeschlagen" -ForegroundColor Red; exit 1 } else { Write-Host 'Alle Tests bestanden' -ForegroundColor Green; exit 0 }
