<#
  AppLimit - föräldrakontroll för lokala Windows-konton
  =====================================================
  * Inloggningstider (vilka klockslag kontot får logga in)
  * Tidsgräns per program och dag, med egna gränser för varje konto
  * Tvingad paus efter en viss tids spelande
  * Spärrade webbplatser i Edge, Chrome och Firefox, med en egen lista för varje konto
  * Familjefilter som spärrar porr och sexsidor, för de konton du väljer
  * Kontotyp (standard/administratör)
  * "Min tid" - fönster där vem som helst kan se hur mycket tid som är kvar
  * Webbåtkomst - administrera från en annan dator eller mobil på hemnätverket

  AppLimit körs som en bakgrundstjänst: en schemalagd uppgift som SYSTEM som
  startar med datorn. (En äkta Windows-tjänst går inte med Smart App Control:
  en egen exe-fil blockeras och PowerShell kan inte köras direkt som tjänst.)
  Inställningsfönstret behöver inte administratör, utan ett eget adminlösenord.
  Bara installation, avinstallation och "glömt lösenordet" kräver ett
  Windows-administratörskonto.

  FÖRSTA GÅNGEN (PowerShell):
      Unblock-File .\AppLimit.ps1
      powershell -ExecutionPolicy Bypass -File .\AppLimit.ps1
  och svara Ja på frågan om att installera.

  Lägen: (inget)       inställningsfönstret (klient till tjänsten)
         -Visa         "Min tid"
         -VisaWebb     "Min tid" som webbsida, för den som är inloggad
         -Installera   installera/uppdatera (admin)
         -Avinstallera avinstallera (admin)
         -NyttLosenord sätt ett nytt adminlösenord (admin)
         -Vard         vakten: startar och vaktar bevakningen och servern
                       (startas av den schemalagda uppgiften AppLimitTjanst)
         -Tjanst       bevakningen (startas av vakten)
         -Server       lokalt API och webbåtkomst (startas av vakten)
#>
param([switch]$Tjanst, [switch]$Server, [switch]$Webb, [switch]$Visa, [switch]$VisaWebb,
      [switch]$Installera, [switch]$Avinstallera, [switch]$NyttLosenord, [switch]$Vard)

$Version    = '2.8'
$IngenGrans = 1440                                           # Min/dag = 1440 (visas tomt) = ingen egen gräns, bara totaltiden

# ------------------------------------------------------------------ Sökvägar
$InstMapp   = Join-Path $env:ProgramFiles 'AppLimit'
$InstSkript = Join-Path $InstMapp 'AppLimit.ps1'
$TjanstUppgift = 'AppLimitTjanst'                           # schemalagd uppgift (SYSTEM) som kör vakten -Vard
$TjanstExe  = Join-Path $InstMapp 'AppLimitTjanst.exe'       # bara i version 2.0-2.2 (tas bort vid uppdatering)
$TjanstNamn = 'AppLimit'                                     # Windows-tjänst i version 2.0-2.2 (tas bort vid uppdatering)
$LokalPort  = 48443                                          # API för inställningsfönstret, bara 127.0.0.1
$LokalUrl   = "http://127.0.0.1:$LokalPort/"
$DataMapp   = Join-Path $env:ProgramData 'AppLimit'          # bara admin
$KonfigFil  = Join-Path $DataMapp 'config.json'
$DataFil    = Join-Path $DataMapp 'forbrukning.json'
$LoggFil    = Join-Path $DataMapp 'logg.txt'
$LasFil     = Join-Path $DataMapp 'data.las'                # låses medan config.json och forbrukning.json ändras
$WebbFil    = Join-Path $DataMapp 'webb.json'                # adminlösenord (hash), webbåtkomst på/av, port, certifikat
$StatusMapp = Join-Path $env:ProgramData 'AppLimitStatus'    # alla får läsa
$StatusFil  = Join-Path $StatusMapp 'status.json'
$MinTidFil  = Join-Path $StatusMapp 'min-tid.html'           # "Min tid" som webbsida: ett kontos sida, eller val av konto om flera har gränser
$Uppgift    = 'AppLimit'                                     # schemalagda uppgifter i version 1 (tas bort vid uppdatering)
$WebbUppgift = 'AppLimitWebb'
$WebbRegel  = 'AppLimit-Webb'                                # brandväggsregel
$WebbAppId  = '{6f1d2c3a-8b4e-4c55-9a7e-2f0b1d3e5a71}'       # för certifikatbindningen
$StandardPort = 8443
$AdminSid   = 'S-1-5-32-544'
$UsersSid   = 'S-1-5-32-545'
$PsExe      = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$LoggTillagg = ''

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
    ConvertTo-Json -InputObject $obj -Depth 8 | Set-Content -LiteralPath $fil -Encoding UTF8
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

# Bevakningen och servern är två processer som ändrar samma filer. Låset gör att den ena inte skriver över
# den andras ändring (t.ex. extra tid). Filen ligger i datamappen, så ett standardkonto kan inte hålla låset.
function Ta-Las {
    if (-not (Test-Path -LiteralPath $DataMapp)) { Sakra-Mappar }
    $slut = (Get-Date).AddSeconds(15)
    while ($true) {
        try { return [IO.File]::Open($LasFil, 'OpenOrCreate', 'ReadWrite', 'None') }
        catch {
            if ((Get-Date) -gt $slut) { throw 'AppLimit är upptaget just nu. Försök igen om en stund.' }
            Start-Sleep -Milliseconds 50
        }
    }
}

# Inställningarna för alla konton: en lista med Anvandare, VarnaMinuter, TotalMinuter, Granser, Webbplatser
# och Familjefilter.
# Till och med version 2.5 fanns bara ett konto, direkt i filens rot.
function Las-Konfig {
    $k = Las-Json $KonfigFil
    if (-not $k) { return }
    $lista = $(if ($k.PSObject.Properties['Konton']) { @($k.Konton) } else { @($k) })
    foreach ($e in $lista) {
        if (-not $e -or -not $e.Anvandare) { continue }
        [pscustomobject]@{
            Anvandare    = [string]$e.Anvandare
            VarnaMinuter = $(if ($null -ne $e.VarnaMinuter) { [int]$e.VarnaMinuter } else { 5 })
            TotalMinuter = $(if ($null -ne $e.TotalMinuter) { [int]$e.TotalMinuter } else { 0 })
            Granser      = @(@($e.Granser) | Where-Object { $_ })
            Webbplatser  = @(@($e.Webbplatser) | Where-Object { $_ } | ForEach-Object { [string]$_ })
            Familjefilter = ($e.Familjefilter -eq $true)
        }
    }
}

# Har kontot någon gräns för program? (Annars finns bara spärrade webbplatser.)
function Har-Granser($k) { [bool]($k -and (@($k.Granser).Count -gt 0 -or $k.TotalMinuter -gt 0)) }

# Ett kontos inställningar, eller $null om kontot inte har några
function Konto-Konfig($anv) { Las-Konfig | Where-Object { $_.Anvandare -eq $anv } | Select-Object -First 1 }

function Spara-Konfig($lista) { Spara-Json ([pscustomobject]@{ Konton = @($lista) }) $KonfigFil }

# Ett kontos tillstånd idag: använd tid, sammanhängande tid, pauser
function Nytt-Tillstand($d = $null) {
    # Total = sekunder idag då minst ett program med gräns var igång (räknas en gång även om flera körs)
    $st = @{ Sekunder = @{}; Sammanhang = @{}; SenastIgang = @{}; PausSlut = @{}; Total = 0.0 }
    if ($d) {
        if ($null -ne $d.Total) { $st.Total = [double]$d.Total }
        $st.Sekunder    = Till-Hash $d.Sekunder -Tal
        $st.Sammanhang  = Till-Hash $d.Sammanhang -Tal
        $st.SenastIgang = Till-Hash $d.SenastIgang
        $st.PausSlut    = Till-Hash $d.PausSlut
    }
    return $st
}

# Alla kontons tillstånd: kontonamn -> tillstånd. Tomt om filen är från en annan dag.
function Las-Forbrukning($datum) {
    $alla = @{}
    $d = Las-Json $DataFil
    if ($d -and $d.Datum -eq $datum) {
        if ($d.PSObject.Properties['Konton']) {
            foreach ($p in $d.Konton.PSObject.Properties) { $alla[$p.Name] = Nytt-Tillstand $p.Value }
        } else {
            # Version 2.5: förbrukningen hör till det enda kontot i config.json
            $forsta = Las-Konfig | Select-Object -First 1
            if ($forsta) { $alla[$forsta.Anvandare] = Nytt-Tillstand $d }
        }
    }
    return $alla
}

function Spara-Forbrukning($datum, $alla) {
    Spara-Json ([pscustomobject]@{ Datum = $datum; Konton = $alla }) $DataFil
}

function Las-Tillstand($datum, $anv) {
    $alla = Las-Forbrukning $datum
    if ($alla.ContainsKey($anv)) { return $alla[$anv] }
    return (Nytt-Tillstand)
}

# Gör om filerna från version 2.5. Förbrukningen först: den behöver kontonamnet i den gamla config.json.
function Uppgradera-Data {
    $las = Ta-Las
    try {
        $k = Las-Json $KonfigFil
        if (-not $k -or $k.PSObject.Properties['Konton']) { return }
        $idag = (Get-Date).ToString('yyyy-MM-dd')
        Spara-Forbrukning $idag (Las-Forbrukning $idag)
        Spara-Konfig @(Las-Konfig)
        Logga 'Inställningarna är uppgraderade: varje konto kan nu ha egna gränser'
    } finally { $las.Dispose() }
}

function Logga($text) {
    try {
        if ((Test-Path -LiteralPath $LoggFil) -and ((Get-Item -LiteralPath $LoggFil).Length -gt 1MB)) {
            Remove-Item -LiteralPath $LoggFil -Force
        }
        Add-Content -LiteralPath $LoggFil -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}{2}' -f (Get-Date), $text, $script:LoggTillagg) -Encoding UTF8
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

# ------------------------------------------------------------------ Stil (fönstren) och ikon
# Varma, lugna färger. Funktionerna används först när System.Drawing är laddat.
$Tema = @{
    Bakgrund = '#FBF7F0'; Yta = '#FFFFFF'; Text = '#2D3142'; Dim = '#6B7280'; Linje = '#E8E1D6'
    Primar = '#2A9D8F'; PrimarMork = '#21867A'; PrimarLjus = '#E3F4F1'
    Accent = '#F4A261'; Korall = '#E76F51'; Fel = '#D64545'; FelLjus = '#FCE8E6'; Varning = '#C77700'; VarningLjus = '#FDF1DC'
    Meny = '#264653'; MenyAktiv = '#2F5D6B'; MenyText = '#E9F5F3'; MenyDim = '#A9C4C0'
}
function Farg([string]$hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
function Typsnitt([double]$storlek = 10.5, [switch]$Fet, [string]$namn = 'Segoe UI') {
    $f = $(if ($Fet) { 'Segoe UI Semibold' } else { $namn })
    New-Object Drawing.Font($f, [single]$storlek)
}

function Ny-Etikett([string]$text, [double]$storlek = 10.5, [switch]$Fet, [switch]$Dim, [int]$bredd = 0) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $text
    $l.Font = Typsnitt $storlek -Fet:$Fet
    $l.ForeColor = Farg $(if ($Dim) { $Tema.Dim } else { $Tema.Text })
    $l.BackColor = [Drawing.Color]::Transparent
    if ($bredd -gt 0) { $l.AutoSize = $false; $l.MaximumSize = New-Object Drawing.Size($bredd, 0); $l.AutoSize = $true }
    else { $l.AutoSize = $true }
    $l.Margin = New-Object Windows.Forms.Padding(3, 10, 8, 3)
    return $l
}

function Ny-Knapp([string]$text, [switch]$Sekundar, [switch]$Fara, [switch]$Liten) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text
    $b.FlatStyle = 'Flat'
    $b.Cursor = [Windows.Forms.Cursors]::Hand
    $b.Font = Typsnitt $(if ($Liten) { 9.5 } else { 10.5 }) -Fet
    $b.AutoSize = $true
    $b.AutoSizeMode = 'GrowAndShrink'
    $b.Padding = New-Object Windows.Forms.Padding(14, 6, 14, 6)
    $b.Margin = New-Object Windows.Forms.Padding(0, 4, 10, 4)
    $b.UseVisualStyleBackColor = $false
    if ($Sekundar) {
        $b.BackColor = Farg $Tema.Yta; $b.ForeColor = Farg $Tema.Text
        $b.FlatAppearance.BorderColor = Farg $Tema.Linje; $b.FlatAppearance.BorderSize = 1
        $b.FlatAppearance.MouseOverBackColor = Farg $Tema.PrimarLjus
    } elseif ($Fara) {
        $b.BackColor = Farg $Tema.Yta; $b.ForeColor = Farg $Tema.Fel
        $b.FlatAppearance.BorderColor = Farg $Tema.Fel; $b.FlatAppearance.BorderSize = 1
        $b.FlatAppearance.MouseOverBackColor = Farg $Tema.FelLjus
    } else {
        $b.BackColor = Farg $Tema.Primar; $b.ForeColor = [Drawing.Color]::White
        $b.FlatAppearance.BorderSize = 0
        $b.FlatAppearance.MouseOverBackColor = Farg $Tema.PrimarMork
    }
    return $b
}

# Vit "kort"-yta med luft runt innehållet
function Ny-Kort([int]$luft = 20) {
    $p = New-Object Windows.Forms.Panel
    $p.BackColor = Farg $Tema.Yta
    $p.Padding = New-Object Windows.Forms.Padding($luft)
    return $p
}

# Rad med kontroller som radbryts när fönstret är smalt
function Ny-Rad([switch]$Uppifran) {
    $f = New-Object Windows.Forms.FlowLayoutPanel
    $f.AutoSize = $true
    $f.AutoSizeMode = 'GrowAndShrink'
    $f.WrapContents = $true
    $f.BackColor = [Drawing.Color]::Transparent
    if ($Uppifran) { $f.FlowDirection = 'TopDown'; $f.WrapContents = $false }
    return $f
}

function Stil-Grid($g) {
    $g.BorderStyle = 'None'
    $g.BackgroundColor = Farg $Tema.Yta
    $g.GridColor = Farg $Tema.Linje
    $g.CellBorderStyle = 'SingleHorizontal'
    $g.EnableHeadersVisualStyles = $false
    $g.ColumnHeadersBorderStyle = 'None'
    $g.ColumnHeadersHeightSizeMode = 'DisableResizing'
    $g.ColumnHeadersHeight = 42
    $g.ColumnHeadersDefaultCellStyle.BackColor = Farg $Tema.PrimarLjus
    $g.ColumnHeadersDefaultCellStyle.ForeColor = Farg $Tema.Text
    $g.ColumnHeadersDefaultCellStyle.Font = Typsnitt 10.5 -Fet
    $g.ColumnHeadersDefaultCellStyle.Padding = New-Object Windows.Forms.Padding(6, 0, 0, 0)
    $g.ColumnHeadersDefaultCellStyle.SelectionBackColor = Farg $Tema.PrimarLjus
    $g.RowTemplate.Height = 38
    $g.DefaultCellStyle.Font = Typsnitt 11
    $g.DefaultCellStyle.ForeColor = Farg $Tema.Text
    $g.DefaultCellStyle.Padding = New-Object Windows.Forms.Padding(6, 0, 0, 0)
    $g.DefaultCellStyle.SelectionBackColor = Farg '#CFEDE8'
    $g.DefaultCellStyle.SelectionForeColor = Farg $Tema.Text
    $g.AlternatingRowsDefaultCellStyle.BackColor = Farg '#FCFAF6'
    $g.RowHeadersVisible = $false
}

function Stil-Tal($n, [double]$storlek = 11) {
    $n.Font = Typsnitt $storlek
    $n.BorderStyle = 'FixedSingle'
    $n.Margin = New-Object Windows.Forms.Padding(0, 6, 6, 3)
}

# Ikonen: rundad ruta med en klocka, och ett litet hjärta för familjen.
# $typ 'admin' = grön (inställningarna), 'mintid' = orange ("Min tid").
function Rita-Ikon([int]$s, [string]$typ = 'admin') {
    $bmp = New-Object Drawing.Bitmap($s, $s, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = 'AntiAlias'
        $g.Clear([Drawing.Color]::Transparent)
        $f1, $f2 = $(if ($typ -eq 'mintid') { (Farg '#F6B26B'), (Farg '#E76F51') } else { (Farg '#3DBEAD'), (Farg '#21867A') })
        $m = [single]($s * 0.04); $b = [single]($s - 2 * $m); $r = [single]($s * 0.24)
        $vag = New-Object Drawing.Drawing2D.GraphicsPath
        $vag.AddArc($m, $m, $r, $r, 180, 90); $vag.AddArc($m + $b - $r, $m, $r, $r, 270, 90)
        $vag.AddArc($m + $b - $r, $m + $b - $r, $r, $r, 0, 90); $vag.AddArc($m, $m + $b - $r, $r, $r, 90, 90)
        $vag.CloseFigure()
        $pensel = New-Object Drawing.Drawing2D.LinearGradientBrush((New-Object Drawing.PointF(0, 0)), (New-Object Drawing.PointF($s, $s)), $f1, $f2)
        $g.FillPath($pensel, $vag)
        # Urtavla
        $cx = [single]($s * 0.47); $cy = [single]($s * 0.47); $rr = [single]($s * 0.29)
        $g.FillEllipse([Drawing.Brushes]::White, $cx - $rr, $cy - $rr, 2 * $rr, 2 * $rr)
        $mork = Farg '#264653'
        $penna = New-Object Drawing.Pen($mork, [single][math]::Max(1.2, $s * 0.055))
        $penna.StartCap = 'Round'; $penna.EndCap = 'Round'
        $g.DrawLine($penna, $cx, $cy, $cx, $cy - $rr * 0.68)                  # minutvisare (12)
        $g.DrawLine($penna, $cx, $cy, $cx + $rr * 0.48, $cy + $rr * 0.22)     # timvisare (ca 4)
        if ($s -ge 24) {
            $p = [single]($s * 0.035)
            foreach ($v in 0, 90, 180, 270) {
                $rad = $v * [math]::PI / 180
                $g.FillEllipse((New-Object Drawing.SolidBrush($mork)), $cx + [math]::Sin($rad) * $rr * 0.82 - $p / 2, $cy - [math]::Cos($rad) * $rr * 0.82 - $p / 2, $p, $p)
            }
        }
        # Hjärta nere till höger
        $h = [single]($s * 0.34); $hx = [single]($s * 0.60); $hy = [single]($s * 0.60)
        $hj = New-Object Drawing.Drawing2D.GraphicsPath
        $hj.AddBezier($hx + $h / 2, $hy + $h * 0.98, $hx - $h * 0.12, $hy + $h * 0.52, $hx + $h * 0.02, $hy - $h * 0.14, $hx + $h / 2, $hy + $h * 0.30)
        $hj.AddBezier($hx + $h / 2, $hy + $h * 0.30, $hx + $h * 0.98, $hy - $h * 0.14, $hx + $h * 1.12, $hy + $h * 0.52, $hx + $h / 2, $hy + $h * 0.98)
        $hj.CloseFigure()
        $kant = New-Object Drawing.Pen([Drawing.Color]::White, [single][math]::Max(1, $s * 0.035))
        $g.FillPath((New-Object Drawing.SolidBrush($(if ($typ -eq 'mintid') { Farg '#2A9D8F' } else { Farg '#E76F51' }))), $hj)
        $g.DrawPath($kant, $hj)
    } finally { $g.Dispose() }
    return $bmp
}

# .ico med flera storlekar (PNG inuti, fungerar från Windows Vista)
function Ikon-Bytes([string]$typ = 'admin') {
    $storlekar = 16, 24, 32, 48, 64, 128, 256
    $pngs = foreach ($s in $storlekar) {
        $bmp = Rita-Ikon $s $typ
        $ms = New-Object IO.MemoryStream
        try { $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png); , $ms.ToArray() } finally { $ms.Dispose(); $bmp.Dispose() }
    }
    $ut = New-Object IO.MemoryStream
    $w = New-Object IO.BinaryWriter($ut)
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$storlekar.Count)
    $offset = 6 + 16 * $storlekar.Count
    for ($i = 0; $i -lt $storlekar.Count; $i++) {
        $s = $storlekar[$i]
        $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256)); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
        $offset += $pngs[$i].Length
    }
    foreach ($p in $pngs) { $w.Write($p) }
    $w.Flush()
    return , $ut.ToArray()
}

function Ny-Ikon([string]$typ = 'admin') {
    $ms = New-Object IO.MemoryStream(, (Ikon-Bytes $typ))
    return New-Object Drawing.Icon($ms)
}

# Pausläge för en gräns: Till = när en pågående paus slutar, Om = minuter till nästa paus ($null = ingen)
function Paus-Info($g, $st, $nu) {
    $namn = $g.Namn
    if ($st.PausSlut[$namn]) {
        $ps = Till-Tid $st.PausSlut[$namn]
        if ($nu -lt $ps) { return @{ Till = $ps; Om = $null } }
    }
    $efter = [double]$g.PausEfter * 60; $langd = [double]$g.PausLangd * 60
    if ($efter -le 0 -or $langd -le 0) { return @{ Till = $null; Om = $null } }
    $samm = [double]$st.Sammanhang[$namn]
    if ($st.SenastIgang[$namn] -and (($nu - (Till-Tid $st.SenastIgang[$namn])).TotalSeconds -ge $langd)) { $samm = 0 }
    return @{ Till = $null; Om = [int][math]::Ceiling([math]::Max(0, $efter - $samm) / 60) }
}

# Pausinfo för en rad: text att visa
function Paus-Text($g, $st, $nu) {
    $p = Paus-Info $g $st $nu
    if ($p.Till) { return ('Paus till {0:HH:mm}' -f $p.Till) }
    if ($null -ne $p.Om) { return ('Paus om {0} min' -f $p.Om) }
    return ''
}

# När slutar den tillåtna inloggningstiden? $t från Las-Tillatna. $null = ingen gräns.
function Inloggning-Slut($t, $nu) {
    if ($null -eq $t) { return $null }
    $l = [int]$nu.DayOfWeek * 24 + $nu.Hour
    for ($i = 0; $i -lt 168; $i++) { if (-not $t[($l + $i) % 168]) { return $nu.Date.AddHours($nu.Hour + $i) } }
    return $null
}

function Tid-Text([int]$min) {
    if ($min -ge 60 -and $min % 60 -eq 0) { return ('{0} h' -f ($min / 60)) }
    if ($min -ge 60) { return ('{0} h {1} min' -f [math]::Floor($min / 60), ($min % 60)) }
    return "$min min"
}

# Varje konto med gränser har en egen sida. (Tecken som inte går i filnamn är inte tillåtna i kontonamn heller.)
function Min-Tid-Sokvag($anv) { Join-Path $StatusMapp "min-tid-$anv.html" }

# Sidan där man väljer konto. $konton: namnen på dem som har gränser.
function Min-Tid-Val-Html($konton) {
    $lankar = @(foreach ($n in $konton) {
        '<li><a href="{0}">{1}</a></li>' -f [Uri]::EscapeDataString("min-tid-$n.html"), [Net.WebUtility]::HtmlEncode($n)
    }) -join "`n"
    $text = $(if ($lankar) { "<h1>Vem är du?</h1>`n<ul>`n$lankar`n</ul>" } else { '<h1>Min tid</h1><p>Inga gränser är inställda.</p>' })
@"
<!DOCTYPE html>
<html lang="sv">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Min tid</title>
<style>
:root { --bg:#f4f5f7; --yta:#fff; --text:#1c2230; --linje:#dfe3e8; color-scheme: light dark; }
@media (prefers-color-scheme: dark) { :root { --bg:#13161b; --yta:#1d2229; --text:#e5e8ec; --linje:#343b46; } }
body { margin:0; background:var(--bg); color:var(--text); font:16px/1.45 system-ui, "Segoe UI", sans-serif; }
main { max-width: 760px; margin: 0 auto; padding: 1.5rem 1rem; }
ul { list-style:none; margin:0; padding:0; display:grid; gap:.8rem; }
a { display:block; background:var(--yta); border:1px solid var(--linje); border-radius:14px; padding:1rem 1.1rem;
    color:inherit; font-size:1.3rem; font-weight:600; text-decoration:none; overflow-wrap:anywhere; }
</style>
</head>
<body><main>
$text
</main></body>
</html>
"@
}

# Skriver Min tid-sidorna. $sidor: kontonamn -> html. Sidor för konton utan gränser tas bort.
function Skriv-Min-Tid($sidor) {
    $utf8 = New-Object Text.UTF8Encoding $false
    $namn = @($sidor.Keys | Sort-Object)
    foreach ($n in $namn) { [IO.File]::WriteAllText((Min-Tid-Sokvag $n), $sidor[$n], $utf8) }
    # Med ett enda konto visas dess tid direkt, som i tidigare versioner
    $start = $(if ($namn.Count -eq 1) { $sidor[$namn[0]] } else { Min-Tid-Val-Html $namn })
    [IO.File]::WriteAllText($MinTidFil, $start, $utf8)
    $behall = @($namn | ForEach-Object { "min-tid-$_.html" })
    Get-ChildItem -LiteralPath $StatusMapp -Filter 'min-tid-*.html' -File |
        Where-Object { $behall -notcontains $_.Name } | Remove-Item -Force -ErrorAction SilentlyContinue
}

# "Min tid" som webbsida. Skrivs av bevakningen till en mapp som alla konton får läsa.
function Min-Tid-Html($anv, $program, $inloggSlut, $nu, $total = $null) {
    $sv = [Globalization.CultureInfo]::GetCultureInfo('sv-SE')
    function K($s) { [Net.WebUtility]::HtmlEncode([string]$s) }
    $sb = New-Object Text.StringBuilder

    # Datortid
    if ($inloggSlut) {
        $kvar = [int][math]::Max(0, [math]::Floor(($inloggSlut - $nu).TotalMinutes))
        $nar = if ($inloggSlut.Date -eq $nu.Date) { $inloggSlut.ToString('HH:mm', $sv) } else { $inloggSlut.ToString('dddd \k\l. HH:mm', $sv) }
        $klass = if ($kvar -le 15) { 'kort datortid snart' } else { 'kort datortid' }
        [void]$sb.Append("<section class=`"$klass`"><div class=`"etikett`">Datortid kvar</div><div class=`"stort`">$(K (Tid-Text $kvar))</div><div class=`"under`">till kl. $(K $nar)</div></section>")
    } else {
        [void]$sb.Append('<section class="kort datortid"><div class="etikett">Datortid</div><div class="stort">Ingen gräns</div><div class="under">du får vara inloggad hela dagen</div></section>')
    }

    # Total tid för alla program tillsammans
    if ($total) {
        $andelT = if ($total.GransMin -gt 0) { [math]::Min(100, [math]::Round(100 * $total.KvarMin / $total.GransMin)) } else { 0 }
        if ($total.KvarMin -le 0)     { $klassT = 'kort datortid slut'; $stortT = 'Slut för idag' }
        elseif ($total.KvarMin -le 15) { $klassT = 'kort datortid snart'; $stortT = "$(Tid-Text $total.KvarMin) kvar" }
        else                           { $klassT = 'kort datortid'; $stortT = "$(Tid-Text $total.KvarMin) kvar" }
        [void]$sb.Append("<section class=`"$klassT`"><div class=`"etikett`">Speltid idag, alla program tillsammans</div>")
        [void]$sb.Append("<div class=`"stort`">$(K $stortT)</div><div class=`"stapel`"><span style=`"width:$andelT%`"></span></div>")
        [void]$sb.Append("<div class=`"under`">$(K "$(Tid-Text $total.AnvantMin) använt av $(Tid-Text $total.GransMin)")</div></section>")
    }

    # Program med gräns
    $utan = @()
    foreach ($p in @($program)) {
        if (-not $p) { continue }
        if (-not $p.Aktiv) { $utan += $p.Namn; continue }
        $pausTill = $null
        if ($p.PausTill) { $pausTill = Till-Tid $p.PausTill }
        $egen = ($p.EgenGrans -ne $false)
        $utanGrans = (-not $egen -and -not $total)          # varken egen gräns eller totaltid
        $slut = (-not $utanGrans -and $p.KvarMin -le 0)
        # Stapeln visar det som tar slut först: egen gräns eller den totala tiden
        $egenKvar = $(if ($egen) { [math]::Max(0, $p.GransMin - $p.AnvantMin) } else { [int]::MaxValue })
        $avTotal  = ($total -and $total.KvarMin -le $egenKvar)
        $namnare  = $(if ($avTotal) { $total.GransMin } elseif ($egen) { $p.GransMin } else { 0 })
        $andel = if ($namnare -gt 0) { [math]::Min(100, [math]::Round(100 * $p.KvarMin / $namnare)) } else { 100 }

        if ($slut)          { $klass = 'slut';  $stort = 'Slut för idag' }
        elseif ($pausTill)  { $klass = 'paus';  $stort = 'Paus' }
        elseif ($utanGrans) { $klass = '';      $stort = 'Ingen tidsgräns' }
        else                { $klass = '';      $stort = "$(Tid-Text $p.KvarMin) kvar" }

        if ($slut) { $rad = 'Du kan spela igen i morgon.' }
        elseif ($pausTill) {
            $om = [int][math]::Max(1, [math]::Ceiling(($pausTill - $nu).TotalMinutes))
            $rad = "Kan startas igen kl. $($pausTill.ToString('HH:mm', $sv)) (om $om min)"
        }
        elseif ($null -ne $p.PausOmMin -and $p.PausOmMin -lt $p.KvarMin) {
            $rad = "Paus om $($p.PausOmMin) min"
            if ($p.PausOmMin -le 10) { $klass += ' snart' }
        }
        else { $rad = '' }

        [void]$sb.Append("<section class=`"kort program $klass`"><div class=`"etikett`">$(K $p.Namn)</div>")
        [void]$sb.Append("<div class=`"stort`">$(K $stort)</div>")
        [void]$sb.Append("<div class=`"stapel`"><span style=`"width:$andel%`"></span></div>")
        $underText = $(if ($egen) { "$(Tid-Text $p.AnvantMin) använt av $(Tid-Text $p.GransMin) idag" }
                       elseif ($total) { "$(Tid-Text $p.AnvantMin) använt idag (delar på den totala tiden)" }
                       else { "$(Tid-Text $p.AnvantMin) använt idag" })
        [void]$sb.Append("<div class=`"under`">$(K $underText)</div>")
        if ($rad) { [void]$sb.Append("<div class=`"pausrad`">$(K $rad)</div>") }
        [void]$sb.Append('</section>')
    }
    if ($utan.Count) { [void]$sb.Append("<p class=`"utan`">Ingen gräns just nu: $(K ($utan -join ', '))</p>") }

    $tid = $nu.ToString('o')
    $klocka = $nu.ToString('HH:mm:ss')
@"
<!DOCTYPE html>
<html lang="sv">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="refresh" content="10">
<title>Min tid</title>
<style>
:root { --bg:#f4f5f7; --yta:#fff; --text:#1c2230; --dim:#5f6b7d; --linje:#dfe3e8; --accent:#2b63d9;
        --varn:#8f5600; --varn-bg:#fcefd7; --fel:#b42318; --fel-bg:#fce7e5; color-scheme: light dark; }
@media (prefers-color-scheme: dark) {
  :root { --bg:#13161b; --yta:#1d2229; --text:#e5e8ec; --dim:#9aa4b2; --linje:#343b46; --accent:#5a8cf0;
          --varn:#f1b65a; --varn-bg:#372a12; --fel:#f28a7e; --fel-bg:#3b1916; } }
* { box-sizing: border-box; }
body { margin:0; background:var(--bg); color:var(--text); font:16px/1.45 system-ui, "Segoe UI", sans-serif; }
main { max-width: 760px; margin: 0 auto; padding: 1.5rem 1rem; }
h1 { font-size: 1.7rem; margin: 0 0 1rem; }
.rutnat { display: grid; gap: .8rem; grid-template-columns: repeat(auto-fill, minmax(220px, 1fr)); }
.kort { background:var(--yta); border:1px solid var(--linje); border-radius:14px; padding:1rem 1.1rem; display:grid; gap:.35rem; }
.datortid { grid-column: 1 / -1; }
.etikett { font-weight:600; color:var(--dim); overflow-wrap:anywhere; }
.stort { font-size: 1.9rem; font-weight: 700; line-height: 1.15; }
.under { color: var(--dim); font-size: .92rem; }
.stapel { height: 10px; border-radius: 99px; background: var(--linje); overflow: hidden; }
.stapel span { display:block; height:100%; background: var(--accent); border-radius: 99px; }
.pausrad { font-weight: 600; color: var(--dim); }
.snart .pausrad, .datortid.snart .stort { color: var(--varn); }
.program.snart, .datortid.snart { background: var(--varn-bg); }
.paus { background: var(--varn-bg); }
.paus .stort, .paus .pausrad { color: var(--varn); }
.slut { background: var(--fel-bg); }
.slut .stort { color: var(--fel); }
.utan, footer { color: var(--dim); font-size: .9rem; }
footer { margin-top: 1.2rem; }
#gammal { display:none; color: var(--fel); font-weight: 600; }
</style>
</head>
<body>
<main>
<h1>Hej $(K $anv)!</h1>
<div class="rutnat">
$($sb.ToString())
</div>
<footer data-tid="$tid">Uppdaterad $klocka. Sidan uppdateras av sig själv. <span id="gammal">Bevakningen verkar inte vara igång just nu.</span></footer>
</main>
<script>
var t = Date.parse(document.querySelector('footer').getAttribute('data-tid'));
if (Date.now() - t > 90000) document.getElementById('gammal').style.display = 'inline';
</script>
</body>
</html>
"@
}

function Las-Heltal($v, [ref]$ut) {
    $s = ([string]$v).Trim()
    if (-not $s) { $ut.Value = 0; return $true }
    $n = 0
    if ([int]::TryParse($s, [ref]$n) -and $n -ge 0) { $ut.Value = $n; return $true }
    return $false
}

# ------------------------------------------------------------------ Konton (inställningar och webb)
function Gruppnamn($sid) {
    (New-Object Security.Principal.SecurityIdentifier $sid).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
}
function Grupp($sid) { [ADSI]"WinNT://$env:COMPUTERNAME/$(Gruppnamn $sid),group" }
function Gruppmedlemmar($sid) {
    @((Grupp $sid).Invoke('Members') | ForEach-Object { $_.GetType().InvokeMember('Name', 'GetProperty', $null, $_, $null) })
}
function Lokala-Konton { @(Get-LocalUser | Where-Object Enabled | Select-Object -ExpandProperty Name) }
function Ar-Admin($anv) { (Gruppmedlemmar $AdminSid) -contains $anv }

# Kontot som ska väljas från början: det första som har gränser, annars första standardkontot
function Standard-Konto($konton) {
    foreach ($k in @(Las-Konfig)) { if ($konton -contains $k.Anvandare) { return $k.Anvandare } }
    $admins = Gruppmedlemmar $AdminSid
    $f = $konton | Where-Object { $admins -notcontains $_ } | Select-Object -First 1
    if (-not $f) { $f = $konton | Where-Object { $_ -ne $env:USERNAME } | Select-Object -First 1 }
    if (-not $f) { $f = $konton | Select-Object -First 1 }
    return $f
}

function Finns-Annan-Admin($anv) {
    $admins = Gruppmedlemmar $AdminSid
    return (@(Get-LocalUser | Where-Object { $_.Enabled -and $_.Name -ne $anv -and ($admins -contains $_.Name) }).Count -gt 0)
}

function Gor-Till-Standard($anv) {
    if (-not (Finns-Annan-Admin $anv)) {
        throw 'Det finns inget annat aktivt administratörskonto på datorn. Skapa ett först, annars kan ingen ändra inställningarna efteråt.'
    }
    (Grupp $AdminSid).Remove("WinNT://$env:COMPUTERNAME/$anv")
    if (-not ((Gruppmedlemmar $UsersSid) -contains $anv)) { (Grupp $UsersSid).Add("WinNT://$env:COMPUTERNAME/$anv") }
    Logga "$anv gjordes till standardkonto"
}

function Gor-Till-Admin($anv) {
    (Grupp $AdminSid).Add("WinNT://$env:COMPUTERNAME/$anv")
    Logga "$anv gjordes till administratör"
}

# ---- Inloggningstider ----
function Hamta-Inloggningstider($anv) {
    try { $till = Las-Tillatna $anv } catch { return "Kunde inte läsa: $($_.Exception.Message)" }
    if ($null -eq $till) { return 'Ingen begränsning - kontot får logga in alla tider.' }
    $kultur = [Globalization.CultureInfo]::GetCultureInfo('sv-SE')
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

# ------------------------------------------------------------------ Gränser och förbrukning
# $rader: objekt med Aktiv, Namn, Processer (text med komma eller lista), Minuter, PausEfter, PausLangd.
# Returnerar de giltiga gränserna, eller kastar ett fel med en text som kan visas för användaren.
function Kontrollera-Granser($rader) {
    $namnSett = @{}
    foreach ($r in @($rader)) {
        if (-not $r) { continue }
        $namn = ([string]$r.Namn).Trim()
        $proc = (@($r.Processer) | ForEach-Object { [string]$_ }) -join ','
        if (-not $namn -and -not $proc.Trim()) { continue }
        $procs = @($proc -split '[,;]' | ForEach-Object { $_.Trim() -replace '\.exe$', '' } | Where-Object { $_ })
        if ($procs.Count -eq 0) { throw "Raden '$namn' saknar processnamn." }
        if (-not $namn) { $namn = $procs[0] }
        if ($namn.Length -gt 60) { throw "Namnet '$namn' är för långt (högst 60 tecken)." }
        if ($namn -eq '*') { throw "Namnet '*' kan inte användas." }

        $m = 0; $pe = 0; $pl = 0
        # Tom Min/dag = ingen egen gräns (bara den totala tiden gäller)
        if (-not ([string]$r.Minuter).Trim()) { $m = $IngenGrans }
        elseif (-not (Las-Heltal $r.Minuter ([ref]$m)) -or $m -gt 1440) {
            throw "Ogiltigt antal minuter per dag på raden '$namn'. Använd 0-1440, eller lämna tomt för att bara räkna mot den totala tiden."
        }
        if (-not (Las-Heltal $r.PausEfter ([ref]$pe)) -or -not (Las-Heltal $r.PausLangd ([ref]$pl)) -or $pe -gt 1440 -or $pl -gt 1440) {
            throw "Ogiltiga pausvärden på raden '$namn'. Använd hela minuter, eller 0 för ingen paus."
        }
        if (($pe -gt 0) -xor ($pl -gt 0)) {
            throw "Raden '$namn': fyll i både 'Paus efter' och 'Pausens längd', eller 0 i båda."
        }
        if ($namnSett.ContainsKey($namn)) { throw "Namnet '$namn' finns två gånger. Ge raderna olika namn." }
        $namnSett[$namn] = $true
        [pscustomobject]@{
            Aktiv = ($r.Aktiv -ne $false); Namn = $namn; Processer = $procs
            Minuter = $m; PausEfter = $pe; PausLangd = $pl }
    }
}

# Total tid per dag för alla program tillsammans. Tomt eller 0 = ingen totalgräns.
function Kontrollera-Total($v) {
    $t = 0
    if (-not (Las-Heltal $v ([ref]$t)) -or $t -gt 1440) { throw 'Den totala tiden måste vara 0-1440 minuter (0 = ingen totalgräns).' }
    return $t
}

# Ändrar ett kontos inställningar, t.ex. @{ TotalMinuter = 60 }. Resten av kontot och de andra kontona ändras inte.
# Ett konto utan gränser, spärrade webbplatser och familjefilter tas bort ur listan.
function Andra-Konto($anv, [hashtable]$nytt) {
    Sakra-Mappar
    $las = Ta-Las
    try {
        # En fil som inte går att läsa får inte skrivas över: då försvinner de andra kontonas inställningar
        if ((Test-Path -LiteralPath $KonfigFil) -and -not (Las-Json $KonfigFil)) {
            throw "Inställningsfilen går inte att läsa ($KonfigFil). Inget har sparats."
        }
        $alla = @(Las-Konfig)
        $k = $alla | Where-Object { $_.Anvandare -eq $anv } | Select-Object -First 1
        if (-not $k) {
            $k = [pscustomobject]@{ Anvandare = [string]$anv; VarnaMinuter = 5; TotalMinuter = 0; Granser = @(); Webbplatser = @(); Familjefilter = $false }
            $alla += $k
        }
        foreach ($n in $nytt.Keys) { $k.$n = $nytt[$n] }
        Spara-Konfig @($alla | Where-Object { (Har-Granser $_) -or @($_.Webbplatser).Count -gt 0 -or $_.Familjefilter })
    } finally { $las.Dispose() }
}

function Spara-Granser($anv, [int]$varna, $lista, [int]$total = 0) {
    $lista = @($lista | Where-Object { $_ })
    Andra-Konto $anv @{ VarnaMinuter = $varna; TotalMinuter = $total; Granser = $lista }
    if ($lista.Count -eq 0 -and $total -le 0) { Logga "Programgränserna borttagna för $anv"; return }
    $txt = "Programgränser sparade för $anv ($($lista.Count) st"
    if ($total -gt 0) { $txt += ", totalt $(Tid-Text $total) per dag" }
    Logga "$txt)"
}

# ------------------------------------------------------------------ Spärrade webbplatser
# Gör om det som skrivits (en adress per rad, eller med komma) till adresser utan https:// och www.
# Kastar ett fel med en text som kan visas för användaren.
function Kontrollera-Webbplatser($text) {
    $sett = @{}
    $ut = @(foreach ($rad in ((@($text) | ForEach-Object { [string]$_ }) -join "`n") -split '[\s,;]+') {
        if (-not $rad) { continue }
        if ($rad -match '[?#]') { throw "Ta bort allt från ? eller # i adressen '$rad'. Det går att spärra en hel webbplats eller en del av den, men inte en enskild video eller sökning." }
        $a = ($rad -replace '^[a-zA-Z][a-zA-Z0-9+.-]*://', '') -replace '^\*\.', ''
        $varddel, $stig = $a -split '/', 2
        $vard = $varddel.ToLowerInvariant().TrimEnd('.') -replace '^www\.(?=.+\.)', ''
        try { $vard = (New-Object Globalization.IdnMapping).GetAscii($vard) } catch { $vard = '' }     # å, ä, ö
        if ($vard.Length -gt 253 -or $vard -notmatch '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,61}[a-z0-9]$') {
            throw "'$rad' är ingen giltig webbadress. Skriv till exempel youtube.com."
        }
        $stig = ([string]$stig).TrimEnd('/')
        if ($stig -match '[*]') { throw "Använd inte * i adressen '$rad'." }
        $adress = $(if ($stig) { "$vard/$stig" } else { $vard })
        if (-not $sett.ContainsKey($adress)) { $sett[$adress] = $true; $adress }
    })
    if ($ut.Count -gt 500) { throw 'Listan kan ha högst 500 webbplatser.' }
    return $ut
}

# $filter: $true/$false slår på eller av familjefiltret, $null lämnar det som det är
function Spara-Webbplatser($anv, $lista, $filter = $null) {
    $lista = @($lista | Where-Object { $_ })
    $nytt = @{ Webbplatser = $lista }
    if ($null -ne $filter) { $nytt.Familjefilter = [bool]$filter }
    Andra-Konto $anv $nytt
    if ($null -ne $filter) { Logga "Familjefiltret är $(if ($filter) { 'på' } else { 'av' }) för $anv" }
    if ($lista.Count) { Logga "Spärrade webbplatser sparade för $($anv): $($lista -join ', ')" }
    else { Logga "Inga webbplatser är längre spärrade för $anv" }
}

# Spärren är webbläsarnas egna principer, i kontots del av registret (HKEY_USERS\<SID>\Software\Policies).
# Ett standardkonto kan läsa dem men inte ändra dem. I $SparrNyckel sparas vad AppLimit har lagt dit, så att
# principer som någon annan har satt får vara kvar.
$SparrNyckel = 'Software\Policies\AppLimit'
$EdgeNyckel  = 'Software\Policies\Microsoft\Edge'
$SparrListor = @(
    @{ Nyckel = "$EdgeNyckel\URLBlocklist"; Firefox = $false }
    @{ Nyckel = 'Software\Policies\Google\Chrome\URLBlocklist'; Firefox = $false }
    @{ Nyckel = 'Software\Policies\Mozilla\Firefox\WebsiteFilter\Block'; Firefox = $true })

# Familjefiltret: webbläsaren slår upp alla adresser hos Cloudflares familjefilter, som inte lämnar ut adressen till
# porr, sexsidor och skadliga sidor. Filtret styr också Google, Bing och DuckDuckGo till deras säkra sökning.
# Webbläsaren får inte falla tillbaka på datorns vanliga uppslagning, och Firefox inbyggda VPN stängs av.
$FilterAdress = 'https://family.cloudflare-dns.com/dns-query'
$ChromeNyckel  = 'Software\Policies\Google\Chrome'
$FirefoxNyckel = 'Software\Policies\Mozilla\Firefox'
$FilterVarden = @(
    @{ Nyckel = $EdgeNyckel;   Namn = 'DnsOverHttpsMode';      Varde = 'secure';      Typ = 'String' }
    @{ Nyckel = $EdgeNyckel;   Namn = 'DnsOverHttpsTemplates'; Varde = $FilterAdress; Typ = 'String' }
    @{ Nyckel = $ChromeNyckel; Namn = 'DnsOverHttpsMode';      Varde = 'secure';      Typ = 'String' }
    @{ Nyckel = $ChromeNyckel; Namn = 'DnsOverHttpsTemplates'; Varde = $FilterAdress; Typ = 'String' }
    @{ Nyckel = "$FirefoxNyckel\DNSOverHTTPS"; Namn = 'Enabled';     Varde = 1;             Typ = 'DWord' }
    @{ Nyckel = "$FirefoxNyckel\DNSOverHTTPS"; Namn = 'ProviderURL'; Varde = $FilterAdress; Typ = 'String' }
    @{ Nyckel = "$FirefoxNyckel\DNSOverHTTPS"; Namn = 'Locked';      Varde = 1;             Typ = 'DWord' }
    @{ Nyckel = "$FirefoxNyckel\DNSOverHTTPS"; Namn = 'Fallback';    Varde = 0;             Typ = 'DWord' }
    @{ Nyckel = $FirefoxNyckel; Namn = 'IPProtectionAvailable'; Varde = 0; Typ = 'DWord' })

# youtube.com spärrar även m.youtube.com och de andra underdomänerna
function Sparr-Monster([string]$adress, [bool]$firefox) {
    if (-not $firefox) { return $adress }
    $vard, $stig = $adress -split '/', 2
    if ($stig) { return "*://*.$vard/$stig*" }
    return "*://*.$vard/*"
}

function Las-Reglista($rot, [string]$nyckel) {
    $k = $rot.OpenSubKey($nyckel)
    if (-not $k) { return }
    try { $k.GetValueNames() | Where-Object { $_ -match '^\d+$' } | Sort-Object { [int]$_ } | ForEach-Object { [string]$k.GetValue($_) } }
    finally { $k.Dispose() }
}

# Bara SYSTEM och administratörer får ändra nyckeln, även om kontot skulle ha större rättigheter högre upp
function Skydda-Nyckel($rot, [string]$nyckel) {
    $a = New-Object Security.AccessControl.RegistrySecurity
    $a.SetSecurityDescriptorSddlForm('D:P(A;CI;KA;;;SY)(A;CI;KA;;;BA)(A;CI;KR;;;BU)(A;CI;KR;;;RC)(A;CI;KR;;;AC)', 'Access')
    # Rätten att ändra behörigheter ingår inte när en nyckel öppnas för vanlig skrivning
    $k = $rot.OpenSubKey($nyckel, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree,
                         [Security.AccessControl.RegistryRights]'ReadKey, ChangePermissions')
    try { $k.SetAccessControl($a) } finally { $k.Dispose() }
}

# Tar bort nyckeln om den är tom, och sedan de tomma nycklarna ovanför
function Ta-Bort-Tom-Nyckel($rot, [string]$nyckel) {
    while ($nyckel -like 'Software\Policies\*') {
        $k = $rot.OpenSubKey($nyckel)
        if ($k) {
            $tom = ($k.ValueCount -eq 0 -and $k.SubKeyCount -eq 0)
            $k.Dispose()
            if (-not $tom) { return }
            $rot.DeleteSubKey($nyckel, $false)
        }
        $nyckel = Split-Path -Parent $nyckel
    }
}

function Skriv-Reglista($rot, [string]$nyckel, $varden) {
    $k = $rot.CreateSubKey($nyckel)
    try {
        foreach ($n in @($k.GetValueNames() | Where-Object { $_ -match '^\d+$' })) { $k.DeleteValue($n) }
        $i = 0
        foreach ($v in @($varden)) { $i++; $k.SetValue([string]$i, [string]$v) }     # måste vara 1, 2, 3 ... utan luckor
        if ($i) { Skydda-Nyckel $rot $nyckel }
    } finally { $k.Dispose() }
    if (-not $i) { Ta-Bort-Tom-Nyckel $rot $nyckel }
}

function Las-Regvarde($rot, [string]$nyckel, [string]$namn) {
    $k = $rot.OpenSubKey($nyckel)
    if ($k) { try { $k.GetValue($namn, $null) } finally { $k.Dispose() } }
}

# Hade någon annan redan satt ett av filtrets värden sparas det här, och läggs tillbaka när filtret stängs av
$ForeNyckel = "$SparrNyckel\Fore"
function Satt-Filter($rot) {
    foreach ($v in $FilterVarden) {
        $k = $rot.CreateSubKey($v.Nyckel)
        try { $k.SetValue($v.Namn, $v.Varde, $v.Typ) } finally { $k.Dispose() }
    }
}

function Spara-Fore($rot) {
    foreach ($v in $FilterVarden) {
        $k = $rot.OpenSubKey($v.Nyckel)
        if (-not $k) { continue }
        try {
            if ($k.GetValueNames() -notcontains $v.Namn) { continue }
            $f = $rot.CreateSubKey("$ForeNyckel\$($v.Nyckel)")
            try { $f.SetValue($v.Namn, $k.GetValue($v.Namn), $k.GetValueKind($v.Namn)) } finally { $f.Dispose() }
        } finally { $k.Dispose() }
    }
}

function Ta-Bort-Filter($rot) {
    foreach ($v in $FilterVarden) {
        $k = $rot.OpenSubKey($v.Nyckel, $true)
        if ($k) {
            $f = $rot.OpenSubKey("$ForeNyckel\$($v.Nyckel)")
            try {
                if ($f -and $f.GetValueNames() -contains $v.Namn) { $k.SetValue($v.Namn, $f.GetValue($v.Namn), $f.GetValueKind($v.Namn)) }
                else { $k.DeleteValue($v.Namn, $false) }
            } finally { $k.Dispose(); if ($f) { $f.Dispose() } }
        }
        Ta-Bort-Tom-Nyckel $rot $v.Nyckel
    }
}

# Lägger in listan och familjefiltret i ett kontos registerdel ($rot), eller tar bort dem om de inte ska finnas.
# Körs varje varv: skriver bara om något skiljer sig. Returnerar $true om något ändrades.
function Satt-Webbsparr($rot, $lista, [bool]$filter = $false) {
    $lista = @($lista | Where-Object { $_ })
    $nagot = ($lista.Count -gt 0 -or $filter)
    $forra = @(); $egenEdge = $false; $egetFilter = $false
    $m = $rot.OpenSubKey($SparrNyckel)
    if ($m) {
        $forra = @($m.GetValue('Webbplatser', @())); $egenEdge = ($m.GetValue('EdgeInloggning', 0) -eq 1)
        $egetFilter = ($m.GetValue('Familjefilter', 0) -eq 1)
        $m.Dispose()
    } elseif (-not $nagot) { return $false }

    $skriv = @(foreach ($l in $SparrListor) {
        $vara  = @($lista | ForEach-Object { Sparr-Monster $_ $l.Firefox })
        $gamla = @($forra | ForEach-Object { Sparr-Monster $_ $l.Firefox })
        $nu    = @(Las-Reglista $rot $l.Nyckel)
        $nya   = @($nu | Where-Object { $gamla -cnotcontains $_ -and $vara -cnotcontains $_ }) + $vara
        if (($nu -join "`n") -cne ($nya -join "`n")) { @{ Nyckel = $l.Nyckel; Varden = $nya } }
    })
    $filterPa = ($filter -and (-not $egetFilter -or
        @($FilterVarden | Where-Object { (Las-Regvarde $rot $_.Nyckel $_.Namn) -cne $_.Varde }).Count -gt 0))
    $filterAv = (-not $filter -and $egetFilter)
    # Edge struntar i spärrlistan i en profil som är inloggad med ett Microsoft-konto. Därför stängs den inloggningen av.
    $edge = $null
    $k = $rot.OpenSubKey($EdgeNyckel)
    if ($k) { $edge = $k.GetValue('BrowserSignin', $null); $k.Dispose() }
    $edgePa = ($nagot -and $null -eq $edge)
    $edgeAv = (-not $nagot -and $egenEdge)
    $nyLista = (($forra -join "`n") -cne ($lista -join "`n"))
    if (-not $skriv.Count -and -not $edgePa -and -not $edgeAv -and -not $filterPa -and -not $filterAv -and
        -not $nyLista -and $nagot) { return $false }

    # Anteckningen först, med både gammalt och nytt: avbryts vi här går allt ändå att ta bort nästa varv
    $m = $rot.CreateSubKey($SparrNyckel)
    try {
        $m.SetValue('Webbplatser', [string[]]@(@($forra) + $lista | Select-Object -Unique), 'MultiString')
        if ($edgePa) { $m.SetValue('EdgeInloggning', 1, 'DWord') }
        if ($filterPa) {
            if (-not $egetFilter) { Spara-Fore $rot; $m.SetValue('Familjefilter', 1, 'DWord') }
            Satt-Filter $rot
        }
        if ($filterAv) {
            Ta-Bort-Filter $rot
            $m.DeleteValue('Familjefilter', $false)
            $rot.DeleteSubKeyTree($ForeNyckel, $false)
        }
        foreach ($e in $skriv) { Skriv-Reglista $rot $e.Nyckel $e.Varden }
        if ($edgePa) { $k = $rot.CreateSubKey($EdgeNyckel); try { $k.SetValue('BrowserSignin', 0, 'DWord') } finally { $k.Dispose() } }
        if ($edgeAv) {
            $k = $rot.OpenSubKey($EdgeNyckel, $true)
            if ($k) { try { $k.DeleteValue('BrowserSignin', $false) } finally { $k.Dispose() }; Ta-Bort-Tom-Nyckel $rot $EdgeNyckel }
        }
        if ($nagot) { $m.SetValue('Webbplatser', [string[]]$lista, 'MultiString'); Skydda-Nyckel $rot $SparrNyckel }
    } finally { $m.Dispose() }
    if (-not $nagot) { $rot.DeleteSubKeyTree($SparrNyckel, $false) }
    return $true
}

function Konto-Sid($anv) {
    (New-Object Security.Principal.NTAccount($env:COMPUTERNAME, $anv)).Translate([Security.Principal.SecurityIdentifier]).Value
}

# Ser till att alla inloggade konton har rätt spärr. Ett konto som är utloggat får den inom 10 sekunder efter inloggning.
# $felMinne: senaste felet per konto, så att samma fel inte loggas varje varv.
function Uppdatera-Webbsparrar($konton, [hashtable]$felMinne) {
    $perSid = @{}
    foreach ($k in @($konton)) {
        if (@($k.Webbplatser).Count -eq 0 -and -not $k.Familjefilter) { continue }
        try { $perSid[(Konto-Sid $k.Anvandare)] = $k } catch { }      # kontot finns inte längre
    }
    foreach ($sid in @([Microsoft.Win32.Registry]::Users.GetSubKeyNames() | Where-Object { $_ -match '^S-1-(5-21|12-1)-[\d-]+$' })) {
        $rot = $null
        try {
            $rot = [Microsoft.Win32.Registry]::Users.OpenSubKey($sid, $true)
            if (-not $rot) { continue }
            $k = $perSid[$sid]
            if (Satt-Webbsparr $rot $(if ($k) { $k.Webbplatser } else { @() }) ([bool]($k -and $k.Familjefilter))) {
                $namn = $(if ($k) { $k.Anvandare } else { $sid })
                Logga "Webbspärren uppdaterad för $namn"
                if ($k) { Skicka $namn 'Webbplatsspärren har ändrats. Stäng och öppna webbläsaren igen.' }
            }
            $felMinne.Remove($sid)
        } catch {
            if ($felMinne[$sid] -ne $_.Exception.Message) { $felMinne[$sid] = $_.Exception.Message; Logga "Webbspärren gick inte att uppdatera för $($sid): $($_.Exception.Message)" }
        } finally { if ($rot) { $rot.Dispose() } }
    }
}

# Tar bort spärren för alla konton på datorn, även de som är utloggade. Returnerar de profiler som inte gick.
function Ta-Bort-Alla-Webbsparrar {
    $lista = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    foreach ($p in @(Get-ChildItem -LiteralPath $lista | Where-Object { $_.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$' })) {
        $sid = $p.PSChildName; $mapp = [string]$p.GetValue('ProfileImagePath')
        $namn = $sid; $laddad = $false; $rot = $null
        try {
            if ([Microsoft.Win32.Registry]::Users.GetSubKeyNames() -notcontains $sid) {
                $fil = Join-Path $mapp 'NTUSER.DAT'
                if (-not (Test-Path -LiteralPath $fil)) { continue }
                $namn = 'AppLimitTillfallig'
                & reg.exe load "HKU\$namn" $fil *> $null
                if ($LASTEXITCODE -ne 0) { throw 'Profilen går inte att öppna.' }
                $laddad = $true
            }
            $rot = [Microsoft.Win32.Registry]::Users.OpenSubKey($namn, $true)
            [void](Satt-Webbsparr $rot @())
        } catch { Split-Path -Leaf $mapp }
        finally {
            if ($rot) { $rot.Dispose() }
            if ($laddad) {
                # Profilen måste stängas igen, annars kan kontot inte logga in normalt
                for ($i = 0; $i -lt 10; $i++) {
                    [GC]::Collect(); [GC]::WaitForPendingFinalizers()
                    & reg.exe unload "HKU\$namn" *> $null
                    if ($LASTEXITCODE -eq 0) { break }
                    Start-Sleep -Milliseconds 300
                }
            }
        }
    }
}

# $atgard: 'extra' (ge $minuter extra idag), 'nollstall' eller 'avbrytpaus'. $namn '*' = den totala tiden.
function Andra-Forbrukning($anv, $namn, $atgard, [int]$minuter = 0) {
    $idag = (Get-Date).ToString('yyyy-MM-dd')
    $las = Ta-Las
    try {
        $alla = Las-Forbrukning $idag
        if (-not $alla.ContainsKey($anv)) { $alla[$anv] = Nytt-Tillstand }
        $st = $alla[$anv]
        if ($namn -eq '*') {
            switch ($atgard) {
                'extra'     { $st.Total = [math]::Max(0.0, [double]$st.Total - $minuter * 60); $txt = "Gav $anv $minuter min extra på den totala tiden" }
                'nollstall' { $st.Total = 0.0; $txt = "Nollställde den totala tiden för $anv" }
                default     { throw 'Den totala tiden har ingen paus.' }
            }
        } else {
            switch ($atgard) {
                'extra'      { $st.Sekunder[$namn] = [math]::Max(0.0, [double]$st.Sekunder[$namn] - $minuter * 60); $txt = "Gav $anv $minuter min extra på $namn" }
                'nollstall'  { $st.Sekunder[$namn] = 0.0; $txt = "Nollställde $namn för $anv" }
                'avbrytpaus' { $st.PausSlut.Remove($namn); $st.Sammanhang[$namn] = 0.0; $txt = "Avbröt paus i $namn för $anv" }
                default      { throw 'Okänd åtgärd.' }
            }
        }
        Spara-Forbrukning $idag $alla
    } finally { $las.Dispose() }
    Logga $txt
}

# Den totala tiden idag, eller $null om ingen totalgräns är satt
function Total-Info($k, $st) {
    $g = 0
    if ($k -and $null -ne $k.TotalMinuter) { $g = [int]$k.TotalMinuter }
    if ($g -le 0) { return $null }
    $anv = [double]$st.Total
    [pscustomobject]@{
        GransMin  = $g
        AnvantMin = [int][math]::Floor($anv / 60)
        KvarMin   = [int][math]::Ceiling([math]::Max(0, $g * 60 - $anv) / 60)
    }
}

# Status för ett program. KvarMin = det som tar slut först av programmets egen gräns och den totala tiden.
function Program-Status($g, $st, $nu, $total) {
    $sek  = [double]$st.Sekunder[[string]$g.Namn]
    $egen = ([int]$g.Minuter -lt $IngenGrans)
    $kvar = [int][math]::Ceiling([math]::Max(0, [double]$g.Minuter * 60 - $sek) / 60)
    if ($total -and $total.KvarMin -lt $kvar) { $kvar = $total.KvarMin }
    $pi = @{}
    if ($g.Aktiv) { $pi = Paus-Info $g $st $nu }
    [pscustomobject]@{
        Namn      = [string]$g.Namn
        Aktiv     = [bool]$g.Aktiv
        AnvantMin = [int][math]::Floor($sek / 60)
        GransMin  = [int]$g.Minuter
        EgenGrans = $egen
        KvarMin   = $kvar
        Paus      = $(if ($g.Aktiv) { Paus-Text $g $st $nu } else { 'avstängd' })
        PausPagar = [bool]$pi.Till
        PausOmMin = $pi.Om
        PausTill  = $(if ($pi.Till) { $pi.Till.ToString('o') } else { $null })
    }
}

# Ett kontos status idag: @{ Total = ...; Program = @(...) }. $k = kontots gränser ($null = inga).
function Status-Idag($k) {
    if (-not $k) { return [pscustomobject]@{ Total = $null; Program = @() } }
    $nu = Get-Date
    $st = Las-Tillstand $nu.ToString('yyyy-MM-dd') $k.Anvandare
    $total = Total-Info $k $st
    [pscustomobject]@{
        Total   = $total
        Program = @(foreach ($g in @($k.Granser)) { if ($g) { Program-Status $g $st $nu $total } })
    }
}

# Tjänsten och bevakningen. Bevakningen skriver status.json var 10:e sekund, så en gammal fil betyder att den har stannat.
function Tjanst-Status {
    $t = Get-ScheduledTask -TaskName $TjanstUppgift -ErrorAction SilentlyContinue
    if (-not $t) { return [pscustomobject]@{ Niva = 'fel'; Text = 'tjänsten är inte installerad' } }
    if ($t.State -ne 'Running') {
        return [pscustomobject]@{ Niva = 'varning'; Text = "tjänsten är installerad men körs inte ($($t.State))" }
    }
    $frisk = $false
    $s = Las-Json $StatusFil
    if ($s -and $s.Uppdaterad) { try { $frisk = (((Get-Date) - (Till-Tid $s.Uppdaterad)).TotalSeconds -lt 60) } catch { } }
    if (-not $frisk) { return [pscustomobject]@{ Niva = 'varning'; Text = 'tjänsten körs, men bevakningen har inte svarat på en stund' } }
    return [pscustomobject]@{ Niva = 'ok'; Text = 'körs' }
}

# ------------------------------------------------------------------ Adminlösenord
function Hasha-Losenord([string]$losen, [byte[]]$salt, [int]$iter) {
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($losen, $salt, $iter, [Security.Cryptography.HashAlgorithmName]::SHA256)
    try { return $kdf.GetBytes(32) } finally { $kdf.Dispose() }
}

function Slump-Bytes([int]$n) {
    $b = New-Object byte[] $n
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($b) } finally { $rng.Dispose() }
    return ,$b
}

function Har-Losenord { $w = Las-Json $WebbFil; return [bool]($w -and $w.Hash) }

function Satt-Losenord([string]$losen) {
    if ($losen.Length -lt 8) { throw 'Lösenordet måste vara minst 8 tecken.' }
    if ($losen.Length -gt 200) { throw 'Lösenordet är för långt.' }
    $salt = Slump-Bytes 16
    $iter = 200000
    $w = Till-Hash (Las-Json $WebbFil)
    $w.Salt = [Convert]::ToBase64String($salt)
    $w.Iterationer = $iter
    $w.Hash = [Convert]::ToBase64String((Hasha-Losenord $losen $salt $iter))
    Sakra-Mappar
    Spara-Json ([pscustomobject]$w) $WebbFil
    Logga 'Adminlösenordet ändrades'
}

function Kontrollera-Losenord([string]$losen) {
    $w = Las-Json $WebbFil
    if (-not $w -or -not $w.Hash -or -not $w.Salt -or $losen.Length -gt 200) { return $false }
    $vantat = [Convert]::FromBase64String($w.Hash)
    $fick   = Hasha-Losenord $losen ([Convert]::FromBase64String($w.Salt)) ([int]$w.Iterationer)
    $skillnad = $vantat.Length -bxor $fick.Length
    for ($i = 0; $i -lt [math]::Min($vantat.Length, $fick.Length); $i++) { $skillnad = $skillnad -bor ($vantat[$i] -bxor $fick[$i]) }
    return ($skillnad -eq 0)
}

# ------------------------------------------------------------------ Webbåtkomst: på/av (körs av tjänsten som SYSTEM)
# 'var' = AppLimits certifikat är kopplat till porten, 'annan' = ett annat program använder den, 'ingen' = ledig
function Sslbindning([int]$port) {
    $ut = (& netsh.exe http show sslcert "ipport=0.0.0.0:$port" 2>&1) | Out-String
    if ($ut -match [regex]::Escape($WebbAppId)) { return 'var' }
    if ($ut -match '\b[0-9a-fA-F]{40}\b') { return 'annan' }
    return 'ingen'
}

function Ta-Bort-Sslbindning([int]$port) {
    if ($port -and (Sslbindning $port) -eq 'var') { & netsh.exe http delete sslcert "ipport=0.0.0.0:$port" *> $null }
}

function Webbadresser([int]$port) {
    $ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
             Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
             Select-Object -ExpandProperty IPAddress)
    @("https://$($env:COMPUTERNAME.ToLower()):$port/") + @($ips | ForEach-Object { "https://$($_):$port/" })
}

# $S = serverns tillstånd (vet om webbdelen faktiskt lyssnar)
function Webb-Info($S) {
    $w = Las-Json $WebbFil
    $port = $StandardPort
    if ($w -and $w.Port) { $port = [int]$w.Port }
    $pa = [bool]($w -and $w.Pa)
    $publik = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { $_.NetworkCategory -eq 'Public' })
    [pscustomobject]@{
        Pa       = $pa
        Kor      = [bool]($pa -and $S -and $S.WebbAktiv)
        Fel      = $(if ($S) { [string]$S.WebbFel } else { '' })
        Port     = $port
        Adresser = @($(if ($pa) { Webbadresser $port }))
        Publik   = $(if ($publik.Count) { [string]$publik[0].Name } else { '' })
    }
}

function Aktivera-Webb([int]$port) {
    if ($port -lt 1024 -or $port -gt 65535) { throw 'Porten måste vara 1024-65535.' }
    if ($port -eq $LokalPort) { throw "Port $LokalPort används av AppLimit självt. Välj en annan port." }
    $w = Till-Hash (Las-Json $WebbFil)
    if (-not $w.Hash) { throw 'Sätt ett adminlösenord först.' }
    if ((Sslbindning $port) -eq 'annan') { throw "Port $port används redan av ett annat program. Välj en annan port." }
    Sakra-Mappar

    # Eget certifikat för HTTPS, så att lösenordet inte skickas okrypterat
    $cert = $null
    if ($w.Tumavtryck) { $cert = Get-Item -LiteralPath "Cert:\LocalMachine\My\$($w.Tumavtryck)" -ErrorAction SilentlyContinue }
    if (-not $cert -or $cert.NotAfter -lt (Get-Date).AddDays(30)) {
        if ($cert) { Remove-Item -LiteralPath $cert.PSPath -Force -ErrorAction SilentlyContinue }
        $cert = New-SelfSignedCertificate -DnsName @($env:COMPUTERNAME.ToLower(), 'localhost') `
                  -CertStoreLocation 'Cert:\LocalMachine\My' -FriendlyName 'AppLimit webbåtkomst' `
                  -NotAfter (Get-Date).AddYears(5) -KeyAlgorithm RSA -KeyLength 2048 -KeyExportPolicy NonExportable
        $w.Tumavtryck = $cert.Thumbprint
    }

    if ($w.Port -and [int]$w.Port -ne $port) { Ta-Bort-Sslbindning ([int]$w.Port) }
    Ta-Bort-Sslbindning $port
    $ut = (& netsh.exe http add sslcert "ipport=0.0.0.0:$port" "certhash=$($cert.Thumbprint)" "appid=$WebbAppId" 2>&1) | Out-String
    if ($LASTEXITCODE -ne 0) { throw "Kunde inte koppla certifikatet till port $($port): $($ut.Trim())" }

    # Brandvägg: bara datorer på samma nätverk, och bara när nätverket är Privat
    Remove-NetFirewallRule -Name $WebbRegel -ErrorAction SilentlyContinue
    New-NetFirewallRule -Name $WebbRegel -DisplayName 'AppLimit webbåtkomst' -Direction Inbound -Action Allow `
        -Protocol TCP -LocalPort $port -RemoteAddress LocalSubnet -Profile Private, Domain -ErrorAction Stop | Out-Null

    $w.Port = $port
    $w.Pa = $true
    Spara-Json ([pscustomobject]$w) $WebbFil
    Logga "Webbåtkomst påslagen på port $port"
}

function Avaktivera-Webb {
    Remove-NetFirewallRule -Name $WebbRegel -ErrorAction SilentlyContinue
    $w = Till-Hash (Las-Json $WebbFil)
    if ($w.Port) { Ta-Bort-Sslbindning ([int]$w.Port) }
    if ($w.Count) { $w.Pa = $false; Spara-Json ([pscustomobject]$w) $WebbFil }
    Logga 'Webbåtkomst avstängd'
}

# ------------------------------------------------------------------ Webbserver (lokalt API + webbåtkomst)
function Svara($ctx, [int]$kod, [string]$typ, [string]$text) {
    $r = $ctx.Response
    $r.StatusCode = $kod
    $r.ContentType = $typ
    $r.AddHeader('X-Content-Type-Options', 'nosniff')
    $r.AddHeader('X-Frame-Options', 'DENY')
    $r.AddHeader('Referrer-Policy', 'no-referrer')
    $r.AddHeader('Cache-Control', 'no-store')
    $r.AddHeader('Content-Security-Policy', "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")
    $b = [Text.Encoding]::UTF8.GetBytes($text)
    $r.ContentLength64 = $b.Length
    $r.OutputStream.Write($b, 0, $b.Length)
}

function Svara-Json($ctx, [int]$kod, $obj) {
    Svara $ctx $kod 'application/json; charset=utf-8' (ConvertTo-Json -InputObject $obj -Depth 6 -Compress)
}

function Las-Kropp($req) {
    if (-not $req.HasEntityBody) { return $null }
    $sr = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
    try {
        $buf = New-Object char[] 65537
        $n = 0
        while ($n -lt $buf.Length) {
            $r = $sr.Read($buf, $n, $buf.Length - $n)
            if ($r -le 0) { break }
            $n += $r
        }
        if ($n -ge $buf.Length) { throw 'För stor begäran.' }
    } finally { $sr.Dispose() }
    $t = [string]::new($buf, 0, $n)
    if (-not $t.Trim()) { return $null }
    return (ConvertFrom-Json $t)
}

# Kontrollerar att kontot finns. Utan namn väljs standardkontot (om -Kravs inte anges).
function Webb-Konto($namn, [switch]$Kravs) {
    $konton = @(Lokala-Konton)
    $n = [string]$namn
    if (-not $n) {
        if ($Kravs) { throw 'Välj ett konto.' }
        return (Standard-Konto $konton)
    }
    $hit = $konton | Where-Object { $_ -eq $n } | Select-Object -First 1
    if (-not $hit) { throw 'Kontot finns inte (eller är inaktiverat).' }
    return $hit
}

function Korande-Program($anv) {
    Anvandarens-Processer $anv |
        Where-Object { $_.Path -and $_.Path -notlike "$env:SystemRoot\*" } |
        Sort-Object ProcessName -Unique |
        ForEach-Object { [pscustomobject]@{ Processnamn = $_.ProcessName; Beskrivning = [string]$_.Description; Sokvag = [string]$_.Path } }
}

function Webb-Data($konto) {
    $konton = @(Lokala-Konton)
    $u = Webb-Konto $konto
    $k = Konto-Konfig $u
    $varna = 5; $totalMin = 0
    if ($k) { $varna = $k.VarnaMinuter; $totalMin = $k.TotalMinuter }
    $idag = Status-Idag $k
    $granser = @(foreach ($g in @($k.Granser)) {
        if ($g) {
            [pscustomobject]@{ Aktiv = [bool]$g.Aktiv; Namn = [string]$g.Namn; Processer = (@($g.Processer) -join ', ')
                               Minuter = [int]$g.Minuter; PausEfter = [int]$g.PausEfter; PausLangd = [int]$g.PausLangd }
        }
    })
    [pscustomobject]@{
        Version          = $Version
        Dator            = $env:COMPUTERNAME
        Konton           = $konton
        Konto            = $u
        KontonMedGranser = @(Las-Konfig | Where-Object { Har-Granser $_ } | ForEach-Object { $_.Anvandare })
        Admin            = [bool](Ar-Admin $u)
        Inloggningstider = Hamta-Inloggningstider $u
        Tjanst           = Tjanst-Status
        VarnaMinuter     = $varna
        TotalMinuter     = $totalMin
        Granser          = $granser
        Webbplatser      = @($k.Webbplatser | Where-Object { $_ })
        Familjefilter    = [bool]($k -and $k.Familjefilter)
        Status           = @($idag.Program)
        Total            = $idag.Total
    }
}

# Läser en parameter ur adressen som UTF-8. HttpListeners QueryString avkodar med fel teckenkodning,
# så att t.ex. kontot "Måns" blir "MÃ¥ns" och inte hittas.
function Query-Varde($req, [string]$namn) {
    $raw = [string]$req.RawUrl
    $i = $raw.IndexOf('?')
    if ($i -lt 0) { return $null }
    foreach ($del in $raw.Substring($i + 1).Split('&')) {
        $kv = $del.Split(@('='), 2, [StringSplitOptions]::None)
        if ([Uri]::UnescapeDataString($kv[0].Replace('+', ' ')) -eq $namn) {
            if ($kv.Count -lt 2) { return '' }
            return [Uri]::UnescapeDataString($kv[1].Replace('+', ' '))
        }
    }
    return $null
}

function Session-Token($req) {
    $c = $req.Cookies['AppLimit']
    if ($c -and $c.Value -match '^[0-9a-f]{64}$') { return $c.Value }
    return $null
}

# $kanal: 'lokal' (inställningsfönstret på datorn) eller 'webb'. Spärren räknas var för sig, så att
# felaktiga försök på datorn inte låser ute föräldern på webben, eller tvärtom.
function Webb-Login($ctx, $S, $in, $ip, $kanal) {
    $nu = Get-Date
    if ($nu -lt $S.Sparr[$kanal]) {
        Svara-Json $ctx 429 @{ fel = ('För många felaktiga försök. Försök igen efter kl. {0:HH:mm:ss}.' -f $S.Sparr[$kanal]) }
        return
    }
    if (Kontrollera-Losenord ([string]$in.losenord)) {
        $S.Fel[$kanal] = 0
        foreach ($t in @($S.Sessioner.Keys)) { if ($S.Sessioner[$t] -lt $nu) { $S.Sessioner.Remove($t) } }
        $tok = -join ((Slump-Bytes 32) | ForEach-Object { $_.ToString('x2') })
        $S.Sessioner[$tok] = $nu.AddHours(8)
        $flaggor = 'Path=/; HttpOnly; SameSite=Strict'
        if ($ctx.Request.IsSecureConnection) { $flaggor += '; Secure' }
        $ctx.Response.AddHeader('Set-Cookie', "AppLimit=$tok; $flaggor")
        Logga $(if ($kanal -eq 'lokal') { "Inloggning i inställningsfönstret ($env:COMPUTERNAME)" } else { "Inloggning från $ip" })
        Svara-Json $ctx 200 @{ ok = $true }
    } else {
        $S.Fel[$kanal] = [int]$S.Fel[$kanal] + 1
        if ($S.Fel[$kanal] -ge 5) { $S.Sparr[$kanal] = $nu.AddMinutes([math]::Min(15, [math]::Pow(2, $S.Fel[$kanal] - 5))) }
        Logga $(if ($kanal -eq 'lokal') { 'Fel lösenord i inställningsfönstret' } else { "Fel lösenord från $ip" })
        Start-Sleep -Milliseconds 500
        Svara-Json $ctx 401 @{ fel = 'Fel lösenord.' }
    }
}

function Hantera-Webbanrop($ctx, $S) {
    $req   = $ctx.Request
    $vag   = $req.Url.AbsolutePath
    $metod = $req.HttpMethod
    $ip    = [string]$req.RemoteEndPoint.Address
    # HTTP lyssnar bara på 127.0.0.1, HTTPS (webbåtkomsten) på nätverket
    $lokal = (-not $req.IsSecureConnection) -and $req.IsLocal -and $req.Url.Port -eq $LokalPort
    $kanal = $(if ($lokal) { 'lokal' } else { 'webb' })
    # Skydd mot "DNS rebinding": en webbsida får inte kunna nå det lokala API:t via ett eget domännamn
    if (-not $req.IsSecureConnection -and $req.Url.Host -notin @('127.0.0.1', 'localhost')) {
        Svara-Json $ctx 403 @{ fel = 'Ogiltigt anrop.' }; return
    }

    if ($metod -eq 'GET' -and $vag -eq '/')      { Svara $ctx 200 'text/html; charset=utf-8' (Webb-Html); return }
    if ($metod -eq 'GET' -and $vag -eq '/app.css') { Svara $ctx 200 'text/css; charset=utf-8' (Webb-Css); return }
    if ($metod -eq 'GET' -and $vag -eq '/app.js')  { Svara $ctx 200 'text/javascript; charset=utf-8' (Webb-Js); return }
    if ($vag -notlike '/api/*') { Svara-Json $ctx 404 @{ fel = 'Sidan finns inte.' }; return }
    # Egen rubrik krävs: en annan webbplats kan inte skicka den utan att webbläsaren stoppar anropet.
    if ($req.Headers['X-AppLimit'] -ne '1') { Svara-Json $ctx 403 @{ fel = 'Ogiltigt anrop.' }; return }

    $in = $null
    if ($metod -eq 'POST') {
        try { $in = Las-Kropp $req } catch { Svara-Json $ctx 400 @{ fel = 'Ogiltig begäran.' }; return }
        if (-not $in) { $in = [pscustomobject]@{} }
    }

    if ($metod -eq 'GET' -and $vag -eq '/api/ping') { Svara-Json $ctx 200 @{ ok = $true; Version = $Version; HarLosenord = (Har-Losenord) }; return }
    if ($metod -eq 'POST' -and $vag -eq '/api/login') { Webb-Login $ctx $S $in $ip $kanal; return }

    $tok = Session-Token $req
    if (-not $tok -or -not $S.Sessioner.ContainsKey($tok) -or $S.Sessioner[$tok] -lt (Get-Date)) {
        if ($tok) { $S.Sessioner.Remove($tok) }
        Svara-Json $ctx 401 @{ fel = 'Du behöver logga in.' }
        return
    }
    $S.Sessioner[$tok] = (Get-Date).AddHours(8)

    $svar = $null
    try {
        switch ("$metod $vag") {
            'GET /api/data'      { $svar = Webb-Data (Query-Varde $req 'konto') }
            'GET /api/status'    { $idag = Status-Idag (Konto-Konfig (Webb-Konto (Query-Varde $req 'konto'))); $svar = [pscustomobject]@{ Status = @($idag.Program); Total = $idag.Total; Tjanst = Tjanst-Status } }
            'GET /api/processer' { $svar = [pscustomobject]@{ Program = @(Korande-Program (Webb-Konto (Query-Varde $req 'konto') -Kravs)) } }
            'GET /api/logg' {
                $rader = @()
                if (Test-Path -LiteralPath $LoggFil) { $rader = @(Get-Content -LiteralPath $LoggFil -Tail 300 -Encoding UTF8 | ForEach-Object { [string]$_ }) }
                [array]::Reverse($rader)
                $svar = [pscustomobject]@{ Rader = $rader }
            }
            'POST /api/logout' {
                $S.Sessioner.Remove($tok)
                $ctx.Response.AddHeader('Set-Cookie', 'AppLimit=; Path=/; Max-Age=0; HttpOnly; SameSite=Strict')
                $svar = @{ ok = $true }
            }
            'POST /api/kontotyp' {
                $u = Webb-Konto $in.konto -Kravs
                $arAdm = Ar-Admin $u
                if ($in.admin -eq $true -and -not $arAdm) { Gor-Till-Admin $u }
                elseif ($in.admin -eq $false -and $arAdm) { Gor-Till-Standard $u }
                $svar = @{ ok = $true }
            }
            'POST /api/inloggningstider' {
                $u = Webb-Konto $in.konto -Kravs
                if ($in.ingen -eq $true) {
                    Ta-Bort-Inloggningstider $u
                    Logga "Inloggningstider borttagna för $u"
                } else {
                    $f = 0; $t = 0
                    if (-not (Las-Heltal $in.fran ([ref]$f)) -or -not (Las-Heltal $in.till ([ref]$t)) -or $f -gt 23 -or $t -lt 1 -or $t -gt 24) {
                        throw 'Ogiltiga klockslag.'
                    }
                    if ($t -le $f) { throw 'Sluttiden måste vara senare än starttiden.' }
                    Satt-Inloggningstider $u $f $t
                    Logga ('Inloggningstider för {0}: {1:00}-{2:00}' -f $u, $f, $t)
                }
                $svar = @{ ok = $true }
            }
            'POST /api/granser' {
                $u = Webb-Konto $in.konto -Kravs
                $v = 0
                if (-not (Las-Heltal $in.varna ([ref]$v)) -or $v -gt 60) { throw 'Varningstiden måste vara 0-60 minuter.' }
                $lista = @(Kontrollera-Granser @($in.granser))
                Spara-Granser $u $v $lista (Kontrollera-Total $in.total)
                $svar = @{ ok = $true }
            }
            'POST /api/webbplatser' {
                $u = Webb-Konto $in.konto -Kravs
                if ($null -ne $in.familjefilter -and $in.familjefilter -isnot [bool]) { throw 'Familjefiltret måste vara på eller av.' }
                Spara-Webbplatser $u @(Kontrollera-Webbplatser $in.webbplatser) $in.familjefilter
                $svar = @{ ok = $true }
            }
            'POST /api/forbrukning' {
                $u = Webb-Konto $in.konto -Kravs
                $k = Konto-Konfig $u
                $namn = [string]$in.namn
                if ($namn -eq '*') {
                    if (-not $k -or [int]$k.TotalMinuter -le 0) { throw 'Ingen total tid är inställd.' }
                } elseif (-not $k -or -not (@($k.Granser) | Where-Object { $_ -and [string]$_.Namn -eq $namn })) { throw 'Programmet finns inte bland gränserna.' }
                $m = 0
                if ($in.atgard -eq 'extra' -and (-not (Las-Heltal $in.minuter ([ref]$m)) -or $m -lt 1 -or $m -gt 240)) {
                    throw 'Ogiltigt antal minuter.'
                }
                Andra-Forbrukning $u $namn ([string]$in.atgard) $m
                $svar = @{ ok = $true }
            }
            # --- Bara från inställningsfönstret på datorn ---
            'GET /api/webb' {
                if (-not $lokal) { throw 'Det här går bara att göra på datorn.' }
                $svar = Webb-Info $S
            }
            'POST /api/webb' {
                if (-not $lokal) { throw 'Webbåtkomsten går bara att slå på eller av på datorn.' }
                if ($in.pa -eq $true) {
                    $p = 0
                    if (-not (Las-Heltal $in.port ([ref]$p))) { throw 'Ogiltig port.' }
                    Aktivera-Webb $p
                } else { Avaktivera-Webb }
                $S.Omstart = $true      # servern startas om av tjänsten och lyssnar då på rätt portar
                $svar = @{ ok = $true }
            }
            'POST /api/losenord' {
                if (-not $lokal) { throw 'Lösenordet går bara att byta på datorn.' }
                if (-not (Kontrollera-Losenord ([string]$in.nuvarande))) { throw 'Det nuvarande lösenordet stämmer inte.' }
                Satt-Losenord ([string]$in.nytt)
                # Alla andra (t.ex. inloggade på webben) loggas ut
                foreach ($t in @($S.Sessioner.Keys)) { if ($t -ne $tok) { $S.Sessioner.Remove($t) } }
                $svar = @{ ok = $true }
            }
            default { Svara-Json $ctx 404 @{ fel = 'Okänt anrop.' }; return }
        }
    } catch {
        Svara-Json $ctx 400 @{ fel = $_.Exception.Message }
        return
    }
    Svara-Json $ctx 200 $svar
}

function Ny-Lyssnare([string[]]$prefix) {
    $lyss = New-Object Net.HttpListener
    foreach ($p in $prefix) { $lyss.Prefixes.Add($p) }
    $lyss.Start()
    try {
        $lyss.TimeoutManager.EntityBody = [TimeSpan]::FromSeconds(15)
        $lyss.TimeoutManager.HeaderWait = [TimeSpan]::FromSeconds(15)
    } catch { }
    return $lyss
}

# Lyssnar alltid på 127.0.0.1 (inställningsfönstret) och, om webbåtkomsten är på, även på nätverket.
# När webbåtkomsten slås på/av ($S.Omstart) byggs lyssnaren om. Inloggningarna ($S.Sessioner) finns kvar.
function Kor-Server($S) {
    while ($true) {
        $lyss = Starta-Lyssnare $S
        while ($lyss.IsListening -and -not $S.Omstart) {
            $ctx = $lyss.GetContext()
            $script:LoggTillagg = $(if ($ctx.Request.IsSecureConnection) { '  [webb]' } else { '' })
            try { Hantera-Webbanrop $ctx $S }
            catch {
                Logga "Fel i servern: $($_.Exception.Message)"
                try { Svara-Json $ctx 500 @{ fel = 'Något gick fel.' } } catch { }
            }
            finally { try { $ctx.Response.Close() } catch { } }
        }
        $script:LoggTillagg = ''
        try { $lyss.Close() } catch { }
        $S.Omstart = $false
    }
}

function Starta-Lyssnare($S) {
    $S.WebbAktiv = $false; $S.WebbFel = ''
    $w = Las-Json $WebbFil
    $port = $StandardPort
    if ($w -and $w.Port) { $port = [int]$w.Port }
    $lyss = $null
    if ($w -and $w.Pa -and $w.Hash) {
        try {
            $lyss = Ny-Lyssnare @($LokalUrl, "https://+:$($port)/")
            $S.WebbAktiv = $true
        } catch {
            $S.WebbFel = $_.Exception.Message
            Logga "Webbåtkomsten kunde inte starta på port $($port): $($S.WebbFel)"
        }
    }
    if (-not $lyss) { $lyss = Ny-Lyssnare @($LokalUrl) }
    Logga $(if ($S.WebbAktiv) { "Servern lyssnar ($LokalUrl och webbåtkomst på port $port)" } else { "Servern lyssnar ($LokalUrl)" })
    return $lyss
}

# ---- Webbsidan ----
function Webb-Html {
@'
<!DOCTYPE html>
<html lang="sv">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>AppLimit</title>
<link rel="stylesheet" href="/app.css">
</head>
<body>
<main id="login" hidden>
  <form id="loginForm" class="kort inloggning">
    <h1>AppLimit</h1>
    <p class="dim">Föräldrakontroll. Logga in med lösenordet för webbåtkomst.</p>
    <label for="losen">Lösenord</label>
    <input type="password" id="losen" autocomplete="current-password" required>
    <button type="submit" class="primar">Logga in</button>
    <p id="loginFel" class="felText" role="alert"></p>
  </form>
</main>

<div id="app" hidden>
  <header>
    <div class="topp">
      <h1>AppLimit <span id="dator" class="dim"></span></h1>
      <button id="loggaUt" class="lank">Logga ut</button>
    </div>
    <div class="kontorad">
      <label for="konto">Konto som begränsas</label>
      <select id="konto"></select>
      <span id="kontotyp" class="bricka"></span>
      <button id="bytTyp" class="sekundar"></button>
    </div>
    <div class="kontorad"><span id="tjanst" class="bricka"></span></div>
  </header>

  <nav role="tablist">
    <button role="tab" data-flik="status" aria-selected="true">Status idag</button>
    <button role="tab" data-flik="granser" aria-selected="false">Programgränser</button>
    <button role="tab" data-flik="sidor" aria-selected="false">Webbplatser</button>
    <button role="tab" data-flik="tider" aria-selected="false">Inloggningstider</button>
    <button role="tab" data-flik="logg" aria-selected="false">Logg</button>
  </nav>

  <section id="flik-status" class="flik">
    <div id="statusLista" class="programLista"></div>
    <p class="dim liten">Uppdateras var 5:e sekund. Visar det valda kontot. Extra tid gäller bara idag. All förbrukning nollställs vid midnatt.</p>
  </section>

  <section id="flik-granser" class="flik" hidden>
    <p id="granserInfo" class="info" hidden></p>
    <div class="tabellRam">
      <table class="granser">
        <thead><tr>
          <th>På</th><th>Namn</th><th>Processnamn (utan .exe)</th><th>Egen gräns (min/dag)</th><th>Paus efter (min)</th><th>Pausens längd (min)</th><th></th>
        </tr></thead>
        <tbody id="granserRader"></tbody>
      </table>
    </div>
    <div class="knappar">
      <button id="nyRad" class="sekundar">+ Ny rad</button>
      <button id="franKorande" class="sekundar">Lägg till från körande program…</button>
    </div>
    <div class="knappar">
      <label for="totalTim"><strong>Total tid per dag, alla program tillsammans</strong></label>
      <input type="number" id="totalTim" min="0" max="24" class="kort-tal" aria-label="Timmar"> tim
      <input type="number" id="totalMin" min="0" max="59" step="5" class="kort-tal" aria-label="Minuter"> min
      <span class="dim liten">(0 = ingen totalgräns)</span>
    </div>
    <div class="knappar">
      <label for="varna">Varna så här många minuter innan</label>
      <input type="number" id="varna" min="0" max="60" class="kort-tal">
    </div>
    <div class="knappar"><button id="sparaGranser" class="primar">Spara programgränser</button></div>
    <p class="dim liten">Lämna <em>Egen gräns</em> tom så räknas programmet bara mot den totala tiden. Fyller du i båda gäller den som tar slut först.
    Tiden räknas en gång även om flera program är igång samtidigt.</p>
    <p class="dim liten">Paus efter 60 och Pausens längd 15 = efter en timmes spelande stängs programmet och går inte att starta på 15 minuter. 0 = ingen paus.
    Flera processnamn på samma rad (med komma) delar på tiden. Processnamnet hittar du i Aktivitetshanteraren &gt; Information.</p>
  </section>

  <section id="flik-sidor" class="flik" hidden>
    <h2>Familjefilter</h2>
    <label class="kryss"><input type="checkbox" id="familjefilter"> <span>Spärra porr och sexsidor</span></label>
    <p class="dim liten">Webbläsaren använder Cloudflares familjefilter, som också slår på säker sökning i Google, Bing och DuckDuckGo. Cloudflare kan då se vilka webbplatser som besöks på kontot.
    Inget filter hittar allt. Går inga webbplatser alls att öppna, till exempel på ett skolnät, kan nätet blockera filtret.</p>
    <h2><label for="sidor">Egna spärrade webbplatser</label></h2>
    <p class="dim liten">En adress per rad, till exempel <em>youtube.com</em>. Spärren gäller alltid, i Edge, Chrome och Firefox på det valda kontot.</p>
    <textarea id="sidor" rows="10" spellcheck="false" autocapitalize="off" placeholder="youtube.com"></textarea>
    <div class="knappar"><button id="sparaSidor" class="primar">Spara webbplatser</button></div>
    <p class="dim liten">Är webbläsaren redan öppen behöver den startas om. Säkrast är att barnet loggar ut och in igen.
    Appar påverkas inte, och andra webbläsare spärrar du under Programgränser. Så länge något är spärrat här går det inte att logga in med ett Microsoft-konto i Edge på barnets konto, eftersom Edge annars kan strunta i spärren.</p>
  </section>

  <section id="flik-tider" class="flik" hidden>
    <h2>Nuvarande tillåtna inloggningstider</h2>
    <pre id="tiderText"></pre>
    <div class="knappar">
      <label for="tidFran">Tillåt inloggning varje dag från kl.</label>
      <select id="tidFran"></select>
      <label for="tidTill">till</label>
      <select id="tidTill"></select>
    </div>
    <div class="knappar">
      <button id="sparaTider" class="primar">Spara tider (alla dagar)</button>
      <button id="taBortTider" class="sekundar">Ta bort begränsningen</button>
    </div>
    <p class="dim liten">Den som redan är inloggad när tiden går ut loggas inte ut automatiskt.
    Windows sparar tiderna i UTC, så de förskjuts en timme vid sommar-/vintertid. Spara tiderna igen efter tidsomställningen.</p>
  </section>

  <section id="flik-logg" class="flik" hidden>
    <div class="knappar"><button id="laddaLogg" class="sekundar">Uppdatera</button><span class="dim liten">Senaste händelserna överst.</span></div>
    <pre id="loggText"></pre>
  </section>
</div>

<dialog id="valjDialog">
  <form method="dialog">
    <h2>Välj program att begränsa</h2>
    <p class="dim liten">Program som körs på kontot just nu.</p>
    <div id="processLista" class="processLista"></div>
    <div class="knappar hoger">
      <button value="avbryt" class="sekundar">Avbryt</button>
      <button id="valjOk" value="ok" class="primar">Lägg till</button>
    </div>
  </form>
</dialog>

<div id="toast" role="status" aria-live="polite"></div>
<script src="/app.js"></script>
</body>
</html>
'@
}

function Webb-Css {
@'
:root {
  --bg: #f4f5f7; --yta: #ffffff; --text: #1c2230; --dim: #5f6b7d; --linje: #d8dce3;
  --accent: #2b63d9; --accent-text: #ffffff;
  --ok: #1d7a3c; --ok-bg: #e2f3e7; --varn: #8f5600; --varn-bg: #fcefd7; --fel: #b42318; --fel-bg: #fce7e5;
  color-scheme: light dark;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #13161b; --yta: #1d2229; --text: #e5e8ec; --dim: #9aa4b2; --linje: #343b46;
    --accent: #5a8cf0; --accent-text: #0d1320;
    --ok: #74d293; --ok-bg: #17321f; --varn: #f1b65a; --varn-bg: #372a12; --fel: #f28a7e; --fel-bg: #3b1916;
  }
}
* { box-sizing: border-box; }
[hidden] { display: none !important; }
body { margin: 0; background: var(--bg); color: var(--text); font: 15px/1.45 system-ui, "Segoe UI", Roboto, sans-serif; }
h1 { font-size: 1.35rem; margin: 0; }
h2 { font-size: 1.05rem; margin: 0 0 .6rem; }
.dim { color: var(--dim); font-weight: normal; }
.liten { font-size: .88rem; }
button, input, select { font: inherit; color: inherit; }
button { cursor: pointer; border-radius: 8px; padding: .45rem .9rem; border: 1px solid var(--linje); background: var(--yta); }
button:hover { border-color: var(--dim); }
button:focus-visible, input:focus-visible, select:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
button.primar { background: var(--accent); color: var(--accent-text); border-color: var(--accent); font-weight: 600; }
button.lank { border: none; background: none; color: var(--accent); padding: .3rem; }
button.liten { padding: .25rem .6rem; font-size: .88rem; }
button.ta-bort { border: none; background: none; color: var(--dim); font-size: 1.1rem; padding: .2rem .5rem; }
button.ta-bort:hover { color: var(--fel); }
input, select { background: var(--yta); border: 1px solid var(--linje); border-radius: 8px; padding: .4rem .55rem; }
pre { background: var(--yta); border: 1px solid var(--linje); border-radius: 8px; padding: .8rem; overflow: auto;
      font: .9rem/1.5 ui-monospace, Consolas, monospace; margin: 0 0 1rem; white-space: pre-wrap; }
.kort { background: var(--yta); border: 1px solid var(--linje); border-radius: 12px; padding: 1rem; }

#login { min-height: 100vh; display: grid; place-items: center; padding: 1rem; }
.inloggning { width: 100%; max-width: 340px; display: grid; gap: .6rem; }
.inloggning h1 { font-size: 1.6rem; }
.felText { color: var(--fel); min-height: 1.2em; margin: 0; }

#app { max-width: 980px; margin: 0 auto; padding: 1rem; }
header { display: grid; gap: .6rem; margin-bottom: 1rem; }
.topp { display: flex; justify-content: space-between; align-items: center; gap: 1rem; }
.kontorad { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem .7rem; }
.bricka { display: inline-block; border-radius: 999px; padding: .2rem .7rem; font-size: .88rem; font-weight: 600; }
.bricka.ok { background: var(--ok-bg); color: var(--ok); }
.bricka.varning { background: var(--varn-bg); color: var(--varn); }
.bricka.fel { background: var(--fel-bg); color: var(--fel); }

nav { display: flex; gap: .3rem; border-bottom: 1px solid var(--linje); margin-bottom: 1rem; overflow-x: auto; }
nav button { border: none; border-bottom: 3px solid transparent; border-radius: 0; background: none; padding: .55rem .9rem; color: var(--dim); white-space: nowrap; }
nav button[aria-selected="true"] { color: var(--text); border-bottom-color: var(--accent); font-weight: 600; }

.programLista { display: grid; gap: .7rem; grid-template-columns: repeat(auto-fill, minmax(280px, 1fr)); margin-bottom: .8rem; }
.program { display: grid; gap: .5rem; }
.program .rad { display: flex; justify-content: space-between; gap: .5rem; align-items: baseline; }
.program .namn { font-weight: 600; font-size: 1.05rem; overflow-wrap: anywhere; }
.stapel { height: 8px; border-radius: 99px; background: var(--linje); overflow: hidden; }
.stapel span { display: block; height: 100%; background: var(--accent); border-radius: 99px; }
.program.slut .stapel span { background: var(--fel); }
.program.slut .kvar { color: var(--fel); font-weight: 600; }
.program.paus .pausText { color: var(--varn); font-weight: 600; }
.program.av { opacity: .6; }
.program .knappar { margin: 0; }

.tabellRam { overflow-x: auto; margin-bottom: .8rem; }
table.granser { border-collapse: collapse; width: 100%; min-width: 720px; }
table.granser th { text-align: left; font-size: .82rem; color: var(--dim); font-weight: 600; padding: .3rem .35rem; }
table.granser td { padding: .25rem .35rem; }
table.granser input[type=text] { width: 100%; }
table.granser input[type=number] { width: 5.5rem; }
table.granser td.mitt { text-align: center; }
input[type=checkbox] { width: 1.1rem; height: 1.1rem; accent-color: var(--accent); }
.kort-tal { width: 5rem; }
.kryss { display: inline-flex; align-items: center; gap: .6rem; font-weight: 600; cursor: pointer; padding: .3rem 0; }
textarea { width: 100%; max-width: 40rem; box-sizing: border-box; padding: .6rem; font: inherit; color: inherit; background: var(--yta); border: 1px solid var(--linje); border-radius: 8px; }
.knappar { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem; margin: 0 0 .9rem; }
.knappar.hoger { justify-content: flex-end; margin: 1rem 0 0; }
.info { background: var(--varn-bg); color: var(--varn); border-radius: 8px; padding: .6rem .8rem; margin: 0 0 .8rem; }

dialog { border: 1px solid var(--linje); border-radius: 12px; background: var(--yta); color: var(--text); width: min(560px, 94vw); padding: 1.2rem; }
dialog::backdrop { background: rgba(0, 0, 0, .45); }
.processLista { display: grid; gap: .3rem; max-height: 50vh; overflow: auto; }
.processLista label { display: flex; gap: .6rem; align-items: flex-start; padding: .4rem; border-radius: 8px; cursor: pointer; }
.processLista label:hover { background: var(--bg); }
.processLista span { display: grid; }
.processLista small { overflow-wrap: anywhere; }

#toast { position: fixed; left: 50%; bottom: 1.2rem; transform: translate(-50%, 1rem); opacity: 0; visibility: hidden;
         transition: transform .2s, opacity .2s, visibility .2s;
         background: var(--text); color: var(--bg); padding: .65rem 1rem; border-radius: 10px; max-width: 92vw; z-index: 10; }
#toast.visa { transform: translate(-50%, 0); opacity: 1; visibility: visible; }
#toast.fel { background: var(--fel); color: #fff; }
@media (prefers-reduced-motion: reduce) { #toast { transition: none; } }
'@
}

function Webb-Js {
@'
'use strict';
(() => {
  const $ = (s) => document.querySelector(s);
  let data = null;
  let konto = '';
  let granserAndrade = false;
  let sidorAndrade = false;
  let statusTimer = null;
  let flik = 'status';

  function el(tag, props, ...barn) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(props || {})) {
      if (k === 'class') e.className = v;
      else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
      else if (k in e && !k.includes('-')) e[k] = v;
      else e.setAttribute(k, v);
    }
    for (const b of barn) if (b !== null && b !== undefined && b !== false) e.append(b);
    return e;
  }

  function toast(text, fel) {
    const t = $('#toast');
    t.textContent = text;
    t.className = fel ? 'visa fel' : 'visa';
    clearTimeout(toast.tid);
    toast.tid = setTimeout(() => { t.className = fel ? 'fel' : ''; }, fel ? 6000 : 3000);
  }

  async function api(metod, vag, kropp) {
    const opt = { method: metod, headers: { 'X-AppLimit': '1' }, credentials: 'same-origin' };
    if (kropp !== undefined) {
      opt.headers['Content-Type'] = 'application/json';
      opt.body = JSON.stringify(kropp);
    }
    let r;
    try { r = await fetch(vag, opt); } catch (e) { throw new Error('Får ingen kontakt med datorn.'); }
    let j = null;
    try { j = await r.json(); } catch (e) { /* tomt svar */ }
    if (r.status === 401 && vag !== '/api/login') { visaLogin(); throw new Error('Du har loggats ut. Logga in igen.'); }
    if (!r.ok) throw new Error((j && j.fel) || ('Fel ' + r.status));
    return j;
  }

  async function forsok(fn, klarText) {
    try {
      await fn();
      if (klarText) toast(klarText);
    } catch (e) {
      toast(e.message, true);
    }
  }

  // ---- Inloggning ----
  function visaLogin() {
    clearInterval(statusTimer);
    $('#app').hidden = true;
    $('#login').hidden = false;
    $('#losen').value = '';
    $('#losen').focus();
  }

  function visaApp() {
    $('#login').hidden = true;
    $('#app').hidden = false;
    clearInterval(statusTimer);
    statusTimer = setInterval(() => {
      if (flik === 'status' && !document.hidden) uppdateraStatus().catch(() => {});
    }, 5000);
  }

  $('#loginForm').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const knapp = ev.target.querySelector('button');
    $('#loginFel').textContent = '';
    knapp.disabled = true;
    try {
      await api('POST', '/api/login', { losenord: $('#losen').value });
      $('#losen').value = '';
      granserAndrade = false;
      sidorAndrade = false;
      await laddaData();
      visaApp();
    } catch (e) {
      $('#loginFel').textContent = e.message;
    } finally {
      knapp.disabled = false;
    }
  });

  $('#loggaUt').addEventListener('click', async () => {
    try { await api('POST', '/api/logout', {}); } catch (e) { /* redan utloggad */ }
    visaLogin();
  });

  // ---- Data ----
  async function laddaData() {
    const d = await api('GET', '/api/data' + (konto ? '?konto=' + encodeURIComponent(konto) : ''));
    data = d;
    konto = d.Konto;
    $('#dator').textContent = d.Dator;
    document.title = 'AppLimit – ' + d.Dator;
    renderKonto(d);
    renderTjanst(d.Tjanst);
    renderStatus(d.Status, d.Total);
    $('#tiderText').textContent = d.Inloggningstider;
    if (!granserAndrade) renderGranser(d);
    if (!sidorAndrade) {
      $('#sidor').value = d.Webbplatser.join('\n');
      $('#familjefilter').checked = d.Familjefilter;
    }
    renderGranserInfo(d);
  }

  async function uppdateraStatus() {
    const vem = konto;
    const s = await api('GET', '/api/status?konto=' + encodeURIComponent(vem));
    if (vem !== konto) return;   // kontot byttes medan svaret var på väg
    renderStatus(s.Status, s.Total);
    renderTjanst(s.Tjanst);
  }

  function renderKonto(d) {
    const s = $('#konto');
    s.replaceChildren(...d.Konton.map((n) => el('option', { value: n, textContent: n })));
    s.value = d.Konto;
    const typ = $('#kontotyp');
    typ.textContent = d.Admin ? 'Administratör' : 'Standardkonto';
    typ.className = 'bricka ' + (d.Admin ? 'fel' : 'ok');
    $('#bytTyp').textContent = d.Admin ? 'Gör till standardkonto' : 'Gör till administratör';
  }

  function renderTjanst(t) {
    const b = $('#tjanst');
    b.textContent = 'AppLimit-tjänsten: ' + t.Text;
    b.className = 'bricka ' + t.Niva;
  }

  // ---- Status idag ----
  function renderStatus(lista, total) {
    const c = $('#statusLista');
    if (!lista.length && !total) {
      c.replaceChildren(el('p', { class: 'dim', textContent: 'Inga programgränser ännu. Lägg till program under fliken Programgränser.' }));
      return;
    }
    const kort = [];
    if (total) {
      const slutT = total.KvarMin <= 0;
      const fyllT = el('span');
      fyllT.style.width = Math.min(100, Math.round(100 * total.AnvantMin / total.GransMin)) + '%';
      kort.push(el('div', { class: 'kort program' + (slutT ? ' slut' : '') },
        el('div', { class: 'rad' },
          el('span', { class: 'namn', textContent: 'Alla program (totalt)' }),
          el('span', { class: 'kvar', textContent: slutT ? 'Slut för idag' : total.KvarMin + ' min kvar' })),
        el('div', { class: 'stapel', role: 'presentation' }, fyllT),
        el('div', { class: 'rad dim liten' },
          el('span', { textContent: total.AnvantMin + ' av ' + total.GransMin + ' min använt, alla program tillsammans' })),
        el('div', { class: 'knappar' },
          el('button', { class: 'sekundar liten', textContent: '+15 min', onclick: () => andra('*', 'extra', 15) }),
          el('button', { class: 'sekundar liten', textContent: '+30 min', onclick: () => andra('*', 'extra', 30) }),
          el('button', { class: 'sekundar liten', textContent: 'Nollställ', onclick: () => andra('*', 'nollstall') }))));
    }
    c.replaceChildren(...kort, ...lista.map((p) => {
      const egen = p.EgenGrans !== false;
      const utanGrans = !egen && !total;
      const slut = p.Aktiv && !utanGrans && p.KvarMin <= 0;
      const namnare = egen ? p.GransMin : (total ? total.GransMin : 0);
      const anvant = egen ? p.AnvantMin : (total ? total.AnvantMin : 0);
      const andel = namnare > 0 ? Math.min(100, Math.round(100 * anvant / namnare)) : 0;
      const fyllning = el('span');
      fyllning.style.width = andel + '%';
      let kvar = 'Ingen gräns (avstängd)';
      if (p.Aktiv) kvar = slut ? 'Slut för idag' : (utanGrans ? 'Ingen tidsgräns' : p.KvarMin + ' min kvar');
      const anvText = egen ? p.AnvantMin + ' av ' + p.GransMin + ' min använt'
                           : p.AnvantMin + ' min använt' + (total ? ' (delar på den totala tiden)' : '');
      const knappar = el('div', { class: 'knappar' },
        el('button', { class: 'sekundar liten', textContent: '+15 min', onclick: () => andra(p.Namn, 'extra', 15) }),
        el('button', { class: 'sekundar liten', textContent: '+30 min', onclick: () => andra(p.Namn, 'extra', 30) }),
        el('button', { class: 'sekundar liten', textContent: 'Nollställ', onclick: () => andra(p.Namn, 'nollstall') }),
        p.PausPagar && el('button', { class: 'sekundar liten', textContent: 'Avbryt paus', onclick: () => andra(p.Namn, 'avbrytpaus') }));
      return el('div', { class: 'kort program' + (p.Aktiv ? '' : ' av') + (slut ? ' slut' : '') + (p.PausPagar ? ' paus' : '') },
        el('div', { class: 'rad' },
          el('span', { class: 'namn', textContent: p.Namn }),
          el('span', { class: 'kvar', textContent: kvar })),
        el('div', { class: 'stapel', role: 'presentation' }, fyllning),
        el('div', { class: 'rad dim liten' },
          el('span', { textContent: anvText }),
          el('span', { class: 'pausText', textContent: p.Aktiv ? p.Paus : '' })),
        knappar);
    }));
  }

  async function andra(id, atgard, minuter) {
    const namn = id === '*' ? 'den totala tiden' : id;
    if (atgard === 'nollstall' && !confirm('Nollställa dagens använda tid för ' + namn + '?')) return;
    const klar = { extra: minuter + ' min extra till ' + namn + '.', nollstall: namn + ' är nollställt.', avbrytpaus: 'Pausen för ' + namn + ' är avbruten.' }[atgard];
    await forsok(async () => {
      await api('POST', '/api/forbrukning', { konto, namn: id, atgard, minuter });
      await uppdateraStatus();
    }, klar);
  }

  // ---- Programgränser ----
  function granserRad(g) {
    const tal = (f, v) => el('input', { type: 'number', min: '0', max: '1440', step: '1', value: String(v), 'data-f': f, 'aria-label': f });
    // 1440 eller tomt = ingen egen gräns, bara den totala tiden
    const egen = (g.Minuter === '' || Number(g.Minuter) >= 1440) ? '' : g.Minuter;
    const minFalt = tal('Minuter', egen);
    minFalt.placeholder = 'bara totalen';
    const tr = el('tr', null,
      el('td', { class: 'mitt' }, el('input', { type: 'checkbox', checked: g.Aktiv, 'data-f': 'Aktiv', 'aria-label': 'På' })),
      el('td', null, el('input', { type: 'text', value: g.Namn, maxLength: 60, placeholder: 't.ex. Minecraft', 'data-f': 'Namn', 'aria-label': 'Namn' })),
      el('td', null, el('input', { type: 'text', value: g.Processer, placeholder: 't.ex. javaw, Minecraft.Windows', 'data-f': 'Processer', 'aria-label': 'Processnamn' })),
      el('td', null, minFalt),
      el('td', null, tal('PausEfter', g.PausEfter)),
      el('td', null, tal('PausLangd', g.PausLangd)),
      el('td', null, el('button', { class: 'ta-bort', title: 'Ta bort raden', 'aria-label': 'Ta bort raden', textContent: '✕',
        onclick: () => { tr.remove(); granserAndrade = true; } })));
    return tr;
  }

  function totalValt() { return (Number($('#totalTim').value) || 0) * 60 + (Number($('#totalMin').value) || 0); }
  // Med en total tid behövs oftast ingen egen gräns per program
  function standardMinuter() { return totalValt() > 0 ? '' : 60; }
  function tomRad() { return { Aktiv: true, Namn: '', Processer: '', Minuter: standardMinuter(), PausEfter: 0, PausLangd: 0 }; }

  function renderGranser(d) {
    $('#varna').value = d.VarnaMinuter;
    const tot = Math.max(0, Math.min(1440, d.TotalMinuter || 0));
    $('#totalTim').value = Math.floor(tot / 60);
    $('#totalMin').value = tot % 60;
    const rader = d.Granser.length ? d.Granser : [tomRad()];
    $('#granserRader').replaceChildren(...rader.map(granserRad));
    granserAndrade = false;
  }

  function renderGranserInfo(d) {
    const info = $('#granserInfo');
    const andra = d.KontonMedGranser.filter((n) => n !== d.Konto);
    if (!d.KontonMedGranser.includes(d.Konto) && andra.length) {
      info.textContent = d.Konto + ' har inga gränser ännu. Det du sparar här gäller bara ' + d.Konto + ' och ändrar inget för ' + andra.join(', ') + '.';
      info.hidden = false;
    } else {
      info.hidden = true;
    }
  }

  function samlaGranser() {
    return [...$('#granserRader').rows].map((tr) => {
      const f = (n) => tr.querySelector('[data-f="' + n + '"]');
      return {
        Aktiv: f('Aktiv').checked, Namn: f('Namn').value, Processer: f('Processer').value,
        Minuter: f('Minuter').value, PausEfter: f('PausEfter').value, PausLangd: f('PausLangd').value,
      };
    });
  }

  $('#granserRader').addEventListener('input', () => { granserAndrade = true; });
  for (const id of ['#totalTim', '#totalMin', '#varna']) $(id).addEventListener('input', () => { granserAndrade = true; });
  $('#nyRad').addEventListener('click', () => {
    const tr = granserRad(tomRad());
    $('#granserRader').append(tr);
    tr.querySelector('[data-f="Namn"]').focus();
    granserAndrade = true;
  });

  $('#sparaGranser').addEventListener('click', () => forsok(async () => {
    await api('POST', '/api/granser', { konto, varna: $('#varna').value, total: totalValt(), granser: samlaGranser() });
    granserAndrade = false;
    await laddaData();
  }, 'Programgränserna är sparade för ' + konto + '. De börjar gälla inom 10 sekunder.'));

  $('#franKorande').addEventListener('click', () => forsok(async () => {
    const r = await api('GET', '/api/processer?konto=' + encodeURIComponent(konto));
    if (!r.Program.length) {
      throw new Error('Hittade inga program för ' + konto + '. Starta programmet på det kontot och försök igen.');
    }
    $('#processLista').replaceChildren(...r.Program.map((p) => el('label', null,
      el('input', { type: 'checkbox', value: p.Processnamn }),
      el('span', null,
        el('strong', { textContent: p.Processnamn }),
        el('small', { class: 'dim', textContent: p.Beskrivning || p.Sokvag })))));
    $('#valjDialog').showModal();
  }));

  $('#valjOk').addEventListener('click', () => {
    const valda = [...document.querySelectorAll('#processLista input:checked')].map((i) => i.value);
    if (!valda.length) return;
    for (const tr of [...$('#granserRader').rows]) {
      const tom = !tr.querySelector('[data-f="Namn"]').value.trim() && !tr.querySelector('[data-f="Processer"]').value.trim();
      if (tom) tr.remove();
    }
    for (const n of valda) $('#granserRader').append(granserRad({ Aktiv: true, Namn: n, Processer: n, Minuter: standardMinuter(), PausEfter: 0, PausLangd: 0 }));
    granserAndrade = true;
    toast('Lagt till ' + valda.length + ' program. Glöm inte att spara.');
  });

  // ---- Webbplatser ----
  $('#sidor').addEventListener('input', () => { sidorAndrade = true; });
  $('#familjefilter').addEventListener('change', () => { sidorAndrade = true; });
  $('#sparaSidor').addEventListener('click', () => forsok(async () => {
    await api('POST', '/api/webbplatser', { konto, webbplatser: $('#sidor').value, familjefilter: $('#familjefilter').checked });
    sidorAndrade = false;
    await laddaData();
  }, 'Webbplatserna är sparade för ' + konto + '. Starta om webbläsaren om den är öppen.'));

  // ---- Inloggningstider ----
  for (let h = 0; h <= 23; h++) $('#tidFran').append(el('option', { value: String(h), textContent: String(h).padStart(2, '0') + ':00' }));
  for (let h = 1; h <= 24; h++) $('#tidTill').append(el('option', { value: String(h), textContent: String(h).padStart(2, '0') + ':00' }));
  $('#tidFran').value = '7';
  $('#tidTill').value = '19';

  $('#sparaTider').addEventListener('click', () => {
    const fran = Number($('#tidFran').value);
    const till = Number($('#tidTill').value);
    if (till <= fran) { toast('Sluttiden måste vara senare än starttiden.', true); return; }
    forsok(async () => {
      await api('POST', '/api/inloggningstider', { konto, fran, till });
      await laddaData();
    }, 'Inloggningstiderna är sparade.');
  });

  $('#taBortTider').addEventListener('click', () => {
    if (!confirm('Låta ' + konto + ' logga in alla tider?')) return;
    forsok(async () => {
      await api('POST', '/api/inloggningstider', { konto, ingen: true });
      await laddaData();
    }, 'Begränsningen är borttagen.');
  });

  // ---- Konto ----
  $('#konto').addEventListener('change', (ev) => {
    const forra = konto;
    if ((granserAndrade || sidorAndrade) && !confirm('Du har ändringar för ' + forra + ' som inte är sparade. Byta konto ändå?')) {
      ev.target.value = forra;
      return;
    }
    const andrade = [granserAndrade, sidorAndrade];
    granserAndrade = sidorAndrade = false;
    konto = ev.target.value;
    forsok(async () => {
      // Går bytet inte igenom visas fortfarande det förra kontots gränser, och då ska de inte sparas på det nya
      try { await laddaData(); } catch (e) { konto = forra; $('#konto').value = forra; [granserAndrade, sidorAndrade] = andrade; throw e; }
    });
  });

  $('#bytTyp').addEventListener('click', () => {
    const tillAdmin = !data.Admin;
    const fraga = tillAdmin
      ? 'Göra ' + konto + ' till administratör?\nDå kan ' + konto + ' ta bort alla begränsningar själv.'
      : 'Göra ' + konto + ' till standardkonto?\nÄndringen gäller från nästa inloggning.';
    if (!confirm(fraga)) return;
    forsok(async () => {
      await api('POST', '/api/kontotyp', { konto, admin: tillAdmin });
      await laddaData();
    }, 'Kontotypen är ändrad. Den gäller från nästa inloggning.');
  });

  // ---- Logg ----
  async function laddaLogg() {
    await forsok(async () => {
      const r = await api('GET', '/api/logg');
      $('#loggText').textContent = r.Rader.length ? r.Rader.join('\n') : 'Loggen är tom än så länge.';
    });
  }
  $('#laddaLogg').addEventListener('click', laddaLogg);

  // ---- Flikar ----
  function visaFlik(namn) {
    flik = namn;
    document.querySelectorAll('nav button').forEach((b) => b.setAttribute('aria-selected', String(b.dataset.flik === namn)));
    document.querySelectorAll('section.flik').forEach((s) => { s.hidden = s.id !== 'flik-' + namn; });
    if (namn === 'logg') laddaLogg();
    if (namn === 'status') uppdateraStatus().catch(() => {});
  }
  document.querySelectorAll('nav button').forEach((b) => b.addEventListener('click', () => visaFlik(b.dataset.flik)));

  // ---- Start ----
  laddaData().then(visaApp).catch(() => { if ($('#app').hidden) visaLogin(); });
})();
'@
}

# ================================================================== VAKTEN
# Startas av den schemalagda uppgiften AppLimitTjanst (som SYSTEM) vid datorstart och var 5:e minut
# (om den redan körs händer inget). Startar bevakningen och servern och startar om dem om de stannar.
if ($Vard) {
    Sakra-Mappar
    $LoggTillagg = '  [vakt]'
    try { Uppgradera-Data } catch { Logga "Kunde inte uppgradera inställningarna: $($_.Exception.Message)" }
    $barn = @{}; $startad = @{}; $vantaTill = @{}
    Logga "Vakten startad (AppLimit $Version)"
    while ($true) {
        foreach ($lage in '-Tjanst', '-Server') {
            $p = $barn[$lage]
            if ($p -and -not $p.HasExited) { continue }
            $nu = Get-Date
            if ($p) {
                # Stannade den direkt? Vänta lite längre innan nästa försök, så att loggen inte fylls.
                $kort = (($nu - $startad[$lage]).TotalSeconds -lt 60)
                Logga "$lage stannade (kod $($p.ExitCode)), startas om$(if ($kort) { ' om 30 sekunder' })"
                $barn[$lage] = $null
                $vantaTill[$lage] = $(if ($kort) { $nu.AddSeconds(30) } else { $nu })
                continue
            }
            if ($vantaTill[$lage] -and $nu -lt $vantaTill[$lage]) { continue }
            try {
                $barn[$lage] = Start-Process $PsExe -WindowStyle Hidden -PassThru -ArgumentList (
                    "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" $lage")
                $startad[$lage] = $nu
            } catch { Logga "Kunde inte starta $($lage): $($_.Exception.Message)"; $vantaTill[$lage] = $nu.AddSeconds(30) }
        }
        Start-Sleep -Seconds 5
    }
}

# ================================================================== BEVAKNING
function Skicka($anv, $text) {
    $msgExe = Join-Path $env:SystemRoot 'System32\msg.exe'
    if (Test-Path $msgExe) { & $msgExe $anv /TIME:60 $text *> $null }
}
function Stoppa($lista) { foreach ($p in $lista) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } } }

# Ett varv för ett konto: räknar tid, varnar och stoppar program. Ändrar $st (kontots tillstånd idag) och
# $minne (vad som redan har meddelats). Returnerar $true om $st har ändrats.
#   $k = kontots gränser, $procs = kontots processer, $delta = sekunder sedan förra varvet
function Bevaka-Konto($k, $st, $minne, $procs, $nu, [double]$delta) {
    $anvNamn = $k.Anvandare
    $andrad  = $false
    $varna   = $k.VarnaMinuter
    # Total tid för alla program tillsammans (0 = ingen totalgräns)
    $totalGrans = [double]$k.TotalMinuter * 60
    $harTotal   = ($totalGrans -gt 0)
    $totalSlut  = ($harTotal -and [double]$st.Total -ge $totalGrans)
    $raknade    = $false          # har något program räknat tid det här varvet?
    $igang      = @()             # träffar för alla aktiva gränser, ifall totaltiden tar slut nu

    foreach ($g in @($k.Granser)) {
        if (-not $g) { continue }
        $namn      = [string]$g.Namn
        $grans     = [double]$g.Minuter * 60
        $egen      = ([int]$g.Minuter -lt $IngenGrans)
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

        if (-not $g.Aktiv) { continue }
        $namnLista = @($g.Processer | ForEach-Object { ([string]$_).Trim() -replace '\.exe$', '' } | Where-Object { $_ })
        $traffar   = @($procs | Where-Object { $namnLista -contains $_.ProcessName })
        if ($traffar.Count -eq 0) { continue }
        $igang += $traffar
        $kanMeddela = (-not $minne.Stoppad[$namn]) -or (($nu - $minne.Stoppad[$namn]).TotalSeconds -gt 60)

        if ($totalSlut) {
            Stoppa $traffar
            if ($kanMeddela) { Skicka $anvNamn "Den totala tiden för idag är slut. $namn stängs."; $minne.Stoppad[$namn] = $nu }
        }
        elseif ($pausSlut) {
            Stoppa $traffar
            if ($kanMeddela) { Skicka $anvNamn ("Paus! $namn kan startas igen kl. {0:HH:mm}." -f $pausSlut); $minne.Stoppad[$namn] = $nu }
        }
        elseif ($anv -ge $grans) {
            Stoppa $traffar
            if ($kanMeddela) { Skicka $anvNamn "Tiden för $namn är slut för idag."; Logga "Stoppade $namn för $anvNamn (dagens tid slut)"; $minne.Stoppad[$namn] = $nu }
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
            $raknade = $true

            if ($anv -ge $grans) {
                Stoppa $traffar
                Skicka $anvNamn "Tiden för $namn är slut för idag."
                Logga "Stoppade $namn för $anvNamn (dagens tid slut)"; $minne.Stoppad[$namn] = $nu
            }
            elseif ($harPaus -and $samm -ge $pausEfter) {
                $ps = $nu.AddSeconds($pausLangd)
                $st.PausSlut[$namn] = $ps.ToString('o')
                Stoppa $traffar
                Skicka $anvNamn ("Dags för paus! $namn kan startas igen kl. {0:HH:mm}." -f $ps)
                Logga ("Paus i $namn för $anvNamn till {0:HH:mm}" -f $ps); $minne.Stoppad[$namn] = $nu
            }
            else {
                # Varna för programmets egen gräns, om den tar slut före den totala tiden
                $kvarDag   = $grans - $anv
                $kvarTotal = $(if ($harTotal) { $totalGrans - [double]$st.Total - $delta } else { [double]::MaxValue })
                if ($egen -and $kvarDag -le $varna * 60 -and $kvarDag -le $kvarTotal) {
                    if (-not $minne.Varnad["dag:$namn"]) { Skicka $anvNamn "$($namn): $([math]::Ceiling($kvarDag / 60)) minuter kvar idag."; $minne.Varnad["dag:$namn"] = $true }
                } elseif ($kvarDag -gt $varna * 60) { $minne.Varnad["dag:$namn"] = $false }

                if ($harPaus) {
                    $tillPaus = $pausEfter - $samm
                    if ($tillPaus -le $varna * 60 -and $tillPaus -lt [math]::Min($kvarDag, $kvarTotal)) {
                        if (-not $minne.Varnad["paus:$namn"]) { Skicka $anvNamn "$($namn): paus om $([math]::Ceiling($tillPaus / 60)) minuter."; $minne.Varnad["paus:$namn"] = $true }
                    } else { $minne.Varnad["paus:$namn"] = $false }
                }
            }
        }
    }

    # Den totala tiden räknas en gång per varv, även om flera program var igång samtidigt
    if ($harTotal -and $raknade) {
        $st.Total = [double]$st.Total + $delta; $andrad = $true
        $kvarTotal = $totalGrans - [double]$st.Total
        if ($kvarTotal -le 0) {
            Stoppa $igang
            Skicka $anvNamn 'Den totala tiden för idag är slut. Programmen stängs.'
            Logga "Stoppade alla program för $anvNamn (den totala tiden är slut)"
            foreach ($g in @($k.Granser)) { if ($g) { $minne.Stoppad[[string]$g.Namn] = $nu } }
        }
        elseif ($kvarTotal -le $varna * 60) {
            if (-not $minne.Varnad['total']) { Skicka $anvNamn "$([math]::Ceiling($kvarTotal / 60)) minuter kvar av dagens totala tid."; $minne.Varnad['total'] = $true }
        }
        else { $minne.Varnad['total'] = $false }
    }
    elseif ($harTotal -and ($totalGrans - [double]$st.Total) -gt $varna * 60) { $minne.Varnad['total'] = $false }   # t.ex. efter extra tid

    return $andrad
}

# Startas av vakten (som SYSTEM).
if ($Tjanst) {
    Sakra-Mappar
    $minnen = @{}; $dag = ''; $sparrFel = @{}
    $senast = Get-Date
    Logga 'Bevakningen startad'

    while ($true) {
        Start-Sleep -Seconds 10
        try {
            $nu = Get-Date
            $delta = ($nu - $senast).TotalSeconds
            $senast = $nu
            if ($delta -lt 0 -or $delta -gt 60) { $delta = 10 }   # t.ex. efter viloläge
            $idag = $nu.ToString('yyyy-MM-dd')
            if ($dag -ne $idag) { $minnen = @{}; $dag = $idag }

            $allaProcs = @(Get-Process -IncludeUserName -ErrorAction SilentlyContinue | Where-Object { $_.UserName })
            $las = Ta-Las
            try {
                $konton = @(Las-Konfig)
                $alla   = Las-Forbrukning $idag
                $andrad = $false
                foreach ($k in $konton) {
                    $anvNamn = $k.Anvandare
                    if (-not $alla.ContainsKey($anvNamn))   { $alla[$anvNamn] = Nytt-Tillstand }
                    if (-not $minnen.ContainsKey($anvNamn)) { $minnen[$anvNamn] = @{ Varnad = @{}; Stoppad = @{} } }
                    # Ett fel för ett konto ska inte stoppa bevakningen av de andra
                    try {
                        $procs = @($allaProcs | Where-Object { ($_.UserName -split '\\')[-1] -eq $anvNamn })
                        if (Bevaka-Konto $k $alla[$anvNamn] $minnen[$anvNamn] $procs $nu $delta) { $andrad = $true }
                    } catch { Logga "Fel för $($anvNamn): $($_.Exception.Message)" }
                }
                if ($andrad) { Spara-Forbrukning $idag $alla }
            } finally { $las.Dispose() }

            Uppdatera-Webbsparrar $konton $sparrFel

            # Status skrivs även utan gränser, så att det syns att bevakningen lever
            $sidor = @{}
            $status = @(foreach ($k in $konton) {
                if (-not (Har-Granser $k)) { continue }
                $st    = $alla[$k.Anvandare]
                $total = Total-Info $k $st
                $rader = @(foreach ($g in @($k.Granser)) { Program-Status $g $st $nu $total })
                $inloggSlut = $null
                try { $inloggSlut = Inloggning-Slut (Las-Tillatna $k.Anvandare) $nu } catch { }
                $sidor[$k.Anvandare] = Min-Tid-Html $k.Anvandare $rader $inloggSlut $nu $total
                [pscustomobject]@{ Anvandare = $k.Anvandare; Total = $total; Program = $rader }
            })
            try { Spara-Json ([pscustomobject]@{ Uppdaterad = $nu.ToString('o'); Konton = $status }) $StatusFil } catch { }
            try { Skriv-Min-Tid $sidor } catch { }
        }
        catch { Logga "Fel: $($_.Exception.Message)" }
    }
}

# ================================================================== SERVER (lokalt API + webbåtkomst)
# Startas av vakten (som SYSTEM). Vakten startar om den om den stannar.
if ($Server -or $Webb) {
    Sakra-Mappar
    $S = @{ Sessioner = @{}; Fel = @{ lokal = 0; webb = 0 }
            Sparr = @{ lokal = [datetime]::MinValue; webb = [datetime]::MinValue }
            Omstart = $false; WebbAktiv = $false; WebbFel = '' }
    try { Kor-Server $S }
    catch { Logga "Servern stoppade: $($_.Exception.Message)"; exit 1 }
    exit
}

# ================================================================== MIN TID (ingen admin krävs)
# Webbsidan: den inloggades egen, annars startsidan
if ($VisaWebb) {
    $sida = Min-Tid-Sokvag $env:USERNAME
    if (-not (Test-Path -LiteralPath $sida)) { $sida = $MinTidFil }
    Start-Process -FilePath $sida
    exit
}

if ($Visa) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()

    $f = New-Object Windows.Forms.Form
    $f.Text = 'Min tid'
    $f.Icon = Ny-Ikon 'mintid'
    $f.ClientSize = New-Object Drawing.Size(620, 480)
    $f.MinimumSize = New-Object Drawing.Size(480, 400)
    $f.StartPosition = 'CenterScreen'
    $f.BackColor = Farg $Tema.Bakgrund
    $f.Font = Typsnitt 11
    $f.Padding = New-Object Windows.Forms.Padding(24, 18, 24, 18)

    # Huvud: ikon, hälsning och inloggningstid
    $huvud = New-Object Windows.Forms.Panel
    $huvud.Dock = 'Top'; $huvud.Height = 78
    $pic = New-Object Windows.Forms.PictureBox
    $pic.Image = Rita-Ikon 56 'mintid'; $pic.Size = New-Object Drawing.Size(56, 56); $pic.Location = New-Object Drawing.Point(0, 4)
    $lblRubrik = Ny-Etikett "Hej $env:USERNAME!" 18 -Fet; $lblRubrik.Location = New-Object Drawing.Point(68, 0)
    $lblInlogg = Ny-Etikett '' 11 -Dim; $lblInlogg.Location = New-Object Drawing.Point(71, 38)
    $huvud.Controls.AddRange(@($pic, $lblRubrik, $lblInlogg))

    # Stor ruta med den totala speltiden
    $kortV = Ny-Kort 16; $kortV.Dock = 'Top'; $kortV.Height = 92
    $kortV.BackColor = Farg $Tema.PrimarLjus
    $lblVRubrik = Ny-Etikett 'Speltid kvar idag' 10.5 -Dim; $lblVRubrik.Location = New-Object Drawing.Point(18, 10)
    $lblVKvar = Ny-Etikett '' 22 -Fet; $lblVKvar.Location = New-Object Drawing.Point(16, 36)
    $kortV.Controls.AddRange(@($lblVRubrik, $lblVKvar))
    $luftV = New-Object Windows.Forms.Panel; $luftV.Dock = 'Top'; $luftV.Height = 14

    $gridV = New-Object Windows.Forms.DataGridView
    Stil-Grid $gridV
    $gridV.Dock = 'Fill'
    $gridV.ReadOnly = $true; $gridV.AllowUserToAddRows = $false; $gridV.AllowUserToResizeRows = $false
    $gridV.AutoSizeColumnsMode = 'Fill'; $gridV.SelectionMode = 'FullRowSelect'
    foreach ($c in 'Program', 'Kvar idag', 'Paus') { $gridV.Columns.Add($c, $c) | Out-Null }
    $lblUppd = Ny-Etikett '' 9.5 -Dim
    $lblUppd.AutoSize = $false; $lblUppd.Dock = 'Bottom'; $lblUppd.Height = 30; $lblUppd.TextAlign = 'BottomLeft'
    # Fill först, sedan Bottom och Top (dockning sker i omvänd ordning)
    $f.Controls.AddRange(@($gridV, $lblUppd, $luftV, $kortV, $huvud))

    function Uppdatera-Visa {
        # Inloggningstid
        try {
            $t = Las-Tillatna $env:USERNAME
            if ($null -eq $t) { $lblInlogg.Text = 'Du har ingen gräns för inloggningstid.' }
            else {
                $nu = Get-Date
                $slut = Inloggning-Slut $t $nu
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
        # Den inloggades gränser. Finns bara ett konto med gränser kan andra (t.ex. föräldern) se dem här.
        $konton = @($s.Konton | Where-Object { $_ })
        $min = $konton | Where-Object { $_.Anvandare -eq $env:USERNAME } | Select-Object -First 1
        if (-not $min -and $konton.Count -eq 1) { $min = $konton[0] }
        $tot = $(if ($min) { $min.Total } else { $null })
        $kortV.Visible = [bool]$tot; $luftV.Visible = [bool]$tot
        if ($tot) {
            if ($tot.KvarMin -le 0) {
                $lblVKvar.Text = 'Slut för idag'; $lblVKvar.ForeColor = Farg $Tema.Fel; $kortV.BackColor = Farg $Tema.FelLjus
            } else {
                $lblVKvar.Text = "$(Tid-Text $tot.KvarMin)  (av $(Tid-Text $tot.GransMin))"
                $snart = ($tot.KvarMin -le 15)
                $lblVKvar.ForeColor = Farg $(if ($snart) { $Tema.Varning } else { $Tema.PrimarMork })
                $kortV.BackColor = Farg $(if ($snart) { $Tema.VarningLjus } else { $Tema.PrimarLjus })
            }
        }
        foreach ($p in @($(if ($min) { $min.Program }))) {
            if (-not $p) { continue }
            $egen = ($p.EgenGrans -ne $false)
            $utanGrans = (-not $egen -and -not $tot)
            if (-not $p.Aktiv -or $utanGrans) { $kvar = 'Ingen gräns' }
            elseif ($p.KvarMin -le 0) { $kvar = 'Slut för idag' }
            elseif ($egen) { $kvar = "$($p.KvarMin) min (av $($p.GransMin))" }
            else { $kvar = "$($p.KvarMin) min (delad tid)" }
            $i = $gridV.Rows.Add($p.Namn, $kvar, $p.Paus)
            if ($p.Aktiv -and -not $utanGrans -and $p.KvarMin -le 0) { $gridV.Rows[$i].DefaultCellStyle.ForeColor = Farg $Tema.Fel }
            elseif ($p.Paus -like 'Paus till*') { $gridV.Rows[$i].DefaultCellStyle.ForeColor = Farg $Tema.Varning }
        }
        $gridV.ClearSelection()
        try {
            $upp = Till-Tid $s.Uppdaterad
            if (((Get-Date) - $upp).TotalSeconds -gt 90) {
                $lblUppd.Text = 'Bevakningen verkar inte vara igång just nu.'; $lblUppd.ForeColor = Farg $Tema.Fel
            } else {
                $txt = 'Uppdaterad {0:HH:mm:ss}' -f $upp
                if (-not $min) { $txt += '  Ditt konto har inga gränser för program.' }
                elseif ($min.Anvandare -ne $env:USERNAME) { $txt += "  (gränserna gäller kontot $($min.Anvandare))" }
                $lblUppd.Text = $txt; $lblUppd.ForeColor = Farg $Tema.Dim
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

# ================================================================== INSTÄLLNINGAR OCH INSTALLATION
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

function Meddela($text, $ikon = 'Information') {
    [Windows.Forms.MessageBox]::Show($text, 'AppLimit', 'OK', $ikon) | Out-Null
}
function Fraga($text) {
    return ([Windows.Forms.MessageBox]::Show($text, 'AppLimit', 'YesNo', 'Question') -eq 'Yes')
}

function Ar-Windows-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Kör det här skriptet som Windows-administratör i ett visst läge och väntar tills det är klart
function Kor-Som-Admin([string]$lage) {
    try {
        Start-Process $PsExe -Verb RunAs -Wait -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`" $lage"
        return $true
    } catch {
        Meddela 'Det här kräver ett Windows-administratörskonto. Försök igen och logga in som administratör när Windows frågar.' 'Warning'
        return $false
    }
}

# Returnerar $null (avbrutet), @{ Glomt = $true }, @{ Fel = '...' } eller @{ Losen = '...' }
function Losenord-Dialog([string]$rubrik, [string]$text, [switch]$Nytt, [switch]$Glomt) {
    $d = New-Object Windows.Forms.Form
    $d.Text = $rubrik
    $d.Icon = Ny-Ikon 'admin'
    $d.StartPosition = 'CenterScreen'
    $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false
    $d.TopMost = $true; $d.ShowInTaskbar = $true
    $d.BackColor = Farg $Tema.Bakgrund
    $d.Font = Typsnitt 10.5
    # Huvud med ikon och namn
    $pic = New-Object Windows.Forms.PictureBox
    $pic.Image = Rita-Ikon 52 'admin'; $pic.Size = New-Object Drawing.Size(52, 52); $pic.Location = New-Object Drawing.Point(28, 24)
    $namn = Ny-Etikett 'AppLimit' 18 -Fet; $namn.Location = New-Object Drawing.Point(90, 22)
    $slogan = Ny-Etikett 'Familjens skärmtid' 10 -Dim; $slogan.Location = New-Object Drawing.Point(93, 56)
    $lbl = Ny-Etikett $text 10.5 -bredd 384; $lbl.Location = New-Object Drawing.Point(28, 96)
    $d.Controls.AddRange(@($pic, $namn, $slogan, $lbl))
    $d.PerformLayout()
    $y = [math]::Max(140, $lbl.Bottom + 10)
    function Ruta([int]$top) {
        $t = New-Object Windows.Forms.TextBox
        $t.UseSystemPasswordChar = $true; $t.Font = Typsnitt 13
        $t.Location = New-Object Drawing.Point(28, $top); $t.Width = 384
        return $t
    }
    $t1 = Ruta $y
    $d.Controls.Add($t1)
    $y += 46
    $t2 = $null
    if ($Nytt) {
        $l2 = Ny-Etikett 'Upprepa lösenordet:' 10.5; $l2.Location = New-Object Drawing.Point(28, $y)
        $t2 = Ruta ($y + 24)
        $d.Controls.AddRange(@($l2, $t2))
        $y += 74
    }
    $y += 8
    $ok = Ny-Knapp $(if ($Nytt) { 'Spara' } else { 'Logga in' }); $ok.DialogResult = 'OK'
    $av = Ny-Knapp 'Avbryt' -Sekundar; $av.DialogResult = 'Cancel'
    $d.Controls.AddRange(@($ok, $av))
    $d.PerformLayout()
    $av.Location = New-Object Drawing.Point((412 - $av.Width), $y)
    $ok.Location = New-Object Drawing.Point(($av.Left - 10 - $ok.Width), $y)
    $d.AcceptButton = $ok; $d.CancelButton = $av
    if ($Glomt) {
        $lnk = New-Object Windows.Forms.LinkLabel
        $lnk.Location = New-Object Drawing.Point(28, ($y + 10))
        $lnk.AutoSize = $true
        $lnk.Text = 'Glömt lösenordet?'
        $lnk.LinkColor = Farg $Tema.PrimarMork; $lnk.ActiveLinkColor = Farg $Tema.Korall
        $lnk.Add_LinkClicked({ $this.FindForm().DialogResult = 'Retry' })
        $d.Controls.Add($lnk)
    }
    $d.ClientSize = New-Object Drawing.Size(440, ($y + $ok.Height + 28))
    $d.Add_Shown({ $t1.Focus() })
    $d.Add_Shown({ $this.Activate() })
    try {
        $r = $d.ShowDialog()
        if ($r -eq 'Retry') { return @{ Glomt = $true } }
        if ($r -ne 'OK') { return $null }
        if ($Nytt -and $t1.Text -cne $t2.Text) { return @{ Fel = 'Lösenorden är inte likadana.' } }
        return @{ Losen = $t1.Text }
    } finally { $d.Dispose() }
}

function Fraga-Nytt-Losenord([string]$text) {
    while ($true) {
        $r = Losenord-Dialog 'AppLimit - adminlösenord' $text -Nytt
        if (-not $r) { return $null }
        if ($r.Fel) { Meddela $r.Fel 'Warning'; continue }
        if ($r.Losen.Length -lt 8) { Meddela 'Lösenordet måste vara minst 8 tecken.' 'Warning'; continue }
        if ($r.Losen.Length -gt 200) { Meddela 'Lösenordet är för långt.' 'Warning'; continue }
        return $r.Losen
    }
}

# ---- Installation ----
# Genvägen startar PowerShell via "conhost --headless". Annars öppnar Windows 11 ett tomt
# terminalfönster bakom AppLimit (Windows Terminal bryr sig inte om -WindowStyle Hidden).
$ConhostExe = Join-Path $env:SystemRoot 'System32\conhost.exe'
function Skapa-Genvag($fil, $argument, $ikon, $beskrivning) {
    $ws  = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut($fil)
    if (Test-Path -LiteralPath $ConhostExe) {
        $lnk.TargetPath = $ConhostExe
        $lnk.Arguments  = "--headless `"$PsExe`" $argument"
    } else {
        $lnk.TargetPath = $PsExe
        $lnk.Arguments  = $argument
    }
    $lnk.IconLocation = $ikon
    $lnk.Description  = $beskrivning
    $lnk.Save()
}
$GenvagAdmin = Join-Path ([Environment]::GetFolderPath('Desktop')) 'AppLimit.lnk'
$GenvagStart = Join-Path ([Environment]::GetFolderPath('CommonPrograms')) 'AppLimit.lnk'
$GenvagMinTid = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Min tid.lnk'
$GenvagMinTidWebb = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Min tid (webbsida).lnk'

function Ta-Bort-Gamla-Uppgifter {
    # Version 1 använde schemalagda uppgifter i stället för en tjänst
    foreach ($t in $Uppgift, $WebbUppgift) {
        if (Get-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue) {
            Stop-ScheduledTask -TaskName $t -ErrorAction SilentlyContinue
            Unregister-ScheduledTask -TaskName $t -Confirm:$false -ErrorAction SilentlyContinue
        }
    }
}

# Stoppar vakten och processerna den har startat (de lever annars kvar när uppgiften stoppas)
function Stoppa-Bakgrund {
    if (Get-ScheduledTask -TaskName $TjanstUppgift -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $TjanstUppgift -ErrorAction SilentlyContinue
    }
    $skript = [regex]::Escape($InstSkript)
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match $skript -and $_.CommandLine -match ' -(Vard|Tjanst|Server|Webb)\b' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

function Starta-Om-Bakgrund {
    Stoppa-Bakgrund
    if (Get-ScheduledTask -TaskName $TjanstUppgift -ErrorAction SilentlyContinue) { Start-ScheduledTask -TaskName $TjanstUppgift }
}

# Version 2.0-2.2 försökte köra AppLimit som en äkta Windows-tjänst
function Ta-Bort-Gammal-Tjanst {
    $svc = Get-Service -Name $TjanstNamn -ErrorAction SilentlyContinue
    if (-not $svc) { return }
    if ($svc.Status -ne 'Stopped') { Stop-Service -Name $TjanstNamn -Force -ErrorAction SilentlyContinue }
    & sc.exe delete $TjanstNamn | Out-Null
}

function Installera-Allt {
    $hadeWebb = [bool](Get-ScheduledTask -TaskName $WebbUppgift -ErrorAction SilentlyContinue)
    $franV1   = [bool](Get-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue)
    $Script:LosenFranWebb = $false
    Sakra-Mappar

    # Adminlösenord. Har webbåtkomsten (version 1) redan ett lösenord blir det adminlösenordet.
    if ($franV1 -and (Har-Losenord)) { $Script:LosenFranWebb = $true }
    if (-not (Har-Losenord)) {
        $l = Fraga-Nytt-Losenord ("Välj ett adminlösenord för AppLimit (minst 8 tecken). Det behövs för att ändra " +
                                  "inställningarna och för webbåtkomsten. Använd inte ditt Windows-lösenord.")
        if (-not $l) { throw 'Installationen avbröts. AppLimit behöver ett adminlösenord.' }
        Satt-Losenord $l
    }

    # Stoppa det som körs, och ta bort det som äldre versioner använde
    Stoppa-Bakgrund
    Ta-Bort-Gammal-Tjanst
    Ta-Bort-Gamla-Uppgifter
    if ($hadeWebb) { $w = Till-Hash (Las-Json $WebbFil); $w.Pa = $true; Spara-Json ([pscustomobject]$w) $WebbFil }

    # Filer
    New-Item -ItemType Directory -Path $InstMapp -Force | Out-Null
    if ($PSCommandPath -ne $InstSkript) { Copy-Item -LiteralPath $PSCommandPath -Destination $InstSkript -Force }
    Remove-Item -LiteralPath (Join-Path $DataMapp 'AppLimit.ps1') -Force -ErrorAction SilentlyContinue   # mycket gammal version
    Remove-Item -LiteralPath $TjanstExe -Force -ErrorAction SilentlyContinue                            # version 2.0-2.2

    # Bakgrundstjänsten: schemalagd uppgift som SYSTEM. Startar vid datorstart och var 5:e minut
    # (IgnoreNew: körs vakten redan händer inget), så den kommer igång igen om den skulle stanna.
    $act = New-ScheduledTaskAction -Execute $PsExe `
           -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`" -Vard"
    $trg = @((New-ScheduledTaskTrigger -AtStartup),
             (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) `
                                       -RepetitionDuration (New-TimeSpan -Days 3650)))
    $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew `
           -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
           -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $TjanstUppgift -Action $act -Trigger $trg -Principal $prn -Settings $set -Force `
        -Description 'AppLimit föräldrakontroll: bevakar programtid och pauser och tar emot ändringar från inställningsfönstret och webbåtkomsten.' `
        -ErrorAction Stop | Out-Null
    Start-ScheduledTask -TaskName $TjanstUppgift -ErrorAction Stop

    # Genvägar. Inställningarna kräver inte längre administratör, så de finns även i Start-menyn för alla.
    # Ikoner (ritas av skriptet, se Rita-Ikon)
    $ikonAdmin = Join-Path $InstMapp 'AppLimit.ico'
    $ikonMinTid = Join-Path $InstMapp 'MinTid.ico'
    [IO.File]::WriteAllBytes($ikonAdmin, (Ikon-Bytes 'admin'))
    [IO.File]::WriteAllBytes($ikonMinTid, (Ikon-Bytes 'mintid'))
    $argInst = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`""
    Skapa-Genvag $GenvagAdmin $argInst "$ikonAdmin,0" 'AppLimit - familjens skärmtid'
    Skapa-Genvag $GenvagStart $argInst "$ikonAdmin,0" 'AppLimit - familjens skärmtid'
    Skapa-Genvag $GenvagMinTid "$argInst -Visa" "$ikonMinTid,0" 'Se hur mycket tid du har kvar'
    # Öppnar den inloggades egen sida i standardwebbläsaren. Bevakningen skriver den inom 10 sekunder.
    Skapa-Genvag $GenvagMinTidWebb "$argInst -VisaWebb" "$ikonMinTid,0" 'Se hur mycket tid du har kvar (i webbläsaren)'

    Logga "AppLimit $Version installerat/uppdaterat"
}

function Avinstallera-Allt {
    try { Avaktivera-Webb } catch { }
    $w = Las-Json $WebbFil
    if ($w -and $w.Tumavtryck) { Remove-Item -LiteralPath "Cert:\LocalMachine\My\$($w.Tumavtryck)" -Force -ErrorAction SilentlyContinue }
    Stoppa-Bakgrund
    $Script:SparrKvar = @(Ta-Bort-Alla-Webbsparrar)
    Unregister-ScheduledTask -TaskName $TjanstUppgift -Confirm:$false -ErrorAction SilentlyContinue
    Ta-Bort-Gammal-Tjanst
    Ta-Bort-Gamla-Uppgifter
    Set-Location $env:SystemRoot
    Start-Sleep -Seconds 1
    foreach ($p in $DataMapp, $StatusMapp, $InstMapp) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
    foreach ($p in $GenvagAdmin, $GenvagStart, $GenvagMinTid, $GenvagMinTidWebb) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue }
}

# ---- Lägen som kräver Windows-administratör ----
if ($Installera -or $Avinstallera -or $NyttLosenord) {
    if (-not (Ar-Windows-Admin)) {
        $lage = $(if ($Installera) { '-Installera' } elseif ($Avinstallera) { '-Avinstallera' } else { '-NyttLosenord' })
        [void](Kor-Som-Admin $lage)
        exit
    }
    if ($Installera) {
        try {
            Installera-Allt
            $txt = ("Klart! AppLimit körs nu i bakgrunden (schemalagda uppgiften '$TjanstUppgift', som SYSTEM) och startar automatiskt med datorn.`r`n`r`n" +
                    "Öppna inställningarna med genvägen 'AppLimit' (skrivbordet eller Start-menyn) och logga in med adminlösenordet. " +
                    "Det fungerar från alla konton, även ett standardkonto.`r`n`r`n" +
                    "'Min tid' och 'Min tid (webbsida)' finns på allas skrivbord.")
            if ($Script:LosenFranWebb) { $txt += "`r`n`r`nOBS: Lösenordet du tidigare valde för webbåtkomsten är nu adminlösenordet." }
            Meddela $txt
        } catch { Meddela "Installationen misslyckades: $($_.Exception.Message)" 'Error'; exit 1 }
        exit
    }
    if ($Avinstallera) {
        if (-not (Fraga "Ta bort AppLimit-tjänsten, webbåtkomsten, alla programgränser, spärrade webbplatser och genvägarna?`r`n`r`nInloggningstider och kontotyp ändras inte.")) { exit 1 }
        try {
            Avinstallera-Allt
            $txt = 'AppLimit är avinstallerat.'
            if ($Script:SparrKvar.Count) { $txt += "`r`n`r`nSpärrade webbplatser gick inte att ta bort för: $($Script:SparrKvar -join ', ')." }
            Meddela $txt
        }
        catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error'; exit 1 }
        exit
    }
    if ($NyttLosenord) {
        $l = Fraga-Nytt-Losenord 'Välj ett nytt adminlösenord för AppLimit (minst 8 tecken).'
        if (-not $l) { exit 1 }
        try {
            Satt-Losenord $l
            # Starta om tjänsten så att alla som är inloggade med det gamla lösenordet loggas ut
            Starta-Om-Bakgrund
            Meddela 'Det nya adminlösenordet är sparat.'
        } catch { Meddela $_.Exception.Message 'Error'; exit 1 }
        exit
    }
}

# ---- Klient mot tjänsten (inget administratörskonto behövs) ----
$Script:Kakor = New-Object Net.CookieContainer

function Api([string]$metod, [string]$vag, $data = $null, [int]$timeout = 60000) {
    $req = [Net.HttpWebRequest]::Create($LokalUrl.TrimEnd('/') + $vag)
    $req.Method = $metod
    $req.Proxy = $null
    $req.CookieContainer = $Script:Kakor
    $req.Timeout = $timeout
    $req.ServicePoint.Expect100Continue = $false
    $req.Headers.Add('X-AppLimit', '1')
    $resp = $null
    try {
        if ($metod -eq 'POST') {
            $json = $(if ($null -ne $data) { ConvertTo-Json -InputObject $data -Depth 6 -Compress } else { '{}' })
            $b = [Text.Encoding]::UTF8.GetBytes($json)
            $req.ContentType = 'application/json; charset=utf-8'
            $req.ContentLength = $b.Length
            $s = $req.GetRequestStream()
            try { $s.Write($b, 0, $b.Length) } finally { $s.Dispose() }
        }
        $resp = $req.GetResponse()
    } catch {
        $we = $_.Exception
        while ($we -and -not ($we -is [Net.WebException])) { $we = $we.InnerException }
        if ($we -and $we.Response) { $resp = $we.Response }
        else { throw 'Får ingen kontakt med AppLimit-tjänsten. Kontrollera att AppLimit är installerat och att tjänsten körs.' }
    }
    $text = ''
    try {
        $kod = [int]$resp.StatusCode
        $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
        try { $text = $sr.ReadToEnd() } finally { $sr.Dispose() }
    } finally { $resp.Close() }
    $obj = $null
    if ($text) { try { $obj = ConvertFrom-Json $text } catch { } }
    if ($kod -ge 400) {
        $e = New-Object Exception ($(if ($obj -and $obj.fel) { [string]$obj.fel } else { "AppLimit-tjänsten svarade med fel $kod." }))
        $e.Data['Kod'] = $kod
        throw $e
    }
    return $obj
}

function Vanta-Pa-Tjanst([int]$sekunder = 20) {
    $slut = (Get-Date).AddSeconds($sekunder)
    while ((Get-Date) -lt $slut) {
        try { return (Api GET '/api/ping' $null 3000) } catch { Start-Sleep -Milliseconds 500 }
    }
    return $null
}

function Logga-In {
    while ($true) {
        $r = Losenord-Dialog 'AppLimit - logga in' "Skriv adminlösenordet för AppLimit på $env:COMPUTERNAME." -Glomt
        if (-not $r) { return $false }
        if ($r.Glomt) {
            if (Fraga ("För att välja ett nytt adminlösenord behövs ett Windows-administratörskonto.`r`n`r`nFortsätta?")) {
                [void](Kor-Som-Admin '-NyttLosenord')
                [void](Vanta-Pa-Tjanst 20)
            }
            continue
        }
        try { $null = Api POST '/api/login' @{ losenord = $r.Losen }; return $true }
        catch { Meddela $_.Exception.Message 'Warning' }
    }
}

# Som Api, men ber om lösenordet igen om inloggningen har gått ut
function Anropa([string]$metod, [string]$vag, $data = $null) {
    try { return (Api $metod $vag $data) }
    catch {
        if ($_.Exception.Data['Kod'] -ne 401) { throw }
        if (-not (Logga-In)) { throw 'Du är inte inloggad.' }
        return (Api $metod $vag $data)
    }
}

# ---- Start: är tjänsten igång? ----
$ping = $null
try { $ping = Api GET '/api/ping' $null 3000 } catch { }
if (-not $ping) {
    $installerad = Test-Path -LiteralPath $InstSkript
    if ($installerad) { $ping = Vanta-Pa-Tjanst 15 }      # den kanske håller på att starta
    if (-not $ping) {
        $txt = $(if ($installerad) { "AppLimit-tjänsten är installerad men svarar inte.`r`n`r`nVill du installera om den? Det kräver ett Windows-administratörskonto." }
                 else { "AppLimit är inte installerat på den här datorn (eller så används en äldre version).`r`n`r`n" +
                        "Vill du installera nu? Det kräver ett Windows-administratörskonto en gång. Sedan räcker adminlösenordet." })
        if (-not (Fraga $txt)) { exit }
        if (-not (Kor-Som-Admin '-Installera')) { exit }
        $ping = Vanta-Pa-Tjanst 30
        if (-not $ping) { exit }     # installationen avbröts eller misslyckades (den har redan visat varför)
    }
}
$Script:TjanstVersion = [string]$ping.Version
if (-not (Logga-In)) { exit }

# ---- Fönster ----
# Helskärm med sidomeny till vänster, kontorad överst och en sida i taget i mitten.
$form = New-Object Windows.Forms.Form
$form.Text = "AppLimit - familjens skärmtid ($env:COMPUTERNAME)"
$form.Icon = Ny-Ikon 'admin'
$form.StartPosition = 'CenterScreen'
$form.Size = New-Object Drawing.Size(1200, 800)
$form.MinimumSize = New-Object Drawing.Size(1000, 680)
$form.WindowState = 'Maximized'
$form.BackColor = Farg $Tema.Bakgrund
$form.Font = Typsnitt 10.5

# --- Sidomeny ---
$sido = New-Object Windows.Forms.Panel
$sido.Dock = 'Left'; $sido.Width = 260
$sido.BackColor = Farg $Tema.Meny
$sido.Padding = New-Object Windows.Forms.Padding(0, 0, 0, 16)

$logga = New-Object Windows.Forms.Panel
$logga.Dock = 'Top'; $logga.Height = 110
$picLogga = New-Object Windows.Forms.PictureBox
$picLogga.Image = Rita-Ikon 56 'admin'
$picLogga.Size = New-Object Drawing.Size(56, 56); $picLogga.Location = New-Object Drawing.Point(22, 28)
$lblApp = New-Object Windows.Forms.Label
$lblApp.Text = 'AppLimit'; $lblApp.Font = Typsnitt 18 -Fet; $lblApp.ForeColor = [Drawing.Color]::White
$lblApp.AutoSize = $true; $lblApp.Location = New-Object Drawing.Point(88, 26)
$lblSlogan = New-Object Windows.Forms.Label
$lblSlogan.Text = 'Familjens skärmtid'; $lblSlogan.Font = Typsnitt 10; $lblSlogan.ForeColor = Farg $Tema.MenyDim
$lblSlogan.AutoSize = $true; $lblSlogan.Location = New-Object Drawing.Point(91, 60)
$logga.Controls.AddRange(@($picLogga, $lblApp, $lblSlogan))

# Längst ner i menyn: tjänstens status och installera/avinstallera
$menyFot = New-Object Windows.Forms.Panel
$menyFot.Dock = 'Bottom'; $menyFot.Height = 150
$menyFot.Padding = New-Object Windows.Forms.Padding(22, 0, 16, 0)
$lblTjanst = New-Object Windows.Forms.Label
$lblTjanst.Dock = 'Top'; $lblTjanst.Height = 56
$lblTjanst.Font = Typsnitt 9.5; $lblTjanst.ForeColor = Farg $Tema.MenyText
$lblTjanst.Text = 'AppLimit-tjänsten: ...'
function Meny-Knapp([string]$text) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $text; $b.Dock = 'Top'; $b.Height = 38
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 1
    $b.FlatAppearance.BorderColor = Farg $Tema.MenyAktiv
    $b.FlatAppearance.MouseOverBackColor = Farg $Tema.MenyAktiv
    $b.BackColor = Farg $Tema.Meny; $b.ForeColor = Farg $Tema.MenyText
    $b.Font = Typsnitt 9.5; $b.Cursor = [Windows.Forms.Cursors]::Hand
    $b.UseVisualStyleBackColor = $false
    return $b
}
$btnAvinst = Meny-Knapp 'Avinstallera...'
$mellan = New-Object Windows.Forms.Panel; $mellan.Dock = 'Top'; $mellan.Height = 8
$btnInst = Meny-Knapp 'Installera / uppdatera'
# Dock Top: den som läggs till sist hamnar överst
$menyFot.Controls.AddRange(@($btnAvinst, $mellan, $btnInst, $lblTjanst))

# Menyval
$menyLista = New-Object Windows.Forms.FlowLayoutPanel
$menyLista.Dock = 'Fill'; $menyLista.FlowDirection = 'TopDown'; $menyLista.WrapContents = $false
$menyLista.Padding = New-Object Windows.Forms.Padding(0, 10, 0, 0)
$Script:MenyKnappar = @{}
foreach ($val in @(
        @{ Id = 'status'; Text = 'Status idag' },
        @{ Id = 'granser'; Text = 'Speltid och program' },
        @{ Id = 'sidor'; Text = 'Webbplatser' },
        @{ Id = 'tider'; Text = 'Inloggningstider' },
        @{ Id = 'webb'; Text = 'Lösenord och webb' })) {
    $b = New-Object Windows.Forms.Button
    $b.Text = '      ' + $val.Text
    $b.Tag = $val.Id
    $b.TextAlign = 'MiddleLeft'
    $b.Size = New-Object Drawing.Size(260, 52)
    $b.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 2)
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0
    $b.FlatAppearance.MouseOverBackColor = Farg $Tema.MenyAktiv
    $b.BackColor = Farg $Tema.Meny; $b.ForeColor = Farg $Tema.MenyText
    $b.Font = Typsnitt 12; $b.Cursor = [Windows.Forms.Cursors]::Hand
    $b.UseVisualStyleBackColor = $false
    $b.Add_Click({ Visa-Sida ([string]$this.Tag) })
    # Färgad markering till vänster om det valda menyvalet
    $b.Add_Paint({
        if ($Script:Sida -eq [string]$this.Tag) {
            $_.Graphics.FillRectangle((New-Object Drawing.SolidBrush((Farg $Tema.Accent))), 0, 8, 5, $this.Height - 16)
        }
    })
    $Script:MenyKnappar[$val.Id] = $b
    [void]$menyLista.Controls.Add($b)
}
# Fill först, sedan Bottom och Top (dockning sker i omvänd ordning)
$sido.Controls.AddRange(@($menyLista, $menyFot, $logga))

# --- Kontoraden överst ---
$topp = New-Object Windows.Forms.Panel
$topp.Dock = 'Top'; $topp.Height = 78
$topp.BackColor = Farg $Tema.Yta
$topp.Padding = New-Object Windows.Forms.Padding(28, 14, 28, 10)
$topp.Add_Paint({ $_.Graphics.DrawLine((New-Object Drawing.Pen((Farg $Tema.Linje))), 0, $this.Height - 1, $this.Width, $this.Height - 1) })
$toppRad = Ny-Rad
$toppRad.Dock = 'Fill'
$lblKonto = Ny-Etikett 'Barnets konto:' 11 -Dim
$lblKonto.Margin = New-Object Windows.Forms.Padding(0, 14, 8, 0)
$cmbKonto = New-Object Windows.Forms.ComboBox
$cmbKonto.DropDownStyle = 'DropDownList'; $cmbKonto.Font = Typsnitt 13 -Fet; $cmbKonto.Width = 230
$cmbKonto.Margin = New-Object Windows.Forms.Padding(0, 7, 18, 0)
$lblTyp = New-Object Windows.Forms.Label
$lblTyp.AutoSize = $true; $lblTyp.Font = Typsnitt 10 -Fet
$lblTyp.Padding = New-Object Windows.Forms.Padding(10, 5, 10, 5)
$lblTyp.Margin = New-Object Windows.Forms.Padding(0, 10, 12, 0)
$lblTyp.Text = 'Standardkonto'
$btnTyp = Ny-Knapp 'Gör till standardkonto' -Sekundar -Liten
$btnTyp.Margin = New-Object Windows.Forms.Padding(0, 6, 0, 0)
$toppRad.Controls.AddRange(@($lblKonto, $cmbKonto, $lblTyp, $btnTyp))
$topp.Controls.Add($toppRad)

# --- Innehåll: en panel per sida ---
$innehall = New-Object Windows.Forms.Panel
$innehall.Dock = 'Fill'
$innehall.Padding = New-Object Windows.Forms.Padding(28, 20, 28, 24)

# Rubrik överst på en sida
function Sid-Rubrik([string]$rubrik, [string]$under) {
    $p = New-Object Windows.Forms.Panel
    $p.Dock = 'Top'; $p.Height = 74
    $l1 = Ny-Etikett $rubrik 20 -Fet; $l1.Location = New-Object Drawing.Point(0, 0)
    $l2 = Ny-Etikett $under 11 -Dim;  $l2.Location = New-Object Drawing.Point(2, 42)
    $p.Controls.AddRange(@($l1, $l2))
    return $p
}
# Luft mellan delar som dockas
function Luft([int]$hojd = 14, [string]$dock = 'Top') { $p = New-Object Windows.Forms.Panel; $p.Dock = $dock; $p.Height = $hojd; return $p }

$Sidor = @{}
foreach ($id in 'status', 'granser', 'sidor', 'tider', 'webb') {
    $p = New-Object Windows.Forms.Panel
    $p.Dock = 'Fill'; $p.Visible = $false
    $Sidor[$id] = $p
    $innehall.Controls.Add($p)
}

# --- Sida: Status idag ---
$gridS = New-Object Windows.Forms.DataGridView
Stil-Grid $gridS
$gridS.Dock = 'Fill'
$gridS.ReadOnly = $true; $gridS.AllowUserToAddRows = $false; $gridS.AllowUserToDeleteRows = $false
$gridS.AllowUserToResizeRows = $false
$gridS.SelectionMode = 'FullRowSelect'; $gridS.MultiSelect = $false
$gridS.AutoSizeColumnsMode = 'Fill'
foreach ($c in 'Program', 'Använt (min)', 'Gräns (min)', 'Kvar (min)', 'Paus') { $gridS.Columns.Add($c, $c) | Out-Null }
$gridS.Columns[0].FillWeight = 180
$kortS = Ny-Kort 0; $kortS.Dock = 'Fill'; $kortS.Controls.Add($gridS)

# Stor ruta med den totala tiden (visas när en totaltid är inställd)
$kortTot = Ny-Kort 18; $kortTot.Dock = 'Top'; $kortTot.Height = 96
$kortTot.BackColor = Farg $Tema.PrimarLjus
$lblTotRubrik = Ny-Etikett 'Speltid kvar idag, alla program tillsammans' 11 -Dim
$lblTotRubrik.Location = New-Object Drawing.Point(20, 12)
$lblTotalKvar = Ny-Etikett '' 22 -Fet
$lblTotalKvar.Location = New-Object Drawing.Point(18, 38)
$kortTot.Controls.AddRange(@($lblTotRubrik, $lblTotalKvar))
$luftTot = Luft 16

$radS = Ny-Rad; $radS.Dock = 'Bottom'; $radS.Padding = New-Object Windows.Forms.Padding(0, 14, 0, 0)
$btn15   = Ny-Knapp '+15 min'
$btn30   = Ny-Knapp '+30 min'
$btnNoll = Ny-Knapp 'Nollställ markerad' -Sekundar
$btnPaus = Ny-Knapp 'Avbryt paus' -Sekundar
$btnLogg = Ny-Knapp 'Visa logg' -Sekundar
$lblNot3 = Ny-Etikett "Markera en rad först. Extra tid gäller bara idag. Markera 'Alla program (totalt)' för att ge tid till allt på en gång." 10 -Dim -bredd 900
$lblNot3.Margin = New-Object Windows.Forms.Padding(0, 10, 0, 0)
$radS.Controls.AddRange(@($btn15, $btn30, $btnNoll, $btnPaus, $btnLogg))
$radS.SetFlowBreak($btnLogg, $true)
$radS.Controls.Add($lblNot3)
$Sidor.status.Controls.AddRange(@($kortS, $radS, $luftTot, $kortTot,
    (Sid-Rubrik 'Status idag' 'Hur mycket tid som är använd och kvar just nu. Uppdateras var 5:e sekund.')))

# --- Sida: Speltid och program ---
# Den totala tiden först - det är oftast det enda man behöver ställa in
$kortTotal = Ny-Kort 20; $kortTotal.Dock = 'Top'; $kortTotal.Height = 128
$radTotal = Ny-Rad; $radTotal.Dock = 'Fill'
$lblTotal = Ny-Etikett 'Total speltid per dag' 14 -Fet
$radTotal.Controls.Add($lblTotal); $radTotal.SetFlowBreak($lblTotal, $true)
$numTimmar = New-Object Windows.Forms.NumericUpDown
$numTimmar.Minimum = 0; $numTimmar.Maximum = 24; $numTimmar.Width = 70; Stil-Tal $numTimmar 16
$lblTim    = Ny-Etikett 'tim' 13
$numMin    = New-Object Windows.Forms.NumericUpDown
$numMin.Minimum = 0; $numMin.Maximum = 59; $numMin.Increment = 5; $numMin.Width = 70; Stil-Tal $numMin 16
$lblMin    = Ny-Etikett 'min' 13
$lblMin.Margin = New-Object Windows.Forms.Padding(3, 10, 24, 3)
$lblTotInfo = Ny-Etikett "Alla program i listan delar på tiden. 0 tim 0 min = ingen totalgräns." 10.5 -Dim
$lblTotInfo.Margin = New-Object Windows.Forms.Padding(0, 14, 0, 0)
$radTotal.Controls.AddRange(@($numTimmar, $lblTim, $numMin, $lblMin, $lblTotInfo))
$kortTotal.Controls.Add($radTotal)

$grid = New-Object Windows.Forms.DataGridView
Stil-Grid $grid
$grid.Dock = 'Fill'
$grid.AllowUserToAddRows = $true
$grid.AllowUserToResizeRows = $false
$grid.RowHeadersVisible = $true; $grid.RowHeadersWidth = 28
$grid.RowHeadersDefaultCellStyle.BackColor = Farg $Tema.Yta
$colAktiv = New-Object Windows.Forms.DataGridViewCheckBoxColumn
$colAktiv.Name = 'Aktiv'; $colAktiv.HeaderText = 'På'; $colAktiv.Width = 50
$grid.Columns.Add($colAktiv) | Out-Null
$grid.Columns.Add('Namn', 'Namn') | Out-Null
$grid.Columns.Add('Processer', 'Processnamn (utan .exe)') | Out-Null
$grid.Columns.Add('Minuter', 'Egen gräns (min/dag)') | Out-Null
$grid.Columns.Add('PausEfter', 'Paus efter (min)') | Out-Null
$grid.Columns.Add('PausLangd', 'Pausens längd (min)') | Out-Null
$grid.Columns['Namn'].Width = 200
$grid.Columns['Processer'].AutoSizeMode = 'Fill'
foreach ($c in 'Minuter', 'PausEfter', 'PausLangd') { $grid.Columns[$c].Width = 170 }
$kortGr = Ny-Kort 0; $kortGr.Dock = 'Fill'; $kortGr.Controls.Add($grid)

$radGr = Ny-Rad; $radGr.Dock = 'Bottom'; $radGr.Padding = New-Object Windows.Forms.Padding(0, 14, 0, 0)
$btnValj   = Ny-Knapp 'Lägg till från körande program...' -Sekundar
$btnTaBort = Ny-Knapp 'Ta bort markerad' -Sekundar
$lbl4      = Ny-Etikett 'Varna så här många minuter innan:' 10.5
$lbl4.Margin = New-Object Windows.Forms.Padding(16, 12, 6, 0)
$numVarna  = New-Object Windows.Forms.NumericUpDown
$numVarna.Minimum = 0; $numVarna.Maximum = 60; $numVarna.Value = 5; $numVarna.Width = 60; Stil-Tal $numVarna 11
$numVarna.Margin = New-Object Windows.Forms.Padding(0, 9, 24, 0)
$btnSparaGr = Ny-Knapp 'Spara'
$btnSparaGr.MinimumSize = New-Object Drawing.Size(130, 0)
$lblNot2   = Ny-Etikett ("Lämna 'Egen gräns' tom så räknas programmet bara mot den totala tiden. Fyller du i både och gäller den som tar slut först. " +
             "Paus efter 60 och Pausens längd 15 = efter en timmes spelande stängs programmet i 15 minuter. Processnamn: Aktivitetshanteraren > Information.") 10 -Dim -bredd 1100
$lblNot2.Margin = New-Object Windows.Forms.Padding(0, 10, 0, 0)
$radGr.Controls.AddRange(@($btnValj, $btnTaBort, $lbl4, $numVarna, $btnSparaGr))
$radGr.SetFlowBreak($btnSparaGr, $true)
$radGr.Controls.Add($lblNot2)
$Sidor.granser.Controls.AddRange(@($kortGr, $radGr, (Luft 16), $kortTotal,
    (Sid-Rubrik 'Speltid och program' 'Gäller kontot som är valt överst. Varje konto har sina egna gränser.')))

# --- Sida: Webbplatser ---
$txtSidor = New-Object Windows.Forms.TextBox
$txtSidor.Multiline = $true; $txtSidor.AcceptsReturn = $true; $txtSidor.ScrollBars = 'Vertical'; $txtSidor.BorderStyle = 'None'
$txtSidor.Dock = 'Fill'; $txtSidor.BackColor = Farg $Tema.Yta
$txtSidor.Font = New-Object Drawing.Font('Consolas', 13)
$kortS = Ny-Kort 24; $kortS.Dock = 'Fill'; $kortS.Controls.Add($txtSidor)

$kortF = Ny-Kort 20; $kortF.Dock = 'Top'; $kortF.Height = 128
$radF = Ny-Rad; $radF.Dock = 'Fill'
$chkFilter = New-Object Windows.Forms.CheckBox
$chkFilter.Text = 'Spärra porr och sexsidor'; $chkFilter.AutoSize = $true; $chkFilter.Cursor = 'Hand'
$chkFilter.Font = (Ny-Etikett 'x' 14 -Fet).Font
$lblFilter = Ny-Etikett ("Webbläsaren använder Cloudflares familjefilter, som också slår på säker sökning i Google, Bing och DuckDuckGo. " +
             "Cloudflare kan då se vilka webbplatser som besöks på kontot. Inget filter hittar allt.") 10 -Dim -bredd 900
$radF.Controls.Add($chkFilter); $radF.SetFlowBreak($chkFilter, $true)
$radF.Controls.Add($lblFilter)
$kortF.Controls.Add($radF)

$radS = Ny-Rad; $radS.Dock = 'Bottom'; $radS.Padding = New-Object Windows.Forms.Padding(0, 16, 0, 0)
$btnSparaSidor = Ny-Knapp 'Spara webbplatser'
$lblNot5 = Ny-Etikett ("Gäller Edge, Chrome och Firefox. Är webbläsaren redan öppen behöver den startas om. Säkrast är att barnet loggar ut och in igen. " +
           "Appar påverkas inte, och andra webbläsare spärrar du under 'Speltid och program'. Så länge något är spärrat här går det inte att " +
           "logga in med ett Microsoft-konto i Edge på barnets konto, eftersom Edge annars kan strunta i spärren.") 10 -Dim -bredd 1000
$lblNot5.Margin = New-Object Windows.Forms.Padding(0, 10, 0, 0)
$radS.Controls.Add($btnSparaSidor)
$radS.SetFlowBreak($btnSparaSidor, $true)
$radS.Controls.Add($lblNot5)
$Sidor.sidor.Controls.AddRange(@($kortS, $radS,
    (Ny-Etikett 'Egna spärrade webbplatser, en adress per rad. Till exempel youtube.com.' 11 | ForEach-Object { $_.Dock = 'Top'; $_.Padding = New-Object Windows.Forms.Padding(0, 16, 0, 8); $_ }), $kortF,
    (Sid-Rubrik 'Spärrade webbplatser' 'Alltid spärrade på kontot som är valt överst.')))

# --- Sida: Inloggningstider ---
$txtTider = New-Object Windows.Forms.TextBox
$txtTider.Multiline = $true; $txtTider.ReadOnly = $true; $txtTider.BorderStyle = 'None'
$txtTider.Dock = 'Fill'; $txtTider.BackColor = Farg $Tema.Yta
$txtTider.Font = New-Object Drawing.Font('Consolas', 13)
$kortT = Ny-Kort 24; $kortT.Dock = 'Fill'; $kortT.Controls.Add($txtTider)

$radT = Ny-Rad; $radT.Dock = 'Bottom'; $radT.Padding = New-Object Windows.Forms.Padding(0, 16, 0, 0)
$lbl2    = Ny-Etikett 'Tillåt inloggning varje dag från kl.' 11
$numFran = New-Object Windows.Forms.NumericUpDown
$numFran.Minimum = 0; $numFran.Maximum = 23; $numFran.Value = 7; $numFran.Width = 64; Stil-Tal $numFran 13
$lbl3    = Ny-Etikett 'till kl.' 11
$numTill = New-Object Windows.Forms.NumericUpDown
$numTill.Minimum = 1; $numTill.Maximum = 24; $numTill.Value = 19; $numTill.Width = 64; Stil-Tal $numTill 13
$numTill.Margin = New-Object Windows.Forms.Padding(0, 6, 24, 3)
$btnSparaTider = Ny-Knapp 'Spara tider (alla dagar)'
$btnAllaTider  = Ny-Knapp 'Ta bort begränsningen' -Sekundar
$lblNot1 = Ny-Etikett ("Den som redan är inloggad när tiden går ut loggas inte ut automatiskt. Windows sparar tiderna i UTC, " +
           "så de förskjuts en timme vid sommar-/vintertid - tryck 'Spara tider' igen efter tidsomställningen.") 10 -Dim -bredd 1000
$lblNot1.Margin = New-Object Windows.Forms.Padding(0, 10, 0, 0)
$radT.Controls.AddRange(@($lbl2, $numFran, $lbl3, $numTill, $btnSparaTider, $btnAllaTider))
$radT.SetFlowBreak($btnAllaTider, $true)
$radT.Controls.Add($lblNot1)
$Sidor.tider.Controls.AddRange(@($kortT, $radT,
    (Sid-Rubrik 'Inloggningstider' 'Vilka klockslag barnets konto får logga in på datorn.')))

# --- Sida: Lösenord och webb ---
$webbLista = Ny-Rad -Uppifran
$webbLista.Dock = 'Fill'; $webbLista.AutoSize = $false; $webbLista.AutoScroll = $true

$kortL = Ny-Kort 22; $kortL.AutoSize = $true; $kortL.AutoSizeMode = 'GrowAndShrink'
$kortL.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 18)
$kortL.MinimumSize = New-Object Drawing.Size(860, 0)
$innerL = Ny-Rad -Uppifran
$innerL.Location = New-Object Drawing.Point(22, 18)
$lblLRubrik = Ny-Etikett 'Adminlösenord' 14 -Fet
$lblLInfo   = Ny-Etikett 'Behövs för att öppna inställningarna och för webbåtkomsten. Det är inte ditt Windows-lösenord.' 10.5 -Dim -bredd 760
$tabL = New-Object Windows.Forms.TableLayoutPanel
$tabL.AutoSize = $true; $tabL.ColumnCount = 2; $tabL.RowCount = 3
$tabL.Margin = New-Object Windows.Forms.Padding(0, 12, 0, 0)
function Losen-Ruta { $t = New-Object Windows.Forms.TextBox; $t.UseSystemPasswordChar = $true; $t.Width = 280; $t.Font = Typsnitt 12; $t.Margin = New-Object Windows.Forms.Padding(0, 4, 0, 4); return $t }
$txtL0 = Losen-Ruta; $txtL1 = Losen-Ruta; $txtL2 = Losen-Ruta
$i = 0
foreach ($par in @(@('Nuvarande lösenord', $txtL0), @('Nytt lösenord', $txtL1), @('Upprepa nytt lösenord', $txtL2))) {
    $l = Ny-Etikett $par[0] 11; $l.Margin = New-Object Windows.Forms.Padding(0, 8, 16, 0)
    $tabL.Controls.Add($l, 0, $i); $tabL.Controls.Add($par[1], 1, $i); $i++
}
$btnLosen = Ny-Knapp 'Byt lösenord'
$btnLosen.Margin = New-Object Windows.Forms.Padding(0, 14, 0, 0)
$innerL.Controls.AddRange(@($lblLRubrik, $lblLInfo, $tabL, $btnLosen))
$kortL.Controls.Add($innerL)

$kortW = Ny-Kort 22; $kortW.AutoSize = $true; $kortW.AutoSizeMode = 'GrowAndShrink'
$kortW.MinimumSize = New-Object Drawing.Size(860, 0)
$kortW.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 18)
$innerW = Ny-Rad -Uppifran
$innerW.Location = New-Object Drawing.Point(22, 18)
$lblWebb = Ny-Etikett 'Webbåtkomst' 14 -Fet
$lblWInfo = Ny-Etikett 'Ändra inställningarna från en annan dator eller mobil på samma nätverk, via webbläsaren och med samma lösenord.' 10.5 -Dim -bredd 760
$radPort = Ny-Rad
$radPort.Margin = New-Object Windows.Forms.Padding(0, 10, 0, 0)
$lblPort = Ny-Etikett 'Port:' 11
$numPort = New-Object Windows.Forms.NumericUpDown
$numPort.Minimum = 1024; $numPort.Maximum = 65535; $numPort.Value = $StandardPort; $numPort.Width = 100; Stil-Tal $numPort 12
$numPort.Margin = New-Object Windows.Forms.Padding(0, 6, 18, 0)
$btnWebbPa = Ny-Knapp 'Slå på webbåtkomst'
$btnWebbAv = Ny-Knapp 'Stäng av webbåtkomst' -Sekundar
$radPort.Controls.AddRange(@($lblPort, $numPort, $btnWebbPa, $btnWebbAv))
$lblAdr = Ny-Etikett 'Öppna någon av de här adresserna i webbläsaren på den andra datorn eller mobilen:' 10.5
$lblAdr.Margin = New-Object Windows.Forms.Padding(0, 14, 0, 4)
$txtAdr = New-Object Windows.Forms.TextBox
$txtAdr.Multiline = $true; $txtAdr.ReadOnly = $true; $txtAdr.ScrollBars = 'Vertical'
$txtAdr.Size = New-Object Drawing.Size(760, 90); $txtAdr.BackColor = Farg '#FCFAF6'
$txtAdr.Font = New-Object Drawing.Font('Consolas', 11.5)
$lblPublik = Ny-Etikett '' 10.5 -bredd 760
$lblPublik.ForeColor = Farg $Tema.Fel
$lblNot4 = Ny-Etikett ("Första gången varnar webbläsaren för att anslutningen inte är privat. Det är väntat: AppLimit skapar ett eget certifikat. " +
           "Välj 'Avancerat' och fortsätt till sidan. Bara datorer på samma nätverk kommer åt sidan, och bara när nätverket är inställt som " +
           "Privat i Windows. Fem felaktiga lösenord i rad spärrar inloggningen en stund.") 10 -Dim -bredd 760
$innerW.Controls.AddRange(@($lblWebb, $lblWInfo, $radPort, $lblAdr, $txtAdr, $lblPublik, $lblNot4))
$kortW.Controls.Add($innerW)
$webbLista.Controls.AddRange(@($kortL, $kortW))
$Sidor.webb.Controls.AddRange(@($webbLista,
    (Sid-Rubrik 'Lösenord och webb' 'Adminlösenordet och åtkomst från andra datorer på hemnätverket.')))

# Fill först, sedan Top och Left (dockning sker i omvänd ordning)
$form.Controls.AddRange(@($innehall, $topp, $sido))

$Script:Sida = ''
function Visa-Sida([string]$id) {
    $Script:Sida = $id
    foreach ($k in $Sidor.Keys) { $Sidor[$k].Visible = ($k -eq $id) }
    foreach ($k in $Script:MenyKnappar.Keys) {
        $b = $Script:MenyKnappar[$k]
        $b.BackColor = Farg $(if ($k -eq $id) { $Tema.MenyAktiv } else { $Tema.Meny })
        $b.Font = Typsnitt 12 -Fet:($k -eq $id)
        $b.Invalidate()
    }
    if ($id -eq 'webb' -and $form.Visible) { Atgard { Uppdatera-Webb -Allt } }
}

# ---- Uppdateringsfunktioner ----
# Statusfärger på den mörka sidomenyn
$Farger = @{ ok = Farg '#8EE3C8'; varning = Farg '#F6C177'; fel = Farg '#FF9B9B' }
$Script:Data = $null
$Script:SenasteTjanst = $null
$Script:Fyller = $false
$Script:LaddatKonto = ''          # kontot vars gränser visas i tabellen
$Script:GranserAndrade = $false   # har något ändrats i tabellen sedan den fylldes?
$Script:SidorAndrade = $false     # samma sak för webbplatserna

function Valt-Konto { [string]$cmbKonto.SelectedItem }

# Hämtar allt för det valda kontot från tjänsten
function Ladda-Data {
    $u = Valt-Konto
    $vag = '/api/data'
    if ($u) { $vag += '?konto=' + [uri]::EscapeDataString($u) }
    $Script:Data = Anropa GET $vag
    if ($Script:Data.Version) { $Script:TjanstVersion = [string]$Script:Data.Version }
}

function Fyll-Konton {
    $Script:Fyller = $true
    try {
        $cmbKonto.Items.Clear()
        foreach ($n in @($Script:Data.Konton)) { if ($n) { [void]$cmbKonto.Items.Add([string]$n) } }
        if ($Script:Data.Konto) { $cmbKonto.SelectedItem = [string]$Script:Data.Konto }
    } finally { $Script:Fyller = $false }
}

function Uppdatera-Konto {
    $d = $Script:Data
    if (-not $d) { return }
    $txtTider.Text = [string]$d.Inloggningstider
    $txtTider.SelectionLength = 0
    # Bricka: rött för administratör (barnet kan stänga av allt), grönt för standardkonto
    if ($d.Admin) {
        $lblTyp.Text = 'Administratör'; $lblTyp.ForeColor = Farg $Tema.Fel; $lblTyp.BackColor = Farg $Tema.FelLjus
        $btnTyp.Text = 'Gör till standardkonto'
    } else {
        $lblTyp.Text = 'Standardkonto'; $lblTyp.ForeColor = Farg $Tema.PrimarMork; $lblTyp.BackColor = Farg $Tema.PrimarLjus
        $btnTyp.Text = 'Gör till administratör'
    }
}

function Visa-Tjanst($t) {
    if (-not $t) { return }
    $Script:SenasteTjanst = $t
    $txt = "AppLimit-tjänsten: $($t.Text)"
    $farg = $Farger[[string]$t.Niva]
    if ($Script:TjanstVersion -and $Script:TjanstVersion -ne $Version) {
        $txt += "`r`nInstallerad version $($Script:TjanstVersion), den här filen är $Version - tryck Installera / uppdatera"
        $farg = $Farger.varning
    }
    $lblTjanst.Text = $txt
    $lblTjanst.ForeColor = $farg
}

$TotalRad = 'Alla program (totalt)'

function Visa-Status($rader, $total) {
    $markerad = $null
    if ($gridS.SelectedRows.Count) { $markerad = [string]$gridS.SelectedRows[0].Cells[0].Value }
    $gridS.Rows.Clear()
    # Stora rutan överst med den totala tiden
    $kortTot.Visible = [bool]$total; $luftTot.Visible = [bool]$total
    if ($total) {
        if ($total.KvarMin -le 0) {
            $lblTotalKvar.Text = 'Slut för idag'; $lblTotalKvar.ForeColor = Farg $Tema.Fel; $kortTot.BackColor = Farg $Tema.FelLjus
        } else {
            $lblTotalKvar.Text = "$(Tid-Text $total.KvarMin) kvar  ·  $(Tid-Text $total.AnvantMin) använt av $(Tid-Text $total.GransMin)"
            $lblTotalKvar.ForeColor = Farg $(if ($total.KvarMin -le 15) { $Tema.Varning } else { $Tema.PrimarMork })
            $kortTot.BackColor = Farg $(if ($total.KvarMin -le 15) { $Tema.VarningLjus } else { $Tema.PrimarLjus })
        }
        $i = $gridS.Rows.Add($TotalRad, $total.AnvantMin, $total.GransMin, $total.KvarMin, '')
        $gridS.Rows[$i].DefaultCellStyle.Font = Typsnitt 11 -Fet
        if ($total.KvarMin -le 0) { $gridS.Rows[$i].DefaultCellStyle.ForeColor = Farg $Tema.Fel }
    }
    foreach ($p in @($rader)) {
        if (-not $p) { continue }
        $egen = ($p.EgenGrans -ne $false)
        $gransText = $(if ($egen) { $p.GransMin } elseif ($total) { 'totalen' } else { '-' })
        $kvarText  = $(if ($egen -or $total) { $p.KvarMin } else { '-' })
        $i = $gridS.Rows.Add($p.Namn, $p.AnvantMin, $gransText, $kvarText, $p.Paus)
        if (-not $p.Aktiv) { $gridS.Rows[$i].DefaultCellStyle.ForeColor = [Drawing.Color]::Gray }
    }
    $gridS.ClearSelection()
    foreach ($r in $gridS.Rows) { if ([string]$r.Cells[0].Value -eq $markerad) { $r.Selected = $true } }
}

function Status-Vag { '/api/status?konto=' + [uri]::EscapeDataString((Valt-Konto)) }

function Uppdatera-Status {
    $s = Anropa GET (Status-Vag)
    Visa-Status $s.Status $s.Total
    Visa-Tjanst $s.Tjanst
}

function Uppdatera-Webb([switch]$Allt) {
    $s = Anropa GET '/api/webb'
    if (-not $s.Pa)  { $lblWebb.Text = 'Webbåtkomst: avstängd'; $lblWebb.ForeColor = Farg $Tema.Dim }
    elseif ($s.Kor)  { $lblWebb.Text = "Webbåtkomst: på (port $($s.Port))"; $lblWebb.ForeColor = Farg $Tema.PrimarMork }
    else             { $lblWebb.Text = "Webbåtkomst: påslagen men körs inte - $($s.Fel)"; $lblWebb.ForeColor = Farg $Tema.Varning }
    $btnWebbAv.Enabled = [bool]$s.Pa
    $btnWebbPa.Text = $(if ($s.Pa) { 'Starta om / byt port' } else { 'Slå på webbåtkomst' })
    if (-not $Allt) { return }
    $numPort.Value = [math]::Min(65535, [math]::Max(1024, [int]$s.Port))
    $txtAdr.Text = $(if ($s.Pa) { @($s.Adresser) -join "`r`n" } else { '(slå på webbåtkomst först)' })
    $lblPublik.Text = $(if ($s.Publik) {
        "OBS: Nätverket '$($s.Publik)' är inställt som Offentligt, så andra datorer kommer inte åt sidan. " +
        "Ändra till Privat under Inställningar > Nätverk och Internet om det är ditt hemnätverk."
    } else { '' })
}

function Ladda-Granser {
    $d = $Script:Data
    if (-not $d) { return }
    $grid.Rows.Clear()
    if ($null -ne $d.VarnaMinuter) { $numVarna.Value = [math]::Min(60, [math]::Max(0, [int]$d.VarnaMinuter)) }
    $tot = [math]::Min(1440, [math]::Max(0, [int]$d.TotalMinuter))
    $numTimmar.Value = [math]::Floor($tot / 60); $numMin.Value = $tot % 60
    foreach ($g in @($d.Granser)) {
        if ($g) {
            $min = $(if ([int]$g.Minuter -ge $IngenGrans) { '' } else { [string][int]$g.Minuter })   # tomt = bara totaltiden
            $grid.Rows.Add([bool]$g.Aktiv, [string]$g.Namn, [string]$g.Processer, $min,
                           [int]$g.PausEfter, [int]$g.PausLangd) | Out-Null
        }
    }
    $Script:LaddatKonto = [string]$d.Konto
    $Script:GranserAndrade = $false
}

function Ladda-Sidor {
    if (-not $Script:Data) { return }
    $txtSidor.Text = @($Script:Data.Webbplatser | Where-Object { $_ }) -join "`r`n"
    $chkFilter.Checked = ($Script:Data.Familjefilter -eq $true)
    $Script:SidorAndrade = $false
}

function Visa-Logg($rader) {
    $f2 = New-Object Windows.Forms.Form
    $f2.Text = 'AppLimit - logg (senaste först)'
    $f2.ClientSize = New-Object Drawing.Size(800, 500)
    $f2.StartPosition = 'CenterParent'
    $t = New-Object Windows.Forms.TextBox
    $t.Multiline = $true; $t.ReadOnly = $true; $t.ScrollBars = 'Both'; $t.WordWrap = $false
    $t.Dock = 'Fill'
    $t.Font = New-Object Drawing.Font('Consolas', 9)
    $t.Text = $(if (@($rader).Count) { @($rader) -join "`r`n" } else { 'Loggen är tom än så länge.' })
    $t.SelectionLength = 0
    $f2.Controls.Add($t)
    try { [void]$f2.ShowDialog($form) } finally { $f2.Dispose() }
}

# Kör en knapptryckning: timern pausas (så att den inte frågar efter lösenord samtidigt) och fel visas
function Atgard([scriptblock]$sb) {
    $timer.Stop()
    try { & $sb }
    catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    finally { $timer.Start() }
}

function Total-Valt { [int]$numTimmar.Value * 60 + [int]$numMin.Value }

function Markerat-Program {
    if ($gridS.SelectedRows.Count -eq 0) { Meddela 'Markera ett program i listan först.'; return $null }
    $n = [string]$gridS.SelectedRows[0].Cells[0].Value
    if ($n -eq $TotalRad) { return '*' }      # den totala tiden
    return $n
}

function Andra-Markerat($atgard, $minuter = 0) {
    Atgard {
        $namn = Markerat-Program; if (-not $namn) { return }
        $null = Anropa POST '/api/forbrukning' @{ konto = (Valt-Konto); namn = $namn; atgard = $atgard; minuter = $minuter }
        Uppdatera-Status
    }
}

# ---- Händelser ----
$cmbKonto.Add_SelectedIndexChanged({
    if ($Script:Fyller) { return }
    Atgard {
        $forra = $Script:LaddatKonto
        $grid.EndEdit() | Out-Null
        $byt = (-not $Script:GranserAndrade -and -not $Script:SidorAndrade) -or
               (Fraga "Du har ändringar för $forra som inte är sparade.`r`n`r`nByta konto ändå?")
        # Går bytet inte igenom väljs det förra kontot igen, så att dess gränser inte kan sparas på fel konto
        $klart = $false
        try {
            if ($byt) { Ladda-Data; Uppdatera-Konto; Ladda-Granser; Ladda-Sidor; $klart = $true; Uppdatera-Status }
        } finally {
            if (-not $klart) {
                $Script:Fyller = $true
                try { $cmbKonto.SelectedItem = $forra } finally { $Script:Fyller = $false }
            }
        }
    }
})

# Håll reda på osparade ändringar (Ladda-Granser nollställer)
$grid.Add_CellValueChanged({ $Script:GranserAndrade = $true })
$grid.Add_RowsRemoved({ $Script:GranserAndrade = $true })
foreach ($n in $numTimmar, $numMin, $numVarna) { $n.Add_ValueChanged({ $Script:GranserAndrade = $true }) }

$txtSidor.Add_TextChanged({ $Script:SidorAndrade = $true })
$chkFilter.Add_CheckedChanged({ $Script:SidorAndrade = $true })
$btnSparaSidor.Add_Click({
    Atgard {
        $u = Valt-Konto; if (-not $u) { return }
        try { $null = @(Kontrollera-Webbplatser $txtSidor.Text) } catch { Meddela $_.Exception.Message 'Warning'; return }
        $null = Anropa POST '/api/webbplatser' @{ konto = $u; webbplatser = $txtSidor.Text; familjefilter = $chkFilter.Checked }
        Ladda-Data; Ladda-Sidor
        Meddela "Webbplatserna är sparade för $u. Starta om webbläsaren om den är öppen."
    }
})

$btnTyp.Add_Click({
    Atgard {
        $u = Valt-Konto; if (-not $u) { return }
        $arAdm = [bool]$Script:Data.Admin
        if ($arAdm) {
            $extra = if ($u -eq $env:USERNAME) { "`r`n`r`nOBS: Det är kontot du är inloggad på nu." } else { '' }
            if (-not (Fraga "Göra $u till standardkonto?`r`nÄndringen gäller från nästa inloggning.$extra")) { return }
        } else {
            if (-not (Fraga "Göra $u till administratör?`r`nDå kan $u ta bort alla begränsningar själv.")) { return }
        }
        $null = Anropa POST '/api/kontotyp' @{ konto = $u; admin = (-not $arAdm) }
        Ladda-Data; Uppdatera-Konto
    }
})

$btnSparaTider.Add_Click({
    Atgard {
        $u = Valt-Konto; if (-not $u) { return }
        $f = [int]$numFran.Value; $t = [int]$numTill.Value
        if ($t -le $f) { Meddela 'Sluttiden måste vara senare än starttiden.' 'Warning'; return }
        $null = Anropa POST '/api/inloggningstider' @{ konto = $u; fran = $f; till = $t }
        Ladda-Data; Uppdatera-Konto
    }
})

$btnAllaTider.Add_Click({
    Atgard {
        $u = Valt-Konto; if (-not $u) { return }
        if (-not (Fraga "Låta $u logga in alla tider?")) { return }
        $null = Anropa POST '/api/inloggningstider' @{ konto = $u; ingen = $true }
        Ladda-Data; Uppdatera-Konto
    }
})

$btnValj.Add_Click({
    Atgard {
        $u = Valt-Konto; if (-not $u) { return }
        $r = Anropa GET ('/api/processer?konto=' + [uri]::EscapeDataString($u))
        $lista = @($r.Program | Where-Object { $_ })
        if ($lista.Count -eq 0) { Meddela "Hittade inga program som körs på kontot $u. Starta programmet på det kontot och försök igen."; return }
        $val = $lista | Select-Object Processnamn, Beskrivning, @{ n = 'Sökväg'; e = { $_.Sokvag } } |
               Out-GridView -Title "Välj program att begränsa för $u (Ctrl+klick för flera), tryck OK" -OutputMode Multiple
        $std = $(if ((Total-Valt) -gt 0) { '' } else { '60' })     # med totaltid räcker oftast den
        foreach ($v in @($val)) { if ($v) { $grid.Rows.Add($true, $v.Processnamn, $v.Processnamn, $std, 0, 0) | Out-Null; $Script:GranserAndrade = $true } }
    }
})

$btnTaBort.Add_Click({
    $rader = @($grid.SelectedRows | Where-Object { -not $_.IsNewRow })
    if ($rader.Count) { foreach ($r in $rader) { $grid.Rows.Remove($r) } }
    elseif ($grid.CurrentRow -and -not $grid.CurrentRow.IsNewRow) { $grid.Rows.Remove($grid.CurrentRow) }
})

$btnSparaGr.Add_Click({
    Atgard {
        $u = Valt-Konto
        if (-not $u) { Meddela 'Välj ett konto överst först.' 'Warning'; return }
        $grid.EndEdit() | Out-Null
        $rader = @(foreach ($r in $grid.Rows) {
            if ($r.IsNewRow) { continue }
            [pscustomobject]@{
                Aktiv = ($r.Cells['Aktiv'].Value -ne $false); Namn = [string]$r.Cells['Namn'].Value
                Processer = [string]$r.Cells['Processer'].Value; Minuter = [string]$r.Cells['Minuter'].Value
                PausEfter = [string]$r.Cells['PausEfter'].Value; PausLangd = [string]$r.Cells['PausLangd'].Value }
        })
        try { $null = @(Kontrollera-Granser $rader) } catch { Meddela $_.Exception.Message 'Warning'; return }
        $tot = Total-Valt
        if ($tot -gt 1440) { Meddela 'Den totala tiden kan vara högst 24 timmar.' 'Warning'; return }
        $null = Anropa POST '/api/granser' @{ konto = $u; varna = [int]$numVarna.Value; granser = $rader; total = $tot }
        $txt = "Programgränserna är sparade för $u."
        if ($tot -gt 0) { $txt += " Total tid per dag: $(Tid-Text $tot)." }
        if ($Script:SenasteTjanst -and $Script:SenasteTjanst.Niva -ne 'ok') { $txt += "`r`n`r`nOBS: AppLimit-tjänsten: $($Script:SenasteTjanst.Text)." }
        Meddela $txt
        Ladda-Data; Ladda-Granser; Uppdatera-Status
    }
})

$btn15.Add_Click({ Andra-Markerat 'extra' 15 })
$btn30.Add_Click({ Andra-Markerat 'extra' 30 })
$btnNoll.Add_Click({ Andra-Markerat 'nollstall' })
$btnPaus.Add_Click({ Andra-Markerat 'avbrytpaus' })
$btnLogg.Add_Click({ Atgard { $r = Anropa GET '/api/logg'; Visa-Logg @($r.Rader) } })

$btnLosen.Add_Click({
    Atgard {
        if ($txtL1.Text -cne $txtL2.Text) { Meddela 'De nya lösenorden är inte likadana.' 'Warning'; return }
        if ($txtL1.Text.Length -lt 8) { Meddela 'Lösenordet måste vara minst 8 tecken.' 'Warning'; return }
        $null = Anropa POST '/api/losenord' @{ nuvarande = $txtL0.Text; nytt = $txtL1.Text }
        $txtL0.Text = ''; $txtL1.Text = ''; $txtL2.Text = ''
        Meddela 'Adminlösenordet är bytt. Alla som var inloggade på webbsidan har loggats ut.'
    }
})

$btnWebbPa.Add_Click({
    Atgard {
        $form.Cursor = 'WaitCursor'
        try {
            $null = Anropa POST '/api/webb' @{ pa = $true; port = [int]$numPort.Value }
            Start-Sleep -Milliseconds 500
            [void](Vanta-Pa-Tjanst 10)
        } finally { $form.Cursor = 'Default' }
        Uppdatera-Webb -Allt
        Meddela ("Webbåtkomsten är på.`r`n`r`nÖppna någon av adresserna i rutan i webbläsaren på den andra datorn. " +
                 "Webbläsaren varnar första gången för certifikatet - välj Avancerat och fortsätt.")
    }
})

$btnWebbAv.Add_Click({
    Atgard {
        if (-not (Fraga 'Stänga av webbåtkomsten? Du kan slå på den igen senare.')) { return }
        $null = Anropa POST '/api/webb' @{ pa = $false }
        Start-Sleep -Milliseconds 500
        [void](Vanta-Pa-Tjanst 10)
        Uppdatera-Webb -Allt
    }
})

$btnInst.Add_Click({
    Atgard {
        if (-not (Kor-Som-Admin '-Installera')) { return }
        if (-not (Vanta-Pa-Tjanst 30)) { Meddela 'AppLimit-tjänsten svarar inte efter installationen. Prova att starta om datorn.' 'Warning'; return }
        Ladda-Data; Fyll-Konton; Uppdatera-Konto; Uppdatera-Status
        if ($Script:Sida -eq 'webb') { Uppdatera-Webb -Allt }
    }
})

$btnAvinst.Add_Click({
    Atgard {
        if (-not (Kor-Som-Admin '-Avinstallera')) { return }
        Start-Sleep -Seconds 1
        if (-not (Test-Path -LiteralPath $InstSkript) -or -not (Vanta-Pa-Tjanst 2)) { $form.Close() }
    }
})

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 5000
$timer.Add_Tick({
    try {
        $s = Api GET (Status-Vag) $null 10000
        Visa-Status $s.Status $s.Total
        Visa-Tjanst $s.Tjanst
        if ($Script:Sida -eq 'webb') { Uppdatera-Webb }
    } catch {
        if ($_.Exception.Data['Kod'] -eq 401) {
            $timer.Stop()
            if (Logga-In) { $timer.Start() } else { $form.Close() }
        } else {
            $lblTjanst.Text = 'AppLimit-tjänsten: svarar inte just nu'
            $lblTjanst.ForeColor = $Farger.fel
        }
    }
})

# ---- Start ----
Visa-Sida 'status'
$form.Add_Shown({
    Atgard {
        Ladda-Data; Fyll-Konton; Uppdatera-Konto; Ladda-Granser; Ladda-Sidor; Uppdatera-Status
    }
})
$form.Add_FormClosed({
    $timer.Stop()
    try { $null = Api POST '/api/logout' $null 3000 } catch { }
})

[void]$form.ShowDialog()
