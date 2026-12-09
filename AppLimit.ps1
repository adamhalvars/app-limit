<#
  AppLimit - föräldrakontroll för lokala Windows-konton
  =====================================================
  * Inloggningstider (vilka klockslag kontot får logga in)
  * Tidsgräns per program och dag
  * Tvingad paus efter en viss tids spelande
  * Kontotyp (standard/administratör)
  * "Min tid" - fönster där vem som helst kan se hur mycket tid som är kvar
  * Webbåtkomst - administrera från en annan dator eller mobil på hemnätverket

  Inställningsfönstret kräver administratör. "Min tid" kräver det inte.

  FÖRSTA GÅNGEN (PowerShell):
      Unblock-File .\AppLimit.ps1
      powershell -ExecutionPolicy Bypass -File .\AppLimit.ps1
  och tryck "Installera / uppdatera".
#>
param([switch]$Tjanst, [switch]$Visa, [switch]$Webb)

# ------------------------------------------------------------------ Sökvägar
$InstMapp   = Join-Path $env:ProgramFiles 'AppLimit'
$InstSkript = Join-Path $InstMapp 'AppLimit.ps1'
$DataMapp   = Join-Path $env:ProgramData 'AppLimit'          # bara admin
$KonfigFil  = Join-Path $DataMapp 'config.json'
$DataFil    = Join-Path $DataMapp 'forbrukning.json'
$LoggFil    = Join-Path $DataMapp 'logg.txt'
$WebbFil    = Join-Path $DataMapp 'webb.json'                # lösenord (hash), port, certifikat
$StatusMapp = Join-Path $env:ProgramData 'AppLimitStatus'    # alla får läsa
$StatusFil  = Join-Path $StatusMapp 'status.json'
$Uppgift    = 'AppLimit'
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

# Kontot som ska väljas från början: det som har gränser, annars första standardkontot
function Standard-Konto($konton) {
    $k = Las-Json $KonfigFil
    if ($k -and $k.Anvandare -and ($konton -contains $k.Anvandare)) { return [string]$k.Anvandare }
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

        $m = 0; $pe = 0; $pl = 0
        if (-not ([string]$r.Minuter).Trim() -or -not (Las-Heltal $r.Minuter ([ref]$m)) -or $m -gt 1440) {
            throw "Ogiltigt antal minuter per dag på raden '$namn'."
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

function Spara-Granser($anv, [int]$varna, $lista) {
    Sakra-Mappar
    Spara-Json ([pscustomobject]@{ Anvandare = $anv; VarnaMinuter = $varna; Granser = @($lista) }) $KonfigFil
    Logga "Programgränser sparade för $anv ($(@($lista).Count) st)"
}

# $atgard: 'extra' (ge $minuter extra idag), 'nollstall' eller 'avbrytpaus'
function Andra-Forbrukning($namn, $atgard, [int]$minuter = 0) {
    $idag = (Get-Date).ToString('yyyy-MM-dd')
    $st = Las-Tillstand $idag
    switch ($atgard) {
        'extra'      { $st.Sekunder[$namn] = [math]::Max(0.0, [double]$st.Sekunder[$namn] - $minuter * 60); $txt = "Gav $minuter min extra på $namn" }
        'nollstall'  { $st.Sekunder[$namn] = 0.0; $txt = "Nollställde $namn" }
        'avbrytpaus' { $st.PausSlut.Remove($namn); $st.Sammanhang[$namn] = 0.0; $txt = "Avbröt paus för $namn" }
        default      { throw 'Okänd åtgärd.' }
    }
    Spara-Tillstand $idag $st
    Logga $txt
}

function Status-Rader {
    $k = Las-Json $KonfigFil
    if (-not $k) { return }
    $nu = Get-Date
    $st = Las-Tillstand $nu.ToString('yyyy-MM-dd')
    foreach ($g in @($k.Granser)) {
        if (-not $g) { continue }
        $anv = [int][math]::Floor([double]$st.Sekunder[$g.Namn] / 60)
        $pausPagar = $false
        if ($st.PausSlut[$g.Namn]) { $pausPagar = ($nu -lt (Till-Tid $st.PausSlut[$g.Namn])) }
        [pscustomobject]@{
            Namn      = [string]$g.Namn
            Aktiv     = [bool]$g.Aktiv
            AnvantMin = $anv
            GransMin  = [int]$g.Minuter
            KvarMin   = [int][math]::Max(0, [int]$g.Minuter - $anv)
            Paus      = $(if ($g.Aktiv) { Paus-Text $g $st $nu } else { 'avstängd' })
            PausPagar = $pausPagar
        }
    }
}

function Tjanst-Status {
    $t = Get-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue
    if (-not $t) { $n = 'fel'; $txt = 'inte installerad' }
    elseif ($t.Actions[0].Arguments -notmatch '-Tjanst' -or -not (Test-Path -LiteralPath $StatusMapp)) {
        $n = 'varning'; $txt = 'gammal version - tryck Installera / uppdatera'
    }
    elseif ($t.State -eq 'Running') { $n = 'ok'; $txt = 'körs' }
    else { $n = 'varning'; $txt = "installerad men körs inte ($($t.State))" }
    return [pscustomobject]@{ Niva = $n; Text = $txt }
}

# ------------------------------------------------------------------ Webbåtkomst: lösenord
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

function Satt-Webblosenord([string]$losen) {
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
    Logga 'Lösenordet för webbåtkomst ändrades'
}

function Kontrollera-Webblosenord([string]$losen) {
    $w = Las-Json $WebbFil
    if (-not $w -or -not $w.Hash -or -not $w.Salt -or $losen.Length -gt 200) { return $false }
    $vantat = [Convert]::FromBase64String($w.Hash)
    $fick   = Hasha-Losenord $losen ([Convert]::FromBase64String($w.Salt)) ([int]$w.Iterationer)
    $skillnad = $vantat.Length -bxor $fick.Length
    for ($i = 0; $i -lt [math]::Min($vantat.Length, $fick.Length); $i++) { $skillnad = $skillnad -bor ($vantat[$i] -bxor $fick[$i]) }
    return ($skillnad -eq 0)
}

# ------------------------------------------------------------------ Webbserver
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
    $k = Las-Json $KonfigFil
    $varna = 5
    if ($k -and $null -ne $k.VarnaMinuter) { $varna = [int]$k.VarnaMinuter }
    $granser = @(foreach ($g in @($k.Granser)) {
        if ($g) {
            [pscustomobject]@{ Aktiv = [bool]$g.Aktiv; Namn = [string]$g.Namn; Processer = (@($g.Processer) -join ', ')
                               Minuter = [int]$g.Minuter; PausEfter = [int]$g.PausEfter; PausLangd = [int]$g.PausLangd }
        }
    })
    [pscustomobject]@{
        Dator            = $env:COMPUTERNAME
        Konton           = $konton
        Konto            = $u
        GranserForKonto  = $(if ($k) { [string]$k.Anvandare } else { '' })
        Admin            = [bool](Ar-Admin $u)
        Inloggningstider = Hamta-Inloggningstider $u
        Tjanst           = Tjanst-Status
        VarnaMinuter     = $varna
        Granser          = $granser
        Status           = @(Status-Rader)
    }
}

function Session-Token($req) {
    $c = $req.Cookies['AppLimit']
    if ($c -and $c.Value -match '^[0-9a-f]{64}$') { return $c.Value }
    return $null
}

function Webb-Login($ctx, $S, $in, $ip) {
    $nu = Get-Date
    if ($nu -lt $S.Sparr) {
        Svara-Json $ctx 429 @{ fel = ('För många felaktiga försök. Försök igen efter kl. {0:HH:mm:ss}.' -f $S.Sparr) }
        return
    }
    if (Kontrollera-Webblosenord ([string]$in.losenord)) {
        $S.Fel = 0
        foreach ($t in @($S.Sessioner.Keys)) { if ($S.Sessioner[$t] -lt $nu) { $S.Sessioner.Remove($t) } }
        $tok = -join ((Slump-Bytes 32) | ForEach-Object { $_.ToString('x2') })
        $S.Sessioner[$tok] = $nu.AddHours(8)
        $flaggor = 'Path=/; HttpOnly; SameSite=Strict'
        if ($S.Sakert) { $flaggor += '; Secure' }
        $ctx.Response.AddHeader('Set-Cookie', "AppLimit=$tok; $flaggor")
        Logga "Inloggning från $ip"
        Svara-Json $ctx 200 @{ ok = $true }
    } else {
        $S.Fel = $S.Fel + 1
        if ($S.Fel -ge 5) { $S.Sparr = $nu.AddMinutes([math]::Min(15, [math]::Pow(2, $S.Fel - 5))) }
        Logga "Fel lösenord från $ip"
        Start-Sleep -Milliseconds 500
        Svara-Json $ctx 401 @{ fel = 'Fel lösenord.' }
    }
}

function Hantera-Webbanrop($ctx, $S) {
    $req   = $ctx.Request
    $vag   = $req.Url.AbsolutePath
    $metod = $req.HttpMethod
    $ip    = [string]$req.RemoteEndPoint.Address

    if ($metod -eq 'GET' -and $vag -eq '/')        { Svara $ctx 200 'text/html; charset=utf-8' (Webb-Html); return }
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

    if ($metod -eq 'POST' -and $vag -eq '/api/login') { Webb-Login $ctx $S $in $ip; return }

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
            'GET /api/data'      { $svar = Webb-Data $req.QueryString['konto'] }
            'GET /api/status'    { $svar = [pscustomobject]@{ Status = @(Status-Rader); Tjanst = Tjanst-Status } }
            'GET /api/processer' { $svar = [pscustomobject]@{ Program = @(Korande-Program (Webb-Konto $req.QueryString['konto'] -Kravs)) } }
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
                Spara-Granser $u $v $lista
                $svar = @{ ok = $true }
            }
            'POST /api/forbrukning' {
                $k = Las-Json $KonfigFil
                $namn = [string]$in.namn
                if (-not $k -or -not (@($k.Granser) | Where-Object { $_ -and [string]$_.Namn -eq $namn })) { throw 'Programmet finns inte bland gränserna.' }
                $m = 0
                if ($in.atgard -eq 'extra' -and (-not (Las-Heltal $in.minuter ([ref]$m)) -or $m -lt 1 -or $m -gt 240)) {
                    throw 'Ogiltigt antal minuter.'
                }
                Andra-Forbrukning $namn ([string]$in.atgard) $m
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

function Kor-Webbserver([string]$prefix) {
    $S = @{ Sessioner = @{}; Fel = 0; Sparr = [datetime]::MinValue; Sakert = ($prefix -like 'https:*') }
    $lyss = New-Object Net.HttpListener
    $lyss.Prefixes.Add($prefix)
    $lyss.Start()
    try {
        $lyss.TimeoutManager.EntityBody = [TimeSpan]::FromSeconds(15)
        $lyss.TimeoutManager.HeaderWait = [TimeSpan]::FromSeconds(15)
    } catch { }
    Logga "Webbåtkomsten startad ($prefix)"
    while ($lyss.IsListening) {
        $ctx = $lyss.GetContext()
        try { Hantera-Webbanrop $ctx $S }
        catch {
            Logga "Fel i webbåtkomsten: $($_.Exception.Message)"
            try { Svara-Json $ctx 500 @{ fel = 'Något gick fel.' } } catch { }
        }
        finally { try { $ctx.Response.Close() } catch { } }
    }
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
    <button role="tab" data-flik="tider" aria-selected="false">Inloggningstider</button>
    <button role="tab" data-flik="logg" aria-selected="false">Logg</button>
  </nav>

  <section id="flik-status" class="flik">
    <div id="statusLista" class="programLista"></div>
    <p class="dim liten">Uppdateras var 5:e sekund. Extra tid gäller bara idag. All förbrukning nollställs vid midnatt.</p>
  </section>

  <section id="flik-granser" class="flik" hidden>
    <p id="granserInfo" class="info" hidden></p>
    <div class="tabellRam">
      <table class="granser">
        <thead><tr>
          <th>På</th><th>Namn</th><th>Processnamn (utan .exe)</th><th>Min/dag</th><th>Paus efter (min)</th><th>Pausens längd (min)</th><th></th>
        </tr></thead>
        <tbody id="granserRader"></tbody>
      </table>
    </div>
    <div class="knappar">
      <button id="nyRad" class="sekundar">+ Ny rad</button>
      <button id="franKorande" class="sekundar">Lägg till från körande program…</button>
    </div>
    <div class="knappar">
      <label for="varna">Varna så här många minuter innan</label>
      <input type="number" id="varna" min="0" max="60" class="kort-tal">
    </div>
    <div class="knappar"><button id="sparaGranser" class="primar">Spara programgränser</button></div>
    <p class="dim liten">Paus efter 60 och Pausens längd 15 = efter en timmes spelande stängs programmet och går inte att starta på 15 minuter. 0 = ingen paus.
    Flera processnamn på samma rad (med komma) delar på tiden. Processnamnet hittar du i Aktivitetshanteraren &gt; Information.</p>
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
    renderStatus(d.Status);
    $('#tiderText').textContent = d.Inloggningstider;
    if (!granserAndrade) renderGranser(d);
    renderGranserInfo(d);
  }

  async function uppdateraStatus() {
    const s = await api('GET', '/api/status');
    renderStatus(s.Status);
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
    b.textContent = 'Programbevakning: ' + t.Text;
    b.className = 'bricka ' + t.Niva;
  }

  // ---- Status idag ----
  function renderStatus(lista) {
    const c = $('#statusLista');
    if (!lista.length) {
      c.replaceChildren(el('p', { class: 'dim', textContent: 'Inga programgränser ännu. Lägg till program under fliken Programgränser.' }));
      return;
    }
    c.replaceChildren(...lista.map((p) => {
      const slut = p.Aktiv && p.KvarMin <= 0;
      const andel = p.GransMin > 0 ? Math.min(100, Math.round(100 * p.AnvantMin / p.GransMin)) : 100;
      const fyllning = el('span');
      fyllning.style.width = andel + '%';
      let kvar = 'Ingen gräns (avstängd)';
      if (p.Aktiv) kvar = slut ? 'Slut för idag' : p.KvarMin + ' min kvar';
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
          el('span', { textContent: p.AnvantMin + ' av ' + p.GransMin + ' min använt' }),
          el('span', { class: 'pausText', textContent: p.Aktiv ? p.Paus : '' })),
        knappar);
    }));
  }

  async function andra(namn, atgard, minuter) {
    if (atgard === 'nollstall' && !confirm('Nollställa dagens använda tid för ' + namn + '?')) return;
    const klar = { extra: minuter + ' min extra till ' + namn + '.', nollstall: namn + ' är nollställt.', avbrytpaus: 'Pausen för ' + namn + ' är avbruten.' }[atgard];
    await forsok(async () => {
      await api('POST', '/api/forbrukning', { namn, atgard, minuter });
      await uppdateraStatus();
    }, klar);
  }

  // ---- Programgränser ----
  function granserRad(g) {
    const tal = (f, v) => el('input', { type: 'number', min: '0', max: '1440', step: '1', value: String(v), 'data-f': f, 'aria-label': f });
    const tr = el('tr', null,
      el('td', { class: 'mitt' }, el('input', { type: 'checkbox', checked: g.Aktiv, 'data-f': 'Aktiv', 'aria-label': 'På' })),
      el('td', null, el('input', { type: 'text', value: g.Namn, maxLength: 60, placeholder: 't.ex. Minecraft', 'data-f': 'Namn', 'aria-label': 'Namn' })),
      el('td', null, el('input', { type: 'text', value: g.Processer, placeholder: 't.ex. javaw, Minecraft.Windows', 'data-f': 'Processer', 'aria-label': 'Processnamn' })),
      el('td', null, tal('Minuter', g.Minuter)),
      el('td', null, tal('PausEfter', g.PausEfter)),
      el('td', null, tal('PausLangd', g.PausLangd)),
      el('td', null, el('button', { class: 'ta-bort', title: 'Ta bort raden', 'aria-label': 'Ta bort raden', textContent: '✕',
        onclick: () => { tr.remove(); granserAndrade = true; } })));
    return tr;
  }

  function tomRad() { return { Aktiv: true, Namn: '', Processer: '', Minuter: 60, PausEfter: 0, PausLangd: 0 }; }

  function renderGranser(d) {
    $('#varna').value = d.VarnaMinuter;
    const rader = d.Granser.length ? d.Granser : [tomRad()];
    $('#granserRader').replaceChildren(...rader.map(granserRad));
    granserAndrade = false;
  }

  function renderGranserInfo(d) {
    const info = $('#granserInfo');
    if (d.GranserForKonto && d.GranserForKonto !== d.Konto) {
      info.textContent = 'Programgränserna gäller just nu kontot ' + d.GranserForKonto + '. Om du sparar här flyttas de till ' + d.Konto + '.';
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
  $('#nyRad').addEventListener('click', () => {
    const tr = granserRad(tomRad());
    $('#granserRader').append(tr);
    tr.querySelector('[data-f="Namn"]').focus();
    granserAndrade = true;
  });

  $('#sparaGranser').addEventListener('click', () => forsok(async () => {
    await api('POST', '/api/granser', { konto, varna: $('#varna').value, granser: samlaGranser() });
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
    for (const n of valda) $('#granserRader').append(granserRad({ Aktiv: true, Namn: n, Processer: n, Minuter: 60, PausEfter: 0, PausLangd: 0 }));
    granserAndrade = true;
    toast('Lagt till ' + valda.length + ' program. Glöm inte att spara.');
  });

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
    konto = ev.target.value;
    forsok(laddaData);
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

# ================================================================== WEBBÅTKOMST
# Körs i bakgrunden av den schemalagda uppgiften AppLimitWebb (som SYSTEM).
if ($Webb) {
    $LoggTillagg = '  [webb]'
    $w = Las-Json $WebbFil
    $port = $StandardPort
    if ($w -and $w.Port) { $port = [int]$w.Port }
    try { Kor-Webbserver "https://+:$($port)/" }
    catch { Logga "Webbåtkomsten stoppade: $($_.Exception.Message)"; exit 1 }
    exit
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

# Schemalagd uppgift som kör det installerade skriptet som SYSTEM vid start
function Registrera-Uppgift($namn, $argument) {
    if (Get-ScheduledTask -TaskName $namn -ErrorAction SilentlyContinue) {
        Stop-ScheduledTask -TaskName $namn -ErrorAction SilentlyContinue
    }
    $act = New-ScheduledTaskAction -Execute $PsExe `
           -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`" $argument"
    $trg = New-ScheduledTaskTrigger -AtStartup
    $prn = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) `
           -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
           -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
    Register-ScheduledTask -TaskName $namn -Action $act -Trigger $trg -Principal $prn -Settings $set -Force -ErrorAction Stop | Out-Null
    Start-ScheduledTask -TaskName $namn
}

function Installera {
    New-Item -ItemType Directory -Path $InstMapp -Force | Out-Null
    if ($PSCommandPath -ne $InstSkript) { Copy-Item -LiteralPath $PSCommandPath -Destination $InstSkript -Force }
    Sakra-Mappar
    Remove-Item -LiteralPath (Join-Path $DataMapp 'AppLimit.ps1') -Force -ErrorAction SilentlyContinue   # gammal version

    Registrera-Uppgift $Uppgift '-Tjanst'
    if (Get-ScheduledTask -TaskName $WebbUppgift -ErrorAction SilentlyContinue) { Registrera-Uppgift $WebbUppgift '-Webb' }

    Skapa-Genvag $GenvagAdmin "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`"" `
                 "$env:SystemRoot\System32\shell32.dll,47" 'AppLimit - inställningar'
    Skapa-Genvag $GenvagMinTid "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$InstSkript`" -Visa" `
                 "$env:SystemRoot\System32\shell32.dll,265" 'Se hur mycket tid du har kvar'
}

# ---- Webbåtkomst: på/av ----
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

function Webb-Status {
    $t = Get-ScheduledTask -TaskName $WebbUppgift -ErrorAction SilentlyContinue
    $w = Las-Json $WebbFil
    $port = $StandardPort
    if ($w -and $w.Port) { $port = [int]$w.Port }
    [pscustomobject]@{
        Pa          = [bool]$t
        Kor         = [bool]($t -and $t.State -eq 'Running')
        Tillstand   = $(if ($t) { [string]$t.State } else { '' })
        Port        = $port
        HarLosenord = [bool]($w -and $w.Hash)
    }
}

function Webbadresser([int]$port) {
    $ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
             Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
             Select-Object -ExpandProperty IPAddress)
    @("https://$($env:COMPUTERNAME.ToLower()):$port/") + @($ips | ForEach-Object { "https://$($_):$port/" })
}

function Aktivera-Webb([int]$port) {
    if (-not (Test-Path -LiteralPath $InstSkript)) { throw "Installera AppLimit först (knappen 'Installera / uppdatera' överst)." }
    $w = Till-Hash (Las-Json $WebbFil)
    if (-not $w.Hash) { throw 'Sätt ett lösenord för webbåtkomsten först.' }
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
    Spara-Json ([pscustomobject]$w) $WebbFil
    Registrera-Uppgift $WebbUppgift '-Webb'
    Logga "Webbåtkomst påslagen på port $port"
}

function Avaktivera-Webb {
    Stop-ScheduledTask -TaskName $WebbUppgift -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $WebbUppgift -Confirm:$false -ErrorAction SilentlyContinue
    Remove-NetFirewallRule -Name $WebbRegel -ErrorAction SilentlyContinue
    $w = Las-Json $WebbFil
    if ($w -and $w.Port) { Ta-Bort-Sslbindning ([int]$w.Port) }
    Logga 'Webbåtkomst avstängd'
}

function Avinstallera {
    Avaktivera-Webb
    $w = Las-Json $WebbFil
    if ($w -and $w.Tumavtryck) { Remove-Item -LiteralPath "Cert:\LocalMachine\My\$($w.Tumavtryck)" -Force -ErrorAction SilentlyContinue }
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
$tab4 = New-Object Windows.Forms.TabPage 'Webbåtkomst'
$tabs.TabPages.AddRange(@($tab1, $tab2, $tab3, $tab4))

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

# --- Flik 4: Webbåtkomst ---
$lblWebb   = Ny Label    10  12 710  22 'Webbåtkomst:'
$lblWebb.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
$lblWInfo  = Ny Label    10  38 710  36 ("Med webbåtkomst kan du ändra inställningarna från en annan dator eller mobil på samma nätverk, " +
             "via webbläsaren. Sidan skyddas med ett eget lösenord som du väljer här.")
$lblL1     = Ny Label    10  88 130  20 'Nytt lösenord:'
$txtL1     = Ny TextBox 145  85 200  24
$txtL1.UseSystemPasswordChar = $true
$lblL2     = Ny Label    10 118 130  20 'Upprepa lösenordet:'
$txtL2     = Ny TextBox 145 115 200  24
$txtL2.UseSystemPasswordChar = $true
$btnLosen  = Ny Button  355 113 150  28 'Spara lösenord'
$lblLStatus = Ny Label  515 118 205  20 ''
$lblPort   = Ny Label    10 163 130  20 'Port:'
$numPort   = Ny NumericUpDown 145 160 80 24
$numPort.Minimum = 1024; $numPort.Maximum = 65535; $numPort.Value = $StandardPort
$btnWebbPa = Ny Button   10 198 230  32 'Slå på webbåtkomst'
$btnWebbAv = Ny Button  250 198 230  32 'Stäng av webbåtkomst'
$lblAdr    = Ny Label    10 245 710  20 'Öppna någon av de här adresserna i webbläsaren på den andra datorn eller mobilen:'
$txtAdr    = Ny TextBox  10 267 710  64
$txtAdr.Multiline = $true; $txtAdr.ReadOnly = $true; $txtAdr.ScrollBars = 'Vertical'
$txtAdr.Font = New-Object Drawing.Font('Consolas', 10)
$lblPublik = Ny Label    10 338 710  36 ''
$lblPublik.ForeColor = [Drawing.Color]::DarkRed
$lblNot4   = Ny Label    10 378 710  80 ("Första gången varnar webbläsaren för att anslutningen inte är privat. Det är väntat: AppLimit " +
             "skapar ett eget certifikat. Välj 'Avancerat' och fortsätt till sidan.`r`n`r`n" +
             "Bara datorer på samma nätverk kommer åt sidan, och bara när nätverket är inställt som Privat i Windows. " +
             "Fem felaktiga lösenord i rad spärrar inloggningen en stund.")
$tab4.Controls.AddRange(@($lblWebb, $lblWInfo, $lblL1, $txtL1, $lblL2, $txtL2, $btnLosen, $lblLStatus,
                          $lblPort, $numPort, $btnWebbPa, $btnWebbAv, $lblAdr, $txtAdr, $lblPublik, $lblNot4))

# ---- Uppdateringsfunktioner ----
function Valt-Konto { [string]$cmbKonto.SelectedItem }

$Farger = @{ ok = [Drawing.Color]::DarkGreen; varning = [Drawing.Color]::DarkOrange; fel = [Drawing.Color]::DarkRed }

function Uppdatera-Konto {
    $u = Valt-Konto
    if (-not $u) { return }
    $txtTider.Text = Hamta-Inloggningstider $u
    $txtTider.SelectionLength = 0
    if (Ar-Admin $u) {
        $lblTyp.Text = 'Kontotyp: Administratör'; $lblTyp.ForeColor = [Drawing.Color]::DarkRed
        $btnTyp.Text = 'Gör till standardkonto'
    } else {
        $lblTyp.Text = 'Kontotyp: Standardkonto'; $lblTyp.ForeColor = [Drawing.Color]::DarkGreen
        $btnTyp.Text = 'Gör till administratör'
    }
}

function Uppdatera-Tjanst {
    $s = Tjanst-Status
    $lblTjanst.Text = "Programbevakning: $($s.Text)"
    $lblTjanst.ForeColor = $Farger[$s.Niva]
}

function Uppdatera-Webb([switch]$Allt) {
    $s = Webb-Status
    if (-not $s.Pa)  { $lblWebb.Text = 'Webbåtkomst: avstängd'; $lblWebb.ForeColor = [Drawing.Color]::Gray }
    elseif ($s.Kor)  { $lblWebb.Text = "Webbåtkomst: på (port $($s.Port))"; $lblWebb.ForeColor = [Drawing.Color]::DarkGreen }
    else             { $lblWebb.Text = "Webbåtkomst: påslagen men körs inte ($($s.Tillstand))"; $lblWebb.ForeColor = [Drawing.Color]::DarkOrange }
    $btnWebbAv.Enabled = $s.Pa
    $btnWebbPa.Text = $(if ($s.Pa) { 'Starta om / byt port' } else { 'Slå på webbåtkomst' })
    if (-not $Allt) { return }
    $lblLStatus.Text = $(if ($s.HarLosenord) { 'Ett lösenord är sparat.' } else { 'Inget lösenord ännu.' })
    $numPort.Value = [math]::Min(65535, [math]::Max(1024, $s.Port))
    $txtAdr.Text = $(if ($s.Pa) { (Webbadresser $s.Port) -join "`r`n" } else { '(slå på webbåtkomst först)' })
    $publik = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { $_.NetworkCategory -eq 'Public' })
    $lblPublik.Text = $(if ($publik.Count) {
        "OBS: Nätverket '$($publik[0].Name)' är inställt som Offentligt, så andra datorer kommer inte åt sidan. " +
        "Ändra till Privat under Inställningar > Nätverk och Internet om det är ditt hemnätverk."
    } else { '' })
}

function Uppdatera-Status {
    $markerad = $null
    if ($gridS.SelectedRows.Count) { $markerad = [string]$gridS.SelectedRows[0].Cells[0].Value }
    $gridS.Rows.Clear()
    foreach ($p in @(Status-Rader)) {
        if (-not $p) { continue }
        $i = $gridS.Rows.Add($p.Namn, $p.AnvantMin, $p.GransMin, $p.KvarMin, $p.Paus)
        if (-not $p.Aktiv) { $gridS.Rows[$i].DefaultCellStyle.ForeColor = [Drawing.Color]::Gray }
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

function Andra-Markerat($atgard, $minuter = 0) {
    $namn = Markerat-Program; if (-not $namn) { return }
    try { Andra-Forbrukning $namn $atgard $minuter } catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    Uppdatera-Status
}

# ---- Händelser ----
$cmbKonto.Add_SelectedIndexChanged({ Uppdatera-Konto })

$btnTyp.Add_Click({
    $u = Valt-Konto; if (-not $u) { return }
    try {
        if (Ar-Admin $u) {
            if (-not (Finns-Annan-Admin $u)) {
                Meddela "Det finns inget annat aktivt administratörskonto på datorn.`r`nSkapa ett först, annars kan ingen ändra inställningarna efteråt." 'Warning'
                return
            }
            $extra = if ($u -eq $env:USERNAME) { "`r`n`r`nOBS: Det är kontot du är inloggad på nu." } else { '' }
            if (-not (Fraga "Göra $u till standardkonto?`r`nÄndringen gäller från nästa inloggning.$extra")) { return }
            Gor-Till-Standard $u
        } else {
            if (-not (Fraga "Göra $u till administratör?`r`nDå kan $u ta bort alla begränsningar själv.")) { return }
            Gor-Till-Admin $u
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

$btnSparaGr.Add_Click({
    $u = Valt-Konto
    if (-not $u) { Meddela 'Välj ett konto överst först.' 'Warning'; return }
    $grid.EndEdit() | Out-Null
    $rader = foreach ($r in $grid.Rows) {
        if ($r.IsNewRow) { continue }
        [pscustomobject]@{
            Aktiv = $r.Cells['Aktiv'].Value; Namn = $r.Cells['Namn'].Value; Processer = [string]$r.Cells['Processer'].Value
            Minuter = $r.Cells['Minuter'].Value; PausEfter = $r.Cells['PausEfter'].Value; PausLangd = $r.Cells['PausLangd'].Value }
    }
    try { $lista = @(Kontrollera-Granser @($rader)) }
    catch { Meddela $_.Exception.Message 'Warning'; return }
    try {
        Spara-Granser $u ([int]$numVarna.Value) $lista
        $txt = "Programgränserna är sparade för $u."
        if (-not (Get-ScheduledTask -TaskName $Uppgift -ErrorAction SilentlyContinue)) {
            $txt += "`r`n`r`nOBS: Programbevakningen är inte installerad. Tryck 'Installera / uppdatera' överst."
        }
        Meddela $txt
    } catch { Meddela "Det gick inte att spara: $($_.Exception.Message)" 'Error' }
    Ladda-Granser; Uppdatera-Status
})

$btn15.Add_Click({ Andra-Markerat 'extra' 15 })
$btn30.Add_Click({ Andra-Markerat 'extra' 30 })
$btnNoll.Add_Click({ Andra-Markerat 'nollstall' })
$btnPaus.Add_Click({ Andra-Markerat 'avbrytpaus' })
$btnLogg.Add_Click({
    if (Test-Path -LiteralPath $LoggFil) { Start-Process notepad.exe -ArgumentList "`"$LoggFil`"" }
    else { Meddela 'Loggen är tom än så länge.' }
})

$btnLosen.Add_Click({
    if ($txtL1.Text -cne $txtL2.Text) { Meddela 'Lösenorden är inte likadana.' 'Warning'; return }
    try {
        Satt-Webblosenord $txtL1.Text
        $txtL1.Text = ''; $txtL2.Text = ''
        # Starta om webbåtkomsten så att alla som är inloggade med det gamla lösenordet loggas ut
        if (Get-ScheduledTask -TaskName $WebbUppgift -ErrorAction SilentlyContinue) {
            Stop-ScheduledTask -TaskName $WebbUppgift -ErrorAction SilentlyContinue
            Start-ScheduledTask -TaskName $WebbUppgift
        }
        Meddela 'Lösenordet för webbåtkomst är sparat.'
    } catch { Meddela $_.Exception.Message 'Warning' }
    Uppdatera-Webb -Allt
})

$btnWebbPa.Add_Click({
    try {
        $form.Cursor = 'WaitCursor'
        Aktivera-Webb ([int]$numPort.Value)
        $form.Cursor = 'Default'
        Meddela ("Webbåtkomsten är på.`r`n`r`nÖppna någon av adresserna i rutan i webbläsaren på den andra datorn. " +
                 "Webbläsaren varnar första gången för certifikatet - välj Avancerat och fortsätt.")
    } catch { $form.Cursor = 'Default'; Meddela "Det gick inte att slå på webbåtkomsten: $($_.Exception.Message)" 'Error' }
    Uppdatera-Webb -Allt
})

$btnWebbAv.Add_Click({
    if (-not (Fraga 'Stänga av webbåtkomsten? Lösenordet sparas så att du kan slå på den igen senare.')) { return }
    try { Avaktivera-Webb } catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    Uppdatera-Webb -Allt
})

$btnInst.Add_Click({
    try {
        Installera
        Logga 'AppLimit installerat/uppdaterat'
        Meddela ("Klart! Programbevakningen körs och startar automatiskt med datorn.`r`n`r`n" +
                 "Genvägar:`r`n - 'AppLimit' på ditt skrivbord (inställningar, kräver admin)`r`n" +
                 " - 'Min tid' på allas skrivbord (visar återstående tid)")
    } catch { Meddela "Installationen misslyckades: $($_.Exception.Message)" 'Error' }
    Uppdatera-Tjanst; Uppdatera-Webb -Allt
})

$btnAvinst.Add_Click({
    if (-not (Fraga "Ta bort programbevakningen, webbåtkomsten, alla programgränser och genvägarna?`r`n`r`nInloggningstider och kontotyp ändras inte.")) { return }
    try { Avinstallera; Meddela 'AppLimit är avinstallerat.' }
    catch { Meddela "Det gick inte: $($_.Exception.Message)" 'Error' }
    Uppdatera-Tjanst; Uppdatera-Webb -Allt; Ladda-Granser; Uppdatera-Status
})

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 5000
$timer.Add_Tick({ Uppdatera-Status; Uppdatera-Tjanst; Uppdatera-Webb })

# ---- Start ----
$form.Add_Shown({
    $konton = @(Lokala-Konton)
    foreach ($n in $konton) { [void]$cmbKonto.Items.Add($n) }
    $forval = Standard-Konto $konton
    if ($forval) { $cmbKonto.SelectedItem = $forval }
    Ladda-Granser; Uppdatera-Status; Uppdatera-Tjanst; Uppdatera-Webb -Allt
    $timer.Start()
})
$form.Add_FormClosed({ $timer.Stop() })

[void]$form.ShowDialog()
