# Administrera AppLimit

Den här guiden är för dig som förälder/administratör. Den förutsätter att AppLimit redan är installerat (se [INSTALLATION.md](INSTALLATION.md)).

## Öppna inställningarna

Öppna genvägen **AppLimit** på ditt skrivbord eller i Start-menyn och skriv **adminlösenordet**. Det fungerar från vilket konto som helst, även barnets – du behöver inte logga in som administratör i Windows.

Inloggningen gäller tills du stänger fönstret (eller i högst 8 timmar utan aktivitet). Efter fem felaktiga lösenord i rad spärras inloggningen en stund.

Har du glömt lösenordet? Klicka **Glömt lösenordet?** i inloggningsrutan. Då frågar Windows efter ett administratörskonto, och sedan väljer du ett nytt adminlösenord.

Högst upp i fönstret finns:

- **Konto som begränsas** – vilket konto alla gränser gäller. AppLimit begränsar ett konto åt gången.
- **Kontotyp** – visar om kontot är administratör eller standardkonto, med en knapp för att byta.
- **AppLimit-tjänsten** – visar om tjänsten och bevakningen körs (grönt = allt är bra).
- **Installera / uppdatera** och **Avinstallera** – de enda knapparna som kräver ett Windows-administratörskonto. Windows frågar när du trycker.

Inställningarna är uppdelade i fyra flikar.

---

## Flik 1: Inloggningstider

Bestämmer vilka klockslag kontot får **logga in** på datorn.

1. Välj **från kl.** och **till kl.** (t.ex. 7 till 19).
2. Tryck **Spara tider (alla dagar)**.

Rutan överst visar de tider som gäller just nu, dag för dag.

**Ta bort begränsningen** låter kontot logga in när som helst igen.

Bra att veta:

- Den som redan är inloggad när tiden går ut **loggas inte ut automatiskt** – men kan inte logga in igen.
- Windows lagrar tiderna i UTC. Vid byte mellan sommar- och vintertid förskjuts de en timme. **Tryck "Spara tider" igen efter tidsomställningen.**
- Samma tider gäller alla veckodagar. Vill du ha olika tider olika dagar går det att sätta med `net user <konto> /times:...` i en administratörsterminal; AppLimit visar sedan resultatet korrekt.

---

## Flik 2: Programgränser och pauser

Här bestämmer du hur länge olika program får användas per dag och om det ska bli tvingade pauser.

### Total tid per dag (alla program tillsammans)

Vill du att barnet får t.ex. **3 timmar sammanlagt** – inte 3 timmar per spel – ställer du in det i fältet **Total tid per dag, alla program tillsammans**:

1. Ställ in **3 tim 0 min**.
2. Lämna kolumnen **Egen gräns (min/dag)** tom för programmen som ska dela på tiden.
3. Tryck **Spara programgränser**.

Så fungerar totaltiden:

- Tiden räknas när **minst ett** av programmen i listan är igång. Kör barnet två spel samtidigt räknas tiden bara en gång.
- När totaltiden är slut stängs **alla** program i listan, och de går inte att starta igen förrän nästa dag.
- Barnet får en varning innan totaltiden tar slut (se *Varna så här många minuter innan*).
- **0 tim 0 min** = ingen totalgräns. Då gäller bara programmens egna gränser.

Du kan kombinera: t.ex. 3 timmar totalt, men högst 60 minuter Roblox. Skriv då `60` i *Egen gräns* för Roblox och lämna de andra tomma. Den gräns som tar slut först gäller.

### Lägg till ett program

**Enklast:** starta programmet/spelet på barnets konto, och tryck sedan **Lägg till från körande program...**. Markera programmet i listan (Ctrl+klick för flera) och tryck **OK**.

**Manuellt:** skriv direkt i en tom rad i tabellen.

| Kolumn | Betydelse |
|---|---|
| **På** | Bocka ur för att tillfälligt stänga av gränsen utan att ta bort den. |
| **Namn** | Valfritt namn som visas för barnet, t.ex. `Minecraft`. Måste vara unikt. |
| **Processnamn** | Programmets processnamn utan `.exe`. Flera kan anges med komma – de **delar då på samma tid**, t.ex. `javaw, Minecraft.Windows`. |
| **Egen gräns (min/dag)** | Hur många minuter per dag just det här programmet får vara igång. **Tom** = ingen egen gräns, programmet räknas bara mot den totala tiden. `0` = programmet får inte köras alls. |
| **Paus efter (min)** | Efter så här lång sammanhängande tid stängs programmet för paus. `0` = ingen paus. |
| **Pausens längd (min)** | Hur länge pausen varar. `0` = ingen paus. |

Tryck **Spara programgränser** när du är klar. Ändringarna börjar gälla inom 10 sekunder.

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

**Varna så här många minuter innan** (standard 5) styr när barnet får ett meddelande på skärmen om att tiden eller pausen närmar sig. `0` stänger av varningarna.

Barnet får också meddelanden när programmet stängs, med information om när det kan startas igen.

---

## Flik 3: Status idag

Visar för varje program: använd tid, gräns, kvarvarande tid och paus. Om en total tid är inställd visas den överst som **Alla program (totalt)**. *Kvar* för ett program är det som tar slut först av dess egen gräns och den totala tiden. Listan uppdateras var 5:e sekund.

Markera ett program (eller raden **Alla program (totalt)**) och använd knapparna:

| Knapp | Vad den gör |
|---|---|
| **+15 min** / **+30 min** | Ger extra tid. Gäller **bara idag**. Markera totalraden för att ge extra tid till alla program på en gång. |
| **Nollställ markerad** | Sätter dagens använda tid till 0. |
| **Avbryt paus** | Avslutar en pågående paus direkt. |
| **Visa logg** | Visar loggen, senaste händelsen först. |

All förbrukning nollställs automatiskt vid midnatt.

---

## Flik 4: Lösenord och webbåtkomst

### Byt adminlösenord

Skriv det nuvarande lösenordet och det nya två gånger (minst 8 tecken), och tryck **Byt lösenord**. Alla som är inloggade på webbsidan loggas ut. Du själv förblir inloggad i fönstret.

### Webbåtkomst

Med webbåtkomst kan du göra allt ovan från en annan dator eller mobil på samma nätverk: byta kontotyp, ställa in inloggningstider och programgränser, ge extra tid och läsa loggen. Du loggar in med samma adminlösenord. Webbåtkomsten är avstängd tills du slår på den.

Att slå på och av webbåtkomsten, och att byta lösenord, går bara att göra i fönstret på datorn – inte via webben.

### Slå på webbåtkomst

1. Låt porten vara **8443**, om du inte vet att något annat program använder den.
2. Tryck **Slå på webbåtkomst**.
3. Rutan visar adresserna, t.ex. `https://192.168.1.20:8443/`. Öppna en av dem i webbläsaren på den andra datorn eller mobilen och logga in med adminlösenordet.

Första gången varnar webbläsaren för att anslutningen *inte är privat*. Det är väntat: AppLimit skapar ett eget certifikat så att trafiken är krypterad, men det är inte utfärdat av en känd utgivare. Välj **Avancerat** och fortsätt till sidan.

> Tips: Spara adressen som bokmärke. Om datorns IP-adress ändras (t.ex. efter en omstart av routern) visar fliken den nya adressen. Adressen med datorns namn brukar fungera även då.

### Säkerhet

- Allt skyddas med adminlösenordet. Det sparas inte i klartext utan som en hash (PBKDF2) i `C:\ProgramData\AppLimit\webb.json`, som bara administratörer och tjänsten kan läsa.
- Inställningsfönstret pratar med tjänsten på `http://127.0.0.1:48443/`, som bara går att nå från datorn själv. Andra webbplatser i webbläsaren kan inte skicka ändringar dit.
- Trafiken på nätverket går över **HTTPS**, så lösenordet kan inte läsas av andra på nätverket.
- Brandväggen släpper bara in datorer på **samma nätverk**, och bara när nätverket är inställt som **Privat** i Windows. Om fliken säger att nätverket är *Offentligt* ändrar du det under **Inställningar > Nätverk och Internet** (gör det bara för ditt eget hemnätverk).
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

Knappen uppe till höger växlar det valda kontot mellan **standardkonto** och **administratör**.

- Barnets konto bör vara **standardkonto**. En administratör kan själv stänga av AppLimit.
- AppLimit vägrar göra om det sista aktiva administratörskontot till standardkonto, så att ingen låses ute.
- Ändringen gäller från nästa inloggning.

---

## "Min tid" – för barnet

Genvägen **Min tid** finns på alla användares skrivbord och kräver ingen administratör. Den visar:

- hur länge kontot får vara inloggat idag,
- hur mycket som är kvar av den totala tiden (om en sådan är inställd),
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

Sidan uppdateras av sig själv var 10:e sekund. Bevakningen skriver om den hela tiden till `C:\ProgramData\AppLimitStatus\min-tid.html`, som alla konton får läsa men inte ändra. Den fungerar även när webbåtkomsten är avstängd och behöver inget lösenord. Om bevakningen har stannat står det *Bevakningen verkar inte vara igång just nu* längst ner.

Sidan finns bara på datorn själv. Du som förälder ser samma sak på fliken *Status idag* i webbåtkomsten.

---

## Filer och loggar

| Fil | Innehåll |
|---|---|
| `C:\ProgramData\AppLimit\config.json` | Inställningar (konto, gränser, total tid, varningstid) |
| `C:\ProgramData\AppLimit\forbrukning.json` | Dagens förbrukning (per program och totalt) och pauser |
| `C:\ProgramData\AppLimit\logg.txt` | Logg över stoppade program, ändringar och fel (rensas vid 1 MB) |
| `C:\ProgramData\AppLimit\webb.json` | Adminlösenordets hash, webbåtkomst på/av, port och certifikat |
| `C:\ProgramData\AppLimitStatus\min-tid.html` | "Min tid" som webbsida (alla kan läsa) |
| `C:\ProgramData\AppLimitStatus\status.json` | Status som "Min tid" läser |

Mappen `C:\ProgramData\AppLimit` kan bara läsas av administratörer och SYSTEM (tjänsten), så barnet kan inte ändra sina egna gränser. Alla ändringar går via tjänsten och kräver adminlösenordet.

---

## Begränsningar att känna till

- AppLimit begränsar **ett konto** åt gången.
- Tiden räknas när programmet **är igång**, även om det ligger minimerat.
- Gränserna gäller per **processnamn**. Ett omdöpt program eller en annan webbläsare räknas inte – bocka för alla vägar till samma sak.
- Webbplatser kan inte begränsas var för sig, bara hela webbläsaren.
- Den som har ett administratörskonto kan stänga av allt, och den som kan adminlösenordet kan ändra allt. Håll båda hemliga.
- Barnet kan inte stoppa tjänsten från ett standardkonto, men den som kan stänga av datorn och starta den i felsäkert läge, eller installera om Windows, kommer förstås runt allt.
