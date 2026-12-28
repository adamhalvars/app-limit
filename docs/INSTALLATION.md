# Installera AppLimit

Den här guiden visar hur du installerar AppLimit på en Windows-dator. Det tar ungefär fem minuter.

## Det här behöver du

- Windows 10 eller 11 (Home eller Pro)
- Ett **administratörskonto** för dig som förälder (med lösenord). Det behövs bara vid installationen, och om du glömmer adminlösenordet.
- Ett **lokalt standardkonto** för varje barn
- Installeraren `AppLimit-Setup.exe` (enklast), eller skriptet `AppLimit.ps1`

> **Viktigt:** Barnets konto måste vara ett *standardkonto*. En administratör kan själv ta bort alla begränsningar. Det går att ändra kontotypen inifrån AppLimit (se [ADMINISTRATION.md](ADMINISTRATION.md)).

## Enklast: installera med AppLimit-Setup.exe

1. Ladda ner **[AppLimit-Setup.exe](https://github.com/adamhalvars/app-limit/releases/latest/download/AppLimit-Setup.exe)** från repots [Releases](https://github.com/adamhalvars/app-limit/releases).
2. Dubbelklicka på filen.
3. Filen är inte signerad ännu, så Windows varnar: **"Windows skyddade datorn"**. Klicka **Mer info** och sedan **Kör ändå**.
4. Windows frågar om administratörsbehörighet. Svara **Ja**, eller logga in med ett administratörskonto.
5. Välj ett **adminlösenord** (minst 8 tecken) och skriv det två gånger.
6. När installationen är klar öppnas AppLimit. Logga in med adminlösenordet och fortsätt med [steg 4](#steg-4--ställ-in-gränser).

Installeraren gör samma sak som stegen nedan: den kopierar AppLimit till `C:\Program Files\AppLimit`, startar bakgrundstjänsten och skapar genvägarna. Är AppLimit redan installerat uppdateras det, och inställningar och lösenord sparas.

> **Smart App Control:** På datorer där Smart App Control är påslaget (Windows 11, *Inställningar > Sekretess och säkerhet > Windows-säkerhet > App- och webbläsarkontroll*) stoppas filen helt, eftersom den inte är signerad. Använd då skriptet i stället, med stegen nedan – det fungerar även med Smart App Control.

## Med skriptet: steg för steg

### Steg 1 – Hämta filen

1. Ladda ner `AppLimit.ps1` från det här repot (knappen **Code → Download ZIP**, eller öppna filen och välj **Download raw file**).
2. Lägg filen någonstans där du hittar den, t.ex. i mappen **Hämtade filer** eller på skrivbordet.

### Steg 2 – Starta AppLimit första gången

1. Logga in på valfritt konto (ditt administratörskonto går bra, men det behövs inte).
2. Högerklicka på Start-knappen och välj **Terminal** eller **Windows PowerShell**.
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

### Steg 3 – Installera tjänsten och välj adminlösenord

1. AppLimit frågar om du vill installera. Svara **Ja**.
2. Windows frågar efter behörighet. Svara **Ja**, eller logga in med ett administratörskonto om du sitter på ett standardkonto.
3. Välj ett **adminlösenord** (minst 8 tecken) och skriv det två gånger. Det är ett eget lösenord för AppLimit, inte ditt Windows-lösenord. Det används både i inställningsfönstret och för webbåtkomsten.
4. Du får ett meddelande om att tjänsten körs.
5. Logga in med adminlösenordet. Inställningsfönstret **AppLimit – föräldrakontroll** öppnas.

Inställningsfönstret öppnas i helskärm. Längst ner i sidomenyn till vänster ska det stå **AppLimit-tjänsten: körs** i grönt. Välj barnets konto i listan **Barnets konto** överst och fortsätt med steg 4.

> Kommer du från version 1 (med schemalagda uppgifter)? Då tas de gamla uppgifterna bort automatiskt, och lösenordet du valde för webbåtkomsten blir adminlösenordet. Var webbåtkomsten påslagen förblir den det.

#### Det här händer vid installationen

| Vad | Var |
|---|---|
| Programmet kopieras | `C:\Program Files\AppLimit\AppLimit.ps1` |
| Bakgrundstjänsten: schemalagda uppgiften **AppLimitTjanst**, som körs som SYSTEM, startar med datorn och kontrolleras var 5:e minut. Den startar bevakningen och servern och startar om dem om de stannar. Den fungerar även med Smart App Control påslaget. | Schemaläggaren (`taskschd.msc`) |
| Inställningar, adminlösenord (som hash), förbrukning och logg – bara admin och tjänsten kan läsa | `C:\ProgramData\AppLimit\` |
| Status för "Min tid" (alla kan läsa) | `C:\ProgramData\AppLimitStatus\` |
| Ikonerna (grön för inställningarna, orange för "Min tid") | `C:\Program Files\AppLimit\AppLimit.ico` och `MinTid.ico` |
| Genväg **AppLimit** (inställningar) | Ditt skrivbord och Start-menyn för alla användare |
| Genväg **Min tid** (visar kvarvarande tid) | Alla användares skrivbord |
| Genväg **Min tid (webbsida)** (samma sak i webbläsaren) | Alla användares skrivbord |

Genvägarna startar AppLimit utan något terminalfönster i bakgrunden.

När installationen är klar kan du ta bort den nedladdade filen. Från och med nu använder du genvägen **AppLimit**. Den fungerar från alla konton, även barnets: utan adminlösenordet kommer man inte längre än inloggningsrutan.

### Steg 4 – Ställ in gränser

Fortsätt med [ADMINISTRATION.md](ADMINISTRATION.md) för att sätta inloggningstider, programgränser och pauser.

## Uppdatera till en ny version

1. Ladda ner den nya `AppLimit.ps1`.
2. Kör den på samma sätt som i steg 2 och logga in med adminlösenordet. Längst ner i sidomenyn står det att den installerade versionen skiljer sig från filen.
3. Tryck **Installera / uppdatera** längst ner i sidomenyn och svara **Ja** när Windows frågar. Tjänsten stoppas, uppdateras och startas igen. Dina inställningar, ditt adminlösenord och dagens förbrukning sparas.

Från och med version 2.6 kan varje konto ha egna gränser. Gränserna du redan har ligger kvar på samma konto som förut. Går du tillbaka till version 2.5 eller äldre efter uppdateringen behöver du ställa in gränserna igen.

I version 2.6 går det också att spärra webbplatser. Saknar din 2.6 sidan *Webbplatser* installerade du den innan spärren fanns med. Kör då den nya installeraren igen, så läggs den till. **Töm listorna under *Webbplatser* innan du går tillbaka till en äldre version**, och låt barnet logga in en gång. Äldre versioner kan inte ta bort spärren.

Kommer du från version 1 svarar du i stället **Ja** på frågan om att installera direkt när du startar filen.

## Avinstallera

1. Öppna **AppLimit** och logga in.
2. Tryck **Avinstallera...** längst ner i sidomenyn, svara **Ja** när Windows frågar och bekräfta.

Det tar bort tjänsten, webbåtkomsten (brandväggsregel och certifikat), alla programgränser, spärrade webbplatser, data och genvägar.
**Inloggningstider och kontotyp ändras inte** – ta bort inloggningsbegränsningen på sidan *Inloggningstider* först om du vill det.

## Felsökning

| Problem | Lösning |
|---|---|
| *"kan inte läsas in eftersom körning av skript är inaktiverad"* | Du glömde `-ExecutionPolicy Bypass`, eller `Unblock-File`. Kör kommandona i steg 2 igen. |
| Inget händer när jag dubbelklickar på `.ps1`-filen | Dubbelklick öppnar bara filen i Anteckningar. Använd kommandona i steg 2. |
| *AppLimit-tjänsten: installerad men körs inte* | Vänta 5 minuter (uppgiften startar sig själv igen), starta om datorn eller tryck **Installera / uppdatera**. Du kan också köra uppgiften **AppLimitTjanst** i Schemaläggaren. |
| *Tjänsten körs, men bevakningen har inte svarat på en stund* | Vänta en halv minut – tjänsten startar om bevakningen själv. Hjälper det inte, kolla loggen och tryck **Installera / uppdatera**. |
| *Installerad version ..., den här filen är ...* | Tryck **Installera / uppdatera**. |
| *Får ingen kontakt med AppLimit-tjänsten* när fönstret öppnas | Tjänsten körs inte. AppLimit frågar om du vill installera om den – svara **Ja**. Annars: starta om datorn. |
| "Min tid" säger *Bevakningen verkar inte vara igång* | Samma som ovan – bevakningen har stannat. |
| Jag har glömt adminlösenordet | Klicka **Glömt lösenordet?** i inloggningsrutan. Windows frågar efter ett administratörskonto, sedan väljer du ett nytt adminlösenord. |
| *För många felaktiga försök* | Inloggningen är spärrad en stund (högst 15 minuter) efter fem fel i rad. Spärren på datorn och på webben räknas var för sig. |
| Webbsidan går inte att nå från den andra datorn | Kontrollera att sidan *Lösenord och webb* säger **Webbåtkomst: på**, att båda enheterna är på samma nätverk och att nätverket är inställt som **Privat** i Windows. Prova adressen med IP-nummer i stället för datornamnet. |
| *Webbåtkomst: påslagen men körs inte* | Raden visar orsaken. Oftast används porten av något annat – välj en annan port och tryck **Starta om / byt port**. |
| *Installationen misslyckades: ... Cannot start service AppLimit* | Version 2.0–2.2 försökte köra AppLimit som en äkta Windows-tjänst, vilket inte fungerar med **Smart App Control**. Ladda ner den senaste `AppLimit.ps1` och installera igen – den gamla tjänsten tas bort automatiskt. |
| Ett tomt svart terminalfönster syns bakom AppLimit | Du använder en genväg från en äldre version. Tryck **Installera / uppdatera** så skapas genvägarna om. (Startar du skriptet själv från en terminal blir den terminalen förstås kvar.) |
| Antivirus varnar | Skriptet stänger andra program, vilket ibland flaggas. Läs koden och lägg till ett undantag för `C:\Program Files\AppLimit` om du litar på den. |
