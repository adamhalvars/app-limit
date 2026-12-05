<#
  AppLimit - föräldrakontroll för lokala Windows-konton
  =====================================================
  * Inloggningstider (vilka klockslag kontot får logga in)
  * Tidsgräns per program och dag
  * Tvingad paus efter en viss tids spelande
  * Kontotyp (standard/administratör)
  * "Min tid" - fönster där vem som helst kan se hur mycket tid som är kvar

  Inställningsfönstret kräver administratör. "Min tid" kräver det inte.

  FÖRSTA GÅNGEN (PowerShell):
      Unblock-File .\AppLimit.ps1
      powershell -ExecutionPolicy Bypass -File .\AppLimit.ps1
  och tryck "Installera / uppdatera".
#>
param([switch]$Tjanst, [switch]$Visa)

# ------------------------------------------------------------------ Sökvägar
$InstMapp   = Join-Path $env:ProgramFiles 'AppLimit'
$InstSkript = Join-Path $InstMapp 'AppLimit.ps1'
$DataMapp   = Join-Path $env:ProgramData 'AppLimit'          # bara admin
$KonfigFil  = Join-Path $DataMapp 'config.json'
$DataFil    = Join-Path $DataMapp 'forbrukning.json'
$LoggFil    = Join-Path $DataMapp 'logg.txt'
$StatusMapp = Join-Path $env:ProgramData 'AppLimitStatus'    # alla får läsa
$StatusFil  = Join-Path $StatusMapp 'status.json'
$Uppgift    = 'AppLimit'
$AdminSid   = 'S-1-5-32-544'
$UsersSid   = 'S-1-5-32-545'
$PsExe      = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

# ------------------------------------------------------------------ Gemensamt
function Las-Json($fil) {
    if (Test-Path -LiteralPath $fil) {
        try { return (Get-Content -LiteralPath $fil -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
    }
    return $null
}

function Sakra-Mappar {
    if (-not (Test-Path -LiteralPath $DataMapp))   { New-Item -ItemType Directory -Path $DataMapp -Force | Out-Null }
    if (-not (Test-Path -LiteralPath $StatusMapp)) { New-Item -ItemType Directory -Path $StatusMapp -Force | Out-Null }
    & icacls.exe $DataMapp   /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' *> $null
    & icacls.exe $StatusMapp /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' *> $null
}

function Spara-Json($obj, $fil) {
    $mapp = Split-Path -Parent $fil
    if (-not (Test-Path -LiteralPath $mapp)) { Sakra-Mappar }
    ConvertTo-Json -InputObject $obj -Depth 5 | Set-Content -LiteralPath $fil -Encoding UTF8
}

function Till-Hash($obj, [switch]$Tal) {
    $h = @{}
    if ($obj) {
        foreach ($p in $obj.PSObject.Properties) { $h[$p.Name] = $(if ($Tal) { [double]$p.Value } else { $p.Value }) }
    }
    return $h
}

function Till-Tid($v) {
    if ($v -is [datetime]) { return $v }
    return [datetime]::Parse([string]$v, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
}

# Dagens tillstånd: använd tid, sammanhängande tid, pauser
function Las-Tillstand($datum) {
    $st = @{ Sekunder = @{}; Sammanhang = @{}; SenastIgang = @{}; PausSlut = @{} }
    $d = Las-Json $DataFil
    if ($d -and $d.Datum -eq $datum) {
        $st.Sekunder    = Till-Hash $d.Sekunder -Tal
        $st.Sammanhang  = Till-Hash $d.Sammanhang -Tal
        $st.SenastIgang = Till-Hash $d.SenastIgang
        $st.PausSlut    = Till-Hash $d.PausSlut
    }
    return $st
}

function Spara-Tillstand($datum, $st) {
    Spara-Json ([pscustomobject]@{
        Datum = $datum; Sekunder = $st.Sekunder; Sammanhang = $st.Sammanhang
        SenastIgang = $st.SenastIgang; PausSlut = $st.PausSlut }) $DataFil
}

function Logga($text) {
    try {
        if ((Test-Path -LiteralPath $LoggFil) -and ((Get-Item -LiteralPath $LoggFil).Length -gt 1MB)) {
            Remove-Item -LiteralPath $LoggFil -Force
        }
        Add-Content -LiteralPath $LoggFil -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $text) -Encoding UTF8
    } catch { }
}

function Anvandarens-Processer($anvandare) {
    @(Get-Process -IncludeUserName -ErrorAction SilentlyContinue |
      Where-Object { $_.UserName -and (($_.UserName -split '\\')[-1] -eq $anvandare) })
}

# Inloggningstider -> 168 timmar (söndag 00 = index 0) i lokal tid. $null = ingen begränsning.
function UtcOffset { [int][TimeZoneInfo]::Local.GetUtcOffset((Get-Date)).TotalHours }

function Las-Tillatna($anv) {
    $u = [ADSI]"WinNT://$env:COMPUTERNAME/$anv,user"
    $b = $u.Properties['LoginHours'].Value
    if (-not $b -or @($b | Where-Object { $_ -ne 255 }).Count -eq 0) { return $null }
    $off = UtcOffset
    $t = New-Object bool[] 168
    for ($i = 0; $i -lt 168; $i++) {
        $bit = ($b[[int][math]::Floor($i / 8)] -shr ($i % 8)) -band 1
        $t[($i + $off + 168) % 168] = ($bit -eq 1)
    }
    return ,$t
}

function Ny($typ, $x, $y, $w, $h, $text) {
    $c = New-Object "System.Windows.Forms.$typ"
    $c.Location = New-Object Drawing.Point($x, $y)
    $c.Size     = New-Object Drawing.Size($w, $h)
    if ($text) { $c.Text = $text }
    return $c
}

# Pausinfo för en rad: text att visa
function Paus-Text($g, $st, $nu) {
    $namn = $g.Namn
    if ($st.PausSlut[$namn]) {
        $ps = Till-Tid $st.PausSlut[$namn]
        if ($nu -lt $ps) { return ('Paus till {0:HH:mm}' -f $ps) }
    }
    $efter = [double]$g.PausEfter * 60; $langd = [double]$g.PausLangd * 60
    if ($efter -le 0 -or $langd -le 0) { return '' }
    $samm = [double]$st.Sammanhang[$namn]
    if ($st.SenastIgang[$namn] -and (($nu - (Till-Tid $st.SenastIgang[$namn])).TotalSeconds -ge $langd)) { $samm = 0 }
    return ('Paus om {0} min' -f [math]::Ceiling([math]::Max(0, $efter - $samm) / 60))
}

# ================================================================== TJÄNST
# Körs i bakgrunden av den schemalagda uppgiften (som SYSTEM).
if ($Tjanst) {
    $msgExe = Join-Path $env:SystemRoot 'System32\msg.exe'
    function Skicka($anv, $text) { if (Test-Path $msgExe) { & $msgExe $anv /TIME:60 $text *> $null } }
    function Stoppa($lista) { foreach ($p in $lista) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } } }

    Sakra-Mappar
    $varnad = @{}; $stoppad = @{}; $dag = ''
    $senast = Get-Date
    Logga 'Bevakningen startad'

    while ($true) {
        Start-Sleep -Seconds 10
        try {
            $nu = Get-Date
            $delta = ($nu - $senast).TotalSeconds
            $senast = $nu
            if ($delta -lt 0 -or $delta -gt 60) { $delta = 10 }   # t.ex. efter viloläge

            $k = Las-Json $KonfigFil
            if (-not $k -or -not $k.Anvandare) { continue }
            $anvNamn = [string]$k.Anvandare

            $idag = $nu.ToString('yyyy-MM-dd')
            if ($dag -ne $idag) { $varnad = @{}; $stoppad = @{}; $dag = $idag }

            $st     = Las-Tillstand $idag
            $procs  = Anvandarens-Processer $anvNamn
            $andrad = $false
            $varna  = 5; if ($null -ne $k.VarnaMinuter) { $varna = [int]$k.VarnaMinuter }
            $status = New-Object System.Collections.ArrayList

            foreach ($g in @($k.Granser)) {
                if (-not $g) { continue }
                $namn      = [string]$g.Namn
                $grans     = [double]$g.Minuter * 60
                $pausEfter = [double]$g.PausEfter * 60
                $pausLangd = [double]$g.PausLangd * 60
                $harPaus   = ($pausEfter -gt 0 -and $pausLangd -gt 0)
                $anv       = [double]$st.Sekunder[$namn]

                # Är en paus slut?
                $pausSlut = $null
                if ($st.PausSlut[$namn]) {
                    $pausSlut = Till-Tid $st.PausSlut[$namn]
                    if ($nu -ge $pausSlut) {
                        $st.PausSlut.Remove($namn); $st.Sammanhang[$namn] = 0.0
                        $pausSlut = $null; $andrad = $true
                    }
                }

                if ($g.Aktiv) {
                    $namnLista = @($g.Processer | ForEach-Object { ([string]$_).Trim() -replace '\.exe$', '' } | Where-Object { $_ })
                    $traffar   = @($procs | Where-Object { $namnLista -contains $_.ProcessName })
                    $nyckel    = $namn

                    if ($traffar.Count -gt 0) {
                        $kanMeddela = (-not $stoppad[$nyckel]) -or (($nu - $stoppad[$nyckel]).TotalSeconds -gt 60)

                        if ($pausSlut) {
                            Stoppa $traffar
                            if ($kanMeddela) { Skicka $anvNamn ("Paus! $namn kan startas igen kl. {0:HH:mm}." -f $pausSlut); $stoppad[$nyckel] = $nu }
                        }
                        elseif ($anv -ge $grans) {
                            Stoppa $traffar
                            if ($kanMeddela) { Skicka $anvNamn "Tiden för $namn är slut för idag."; Logga "Stoppade $namn (dagens tid slut)"; $stoppad[$nyckel] = $nu }
                        }
                        else {
                            # Har programmet varit avstängt minst lika länge som pausen? Då räknas det som paus.
                            if ($harPaus -and $st.SenastIgang[$namn]) {
                                if (($nu - (Till-Tid $st.SenastIgang[$namn])).TotalSeconds -ge $pausLangd) { $st.Sammanhang[$namn] = 0.0 }
                            }
                            $anv += $delta
                            $samm = [double]$st.Sammanhang[$namn] + $delta
                            $st.Sekunder[$namn] = $anv; $st.Sammanhang[$namn] = $samm
                            $st.SenastIgang[$namn] = $nu.ToString('o'); $andrad = $true

                            if ($anv -ge $grans) {
                                Stoppa $traffar
                                Skicka $anvNamn "Tiden för $namn är slut för idag."
                                Logga "Stoppade $namn (dagens tid slut)"; $stoppad[$nyckel] = $nu
                            }
                            elseif ($harPaus -and $samm -ge $pausEfter) {
                                $ps = $nu.AddSeconds($pausLangd)
                                $st.PausSlut[$namn] = $ps.ToString('o')
                                Stoppa $traffar
                                Skicka $anvNamn ("Dags för paus! $namn kan startas igen kl. {0:HH:mm}." -f $ps)
                                Logga ("Paus för $namn till {0:HH:mm}" -f $ps); $stoppad[$nyckel] = $nu
                            }
                            else {
                                $kvarDag = $grans - $anv
                                if ($kvarDag -le $varna * 60) {
                                    if (-not $varnad["dag:$namn"]) { Skicka $anvNamn "$($namn): $([math]::Ceiling($kvarDag / 60)) minuter kvar idag."; $varnad["dag:$namn"] = $true }
                                } else { $varnad["dag:$namn"] = $false }

                                if ($harPaus) {
                                    $tillPaus = $pausEfter - $samm
                                    if ($tillPaus -le $varna * 60 -and $tillPaus -lt $kvarDag) {
                                        if (-not $varnad["paus:$namn"]) { Skicka $anvNamn "$($namn): paus om $([math]::Ceiling($tillPaus / 60)) minuter."; $varnad["paus:$namn"] = $true }
                                    } else { $varnad["paus:$namn"] = $false }
                                }
                            }
                        }
                    }
                }

                [void]$status.Add([pscustomobject]@{
                    Namn      = $namn
                    Aktiv     = [bool]$g.Aktiv
                    AnvantMin = [int][math]::Floor($anv / 60)
                    GransMin  = [int]$g.Minuter
                    KvarMin   = [int][math]::Ceiling([math]::Max(0, $grans - $anv) / 60)
                    Paus      = $(if ($g.Aktiv) { Paus-Text $g $st $nu } else { '' })
                })
            }

            if ($andrad) { Spara-Tillstand $idag $st }
            try { Spara-Json ([pscustomobject]@{ Uppdaterad = $nu.ToString('o'); Anvandare = $anvNamn; Program = @($status) }) $StatusFil } catch { }
        }
        catch { Logga "Fel: $($_.Exception.Message)" }
    }
}

# ================================================================== MIN TID (ingen admin krävs)
if ($Visa) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()

    $f = New-Object Windows.Forms.Form
    $f.Text = 'Min tid'
    $f.ClientSize = New-Object Drawing.Size(470, 300)
    $f.StartPosition = 'CenterScreen'
    $f.FormBorderStyle = 'FixedSingle'; $f.MaximizeBox = $false
    $f.Font = New-Object Drawing.Font('Segoe UI', 10)

    $lblRubrik = Ny Label 12 10 446 26 "Hej $env:USERNAME!"
    $lblRubrik.Font = New-Object Drawing.Font('Segoe UI', 12, [Drawing.FontStyle]::Bold)
    $lblInlogg = Ny Label 12 40 446 22 ''
    $gridV = Ny DataGridView 12 68 446 190
    $gridV.ReadOnly = $true; $gridV.AllowUserToAddRows = $false; $gridV.RowHeadersVisible = $false
    $gridV.AutoSizeColumnsMode = 'Fill'; $gridV.SelectionMode = 'FullRowSelect'
    $gridV.BackgroundColor = [Drawing.SystemColors]::Window
    foreach ($c in 'Program', 'Kvar idag', 'Paus') { $gridV.Columns.Add($c, $c) | Out-Null }
    $lblUppd = Ny Label 12 266 446 22 ''
    $lblUppd.ForeColor = [Drawing.Color]::Gray
    $f.Controls.AddRange(@($lblRubrik, $lblInlogg, $gridV, $lblUppd))

    function Uppdatera-Visa {
        # Inloggningstid
        try {
            $t = Las-Tillatna $env:USERNAME
            if ($null -eq $t) { $lblInlogg.Text = 'Du har ingen gräns för inloggningstid.' }
            else {
                $nu = Get-Date
                $l = [int]$nu.DayOfWeek * 24 + $nu.Hour
                $slut = $null
                for ($i = 0; $i -lt 168; $i++) { if (-not $t[($l + $i) % 168]) { $slut = $nu.Date.AddHours($nu.Hour + $i); break } }
                if (-not $slut) { $lblInlogg.Text = '' }
                elseif ($slut.Date -eq $nu.Date) { $lblInlogg.Text = ('Datortid idag till kl. {0:HH:mm}' -f $slut) }
                else { $lblInlogg.Text = ('Datortid till {0:dddd} kl. {0:HH:mm}' -f $slut) }
            }
        } catch { $lblInlogg.Text = '' }

        # Programtid
        $s = $null
        try { $s = Las-Json $StatusFil } catch { }
        $gridV.Rows.Clear()
        if (-not $s) { $lblUppd.Text = 'Ingen information ännu.'; return }
        foreach ($p in @($s.Program)) {
            if (-not $p) { continue }
            if (-not $p.Aktiv) { $kvar = 'Ingen gräns' }
            elseif ($p.KvarMin -le 0) { $kvar = 'Slut för idag' }
            else { $kvar = "$($p.KvarMin) min (av $($p.GransMin))" }
            $i = $gridV.Rows.Add($p.Namn, $kvar, $p.Paus)
            if ($p.Aktiv -and $p.KvarMin -le 0) { $gridV.Rows[$i].DefaultCellStyle.ForeColor = [Drawing.Color]::DarkRed }
            elseif ($p.Paus -like 'Paus till*') { $gridV.Rows[$i].DefaultCellStyle.ForeColor = [Drawing.Color]::DarkOrange }
        }
        $gridV.ClearSelection()
        try {
            $upp = Till-Tid $s.Uppdaterad
            if (((Get-Date) - $upp).TotalSeconds -gt 90) {
                $lblUppd.Text = 'Bevakningen verkar inte vara igång just nu.'; $lblUppd.ForeColor = [Drawing.Color]::DarkRed
            } else {
                $txt = 'Uppdaterad {0:HH:mm:ss}' -f $upp
                if ($s.Anvandare -and $s.Anvandare -ne $env:USERNAME) { $txt += "  (gränserna gäller kontot $($s.Anvandare))" }
                $lblUppd.Text = $txt; $lblUppd.ForeColor = [Drawing.Color]::Gray
            }
        } catch { }
    }

    $tv = New-Object Windows.Forms.Timer
    $tv.Interval = 5000
    $tv.Add_Tick({ Uppdatera-Visa })
    $f.Add_Shown({ Uppdatera-Visa; $tv.Start() })
    $f.Add_FormClosed({ $tv.Stop() })
    [void]$f.ShowDialog()
    exit
}

# ================================================================== INSTÄLLNINGAR (admin)

$arAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
             [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $arAdmin) {
    try {
        Start-Process $PsExe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    } catch {
        Add-Type -AssemblyName System.Windows.Forms
        [Windows.Forms.MessageBox]::Show('Inställningarna kräver administratörsbehörighet.', 'AppLimit', 'OK', 'Stop') | Out-Null
    }
    exit
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

function Meddela($text, $ikon = 'Information') {
    [Windows.Forms.MessageBox]::Show($text, 'AppLimit', 'OK', $ikon) | Out-Null
}
function Fraga($text) {
    return ([Windows.Forms.MessageBox]::Show($text, 'AppLimit', 'YesNo', 'Question') -eq 'Yes')
}

# ---- Konton och grupper ----
function Gruppnamn($sid) {
    (New-Object Security.Principal.SecurityIdentifier $sid).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
}
function Grupp($sid) { [ADSI]"WinNT://$env:COMPUTERNAME/$(Gruppnamn $sid),group" }
function Gruppmedlemmar($sid) {
    @((Grupp $sid).Invoke('Members') | ForEach-Object { $_.GetType().InvokeMember('Name', 'GetProperty', $null, $_, $null) })
}

# ---- Inloggningstider ----
function Hamta-Inloggningstider($anv) {
    try { $till = Las-Tillatna $anv } catch { return "Kunde inte läsa: $($_.Exception.Message)" }
    if ($null -eq $till) { return 'Ingen begränsning - kontot får logga in alla tider.' }
    $kultur = Get-Culture
    $rader = foreach ($d in 1, 2, 3, 4, 5, 6, 0) {
        $intervall = @(); $start = $null
        for ($h = 0; $h -le 24; $h++) {
            $pa = ($h -lt 24) -and $till[$d * 24 + $h]
            if ($pa -and $null -eq $start) { $start = $h }
            if (-not $pa -and $null -ne $start) { $intervall += ('{0:00}:00 - {1:00}:00' -f $start, $h); $start = $null }
        }
        $txt = if ($intervall.Count) { $intervall -join ',  ' } else { 'Spärrad hela dagen' }
        '{0,-9} {1}' -f $kultur.TextInfo.ToTitleCase($kultur.DateTimeFormat.DayNames[$d]), $txt
    }
    return ($rader -join "`r`n")
}

function Skriv-LoginHours($anv, [bool[]]$tillLokal) {
    $off = UtcOffset
    $b = New-Object byte[] 21
    for ($l = 0; $l -lt 168; $l++) {
        if ($tillLokal[$l]) {
            $i = ($l - $off + 168) % 168
            $idx = [int][math]::Floor($i / 8)
            $b[$idx] = $b[$idx] -bor (1 -shl ($i % 8))
        }
    }
    $u = [ADSI]"WinNT://$env:COMPUTERNAME/$anv,user"
    $u.Put('LoginHours', $b)
    $u.SetInfo()
}

function Satt-Inloggningstider($anv, [int]$fran, [int]$till) {
    $tid = '{0:00}:00-{1:00}:00' -f $fran, $till
    $k   = Get-Culture
    $man = $k.TextInfo.ToTitleCase($k.DateTimeFormat.DayNames[1])
    $son = $k.TextInfo.ToTitleCase($k.DateTimeFormat.DayNames[0])
    foreach ($arg in @("$man-$son,$tid", "M-Su,$tid", "Monday-Sunday,$tid")) {
        & net.exe user $anv "/times:$arg" *> $null
        if ($LASTEXITCODE -eq 0) { return }
    }
    $t = New-Object bool[] 168
    foreach ($d in 0..6) { for ($h = $fran; $h -lt $till; $h++) { $t[$d * 24 + $h] = $true } }
    Skriv-LoginHours $anv $t
}

function Ta-Bort-Inloggningstider($anv) {
    foreach ($arg in 'all', 'alla') {
        & net.exe user $anv "/times:$arg" *> $null
        if ($LASTEXITCODE -eq 0) { return }
    }
    $t = New-Object bool[] 168
    for ($i = 0; $i -lt 168; $i++) { $t[$i] = $true }
    Skriv-LoginHours $anv $t
}

# ---- Installation ----
function Skapa-Genvag($fil, $argument, $ikon, $beskrivning) {
    $ws  = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut($fil)
    $lnk.TargetPath   = $PsExe
    $lnk.Arguments    = $argument
    $lnk.IconLocation = $ikon
    $lnk.Description  = $beskrivning
    $lnk.Save()
}
$GenvagAdmin = Join-Path ([Environment]::GetFolderPath('Desktop')) 'AppLimit.lnk'
$GenvagMinTid = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Min tid.lnk'

function Installera {
    New-Item -ItemType Directory -Path $InstMapp -Force | Out-Null
    if ($PSCommandPath -ne $InstSkript) { Copy-Item -LiteralPath $PSCommandPath -Destination $InstSkript -Force }
    Sakra-Mappar
    Remove-Item -LiteralPath (Join-Path $DataMapp 'AppLimit.ps1') -Force -ErrorAction SilentlyContinue   # gammal version

    if (Get-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue
    }
    $act = New-ScheduledTaskAction -Execute $PsExe `
           -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`" -Tjanst"
    $trg = New-ScheduledTaskTrigger -AtStartup
    $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
           -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
           -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $Uppgift -Action $act -Trigger $trg -Principal $prn -Settings $set -Force -ErrorAction Stop | Out-Null
    Start-ScheduledTask -TaskName $Uppgift

    Skapa-Genvag $GenvagAdmin "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`"" `
                 "$env:SystemRoot\System32\shell32.dll,47" 'AppLimit - inställningar'
    Skapa-Genvag $GenvagMinTid "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`" -Visa" `
                 "$env:SystemRoot\System32\shell32.dll,265" 'Se hur mycket tid du har kvar'
}

function Avinstallera {
    Stop-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $Uppgift -Confirm:$false -ErrorAction SilentlyContinue
    Set-Location $env:SystemRoot
    foreach ($p in $DataMapp, $StatusMapp, $InstMapp) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    foreach ($p in $GenvagAdmin, $GenvagMinTid) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
}

# ---- Fönster ----
$form = New-Object Windows.Forms.Form
$form.Text = 'AppLimit - föräldrakontroll'
$form.ClientSize = New-Object Drawing.Size(760, 590)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.Font = New-Object Drawing.Font('Segoe UI', 9)

$lblKonto  = Ny Label     12  14 150  20 'Konto som begränsas:'
$cmbKonto  = Ny ComboBox 165  10 180  24
$cmbKonto.DropDownStyle = 'DropDownList'
$lblTyp    = Ny Label    360  14 220  20 'Kontotyp:'
$btnTyp    = Ny Button   600   9 150  27 'Gör till standardkonto'
$lblTjanst = Ny Label     12  50 390  20 'Programbevakning:'
$btnInst   = Ny Button   410  45 165  27 'Installera / uppdatera'
$btnAvinst = Ny Button   585  45 165  27 'Avinstallera'
$form.Controls.AddRange(@($lblKonto, $cmbKonto, $lblTyp, $btnTyp, $lblTjanst, $btnInst, $btnAvinst))

$tabs = Ny TabControl 10 85 740 495
$form.Controls.Add($tabs)
$tab1 = New-Object Windows.Forms.TabPage 'Inloggningstider'
$tab2 = New-Object Windows.Forms.TabPage 'Programgränser och pauser'
$tab3 = New-Object Windows.Forms.TabPage 'Status idag'
$tabs.TabPages.AddRange(@($tab1, $tab2, $tab3))

# --- Flik 1: Inloggningstider ---
$lbl1     = Ny Label    10  12 400  20 'Nuvarande tillåtna inloggningstider:'
$txtTider = Ny TextBox  10  35 710 175
$txtTider.Multiline = $true; $txtTider.ReadOnly = $true
$txtTider.Font = New-Object Drawing.Font('Consolas', 10)
$lbl2     = Ny Label    10 232 210  20 'Tillåt inloggning varje dag från kl.'
$numFran  = Ny NumericUpDown 222 229 55 24
$numFran.Minimum = 0;  $numFran.Maximum = 23; $numFran.Value = 7
$lbl3     = Ny Label   285 232  35  20 'till'
$numTill  = Ny NumericUpDown 320 229 55 24
$numTill.Minimum = 1;  $numTill.Maximum = 24; $numTill.Value = 19
$btnSparaTider = Ny Button 10 270 230 32 'Spara tider (alla dagar)'
$btnAllaTider  = Ny Button 250 270 230 32 'Ta bort begränsningen'
$lblNot1  = Ny Label    10 320 710 80 ("Den som redan är inloggad när tiden går ut loggas inte ut automatiskt.`r`n`r`n" +
            "Windows sparar tiderna i UTC, så de förskjuts en timme vid sommar-/vintertid. " +
            "Tryck 'Spara tider' igen efter tidsomställningen.")
$tab1.Controls.AddRange(@($lbl1, $txtTider, $lbl2, $numFran, $lbl3, $numTill, $btnSparaTider, $btnAllaTider, $lblNot1))

# --- Flik 2: Programgränser och pauser ---
$grid = Ny DataGridView 10 10 710 290
$grid.AllowUserToAddRows = $true
$grid.RowHeadersWidth = 25
$grid.BackgroundColor = [Drawing.SystemColors]::Window
$colAktiv = New-Object Windows.Forms.DataGridViewCheckBoxColumn
$colAktiv.Name = 'Aktiv'; $colAktiv.HeaderText = 'På'; $colAktiv.Width = 35
$grid.Columns.Add($colAktiv) | Out-Null
$grid.Columns.Add('Namn', 'Namn') | Out-Null
$grid.Columns.Add('Processer', 'Processnamn (utan .exe)') | Out-Null
$grid.Columns.Add('Minuter', 'Min/dag') | Out-Null
$grid.Columns.Add('PausEfter', 'Paus efter (min)') | Out-Null
$grid.Columns.Add('PausLangd', 'Pausens längd (min)') | Out-Null
$grid.Columns['Namn'].Width = 110
$grid.Columns['Processer'].AutoSizeMode = 'Fill'
$grid.Columns['Minuter'].Width = 65
$grid.Columns['PausEfter'].Width = 95
$grid.Columns['PausLangd'].Width = 115

$btnValj   = Ny Button  10 310 240 30 'Lägg till från körande program...'
$btnTaBort = Ny Button 260 310 130 30 'Ta bort markerad'
$lbl4      = Ny Label   10 357 230  20 'Varna så här många minuter innan:'
$numVarna  = Ny NumericUpDown 245 354 55 24
$numVarna.Minimum = 0; $numVarna.Maximum = 60; $numVarna.Value = 5
$btnSparaGr = Ny Button 10 392 230 32 'Spara programgränser'
$lblNot2   = Ny Label  250 345 470 110 ("Exempel: Paus efter 60 och Pausens längd 15 = efter en timmes spelande stängs " +
             "programmet och går inte att starta på 15 minuter. 0 = ingen paus. Stänger han själv av programmet " +
             "minst lika länge som pausen räknas det som paus.`r`n`r`n" +
             "Processnamn: Aktivitetshanteraren > Information. Flera processer på samma rad (kommaseparerade) delar på tiden.")
$tab2.Controls.AddRange(@($grid, $btnValj, $btnTaBort, $lbl4, $numVarna, $btnSparaGr, $lblNot2))

# --- Flik 3: Status idag ---
$gridS = Ny DataGridView 10 10 710 290
$gridS.ReadOnly = $true
$gridS.AllowUserToAddRows = $false
$gridS.AllowUserToDeleteRows = $false
$gridS.RowHeadersVisible = $false
$gridS.SelectionMode = 'FullRowSelect'
$gridS.MultiSelect = $false
$gridS.AutoSizeColumnsMode = 'Fill'
$gridS.BackgroundColor = [Drawing.SystemColors]::Window
foreach ($c in 'Program', 'Använt (min)', 'Gräns (min)', 'Kvar (min)', 'Paus') { $gridS.Columns.Add($c, $c) | Out-Null }

$btn15    = Ny Button  10 310 100 30 '+15 min'
$btn30    = Ny Button 120 310 100 30 '+30 min'
$btnNoll  = Ny Button 230 310 150 30 'Nollställ markerad'
$btnPaus  = Ny Button 390 310 120 30 'Avbryt paus'
$btnLogg  = Ny Button 520 310 120 30 'Visa logg'
$lblNot3  = Ny Label   10 355 710 40 ("Listan uppdateras var 5:e sekund. Extra tid gäller bara idag. " +
            "Genvägen 'Min tid' på allas skrivbord visar återstående tid utan att kräva administratör.")
$tab3.Controls.AddRange(@($gridS, $btn15, $btn30, $btnNoll, $btnPaus, $btnLogg, $lblNot3))

# ---- Uppdateringsfunktioner ----
function Valt-Konto { [string]$cmbKonto.SelectedItem }
function Idag { (Get-Date).ToString('yyyy-MM-dd') }

function Uppdatera-Konto {
    $u = Valt-Konto
    if (-not $u) { return }
    $txtTider.Text = Hamta-Inloggningstider $u
    $txtTider.SelectionLength = 0
    if ((Gruppmedlemmar $AdminSid) -contains $u) {
        $lblTyp.Text = 'Kontotyp: Administratör'; $lblTyp.ForeColor = [Drawing.Color]::DarkRed
        $btnTyp.Text = 'Gör till standardkonto'
    } else {
        $lblTyp.Text = 'Kontotyp: Standardkonto'; $lblTyp.ForeColor = [Drawing.Color]::DarkGreen
        $btnTyp.Text = 'Gör till administratör'
    }
}

function Uppdatera-Tjanst {
    $t = Get-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue
    if (-not $t) {
        $lblTjanst.Text = 'Programbevakning: inte installerad'; $lblTjanst.ForeColor = [Drawing.Color]::DarkRed
    } elseif ($t.Actions[0].Arguments -notmatch '-Tjanst' -or -not (Test-Path -LiteralPath $StatusMapp)) {
        $lblTjanst.Text = 'Programbevakning: gammal version - tryck Installera / uppdatera'; $lblTjanst.ForeColor = [Drawing.Color]::DarkOrange
    } elseif ($t.State -eq 'Running') {
        $lblTjanst.Text = 'Programbevakning: körs'; $lblTjanst.ForeColor = [Drawing.Color]::DarkGreen
    } else {
        $lblTjanst.Text = "Programbevakning: installerad men körs inte ($($t.State))"; $lblTjanst.ForeColor = [Drawing.Color]::DarkOrange
    }
}

function Uppdatera-Status {
    $markerad = $null
    if ($gridS.SelectedRows.Count) { $markerad = [string]$gridS.SelectedRows[0].Cells[0].Value }
    $gridS.Rows.Clear()
    $k = Las-Json $KonfigFil
    if (-not $k) { return }
    $nu = Get-Date
    $st = Las-Tillstand (Idag)
    foreach ($g in @($k.Granser)) {
        if (-not $g) { continue }
        $anv  = [math]::Floor([double]$st.Sekunder[$g.Namn] / 60)
        $kvar = [math]::Max(0, [int]$g.Minuter - $anv)
        $paus = if ($g.Aktiv) { Paus-Text $g $st $nu } else { 'avstängd' }
        $i = $gridS.Rows.Add($g.Namn, $anv, $g.Minuter, $kvar, $paus)
        if (-not $g.Aktiv) { $gridS.Rows[$i].DefaultCellStyle.ForeColor = [Drawing.Color]::Gray }
    }
    $gridS.ClearSelection()
    foreach ($r in $gridS.Rows) { if ([string]$r.Cells[0].Value -eq $markerad) { $r.Selected = $true } }
}

function Ladda-Granser {
    $grid.Rows.Clear()
    $k = Las-Json $KonfigFil
    if (-not $k) { return }
    if ($null -ne $k.VarnaMinuter) { $numVarna.Value = [math]::Min(60, [math]::Max(0, [int]$k.VarnaMinuter)) }
    foreach ($g in @($k.Granser)) {
        if ($g) {
            $grid.Rows.Add([bool]$g.Aktiv, $g.Namn, (@($g.Processer) -join ', '), $g.Minuter,
                           [int]$g.PausEfter, [int]$g.PausLangd) | Out-Null
        }
    }
}

function Markerat-Program {
    if ($gridS.SelectedRows.Count -eq 0) { Meddela 'Markera ett program i listan först.'; return $null }
    return [string]$gridS.SelectedRows[0].Cells[0].Value
}

function Ge-Extra($minuter) {
    $namn = Markerat-Program; if (-not $namn) { return }
    $st = Las-Tillstand (Idag)
    if ($minuter -lt 0) { $st.Sekunder[$namn] = 0.0 }
    else { $st.Sekunder[$namn] = [math]::Max(0.0, [double]$st.Sekunder[$namn] - $minuter * 60) }
    Spara-Tillstand (Idag) $st
    Logga $(if ($minuter -lt 0) { "Nollställde $namn" } else { "Gav $minuter min extra på $namn" })
    Uppdatera-Status
}

# ---- Händelser ----
$cmbKonto.Add_SelectedIndexChanged({ Uppdatera-Konto })

$btnTyp.Add_Click({
    $u = Valt-Konto; if (-not $u) { return }
    try {
        $admins = Gruppmedlemmar $AdminSid
        if ($admins -contains $u) {
            $andra = @(Get-LocalUser | Where-Object { $_.Enabled -and $_.Name -ne $u -and ($admins -contains $_.Name) })
            if ($andra.Count -eq 0) {
                Meddela "Det finns inget annat aktivt administratörskonto på datorn.`r`nSkapa ett först, annars kan ingen ändra inställningarna efteråt." 'Warning'
                return
            }
            $extra = if ($u -eq $env:USERNAME) { "`r`n`r`nOBS: Det är kontot du är inloggad på nu." } else { '' }
            if (-not (Fraga "Göra $u till standardkonto?`r`nÄndringen gäller från nästa inloggning.$extra")) { return }
            (Grupp $AdminSid).Remove("WinNT://$env:COMPUTERNAME/$u")
            if (-not ((Gruppmedlemmar $UsersSid) -contains $u)) { (Grupp $UsersSid).Add("WinNT://$env:COMPUTERNAME/$u") }
            Logga "$u gjordes till standardkonto"
        } else {
            if (-not (Fraga "Göra $u till administratör?`r`nDå kan $u ta bort alla begränsningar själv.")) { return }
            (Grupp $AdminSid).Add("WinNT://$env:COMPUTERNAME/$u")
            Logga "$u gjordes till administratör"
        }
    } catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    Uppdatera-Konto
})

$btnSparaTider.Add_Click({
    $u = Valt-Konto; if (-not $u) { return }
    $f = [int]$numFran.Value; $t = [int]$numTill.Value
    if ($t -le $f) { Meddela 'Sluttiden måste vara senare än starttiden.' 'Warning'; return }
    try {
        Satt-Inloggningstider $u $f $t
        Logga ("Inloggningstider för {0}: {1:00}-{2:00}" -f $u, $f, $t)
    } catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    Uppdatera-Konto
})

$btnAllaTider.Add_Click({
    $u = Valt-Konto; if (-not $u) { return }
    if (-not (Fraga "Låta $u logga in alla tider?")) { return }
    try { Ta-Bort-Inloggningstider $u; Logga "Inloggningstider borttagna för $u" }
    catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    Uppdatera-Konto
})

$btnValj.Add_Click({
    $u = Valt-Konto
    $lista = @(Get-Process -IncludeUserName -ErrorAction SilentlyContinue |
        Where-Object { $_.UserName -and ((($_.UserName -split '\\')[-1] -eq $u) -or $_.MainWindowTitle) } |
        Sort-Object ProcessName -Unique |
        Select-Object @{ n = 'Processnamn'; e = { $_.ProcessName } },
                      @{ n = 'Användare';   e = { ($_.UserName -split '\\')[-1] } },
                      @{ n = 'Fönster';     e = { $_.MainWindowTitle } },
                      @{ n = 'Sökväg';      e = { $_.Path } })
    if ($lista.Count -eq 0) { Meddela 'Hittade inga program. Starta programmet och försök igen.'; return }
    $val = $lista | Out-GridView -Title 'Välj program att begränsa (Ctrl+klick för flera), tryck OK' -OutputMode Multiple
    foreach ($v in @($val)) { if ($v) { $grid.Rows.Add($true, $v.Processnamn, $v.Processnamn, 60, 0, 0) | Out-Null } }
})

$btnTaBort.Add_Click({
    $rader = @($grid.SelectedRows | Where-Object { -not $_.IsNewRow })
    if ($rader.Count) { foreach ($r in $rader) { $grid.Rows.Remove($r) } }
    elseif ($grid.CurrentRow -and -not $grid.CurrentRow.IsNewRow) { $grid.Rows.Remove($grid.CurrentRow) }
})

function Las-Heltal($v, [ref]$ut) {
    $s = ([string]$v).Trim()
    if (-not $s) { $ut.Value = 0; return $true }
    $n = 0
    if ([int]::TryParse($s, [ref]$n) -and $n -ge 0) { $ut.Value = $n; return $true }
    return $false
}

$btnSparaGr.Add_Click({
    $u = Valt-Konto
    if (-not $u) { Meddela 'Välj ett konto överst först.' 'Warning'; return }
    $grid.EndEdit() | Out-Null
    $lista = New-Object System.Collections.ArrayList
    $namnSett = @{}
    foreach ($r in $grid.Rows) {
        if ($r.IsNewRow) { continue }
        $namn = ([string]$r.Cells['Namn'].Value).Trim()
        $proc = [string]$r.Cells['Processer'].Value
        if (-not $namn -and -not $proc.Trim()) { continue }
        $procs = @($proc -split '[,;]' | ForEach-Object { $_.Trim() -replace '\.exe$', '' } | Where-Object { $_ })
        if ($procs.Count -eq 0) { Meddela "Raden '$namn' saknar processnamn." 'Warning'; return }
        if (-not $namn) { $namn = $procs[0] }

        $m = 0; $pe = 0; $pl = 0
        if (-not (Las-Heltal $r.Cells['Minuter'].Value ([ref]$m)) -or -not ([string]$r.Cells['Minuter'].Value).Trim()) {
            Meddela "Ogiltigt antal minuter per dag på raden '$namn'." 'Warning'; return
        }
        if (-not (Las-Heltal $r.Cells['PausEfter'].Value ([ref]$pe)) -or -not (Las-Heltal $r.Cells['PausLangd'].Value ([ref]$pl))) {
            Meddela "Ogiltiga pausvärden på raden '$namn'. Använd hela minuter, eller 0 för ingen paus." 'Warning'; return
        }
        if (($pe -gt 0) -xor ($pl -gt 0)) {
            Meddela "Raden '$namn': fyll i både 'Paus efter' och 'Pausens längd', eller 0 i båda." 'Warning'; return
        }
        if ($namnSett.ContainsKey($namn)) { Meddela "Namnet '$namn' finns två gånger. Ge raderna olika namn." 'Warning'; return }
        $namnSett[$namn] = $true
        [void]$lista.Add([pscustomobject]@{
            Aktiv = ($r.Cells['Aktiv'].Value -ne $false); Namn = $namn; Processer = $procs
            Minuter = $m; PausEfter = $pe; PausLangd = $pl })
    }
    try {
        Sakra-Mappar
        Spara-Json ([pscustomobject]@{ Anvandare = $u; VarnaMinuter = [int]$numVarna.Value; Granser = @($lista) }) $KonfigFil
        Logga "Programgränser sparade för $u ($($lista.Count) st)"
        $txt = "Programgränserna är sparade för $u."
        if (-not (Get-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue)) {
            $txt += "`r`n`r`nOBS: Programbevakningen är inte installerad. Tryck 'Installera / uppdatera' överst."
        }
        Meddela $txt
    } catch { Meddela "Det gick inte att spara: $($_.Exception.Message)" 'Error' }
    Ladda-Granser; Uppdatera-Status
})

$btn15.Add_Click({ Ge-Extra 15 })
$btn30.Add_Click({ Ge-Extra 30 })
$btnNoll.Add_Click({ Ge-Extra -1 })
$btnPaus.Add_Click({
    $namn = Markerat-Program; if (-not $namn) { return }
    $st = Las-Tillstand (Idag)
    $st.PausSlut.Remove($namn); $st.Sammanhang[$namn] = 0.0
    Spara-Tillstand (Idag) $st
    Logga "Avbröt paus för $namn"
    Uppdatera-Status
})
$btnLogg.Add_Click({
    if (Test-Path -LiteralPath $LoggFil) { Start-Process notepad.exe -ArgumentList "`"$LoggFil`"" }
    else { Meddela 'Loggen är tom än så länge.' }
})

$btnInst.Add_Click({
    try {
        Installera
        Logga 'AppLimit installerat/uppdaterat'
        Meddela ("Klart! Programbevakningen körs och startar automatiskt med datorn.`r`n`r`n" +
                 "Genvägar:`r`n - 'AppLimit' på ditt skrivbord (inställningar, kräver admin)`r`n" +
                 " - 'Min tid' på allas skrivbord (visar återstående tid)")
    } catch { Meddela "Installationen misslyckades: $($_.Exception.Message)" 'Error' }
    Uppdatera-Tjanst
})

$btnAvinst.Add_Click({
    if (-not (Fraga "Ta bort programbevakningen, alla programgränser och genvägarna?`r`n`r`nInloggningstider och kontotyp ändras inte.")) { return }
    try { Avinstallera; Meddela 'AppLimit är avinstallerat.' }
    catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    Uppdatera-Tjanst; Ladda-Granser; Uppdatera-Status
})

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 5000
$timer.Add_Tick({ Uppdatera-Status; Uppdatera-Tjanst })

# ---- Start ----
$form.Add_Shown({
    $konton = @(Get-LocalUser | Where-Object Enabled | Select-Object -ExpandProperty Name)
    foreach ($n in $konton) { [void]$cmbKonto.Items.Add($n) }
    $k = Las-Json $KonfigFil
    $forval = $null
    if ($k -and $k.Anvandare -and ($konton -contains $k.Anvandare)) { $forval = $k.Anvandare }
    else {
        $admins = Gruppmedlemmar $AdminSid
        $forval = $konton | Where-Object { $admins -notcontains $_ } | Select-Object -First 1
        if (-not $forval) { $forval = $konton | Where-Object { $_ -ne $env:USERNAME } | Select-Object -First 1 }
    }
    if ($forval) { $cmbKonto.SelectedItem = $forval } elseif ($konton.Count) { $cmbKonto.SelectedIndex = 0 }
    Ladda-Granser; Uppdatera-Status; Uppdatera-Tjanst
    $timer.Start()
})
$form.Add_FormClosed({ $timer.Stop() })

[void]$form.ShowDialog()
