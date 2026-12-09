# Administrera AppLimit

Den här guiden är för dig som förälder/administratör. Den förutsätter att AppLimit redan är installerat (se [INSTALLATION.md](INSTALLATION.md)).

## Öppna inställningarna

Dubbelklicka på genvägen **AppLimit** på ditt skrivbord. Om du inte är inloggad som administratör frågar Windows efter ett administratörslösenord.

Högst upp i fönstret finns:

- **Konto som begränsas** – vilket konto alla gränser gäller. AppLimit begränsar ett konto åt gången.
- **Kontotyp** – visar om kontot är administratör eller standardkonto, med en knapp för att byta.
- **Programbevakning** – visar om bakgrundsbevakningen körs (grönt = allt är bra).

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

### Lägg till ett program

**Enklast:** starta programmet/spelet på barnets konto, och tryck sedan **Lägg till från körande program...**. Markera programmet i listan (Ctrl+klick för flera) och tryck **OK**.

**Manuellt:** skriv direkt i en tom rad i tabellen.

| Kolumn | Betydelse |
|---|---|
| **På** | Bocka ur för att tillfälligt stänga av gränsen utan att ta bort den. |
| **Namn** | Valfritt namn som visas för barnet, t.ex. `Minecraft`. Måste vara unikt. |
| **Processnamn** | Programmets processnamn utan `.exe`. Flera kan anges med komma – de **delar då på samma tid**, t.ex. `javaw, Minecraft.Windows`. |
| **Min/dag** | Hur många minuter per dag programmet får vara igång. |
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

Visar för varje program: använd tid, gräns, kvarvarande tid och paus. Listan uppdateras var 5:e sekund.

Markera ett program och använd knapparna:

| Knapp | Vad den gör |
|---|---|
| **+15 min** / **+30 min** | Ger extra tid. Gäller **bara idag**. |
| **Nollställ markerad** | Sätter dagens använda tid till 0. |
| **Avbryt paus** | Avslutar en pågående paus direkt. |
| **Visa logg** | Öppnar loggen i Anteckningar. |

All förbrukning nollställs automatiskt vid midnatt.

---

## Flik 4: Webbåtkomst

Med webbåtkomst kan du göra allt ovan från en annan dator eller mobil på samma nätverk: byta kontotyp, ställa in inloggningstider och programgränser, ge extra tid och läsa loggen. Webbåtkomsten är avstängd tills du slår på den.

### Slå på webbåtkomst

1. Se till att AppLimit är installerat (**Installera / uppdatera**).
2. Skriv ett lösenord (minst 8 tecken) i båda rutorna och tryck **Spara lösenord**. Det är ett eget lösenord bara för webbsidan, inte ditt Windows-lösenord.
3. Låt porten vara **8443**, om du inte vet att något annat program använder den.
4. Tryck **Slå på webbåtkomst**.
5. Rutan visar adresserna, t.ex. `https://192.168.1.20:8443/`. Öppna en av dem i webbläsaren på den andra datorn eller mobilen och logga in med lösenordet.

Första gången varnar webbläsaren för att anslutningen *inte är privat*. Det är väntat: AppLimit skapar ett eget certifikat så att trafiken är krypterad, men det är inte utfärdat av en känd utgivare. Välj **Avancerat** och fortsätt till sidan.

> Tips: Spara adressen som bokmärke. Om datorns IP-adress ändras (t.ex. efter en omstart av routern) visar fliken den nya adressen. Adressen med datorns namn brukar fungera även då.

### Säkerhet

- Sidan skyddas med lösenordet. Lösenordet sparas inte i klartext utan som en hash i `C:\ProgramData\AppLimit\webb.json`, som bara administratörer kan läsa.
- Trafiken går över **HTTPS**, så lösenordet kan inte läsas av andra på nätverket.
- Brandväggen släpper bara in datorer på **samma nätverk**, och bara när nätverket är inställt som **Privat** i Windows. Om fliken säger att nätverket är *Offentligt* ändrar du det under **Inställningar > Nätverk och Internet** (gör det bara för ditt eget hemnätverk).
- Efter fem felaktiga lösenord i rad spärras inloggningen en stund (1 minut, sedan längre och längre, högst 15 minuter).
- Du loggas ut automatiskt efter 8 timmar utan aktivitet.
- När du byter lösenord loggas alla som är inloggade på webbsidan ut.
- Inloggningar och felaktiga lösenord skrivs i loggen, märkta med `[webb]`.

> Viktigt: Den som kan logga in på webbsidan kan göra barnets konto till administratör. Välj ett lösenord som barnet inte kan gissa, och spara det inte i webbläsaren på en dator som barnet använder.

### Stäng av webbåtkomst

Tryck **Stäng av webbåtkomst**. Bakgrundsuppgiften, brandväggsregeln och certifikatbindningen tas bort. Lösenordet sparas, så du kan slå på webbåtkomsten igen senare. Vid **Avinstallera** tas allt bort.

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
- hur många minuter som är kvar för varje program,
- när nästa paus kommer eller när en pågående paus slutar.

Rader i **rött** = tiden är slut för idag. Rader i **orange** = paus pågår.

---

## Filer och loggar

| Fil | Innehåll |
|---|---|
| `C:\ProgramData\AppLimit\config.json` | Inställningar (konto, gränser, varningstid) |
| `C:\ProgramData\AppLimit\forbrukning.json` | Dagens förbrukning och pauser |
| `C:\ProgramData\AppLimit\logg.txt` | Logg över stoppade program, ändringar och fel (rensas vid 1 MB) |
| `C:\ProgramData\AppLimit\webb.json` | Webbåtkomst: lösenordshash, port och certifikat |
| `C:\ProgramData\AppLimitStatus\status.json` | Status som "Min tid" läser |

Mappen `C:\ProgramData\AppLimit` kan bara läsas av administratörer och SYSTEM, så barnet kan inte ändra sina egna gränser.

---

## Begränsningar att känna till

- AppLimit begränsar **ett konto** åt gången.
- Tiden räknas när programmet **är igång**, även om det ligger minimerat.
- Gränserna gäller per **processnamn**. Ett omdöpt program eller en annan webbläsare räknas inte – bocka för alla vägar till samma sak.
- Webbplatser kan inte begränsas var för sig, bara hela webbläsaren.
- Den som har ett administratörskonto kan stänga av allt. Håll ditt lösenord hemligt.
