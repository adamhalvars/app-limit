# AppLimit – föräldrakontroll med "Min tid"

AppLimit är ett litet PowerShell-program för föräldrakontroll på lokala Windows-konton. Allt finns i en enda fil, `AppLimit.ps1`, och kräver inga extra installationer.

## Funktioner

- **Inloggningstider** – vilka klockslag kontot får logga in.
- **Total tid per dag** – t.ex. 3 timmar sammanlagt för alla spel, oavsett vilket barnet väljer.
- **Tidsgräns per program och dag** – t.ex. högst 60 minuter Minecraft per dag (valfritt, går att kombinera med totaltiden).
- **Tvingade pauser** – t.ex. 15 minuters paus efter en timmes spelande.
- **Varningar** på skärmen innan tiden eller pausen tar slut.
- **Extra tid** med en knapptryckning (+15 / +30 min, bara idag).
- **Kontotyp** – byt mellan standardkonto och administratör.
- **Min tid** – ett fönster och en webbsida där barnet själv ser datortid kvar, tid kvar per program och när nästa paus kommer (kräver inte administratör).
- **Webbåtkomst** – administrera allt från en annan dator eller mobil på hemnätverket, via webbläsaren (HTTPS).
- **Adminlösenord** – inställningarna öppnas med ett eget lösenord, från vilket konto som helst. Inget Windows-administratörskonto behövs för det dagliga.

## Kom igång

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

- **Bevakningen** kontrollerar var 10:e sekund vilka program det begränsade kontot kör. Den räknar tiden, skickar varningar och stänger program när tiden eller pausen är slut.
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
- Ett administratörskonto för föräldern (behövs bara vid installation och om du glömmer adminlösenordet) och ett lokalt standardkonto för barnet
