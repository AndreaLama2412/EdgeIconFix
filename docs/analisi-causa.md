# Analisi della causa

Diagnosi eseguita su una macchina con il difetto, prima di scrivere lo script.
Ambiente rilevato:

```
Windows 11 26H2 (build 26300)
Microsoft Edge 156.0.4314.58
Installato in: C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe
PowerShell 5.1
```

## 1. Sintomo

Sulla barra delle applicazioni il pulsante di Microsoft Edge mostra l'icona generica
di file. Menu Start, desktop e collegamento pubblico mostrano l'icona corretta.

## 2. Il collegamento pinnato

```powershell
$sh = New-Object -ComObject WScript.Shell
$sh.CreateShortcut("$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar\Microsoft Edge.lnk")
```

```
TargetPath       : C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe
Arguments        : --profile-directory=Default
WorkingDirectory : C:\Program Files (x86)\Microsoft\Edge\Application
IconLocation     : C:\Users\User\AppData\Local\Microsoft\Edge\User Data\Default\Edge Profile.ico,0
Description      : Esplora il Web
```

Il campo decisivo e' `IconLocation`: **non** punta all'eseguibile ma a un `.ico`
separato. Verifica del file:

```powershell
Test-Path "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Edge Profile.ico"
# False
```

Il file non esiste. La shell non ha modo di risolvere l'icona e usa quella generica.

## 3. L'eseguibile e' sano

```powershell
[System.Drawing.Icon]::ExtractAssociatedIcon('C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe')
# OK -> 32x32
```

Anche gli altri collegamenti Edge del sistema hanno `IconLocation = "msedge.exe",0`
e mostrano l'icona corretta:

| Collegamento | IconLocation | Esito |
|---|---|---|
| `%ProgramData%\...\Start Menu\Programs\Microsoft Edge.lnk` | `msedge.exe,0` | icona corretta |
| `%PUBLIC%\Desktop\Microsoft Edge.lnk` | `msedge.exe,0` | icona corretta |
| `%APPDATA%\...\User Pinned\TaskBar\Microsoft Edge.lnk` | `...\User Data\Default\Edge Profile.ico,0` | **icona bianca** |

Stessa installazione, stessa cache, stessa macchina: cambia solo il puntatore.
Questo esclude l'installazione e la cache come causa.

## 4. Perche' non e' la cache delle icone

* `%LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache_*.db` e
  `%LOCALAPPDATA%\IconCache.db` esistono e sono coerenti; i `iconcache_*.db` da 24 byte
  sono semplicemente dimensioni non usate (normale).
* La cache **indicizza il risultato della risoluzione** di `IconLocation`: se il file
  indicato non esiste, svuotare la cache fa solo rigenerare la stessa icona generica.
* Prova logica: gli altri collegamenti Edge vengono disegnati correttamente dalla
  **stessa** cache. Se la cache fosse corrotta, sarebbero rotti anche quelli.

## 5. Perche' il file sparisce

Il pinnato e' un collegamento "profilo" (`--profile-directory=Default`): Edge crea
`Edge Profile.ico` nella cartella del profilo e lo referenzia nel `.lnk`.
Il file puo' sparire per:

* pulizia/reset del profilo o del "profilo predefinito" di Edge;
* reinstallazione o migrazione del profilo;
* rimozione manuale della cartella del profilo;
* ripristino di un backup parziale di `User Data`.

Nota: la cartella `User Data\Default` esiste e contiene tutto il resto del profilo,
manca solo l'`.ico` -> il collegamento resta rotto in modo permanente.

## 6. Perche' la taskbar resta "bianca"

La barra delle applicazioni ricostruisce i pulsanti da
`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband` (blob binari
`Favorites`/`FavoritesResolve`) e dai `.lnk` in `User Pinned\TaskBar`.

Correggere il `.lnk` e' la soluzione durevole. **Verificato su questa macchina**
(Windows 11 26H2): dopo la riparazione e' bastato il refresh della shell
(`SHChangeNotify` + `ie4uinit.exe -show`) — l'icona classica e' comparsa subito, senza
riavviare Esplora risorse e senza riavviare Windows. Su sistemi piu' ostinati
l'opzione `-RestartExplorer` esegue il refresh completo; al logon successivo la
taskbar legge comunque il `.lnk` gia' corretto.

## 7. Scelta della riparazione

| Ipotesi | Valutazione |
|---|---|
| Rigenerare `Edge Profile.ico` | Fragile: Edge puo' cancellarlo di nuovo; inoltre il percorso dipende dal profilo |
| Impostare `IconLocation = "<msedge.exe>",0` | **Scelta**: icona classica di Edge, file sempre presente, percorso stabile tra gli aggiornamenti |
| Ripinnare Edge dalla taskbar | Manuale, non automatizzabile in modo affidabile (in Windows 11 i verbi `TaskbarPin`/`TaskbarUnpin` sono limitati) e non risolve il caso in cui Edge ricrei il collegamento rotto |
| Svuotare la cache icone | Inutile se il puntatore e' rotto (vedi punto 4) |

## 8. Caso separato: le app (PWA)

Su `%USERPROFILE%\Desktop` e' stato trovato un secondo collegamento rotto:

```
Tubi - Free Movies & TV.lnk
  TargetPath   : ...\msedge_proxy.exe  --app-id=...
  IconLocation : ...\Web Applications\_crx__fehabnkmajokachfhgpobflpljindncg\Tubi - Free Movies & TV.ico,0
  file icona   : inesistente
```

Per le PWA l'icona e' quella dell'app: ripuntarla a `msedge.exe` mostrerebbe
l'icona di Edge su un'app, quindi lo script **non** le modifica, le segnala soltanto.
Il rimedio corretto e' reinstallare l'app (o eliminare il collegamento residuo).

## 9. Riproduzione e verifica

```powershell
# diagnosi (nessuna modifica)
.\src\Repair-EdgeIcon.ps1 -Check

# riparazione (il refresh della shell basta per l'effetto immediato)
.\src\Repair-EdgeIcon.ps1

# solo se l'icona non si aggiorna: riavvio di Esplora risorse
.\src\Repair-EdgeIcon.ps1 -RestartExplorer

# verifica del .lnk
(New-Object -ComObject WScript.Shell).CreateShortcut(
    "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar\Microsoft Edge.lnk"
).IconLocation
# atteso: C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe,0
```

Esito rilevato: icona classica di Edge visibile nella barra delle applicazioni subito
dopo l'esecuzione, senza riavvio di Esplora risorse; l'esecuzione successiva (attivita'
pianificata `EdgeTaskbarIconFix`) riporta `0 broken, 0 repaired`, exit 0 — quindi
idempotente.

## 10. Strumenti

Diagnosi e implementazione sono state fatte in **Visual Studio Code** con
**[Cline](https://cline.bot)** (agente di coding AI dentro l'editor) e il modello
**DeepSeek V4 Flash**, sulla macchina dell'autore che aveva il difetto: nessun caso
riprodotto artificialmente, ma il problema reale da risolvere.
