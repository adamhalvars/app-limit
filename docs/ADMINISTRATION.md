# Administrera AppLimit

Den här guiden är för dig som förälder/administratör. Den förutsätter att AppLimit redan är installerat (se [INSTALLATION.md](INSTALLATION.md)).

## Öppna inställningarna

Dubbelklicka på genvägen **AppLimit** på ditt skrivbord. Om du inte är inloggad som administratör frågar Windows efter ett administratörslösenord.

Högst upp i fönstret finns:

- **Konto som begränsas** – vilket konto alla gränser gäller. AppLimit begränsar ett konto åt gången.
- **Kontotyp** – visar om kontot är administratör eller standardkonto, med en knapp för att byta.
- **Programbevakning** – visar om bakgrundsbevakningen körs (grönt = allt är bra).

Inställningarna är uppdelade i tre flikar.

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
| `C:\ProgramData\AppLimitStatus\status.json` | Status som "Min tid" läser |

Mappen `C:\ProgramData\AppLimit` kan bara läsas av administratörer och SYSTEM, så barnet kan inte ändra sina egna gränser.

---

## Begränsningar att känna till

- AppLimit begränsar **ett konto** åt gången.
- Tiden räknas när programmet **är igång**, även om det ligger minimerat.
- Gränserna gäller per **processnamn**. Ett omdöpt program eller en annan webbläsare räknas inte – bocka för alla vägar till samma sak.
- Webbplatser kan inte begränsas var för sig, bara hela webbläsaren.
- Den som har ett administratörskonto kan stänga av allt. Håll ditt lösenord hemligt.
