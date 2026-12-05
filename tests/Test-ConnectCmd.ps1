<#
.SYNOPSIS
    Test der erzeugten connect.cmd unter echtem cmd.exe (ohne Adminrechte, ohne Netzwerk).
    connect.cmd wird per Git Bash mit write_connect_cmd (src/payload/scripts/common.sh) erzeugt.
    Statt ssh.exe laeuft eine Attrappe (wird hier kompiliert), die Argumente, Existenz und
    Rechte (ACL) des Schluessels protokolliert und mit einem waehlbaren Code endet.
    Geprueft: eindeutiger Ordner %TEMP%\tc-ssh-*, Rechte nur fuer den aktuellen Benutzer,
    Aufraeumen nach ssh (auch bei Fehler), Entfernen alter Reste, fehlender Schluessel.
    Aufruf:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-ConnectCmd.ps1
    (Windows PowerShell 5.1: die ssh-Attrappe wird mit Add-Type -OutputType ConsoleApplication gebaut)
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fail = 0
function Check($name, $cond) {
    if ($cond) { Write-Host "OK   $name" } else { Write-Host "FAIL $name" -ForegroundColor Red; $script:fail++ }
}
if ($PSVersionTable.PSVersion.Major -ne 5) { Write-Host 'Bitte mit Windows PowerShell 5.1 starten (powershell.exe).'; exit 2 }
$bash = 'C:\Program Files\Git\bin\bash.exe'
if (-not (Test-Path $bash)) { Write-Host 'Git Bash fehlt - Test uebersprungen.'; exit 0 }

$w = Join-Path ([IO.Path]::GetTempPath()) ("tc-cmdtest-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$stick = Join-Path $w 'stick\reports\tc-test'
$fakeTemp = Join-Path $w 'temp mit leerzeichen'
$binDir = Join-Path $w 'bin'
New-Item -ItemType Directory -Force $stick, $fakeTemp, $binDir | Out-Null
$oldTemp = $env:TEMP; $oldTmp = $env:TMP; $oldPath = $env:Path

try {
    # --- ssh.exe-Attrappe ---------------------------------------------------------
    $cs = @'
using System; using System.IO; using System.Text;
using System.Security.AccessControl; using System.Security.Principal;
public static class P {
  public static int Main(string[] a) {
    string log = Environment.GetEnvironmentVariable("TC_STUB_LOG");
    string key = null;
    for (int i = 0; i < a.Length - 1; i++) if (a[i] == "-i") key = a[i + 1];
    var sb = new StringBuilder();
    sb.AppendLine("ARGS " + string.Join(" | ", a));
    sb.AppendLine("KEY " + key);
    bool ex = key != null && File.Exists(key);
    sb.AppendLine("KEYEXISTS " + ex);
    if (ex) {
      sb.AppendLine("KEYCONTENT " + File.ReadAllText(key).Trim());
      var acl = File.GetAccessControl(key);
      sb.AppendLine("PROTECTED " + acl.AreAccessRulesProtected);
      foreach (FileSystemAccessRule r in acl.GetAccessRules(true, true, typeof(NTAccount)))
        sb.AppendLine("ACE " + r.IdentityReference + "|" + r.FileSystemRights + "|" + r.AccessControlType + "|" + r.IsInherited);
    }
    File.AppendAllText(log, sb.ToString());
    string rc = Environment.GetEnvironmentVariable("TC_STUB_RC");
    return string.IsNullOrEmpty(rc) ? 0 : int.Parse(rc);
  }
}
'@
    Add-Type -TypeDefinition $cs -OutputAssembly (Join-Path $binDir 'ssh.exe') -OutputType ConsoleApplication

    # --- connect.cmd + Stick-Dateien erzeugen -------------------------------------
    $sh = Join-Path $w 'gen.sh'
    $common = (Join-Path $root 'src\payload\scripts\common.sh').Replace('\', '/')
    [IO.File]::WriteAllText($sh, "export TC_RUN=`"`$1/run`"`n. `"`$2`"`nwrite_connect_cmd `"`$3/connect.cmd`" 10.0.0.5 tc-test`n", (New-Object Text.UTF8Encoding $false))
    & $bash $sh.Replace('\', '/') $w.Replace('\', '/') $common $stick.Replace('\', '/')
    Check 'connect.cmd erzeugt' (Test-Path (Join-Path $stick 'connect.cmd'))
    Set-Content -Path (Join-Path $stick 'admin_ed25519') -Value 'PRIVATER-TESTSCHLUESSEL' -Encoding Ascii
    Set-Content -Path (Join-Path $stick 'known_hosts') -Value '10.0.0.5 ssh-ed25519 AAAAHOST' -Encoding Ascii

    $env:TEMP = $fakeTemp; $env:TMP = $fakeTemp
    $env:Path = "$binDir;$oldPath"
    $log = Join-Path $w 'ssh.log'
    $env:TC_STUB_LOG = $log

    function Invoke-Connect([int]$Rc) {
        Remove-Item $log -ErrorAction SilentlyContinue
        $env:TC_STUB_RC = "$Rc"
        $p = Start-Process -FilePath $env:ComSpec -ArgumentList '/c', "`"$(Join-Path $stick 'connect.cmd')`"" `
            -RedirectStandardInput (Join-Path $w 'leer.txt') -RedirectStandardOutput (Join-Path $w 'out.txt') `
            -NoNewWindow -Wait -PassThru
        return $p.ExitCode
    }
    Set-Content (Join-Path $w 'leer.txt') '' -Encoding Ascii
    function Get-Leftovers { @(Get-ChildItem -LiteralPath $fakeTemp -Directory -Filter 'tc-ssh-*' -ErrorAction SilentlyContinue) }

    # 1) Alte Reste (mit schreibgeschuetztem Schluessel) + fremder Ordner
    $old = Join-Path $fakeTemp 'tc-ssh-alt12345'
    New-Item -ItemType Directory $old | Out-Null
    $oldKey = Join-Path $old 'admin_ed25519'
    Set-Content $oldKey 'ALT' -Encoding Ascii
    & icacls.exe $oldKey /inheritance:r | Out-Null
    & icacls.exe $oldKey /grant:r "$($env:USERNAME):R" | Out-Null
    New-Item -ItemType Directory (Join-Path $fakeTemp 'anderer-ordner') | Out-Null

    # 2) ssh endet mit Fehler (255)
    $rc = Invoke-Connect 255
    $l = Get-Content $log -Raw
    Check 'ssh wurde aufgerufen'                 ($l -match 'ARGS ')
    Check 'Fehlercode von ssh wird weitergegeben' ($rc -eq 255)
    Check 'Schluessel existierte waehrend ssh'   ($l -match 'KEYEXISTS True')
    Check 'Schluessel-Inhalt korrekt kopiert'    ($l -match 'KEYCONTENT PRIVATER-TESTSCHLUESSEL')
    $key1 = ([regex]::Match($l, 'KEY (.+)')).Groups[1].Value.Trim()
    Check "Schluessel in eindeutigem Ordner (%TEMP%\tc-ssh-<Zufall>): $key1" ($key1 -match '\\tc-ssh-\d+\\admin_ed25519$' -and $key1.StartsWith($fakeTemp))
    Check 'Vererbung entfernt (geschuetzte ACL)' ($l -match 'PROTECTED True')
    $aces = [regex]::Matches($l, 'ACE (.+)') | ForEach-Object { $_.Groups[1].Value.Trim() }
    Check "genau ein Rechteeintrag: $($aces -join '; ')" (@($aces).Count -eq 1)
    Check 'nur aktueller Benutzer, nur Lesen'    (@($aces)[0] -match "\\$([regex]::Escape($env:USERNAME))\|Read" -and @($aces)[0] -match '\|Allow\|False$')
    Check 'known_hosts im selben Ordner'         ($l -match [regex]::Escape("UserKnownHostsFile=") -and $l -match 'tc-ssh-\d+\\known_hosts')
    Check 'Verbindung zu admin@10.0.0.5'          ($l -match 'admin@10\.0\.0\.5')
    Check 'nach ssh-FEHLER aufgeraeumt (kein tc-ssh-* mehr)' ((Get-Leftovers).Count -eq 0)
    Check 'alte Reste beim Start geloescht'      (-not (Test-Path $old))
    Check 'fremder Ordner bleibt unberuehrt'     (Test-Path (Join-Path $fakeTemp 'anderer-ordner'))

    # 3) ssh erfolgreich, zweiter Lauf -> anderer Ordnername
    $rc = Invoke-Connect 0
    $l2 = Get-Content $log -Raw
    $key2 = ([regex]::Match($l2, 'KEY (.+)')).Groups[1].Value.Trim()
    Check 'Erfolg: Code 0'                        ($rc -eq 0)
    Check 'nach Erfolg aufgeraeumt'               ((Get-Leftovers).Count -eq 0)
    Check 'jeder Lauf mit neuem Ordnernamen'      ($key2 -ne $key1 -and $key2 -match 'tc-ssh-\d+')

    # 4) Schluessel fehlt auf dem Stick -> Fehler, nichts bleibt liegen, ssh nicht aufgerufen
    Remove-Item (Join-Path $stick 'admin_ed25519')
    $rc = Invoke-Connect 0
    Check 'fehlender Schluessel: Fehlercode'      ($rc -ne 0)
    Check 'fehlender Schluessel: ssh nicht gestartet' (-not (Test-Path $log))
    Check 'fehlender Schluessel: Meldung'         ((Get-Content (Join-Path $w 'out.txt') -Raw) -match 'Schluessel nicht gefunden')
    Check 'fehlender Schluessel: aufgeraeumt'     ((Get-Leftovers).Count -eq 0)
}
finally {
    $env:TEMP = $oldTemp; $env:TMP = $oldTmp; $env:Path = $oldPath
    Remove-Item Env:TC_STUB_LOG, Env:TC_STUB_RC -ErrorAction SilentlyContinue
    & icacls.exe $w /grant "$($env:USERNAME):F" /T /C 2>&1 | Out-Null
    Remove-Item -Recurse -Force $w -ErrorAction SilentlyContinue
}
Write-Host ''
if ($fail) { Write-Host "$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 } else { Write-Host 'Alle Tests bestanden' -ForegroundColor Green; exit 0 }
