# Administrera AppLimit

Den här guiden är för dig som förälder/administratör. Den förutsätter att AppLimit redan är installerat (se [INSTALLATION.md](INSTALLATION.md)).

## Öppna inställningarna

Öppna genvägen **AppLimit** (den gröna ikonen med klocka och hjärta) på ditt skrivbord eller i Start-menyn och skriv **adminlösenordet**. Det fungerar från vilket konto som helst, även barnets – du behöver inte logga in som administratör i Windows.

Inloggningen gäller tills du stänger fönstret (eller i högst 8 timmar utan aktivitet). Efter fem felaktiga lösenord i rad spärras inloggningen en stund.

Har du glömt lösenordet? Klicka **Glömt lösenordet?** i inloggningsrutan. Då frågar Windows efter ett administratörskonto, och sedan väljer du ett nytt adminlösenord.

### Så ser fönstret ut

Fönstret öppnas i helskärm.

- **Överst:** **Barnets konto** – vilket konto du ser och ändrar just nu. Varje konto har sina egna gränser (se [Flera barn på samma dator](#flera-barn-på-samma-dator)). Bredvid står det i en grön bricka **Standardkonto** eller i en röd **Administratör**, med en knapp för att byta (se [Kontotyp](#kontotyp)).
- **Sidomenyn till vänster** har fyra sidor: [Status idag](#status-idag), [Speltid och program](#speltid-och-program), [Inloggningstider](#inloggningstider) och [Lösenord och webb](#lösenord-och-webb).
- **Längst ner i sidomenyn:**
  - **AppLimit-tjänsten** – visar om bakgrundstjänsten och bevakningen körs (grönt = allt är bra).
  - **Installera / uppdatera** och **Avinstallera...** – de enda knapparna som kräver ett Windows-administratörskonto. Windows frågar när du trycker.

---

## Flera barn på samma dator

Du installerar AppLimit en gång. Sedan ställer du in varje barn för sig:

1. Välj barnets konto i **Barnets konto** överst.
2. Ställ in speltid, program, pauser och inloggningstider, och tryck **Spara**.
3. Välj nästa konto och gör likadant.

Det du sparar gäller bara det valda kontot. Tiden räknas också för sig, så om ett barn har spelat slut på sin tid påverkar det inte syskonen. Byter du konto utan att ha sparat frågar AppLimit först.

Vill du ta bort speltidsgränserna för ett konto tar du bort alla program, sätter den totala tiden till 0 och trycker **Spara**.

---

## Status idag

Visar hur mycket tid som är använd och kvar just nu för det valda kontot. Sidan uppdateras var 5:e sekund.

Om en total tid är inställd visas en stor ruta överst, t.ex. *1 h 5 min kvar · 1 h 55 min använt av 3 h*. Rutan blir orange de sista 15 minuterna och röd när tiden är slut.

Tabellen visar för varje program: använd tid, gräns, kvarvarande tid och paus. Den totala tiden står överst som **Alla program (totalt)**. *Kvar* för ett program är det som tar slut först av dess egen gräns och den totala tiden. Program som bara räknas mot den totala tiden har *totalen* som gräns.

Markera en rad och använd knapparna under tabellen:

| Knapp | Vad den gör |
|---|---|
| **+15 min** / **+30 min** | Ger extra tid. Gäller **bara idag**. Markera raden **Alla program (totalt)** för att ge extra tid till alla program på en gång. |
| **Nollställ markerad** | Sätter dagens använda tid till 0. |
| **Avbryt paus** | Avslutar en pågående paus direkt. |
| **Visa logg** | Visar loggen, senaste händelsen först. |

All förbrukning nollställs automatiskt vid midnatt.

---

## Speltid och program

Här bestämmer du hur länge spel och program får användas per dag och om det ska bli tvingade pauser.

### Total speltid per dag

Rutan **Total speltid per dag** överst på sidan är oftast det enda du behöver ställa in. Vill du att barnet får t.ex. **3 timmar sammanlagt** – inte 3 timmar per spel:

1. Ställ in **3 tim 0 min**.
2. Lägg till spelen i tabellen och lämna kolumnen **Egen gräns (min/dag)** tom.
3. Tryck **Spara**.

Så fungerar totaltiden:

- Tiden räknas när **minst ett** av programmen i listan är igång. Kör barnet två spel samtidigt räknas tiden bara en gång.
- När totaltiden är slut stängs **alla** program i listan, och de går inte att starta igen förrän nästa dag.
- Barnet får en varning innan totaltiden tar slut (se *Varna så här många minuter innan*).
- **0 tim 0 min** = ingen totalgräns. Då gäller bara programmens egna gränser.

Du kan kombinera: t.ex. 3 timmar totalt, men högst 60 minuter Roblox. Skriv då `60` i *Egen gräns* för Roblox och lämna de andra tomma. Den gräns som tar slut först gäller.

### Lägg till ett program

**Enklast:** starta programmet/spelet på barnets konto, och tryck sedan **Lägg till från körande program...**. Markera programmet i listan (Ctrl+klick för flera) och tryck **OK**. Är en total tid inställd lämnas *Egen gräns* tom, annars får programmet 60 minuter.

**Manuellt:** skriv direkt i den tomma raden längst ner i tabellen.

| Kolumn | Betydelse |
|---|---|
| **På** | Bocka ur för att tillfälligt stänga av gränsen utan att ta bort den. |
| **Namn** | Valfritt namn som visas för barnet, t.ex. `Minecraft`. Måste vara unikt. |
| **Processnamn** | Programmets processnamn utan `.exe`. Flera kan anges med komma – de **delar då på samma tid**, t.ex. `javaw, Minecraft.Windows`. |
| **Egen gräns (min/dag)** | Hur många minuter per dag just det här programmet får vara igång. **Tom** = ingen egen gräns, programmet räknas bara mot den totala tiden. `0` = programmet får inte köras alls. |
| **Paus efter (min)** | Efter så här lång sammanhängande tid stängs programmet för paus. `0` = ingen paus. |
| **Pausens längd (min)** | Hur länge pausen varar. `0` = ingen paus. |

Markera en rad och tryck **Ta bort markerad** för att ta bort den. Tryck **Spara** när du är klar. Ändringarna börjar gälla inom 10 sekunder.

### Hitta processnamnet

Öppna **Aktivitetshanteraren** (Ctrl+Shift+Esc) → fliken **Information**. Kolumnen *Namn* visar t.ex. `RobloxPlayerBeta.exe` – skriv `RobloxPlayerBeta`.

Vanliga exempel:

| Program | Processnamn |
|---|---|
| Minecraft (Java) | `javaw` |
| Minecraft (Bedrock) | `Minecraft.Windows` |
| Roblox | `RobloxPlayerBeta` |
| Fortnite | `FortniteClient-Win64-Shipping` |
| Discord | `Discord` |
| Google Chrome | `chrome` |
| Microsoft Edge | `msedge` |

> Tips: Om du begränsar ett spel, begränsa även startprogrammet (t.ex. Steam eller Epic) om barnet annars kan starta spelet på annat sätt.

### Så fungerar pauser

Exempel: *Paus efter* = 60, *Pausens längd* = 15.
Efter en timmes sammanhängande spelande stängs programmet och går inte att starta igen förrän 15 minuter senare.

Om barnet själv stänger programmet i minst lika lång tid som pausen räknas det som en paus, och nedräkningen börjar om.

### Varningar

**Varna så här många minuter innan** (standard 5, längst ner på sidan) styr när barnet får ett meddelande på skärmen om att tiden eller pausen närmar sig. `0` stänger av varningarna.

Barnet får också meddelanden när programmet stängs, med information om när det kan startas igen.

---

## Webbplatser

Här spärrar du webbplatser på kontot som är valt överst. Varje konto har sin egen lista.

1. Skriv en adress per rad, till exempel `youtube.com`.
2. Tryck **Spara webbplatser**.
3. Starta om webbläsaren på barnets konto om den är öppen. Säkrast är att barnet loggar ut och in igen, eftersom Edge och Chrome kan ligga kvar i bakgrunden.

Ta bort en rad och spara för att öppna webbplatsen igen. Även då behöver webbläsaren startas om.

| Du skriver | Det här spärras |
|---|---|
| `youtube.com` | Hela YouTube, även `www.youtube.com` och `m.youtube.com` |
| `example.com/spel` | Bara den delen av webbplatsen |

Bra att veta:

- Spärren gäller i **Edge, Chrome och Firefox**. Andra webbläsare stoppar du under *Speltid och program*, med *Egen gräns* = 0.
- **Appar påverkas inte.** Finns webbplatsen också som app får du begränsa appen under *Speltid och program*.
- Så länge listan inte är tom går det **inte att logga in med ett Microsoft-konto i Edge** på barnets konto. Edge struntar nämligen i spärrlistan i en profil som är inloggad med ett privat Microsoft-konto.
- Spärrar du bara en del av en webbplats kan barnet ibland ändå komma dit genom att klicka sig fram på webbplatsen. Spärra hela webbplatsen om det är viktigt.
- Webbläsaren kan visa att den "hanteras av din organisation". Det är AppLimits spärr som syns.
- Barnets konto måste vara ett **standardkonto**. En administratör kan ta bort spärren.

### Familjefilter

Kryssa i **Spärra porr och sexsidor** och tryck **Spara webbplatser**. Filtret gäller bara kontot som är valt överst och är avstängt från början. Starta sedan om webbläsaren på barnets konto.

Webbläsaren slår då upp alla webbadresser hos [Cloudflares familjefilter](https://developers.cloudflare.com/1.1.1.1/setup/). Det lämnar inte ut adressen till porr, sexsidor och kända skadliga sidor, så de går inte att öppna. Barnet ser ett vanligt felmeddelande i webbläsaren. Filtret slår också på säker sökning i Google, Bing och DuckDuckGo. Cloudflare håller listan uppdaterad.

Prova filtret på barnets konto med Cloudflares testsida `https://nudity.testcategory.com`. Den är ofarlig och ska inte gå att öppna.

Bra att veta:

- **Inget filter hittar allt.** Hela webbplatser spärras, inte enskilda inlägg. Webbplatser med blandat innehåll, till exempel Reddit och X, och andra sökmotorer lägger du själv till i listan.
- **Cloudflare kan se vilka webbplatser som besöks** på kontot, men inte vad barnet gör där.
- **Går inga webbplatser att öppna** når webbläsaren inte filtret. Det kan hända på skolnät och hotell. Stäng av filtret så länge om barnet behöver webben där.
- Enheter på hemnätet, till exempel en skrivare eller NAS, kan behöva öppnas med sin IP-adress i stället för sitt namn.
- Appar, andra webbläsare och VPN-program går inte genom filtret. Dem begränsar du under *Speltid och program*.
- Så länge filtret är på går det inte att logga in med ett Microsoft-konto i Edge på barnets konto.

---

## Inloggningstider

Bestämmer vilka klockslag kontot får **logga in** på datorn. Den stora rutan visar de tider som gäller just nu, dag för dag.

1. Längst ner på sidan: välj **Tillåt inloggning varje dag från kl.** och **till kl.** (t.ex. 7 till 19).
2. Tryck **Spara tider (alla dagar)**.

**Ta bort begränsningen** låter kontot logga in när som helst igen.

Bra att veta:

- Den som redan är inloggad när tiden går ut **loggas inte ut automatiskt** – men kan inte logga in igen.
- Windows lagrar tiderna i UTC. Vid byte mellan sommar- och vintertid förskjuts de en timme. **Tryck "Spara tider" igen efter tidsomställningen.**
- Samma tider gäller alla veckodagar. Vill du ha olika tider olika dagar går det att sätta med `net user <konto> /times:...` i en administratörsterminal; AppLimit visar sedan resultatet korrekt.

---

## Lösenord och webb

### Byt adminlösenord

I rutan **Adminlösenord**: skriv det nuvarande lösenordet och det nya två gånger (minst 8 tecken), och tryck **Byt lösenord**. Alla som är inloggade på webbsidan loggas ut. Du själv förblir inloggad i fönstret.

### Webbåtkomst

Med webbåtkomst kan du göra allt ovan från en annan dator eller mobil på samma nätverk: byta kontotyp, ställa in inloggningstider, programgränser och spärrade webbplatser, ge extra tid och läsa loggen. Du loggar in med samma adminlösenord. Webbåtkomsten är avstängd tills du slår på den.

Att slå på och av webbåtkomsten, och att byta lösenord, går bara att göra i fönstret på datorn – inte via webben.

### Slå på webbåtkomst

1. I rutan **Webbåtkomst**: låt porten vara **8443**, om du inte vet att något annat program använder den.
2. Tryck **Slå på webbåtkomst**. Rubriken ändras till **Webbåtkomst: på (port 8443)**.
3. Rutan visar adresserna, t.ex. `https://192.168.1.20:8443/`. Öppna en av dem i webbläsaren på den andra datorn eller mobilen och logga in med adminlösenordet.

Första gången varnar webbläsaren för att anslutningen *inte är privat*. Det är väntat: AppLimit skapar ett eget certifikat så att trafiken är krypterad, men det är inte utfärdat av en känd utgivare. Välj **Avancerat** och fortsätt till sidan.

> Tips: Spara adressen som bokmärke. Om datorns IP-adress ändras (t.ex. efter en omstart av routern) visar sidan *Lösenord och webb* den nya adressen. Adressen med datorns namn brukar fungera även då.

### Säkerhet

- Allt skyddas med adminlösenordet. Det sparas inte i klartext utan som en hash (PBKDF2) i `C:\ProgramData\AppLimit\webb.json`, som bara administratörer och tjänsten kan läsa.
- Inställningsfönstret pratar med tjänsten på `http://127.0.0.1:48443/`, som bara går att nå från datorn själv. Andra webbplatser i webbläsaren kan inte skicka ändringar dit.
- Trafiken på nätverket går över **HTTPS**, så lösenordet kan inte läsas av andra på nätverket.
- Brandväggen släpper bara in datorer på **samma nätverk**, och bara när nätverket är inställt som **Privat** i Windows. Om sidan visar en röd text om att nätverket är *Offentligt* ändrar du det under **Inställningar > Nätverk och Internet** (gör det bara för ditt eget hemnätverk).
- Efter fem felaktiga lösenord i rad spärras inloggningen en stund (1 minut, sedan längre och längre, högst 15 minuter). Spärren på datorn och på webben räknas var för sig, så att barnet inte kan låsa ute dig från webben genom att gissa på datorn.
- Du loggas ut automatiskt efter 8 timmar utan aktivitet.
- När lösenordet byts loggas alla som är inloggade på webbsidan ut.
- Inloggningar och felaktiga lösenord skrivs i loggen. De från webben är märkta med `[webb]`.

> Viktigt: Den som kan adminlösenordet kan göra barnets konto till administratör. Välj ett lösenord som barnet inte kan gissa, och spara det inte i webbläsaren på en dator som barnet använder. Lämna inte inställningsfönstret öppet på barnets konto.

### Stäng av webbåtkomst

Tryck **Stäng av webbåtkomst**. Brandväggsregeln och certifikatbindningen tas bort och tjänsten slutar lyssna på nätverket. Inställningsfönstret på datorn fungerar som vanligt. Vid **Avinstallera** tas allt bort.

Webbåtkomsten går inte att nå utanför hemnätverket, och det går inte att installera eller avinstallera AppLimit via webben.

---

## Kontotyp

Brickan överst bredvid **Barnets konto** visar om kontot är **Standardkonto** (grön) eller **Administratör** (röd). Knappen bredvid växlar mellan dem.

- Barnets konto bör vara **standardkonto**. En administratör kan själv stänga av AppLimit.
- AppLimit vägrar göra om det sista aktiva administratörskontot till standardkonto, så att ingen låses ute.
- Ändringen gäller från nästa inloggning.

---

## "Min tid" – för barnet

Genvägen **Min tid** (den orange ikonen) finns på alla användares skrivbord och kräver inget lösenord. Varje barn ser sin egen tid. Fönstret visar:

- hur länge kontot får vara inloggat idag,
- en stor ruta med **speltid kvar idag**, om en total tid är inställd (orange de sista 15 minuterna, röd när den är slut),
- hur många minuter som är kvar för varje program,
- när nästa paus kommer eller när en pågående paus slutar.

Rader i **rött** = tiden är slut för idag. Rader i **orange** = paus pågår.

### Min tid som webbsida

Genvägen **Min tid (webbsida)** finns också på alla användares skrivbord. Den öppnar samma information i webbläsaren, med större text:

- **Datortid kvar**, t.ex. *2 h 15 min, till kl. 19:00*. Rutan blir orange när det är 15 minuter eller mindre kvar.
- **Speltid idag, alla program tillsammans**, t.ex. *1 h 40 min kvar*, om en total tid är inställd. Den blir också orange de sista 15 minuterna.
- För varje program: **tid kvar idag**, en stapel och hur mycket som är använt.
- **Paus om 10 min**, alltså när nästa tvingade paus kommer. Rutan blir orange de sista 10 minuterna.
- Under en paus: **Paus**, med klockslaget när programmet kan startas igen och hur många minuter det är kvar.
- **Slut för idag** i rött när dagens tid är slut.

Sidan uppdateras av sig själv var 10:e sekund. Genvägen öppnar sidan för den som är inloggad. Bevakningen skriver om sidorna hela tiden i `C:\ProgramData\AppLimitStatus`, som alla konton får läsa men inte ändra. Syskon kan alltså se varandras tid. Den fungerar även när webbåtkomsten är avstängd och behöver inget lösenord. Om bevakningen har stannat står det *Bevakningen verkar inte vara igång just nu* längst ner.

Sidan finns bara på datorn själv. Du som förälder ser samma sak på fliken *Status idag* i webbåtkomsten.

---

## Filer och loggar

| Fil | Innehåll |
|---|---|
| `C:\ProgramData\AppLimit\config.json` | Inställningar för varje konto (gränser, total tid, varningstid, spärrade webbplatser, familjefilter) |
| `C:\ProgramData\AppLimit\forbrukning.json` | Dagens förbrukning för varje konto (per program och totalt) och pauser |
| `C:\ProgramData\AppLimit\logg.txt` | Logg över stoppade program, ändringar och fel (rensas vid 1 MB) |
| `C:\ProgramData\AppLimit\webb.json` | Adminlösenordets hash, webbåtkomst på/av, port och certifikat |
| `C:\ProgramData\AppLimitStatus\min-tid-<konto>.html` | "Min tid" som webbsida för ett konto (alla kan läsa) |
| `C:\ProgramData\AppLimitStatus\min-tid.html` | Startsida där man väljer konto, om flera har gränser |
| `C:\ProgramData\AppLimitStatus\status.json` | Status som "Min tid" läser |

Mappen `C:\ProgramData\AppLimit` kan bara läsas av administratörer och SYSTEM (tjänsten), så barnet kan inte ändra sina egna gränser. Alla ändringar går via tjänsten och kräver adminlösenordet.

---

## Begränsningar att känna till

- Tiden räknas när programmet **är igång**, även om det ligger minimerat.
- Gränserna gäller per **processnamn**. Ett omdöpt program eller en annan webbläsare räknas inte – bocka för alla vägar till samma sak.
- Webbplatser kan spärras helt, men inte få en egen tid per dag. Spärren och familjefiltret gäller bara i Edge, Chrome och Firefox.
- Den som har ett administratörskonto kan stänga av allt, och den som kan adminlösenordet kan ändra allt. Håll båda hemliga.
- Barnet kan inte stoppa tjänsten från ett standardkonto, men den som kan stänga av datorn och starta den i felsäkert läge, eller installera om Windows, kommer förstås runt allt.
