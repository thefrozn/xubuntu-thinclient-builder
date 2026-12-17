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
    Check 'Startseite: Updates auch bei Nur-Lesen (Skript bietet Ausschalten an)' ($i.Text -match 'data-a="update" data-id="hp-t630-4g-16g-c3d4"' -and $i.Text -notmatch '<button disabled')
    Check 'Startseite: Updates sonst aktiv' ($i.Text -match 'data-a="update" data-id="dell-n5105-8g-64g-a1b2"')
    Check 'Startseite: Knopf Nur-Lesen je Geraet' (([regex]::Matches($i.Text, 'data-a="readonly" data-id=')).Count -eq 3 -and $i.Text -match 'wirkt erst nach einem Neustart')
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
    Remove-Item $dry -ErrorAction SilentlyContinue
    $rr = Req POST '/run?a=update&id=hp-t630-4g-16g-c3d4' $ph
    Check 'Updates bei Nur-Lesen-Geraet: Fenster wird geoeffnet' ($rr.Code -eq 200 -and (Get-Content $dry -Raw) -match '-Run update ')
    Remove-Item $dry -ErrorAction SilentlyContinue
    $rr = Req POST '/run?a=readonly&id=hp-t630-4g-16g-c3d4' $ph
    Check 'Nur-Lesen: Fenster gestartet, Hinweis auf Neustart' ($rr.Code -eq 200 -and $rr.Text -match 'Neustart' -and (Get-Content $dry -Raw) -match '-Run readonly -Dir ".*hp-t630-4g-16g-c3d4"')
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
    $unz = { param($s) $m = [regex]::Match($s, 'echo ([A-Za-z0-9+/=]+) \| base64 -d \| gzip -dc > ').Groups[1].Value
        if (-not $m) { return '' }
        $gz = New-Object IO.Compression.GZipStream((New-Object IO.MemoryStream(, [Convert]::FromBase64String($m))), [IO.Compression.CompressionMode]::Decompress)
        $sr = New-Object IO.StreamReader($gz, [Text.Encoding]::UTF8); $x = $sr.ReadToEnd(); $sr.Close(); $x }
    $us = & $unz $sl
    Check 'Update-Skript: im Nur-Lesen-Modus erst Ausschalten + Neustart anbieten, sonst Abbruch' ($us -match 'rd\\\.overlay' -and $us -match 'exit 3' -and $us -match 'thinclient-readonly off && sudo systemctl reboot')
    Check 'Update-Skript: apt full-upgrade, wartet auf Sperre, fragt vor Neustart' ($us -match 'full-upgrade' -and $us -match 'DPkg::Lock::Timeout' -and $us -match 'Jetzt neu starten\?')
    Check 'Update-Skript: LF, kein Passwort im Skript' ($us -notmatch "`r" -and $us -notmatch 'PASSWORD|passwd')
    $bash = @('C:\Program Files\Git\bin\bash.exe') | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($bash) {
        $tf = Join-Path $w 'upd.sh'; [IO.File]::WriteAllText($tf, $us)
        & $bash -n ($tf -replace '\\', '/') 2>&1 | Out-Null
        Check 'Update-Skript: bash -n ohne Fehler' ($LASTEXITCODE -eq 0)
    }
    Remove-Item $dry -ErrorAction SilentlyContinue
    Invoke-TcRun -Action readonly -Dir (Join-Path $rep 'dell-n5105-8g-64g-a1b2') -Address '127.0.0.1' *> $null
    $sl2 = Get-Content $dry -Raw
    $rs = & $unz $sl2
    Check 'Nur-Lesen-Skript: mit Terminal (-t), status, on/off, Warnung Neustart, fragt vor Neustart' ($sl2 -match '\| -t \| admin@127\.0\.0\.1 \|' -and $rs -match 'thinclient-readonly' -and $rs.Contains('"$RO" status') -and $rs -match 'm=on' -and $rs -match 'm=off' -and $rs -match 'wirkt erst nach einem NEUSTART' -and $rs -match 'Jetzt neu starten, damit es wirkt\?')
    Check 'Nur-Lesen-Skript: LF, kein Passwort' ($rs -notmatch "`r" -and $rs -notmatch 'PASSWORD|passwd')
    if ($bash) {
        $tf = Join-Path $w 'ro.sh'; [IO.File]::WriteAllText($tf, $rs)
        & $bash -n ($tf -replace '\\', '/') 2>&1 | Out-Null
        Check 'Nur-Lesen-Skript: bash -n ohne Fehler' ($LASTEXITCODE -eq 0)
        # Ablauf mit Attrappen: Eingabe "a" (aus) und "n" (kein Neustart)
        $fb = Join-Path $w 'fakebin'; New-Item -ItemType Directory $fb -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $fb 'sudo'), ('#!/bin/bash' + "`n" + 'echo SUDO "$*"' + "`n"))
        [IO.File]::WriteAllText((Join-Path $fb 'tro'), ('#!/bin/bash' + "`n" + 'echo TRO "$*"' + "`n"))
        $rs2 = $rs.Replace('RO=/usr/local/sbin/thinclient-readonly', 'RO=' + ((Join-Path $fb 'tro') -replace '\\', '/'))
        [IO.File]::WriteAllText($tf, $rs2)
        $inp = Join-Path $w 'ro-input.txt'; [IO.File]::WriteAllText($inp, "a`nn`n")
        $fbu = $fb -replace '\\', '/'
        $runner = Join-Path $w 'ro-run.sh'
        [IO.File]::WriteAllText($runner, ("chmod +x '$fbu'/*`n" + 'PATH="$(cygpath -u ' + "'$fbu'" + '):$PATH"' + "`n" + "bash '$(($tf -replace '\\', '/'))' < '$(($inp -replace '\\', '/'))'`n"))
        $o = & $bash ($runner -replace '\\', '/') 2>&1 | Out-String
        Check 'Nur-Lesen-Skript: "a" -> sudo thinclient-readonly off, kein Neustart' ($o -match 'TRO status' -and $o -match 'SUDO .*tro off' -and $o -notmatch 'reboot' -and $o -match 'wirkt beim naechsten Start') $o
    }

    # --- RDP-Einstellungen (Knopf RDP, Werkzeug thinclient-rdp wird mitgeschickt) ---
    Check 'Startseite: Knopf RDP je Geraet' (([regex]::Matches($i.Text, 'data-a="rdp" data-id=')).Count -eq 3)
    Remove-Item $dry -ErrorAction SilentlyContinue
    $rr = Req POST '/run?a=rdp&id=hp-t630-4g-16g-c3d4' $ph
    Check 'RDP: Fenster gestartet (auch bei Nur-Lesen-Geraet)' ($rr.Code -eq 200 -and (Get-Content $dry -Raw) -match '-Run rdp -Dir ".*hp-t630-4g-16g-c3d4"')
    $sd = Join-Path $w 'stick-payload'; New-Item -ItemType Directory (Join-Path $sd 'windows'), (Join-Path $sd 'scripts') -Force | Out-Null
    $toolSrc = Join-Path $root 'src\payload\scripts\thinclient-rdp.sh'
    Copy-Item $toolSrc (Join-Path $sd 'scripts\thinclient-rdp.sh')
    $rsc = Get-TcRdpScript -Dir (Join-Path $sd 'windows')
    $emb = [regex]::Match($rsc, "echo '([A-Za-z0-9+/=]*)' \| base64 -d").Groups[1].Value
    $want = ([IO.File]::ReadAllText($toolSrc)) -replace "`r", ''
    $rcmd = New-TcRemoteCommand $rsc
    Check 'RDP-Skript: ssh-Befehl mit eingebettetem Werkzeug passt in eine Windows-Befehlszeile (< 20000 Zeichen)' ($rcmd.Length -lt 20000) "$($rcmd.Length) Zeichen"
    Check 'RDP-Skript: ssh-Befehl entpackt wieder genau das Skript (LF)' ((& $unz $rcmd) -eq ($rsc -replace "`r`n", "`n"))
    Check 'RDP-Skript: Werkzeug aus payload\scripts eingebettet (LF, unveraendert)' ($emb -and [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($emb)) -eq $want)
    Copy-Item $toolSrc (Join-Path $sd 'windows\thinclient-rdp.sh')
    Check 'RDP-Skript: Kopie neben der Uebersicht wird auch gefunden' ((Get-TcRdpScript -Dir (Join-Path $sd 'windows')) -match "echo '[A-Za-z0-9+/=]{100,}'")
    $rsn = Get-TcRdpScript -Dir (Join-Path $w 'leer\windows')
    Check 'RDP-Skript ohne Werkzeug: nimmt das des Geraets' ($rsn -match "echo '' \| base64 -d" -and $rsn -match 'TOOL=/usr/local/sbin/thinclient-rdp')
    Check 'RDP-Skript: Hinweis Nur-Lesen, Warnung Passwort, fragt vor Neustart' ($rsc -match 'Nur-Lesen-Modus ist an' -and $rsc -match 'Jeder, der' -and $rsc -match 'Jetzt neu starten, damit es wirkt\?' -and $rsc -notmatch '@@TOOL@@')
    Check 'RDP-Skript: kein Passwort im Skript, LF beim Senden' (($rsc -replace "`r`n", "`n") -notmatch "`r" -and $rsc -cnotmatch 'PASSWORD|passwd|GeheimesPw')
    if ($bash) {
        $tf3 = Join-Path $w 'rdp.sh'; [IO.File]::WriteAllText($tf3, ($rsc -replace "`r`n", "`n"))
        & $bash -n ($tf3 -replace '\\', '/') 2>&1 | Out-Null
        Check 'RDP-Skript: bash -n ohne Fehler' ($LASTEXITCODE -eq 0)
        # Ablauf: sudo-Attrappe fuehrt das eingebettete Werkzeug im Testmodus gegen eine Test-conf aus
        $cf = Join-Path $w 'rdp-tc.conf'
        [IO.File]::WriteAllText($cf, "TC_RDP_SERVER=alt.example.com`nTC_RDP_DOMAIN=FIRMA`nTC_RDP_CLIENT=freerdp`nTC_RDP_LOGIN=remember`nTC_RDP_USER=''`nTC_RDP_CERT_IGNORE=false`n")
        $fb2 = Join-Path $w 'fakebin2'; New-Item -ItemType Directory $fb2 -Force | Out-Null
        [IO.File]::WriteAllText((Join-Path $fb2 'sudo'), ('#!/bin/bash' + "`n" + 'echo "SUDO $*"' + "`n" + 'exec "$@"' + "`n"))
        $inp3 = Join-Path $w 'rdp-input.txt'; [IO.File]::WriteAllText($inp3, "1`nneu.example.com:3390`n2`n`n7`nn`n0`nn`n")
        $cfu = $cf -replace '\\', '/'
        $run3 = Join-Path $w 'rdp-run.sh'
        [IO.File]::WriteAllText($run3, ("chmod +x '$($fb2 -replace '\\', '/')'/*`n" + 'PATH="$(cygpath -u ' + "'$($fb2 -replace '\\', '/')'" + '):$PATH"' + "`n" +
            "export TC_RDP_TEST=1 TC_RDP_CONF='$cfu' TC_RDP_PWFILE='$cfu.pw' TC_RDP_BASE='$cfu.gibtsnicht'`n" +
            "bash '$(($tf3 -replace '\\', '/'))' < '$(($inp3 -replace '\\', '/'))'`n"))
        $o3 = & $bash ($run3 -replace '\\', '/') 2>&1 | Out-String
        $c3 = [IO.File]::ReadAllText($cf)
        Check 'RDP-Ablauf: Server, Domaene leer, Zertifikat aus gesetzt; kein Neustart' ($c3 -match "(?m)^TC_RDP_SERVER=neu\.example\.com:3390$" -and $c3 -match "(?m)^TC_RDP_DOMAIN=''$" -and $c3 -match "(?m)^TC_RDP_CERT_IGNORE=true$" -and $o3 -match 'Man-in-the-Middle' -and $o3 -notmatch 'reboot' -and $o3 -match 'Kein Neustart') $o3
        # Mehrere Verbindungen (ab v0.4.1): Lauf mit eigener Eingabe und Kiosk-Datei
        $runMulti = {
            param([string]$Eingabe, [string]$Kiosk)
            [IO.File]::WriteAllText($inp3, $Eingabe)
            [IO.File]::WriteAllText($run3, ("chmod +x '$($fb2 -replace '\\', '/')'/*`n" + 'PATH="$(cygpath -u ' + "'$($fb2 -replace '\\', '/')'" + '):$PATH"' + "`n" +
                "export TC_RDP_TEST=1 TC_RDP_CONF='$cfu' TC_RDP_PWFILE='$cfu.pw' TC_RDP_BASE='$cfu.gibtsnicht' TC_RDP_KIOSK='$($Kiosk -replace '\\', '/')'`n" +
                "bash '$(($tf3 -replace '\\', '/'))' < '$(($inp3 -replace '\\', '/'))'`n"))
            & $bash ($run3 -replace '\\', '/') 2>&1 | Out-String
        }
        $o4 = & $runMulti "n`n0`n" (Join-Path $w 'gibtsnicht-kiosk.sh')
        Check 'RDP-Mehrere: altes Geraet (Kiosk ohne Liste) -> keine neue Verbindung' ($o4 -match 'vor v0\.4\.1 installiert' -and [IO.File]::ReadAllText($cf) -notmatch 'TC_RDP2_') $o4
        $kf = Join-Path $w 'kiosk-neu.sh'; [IO.File]::WriteAllText($kf, "RDP_COUNT=`"`${TC_RDP_COUNT:-1}`"`n")
        $o5 = & $runMulti "n`nlager.example.com`nLager`n3`nf`n4`nmax`n0`nn`n" $kf
        $c5 = [IO.File]::ReadAllText($cf)
        Check 'RDP-Mehrere: neue Verbindung 2 mit Name, danach Anmeldeart und Benutzer fuer 2' ($c5 -match "(?m)^TC_RDP_COUNT=2$" -and $c5 -match "(?m)^TC_RDP2_SERVER=lager\.example\.com$" -and $c5 -match "(?m)^TC_RDP2_NAME=Lager$" -and $c5 -match "(?m)^TC_RDP2_LOGIN=fixed$" -and $c5 -match "(?m)^TC_RDP2_USER=max$") $o5
        Check 'RDP-Mehrere: Verbindung 1 bleibt' ($c5 -match "(?m)^TC_RDP_LOGIN=remember$" -and $c5 -match "(?m)^TC_RDP_SERVER=neu\.example\.com:3390$")
        $o6 = & $runMulti "w`n2`nx`nj`n0`nn`n" $kf
        $c6 = [IO.File]::ReadAllText($cf)
        Check 'RDP-Mehrere: wechseln zu 2 und loeschen' ($c6 -match "(?m)^TC_RDP_COUNT=1$" -and $c6 -notmatch 'TC_RDP2_' -and $o6 -match 'Verbindung 2 \(Lager\) geloescht') $o6
        $o7 = & $runMulti "x`n0`n" $kf
        Check 'RDP-Mehrere: letzte Verbindung nicht loeschbar' ($o7 -match 'letzte Verbindung kann nicht') $o7
    }
    # --- Fernwartung (Knopf Bildschirm, ab v0.4.3) ---
    Copy-Item (Join-Path $root 'src\payload\scripts\thinclient-vnc.sh') (Join-Path $sd 'scripts\thinclient-vnc.sh')
    $vsc = Get-TcVncScript -Dir (Join-Path $sd 'windows')
    $vemb = [regex]::Match($vsc, "echo '([A-Za-z0-9+/=]*)' \| base64 -d").Groups[1].Value
    Check 'VNC-Skript: thinclient-vnc eingebettet (LF, unveraendert)' ($vemb -and [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($vemb)) -eq (([IO.File]::ReadAllText((Join-Path $root 'src\payload\scripts\thinclient-vnc.sh'))) -replace "`r", ''))
    Check 'VNC-Skript: Menue mit Bildschirm, ein/aus, Zustimmung; Warnung vor Abschalten der Zustimmung' ($vsc -match 'session 5900' -and $vsc -match '" on' -and $vsc -match 'consent off' -and $vsc -match 'ACHTUNG: Ohne Zustimmung')
    Check 'VNC-Skript: fehlender Server -> Installation nur ohne Nur-Lesen' ($vsc -match 'tigervnc-scraping-server' -and $vsc -match 'Nur-Lesen-Modus ist an: erst ausschalten')
    $vcmd = New-TcRemoteCommand $vsc
    Check 'VNC-Skript: ssh-Befehl kurz genug und entpackbar' ($vcmd.Length -lt 20000 -and (& $unz $vcmd) -eq ($vsc -replace "`r`n", "`n")) "$($vcmd.Length) Zeichen"
    if ($bash) {
        $tf4 = Join-Path $w 'vnc.sh'; [IO.File]::WriteAllText($tf4, ($vsc -replace "`r`n", "`n"))
        & $bash -n ($tf4 -replace '\\', '/') 2>&1 | Out-Null
        Check 'VNC-Skript: bash -n ohne Fehler' ($LASTEXITCODE -eq 0)
    }
    Remove-Item $dry -ErrorAction SilentlyContinue
    Invoke-TcRun -Action screen -Dir (Join-Path $rep 'dell-n5105-8g-64g-a1b2') -Address '127.0.0.1' *> $null
    $sl5 = Get-Content $dry -Raw
    Check 'Bildschirm: Tunnel nur zu 127.0.0.1:5900, freier lokaler Port, Waechter' ($sl5 -match '\| -L \| (\d+):127\.0\.0\.1:5900 \|' -and $sl5 -match "WATCH port=$($Matches[1])") $sl5
    Check 'Bildschirm: Host-Schluessel geprueft, ssh-Meldungen der Versuche unterdrueckt, Abbruch bei belegtem Port' ($sl5 -match 'StrictHostKeyChecking=yes' -and $sl5 -match 'LogLevel=FATAL' -and $sl5 -match 'ExitOnForwardFailure=yes' -and $sl5 -match '\| -t \| admin@127\.0\.0\.1 \|')
    Check 'Bildschirm: Waechter-Skript startet Viewer nur nach RFB-Antwort, endet mit dem Fenster' ($script:VncWatch -match "'RFB '" -and $script:VncWatch -match 'Get-Process -Id @@PARENT@@' -and $script:VncWatch -match "127\.0\.0\.1::@@PORT@@" -and $script:VncWatch -match 'RemoteResize=0')
    $wp = Get-TcFreePort; Check 'Freier Port ist ein lokaler Port' ($wp -gt 1024 -and $wp -lt 65536)
    # Viewer: Pruefsumme (ohne Download: Datei liegt schon im Cache)
    $vd = Join-Path $w 'viewer'; New-Item -ItemType Directory $vd -Force | Out-Null
    $vf = Join-Path $vd $script:VncViewer.Name; [IO.File]::WriteAllText($vf, 'kein echter viewer')
    $good = (Get-FileHash $vf -Algorithm SHA256).Hash
    Check 'Viewer: passende Pruefsumme -> Pfad' ((Get-TcVncViewer -CacheDir $vd -Url 'http://127.0.0.1:1/x' -Sha256 $good) -eq $vf)
    $vbad = $false; try { Get-TcVncViewer -CacheDir $vd -Url 'http://127.0.0.1:1/x' -Sha256 ('0' * 64) | Out-Null } catch { $vbad = $_.Exception.Message -like '*Pruefsumme falsch*' }
    Check 'Viewer: falsche Pruefsumme -> Fehler und Datei geloescht' ($vbad -and -not (Test-Path $vf))
    Check 'Viewer: feste Version mit SHA-256 und Download von SourceForge (https)' ($script:VncViewer.Sha256 -match '^[0-9A-F]{64}$' -and $script:VncViewer.Url -like 'https://sourceforge.net/projects/tigervnc/files/stable/*' -and $script:VncViewer.Name -like 'vncviewer64-*.exe')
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
    Check 'Stick-Bau kopiert .cmd nach TCDATA und .ps1 nach payload\windows' ($b -match [regex]::Escape("Copy-Item -LiteralPath (Join-Path `$SrcDir 'windows\Thin-Clients-Uebersicht.cmd') -Destination `$DataRoot") -and $b -match [regex]::Escape("Copy-Item -LiteralPath (Join-Path `$SrcDir 'windows\Thin-Clients-Uebersicht.ps1') -Destination `$wd") -and $b -match [regex]::Escape("`$wd = Join-Path `$DataRoot 'payload\windows'"))
    $pe = $null; [void][Management.Automation.Language.Parser]::ParseFile($ue, [ref]$null, [ref]$pe)
    Check 'Uebersicht.ps1: ohne Syntaxfehler' ($pe.Count -eq 0)
} finally {
    $env:TC_UEBERSICHT_DRYRUN = $null
    Remove-Item -LiteralPath $w -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
if ($fail) { Write-Host "$fail Pruefung(en) fehlgeschlagen" -ForegroundColor Red; exit 1 } else { Write-Host 'Alle Tests bestanden' -ForegroundColor Green; exit 0 }
