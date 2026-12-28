# AppLimit – föräldrakontroll med "Min tid"

AppLimit är ett litet PowerShell-program för föräldrakontroll på lokala Windows-konton. Allt finns i en enda fil, `AppLimit.ps1`, och kräver inga extra installationer.

## Funktioner

- **Inloggningstider** – vilka klockslag kontot får logga in.
- **Total tid per dag** – t.ex. 3 timmar sammanlagt för alla spel, oavsett vilket barnet väljer.
- **Tidsgräns per program och dag** – t.ex. högst 60 minuter Minecraft per dag (valfritt, går att kombinera med totaltiden).
- **Flera barn på samma dator** – varje konto har sina egna gränser, sin egen totaltid och sina egna pauser.
- **Tvingade pauser** – t.ex. 15 minuters paus efter en timmes spelande.
- **Spärrade webbplatser** – t.ex. youtube.com, med en egen lista för varje konto (Edge, Chrome och Firefox).
- **Familjefilter** – spärrar porr och sexsidor och slår på säker sökning, för de konton du väljer.
- **Varningar** på skärmen innan tiden eller pausen tar slut.
- **Extra tid** med en knapptryckning (+15 / +30 min, bara idag).
- **Kontotyp** – byt mellan standardkonto och administratör.
- **Min tid** – ett fönster och en webbsida där barnet själv ser datortid kvar, tid kvar per program och när nästa paus kommer (kräver inte administratör).
- **Webbåtkomst** – administrera allt från en annan dator eller mobil på hemnätverket, via webbläsaren (HTTPS).
- **Adminlösenord** – inställningarna öppnas med ett eget lösenord, från vilket konto som helst. Inget Windows-administratörskonto behövs för det dagliga.

## Kom igång

**Enklast:** ladda ner **[AppLimit-Setup.exe](https://github.com/adamhalvars/app-limit/releases/latest/download/AppLimit-Setup.exe)** från [Releases](https://github.com/adamhalvars/app-limit/releases), dubbelklicka på den, svara **Ja** när Windows frågar och välj ett adminlösenord. Filen är inte signerad ännu, så Windows varnar först – se [Installation](docs/INSTALLATION.md#enklast-installera-med-applimit-setupexe).

**Eller med skriptet direkt** (fungerar även med Smart App Control påslaget):

```powershell
Unblock-File .\AppLimit.ps1
powershell -ExecutionPolicy Bypass -File .\AppLimit.ps1
```

Svara **Ja** på frågan om att installera, logga in som administratör när Windows frågar och välj ett adminlösenord.

## Dokumentation

- 📦 [Installation](docs/INSTALLATION.md) – installera, uppdatera, avinstallera och felsöka
- ⚙️ [Administration](docs/ADMINISTRATION.md) – inloggningstider, programgränser, pauser, extra tid, "Min tid" och webbåtkomst

## Så fungerar det

AppLimit körs som en bakgrundstjänst: den schemalagda uppgiften **AppLimitTjanst**, som körs som SYSTEM och startar med datorn. En liten vakt startar två delar och startar om dem om de stannar:

- **Bevakningen** kontrollerar var 10:e sekund vilka program kontona med gränser kör. Den räknar tiden för varje konto för sig, skickar varningar och stänger program när tiden eller pausen är slut. Den ser också till att spärrade webbplatser ligger kvar i webbläsarnas inställningar.
- **Servern** tar emot ändringar från inställningsfönstret (på `127.0.0.1`, bara från datorn själv) och, om du slår på det, från webbåtkomsten på hemnätverket. Varje ändring kräver adminlösenordet.

Inställningsfönstret körs alltså som en vanlig användare och ber tjänsten göra ändringarna. Inställningarna sparas i `C:\ProgramData\AppLimit`, som bara administratörer och tjänsten kan läsa.

```
 Inställningsfönstret ──(adminlösenord)──┐
 (vilket konto som helst)                ▼
                              Tjänsten AppLimit (SYSTEM) ── bevakar program, ändrar konton
 Webbläsare på nätverket ──(HTTPS + adminlösenord)──┘
```

## Krav

- Windows 10 / 11
- Windows PowerShell 5.1 (ingår i Windows)
- Ett administratörskonto för föräldern (behövs bara vid installation och om du glömmer adminlösenordet) och ett lokalt standardkonto för varje barn

## Installeraren och nya versioner

`AppLimit-Setup.exe` byggs automatiskt av GitHub Actions ([release.yml](.github/workflows/release.yml)) från `AppLimit.ps1`, med skriptet [build/Bygg-Exe.ps1](build/Bygg-Exe.ps1):

1. Ändra `$Version` i `AppLimit.ps1`, t.ex. till `2.8`, skriv vad som är nytt i [docs/NYTT.md](docs/NYTT.md) och pusha.
2. Skapa taggen `v2.8` och pusha den: `git tag v2.8` och sedan `git push origin v2.8`.
3. GitHub bygger installeraren och publicerar releasen med filen inom några minuter. Finns releasen redan läggs filen in i den.

Den går också att bygga lokalt (ingen administratör behövs). Filen hamnar i `dist\`:

```powershell
powershell -ExecutionPolicy Bypass -File .\build\Bygg-Exe.ps1
```

## Kodsignering

Ansökan om gratis kodsignering för öppen källkod hos [SignPath Foundation](https://signpath.org) är på väg. När den är godkänd gäller:

*Gratis kodsignering tillhandahålls av [SignPath.io](https://about.signpath.io), certifikat av [SignPath Foundation](https://signpath.org).*

- **Bygge:** bara filer som GitHub Actions bygger från koden i det här repot signeras. Ingen fil byggs eller signeras på någons egen dator.
- **Ansvariga:** [@adamhalvars](https://github.com/adamhalvars) skriver och granskar koden och godkänner varje signerad release.
- **Integritet:** AppLimit skickar inga uppgifter till andra datorer eller tjänster, om du inte själv slår på familjefiltret. Då slår webbläsaren på barnets konto upp webbadresser hos [Cloudflare](https://developers.cloudflare.com/1.1.1.1/privacy/public-dns-resolver/), som kan se vilka webbplatser som besöks. Filtret är avstängt från början. Allt sparas på datorn i `C:\ProgramData\AppLimit`. Webbåtkomsten, som är avstängd tills du slår på den, går bara att nå från datorer på samma hemnätverk.

## Licens

[MIT](LICENSE) – fri att använda, ändra och dela. Programmet levereras i befintligt skick, utan garantier.
