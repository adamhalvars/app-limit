# Installera AppLimit

Den här guiden visar hur du installerar AppLimit på en Windows-dator. Det tar ungefär fem minuter.

## Det här behöver du

- Windows 10 eller 11 (Home eller Pro)
- Ett **administratörskonto** för dig som förälder (med lösenord)
- Ett **lokalt standardkonto** för barnet
- Filen `AppLimit.ps1`

> **Viktigt:** Barnets konto måste vara ett *standardkonto*. En administratör kan själv ta bort alla begränsningar. Det går att ändra kontotypen inifrån AppLimit (se [ADMINISTRATION.md](ADMINISTRATION.md)).

## Steg 1 – Hämta filen

1. Ladda ner `AppLimit.ps1` från det här repot (knappen **Code → Download ZIP**, eller öppna filen och välj **Download raw file**).
2. Lägg filen någonstans där du hittar den, t.ex. i mappen **Hämtade filer** eller på skrivbordet.

## Steg 2 – Starta AppLimit första gången

1. Logga in på **ditt administratörskonto**.
2. Högerklicka på Start-knappen och välj **Terminal (administratör)** eller **Windows PowerShell (administratör)**.
3. Gå till mappen där filen ligger, till exempel:

   ```powershell
   cd $HOME\Downloads
   ```

4. Ta bort Windows spärr för nedladdade filer:

   ```powershell
   Unblock-File .\AppLimit.ps1
   ```

5. Starta programmet:

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\AppLimit.ps1
   ```

   Inställningsfönstret **AppLimit – föräldrakontroll** öppnas. Om du inte körde som administratör frågar Windows om behörighet – svara **Ja**.

## Steg 3 – Installera bevakningen

1. Välj barnets konto i listan **Konto som begränsas** högst upp.
2. Tryck på **Installera / uppdatera**.
3. Du får ett meddelande om att programbevakningen körs.

Raden **Programbevakning** högst upp ska nu visa **körs** i grönt.

### Det här händer vid installationen

| Vad | Var |
|---|---|
| Programmet kopieras | `C:\Program Files\AppLimit\AppLimit.ps1` |
| Inställningar, förbrukning och logg (bara admin kan läsa) | `C:\ProgramData\AppLimit\` |
| Status för "Min tid" (alla kan läsa) | `C:\ProgramData\AppLimitStatus\` |
| Schemalagd uppgift **AppLimit** som körs som SYSTEM och startar med datorn | Schemaläggaren |
| Genväg **AppLimit** (inställningar) | Ditt skrivbord |
| Genväg **Min tid** (visar kvarvarande tid) | Alla användares skrivbord |

När installationen är klar kan du ta bort den nedladdade filen. Från och med nu använder du genvägen **AppLimit** på skrivbordet.

## Steg 4 – Ställ in gränser

Fortsätt med [ADMINISTRATION.md](ADMINISTRATION.md) för att sätta inloggningstider, programgränser och pauser.

## Uppdatera till en ny version

1. Ladda ner den nya `AppLimit.ps1`.
2. Kör den på samma sätt som i steg 2.
3. Tryck **Installera / uppdatera**. Dina inställningar och dagens förbrukning sparas.

## Avinstallera

1. Öppna **AppLimit** från skrivbordet.
2. Tryck **Avinstallera** och bekräfta.

Det tar bort bevakningen, webbåtkomsten (uppgift, brandväggsregel och certifikat), alla programgränser, data och genvägar.
**Inloggningstider och kontotyp ändras inte** – ta bort inloggningsbegränsningen under fliken *Inloggningstider* först om du vill det.

## Felsökning

| Problem | Lösning |
|---|---|
| *"kan inte läsas in eftersom körning av skript är inaktiverad"* | Du glömde `-ExecutionPolicy Bypass`, eller `Unblock-File`. Kör kommandona i steg 2 igen. |
| Inget händer när jag dubbelklickar på `.ps1`-filen | Dubbelklick öppnar bara filen i Anteckningar. Använd kommandona i steg 2. |
| *Programbevakning: installerad men körs inte* | Tryck **Installera / uppdatera** igen, eller starta om datorn. |
| *Programbevakning: gammal version* | Tryck **Installera / uppdatera**. |
| "Min tid" säger *Bevakningen verkar inte vara igång* | Samma som ovan – bevakningen har stannat. |
| Webbsidan går inte att nå från den andra datorn | Kontrollera att fliken *Webbåtkomst* säger **på**, att båda enheterna är på samma nätverk och att nätverket är inställt som **Privat** i Windows. Prova adressen med IP-nummer i stället för datornamnet. |
| *Webbåtkomst: påslagen men körs inte* | Tryck **Starta om / byt port**. Kolla loggen. Om porten används av något annat, välj en annan port. |
| Jag har glömt lösenordet till webbsidan | Öppna AppLimit på datorn och spara ett nytt lösenord under fliken *Webbåtkomst*. |
| Antivirus varnar | Skriptet stänger andra program, vilket ibland flaggas. Läs koden och lägg till ett undantag för `C:\Program Files\AppLimit` om du litar på den. |
