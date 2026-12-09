# AppLimit – föräldrakontroll med "Min tid"

AppLimit är ett litet PowerShell-program för föräldrakontroll på lokala Windows-konton. Allt finns i en enda fil, `AppLimit.ps1`, och kräver inga extra installationer.

## Funktioner

- **Inloggningstider** – vilka klockslag kontot får logga in.
- **Tidsgräns per program och dag** – t.ex. 60 minuter Minecraft per dag.
- **Tvingade pauser** – t.ex. 15 minuters paus efter en timmes spelande.
- **Varningar** på skärmen innan tiden eller pausen tar slut.
- **Extra tid** med en knapptryckning (+15 / +30 min, bara idag).
- **Kontotyp** – byt mellan standardkonto och administratör.
- **Min tid** – ett fönster där barnet själv ser hur mycket tid som är kvar (kräver inte administratör).
- **Webbåtkomst** – administrera allt från en annan dator eller mobil på hemnätverket, via webbläsaren (HTTPS och eget lösenord).

## Kom igång

```powershell
Unblock-File .\AppLimit.ps1
powershell -ExecutionPolicy Bypass -File .\AppLimit.ps1
```

Tryck sedan **Installera / uppdatera**.

## Dokumentation

- 📦 [Installation](docs/INSTALLATION.md) – installera, uppdatera, avinstallera och felsöka
- ⚙️ [Administration](docs/ADMINISTRATION.md) – inloggningstider, programgränser, pauser, extra tid, "Min tid" och webbåtkomst

## Så fungerar det

En schemalagd uppgift körs som SYSTEM i bakgrunden och kontrollerar var 10:e sekund vilka program det begränsade kontot kör. Den räknar tiden, skickar varningar och stänger program när tiden eller pausen är slut. Inställningarna sparas i `C:\ProgramData\AppLimit`, som bara administratörer kan läsa.

## Krav

- Windows 10 / 11
- Windows PowerShell 5.1 (ingår i Windows)
- Ett administratörskonto för föräldern och ett lokalt standardkonto för barnet
