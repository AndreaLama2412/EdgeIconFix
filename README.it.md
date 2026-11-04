# Edge Taskbar Icon Fix

[![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-blue?logo=powershell&logoColor=white)](#requisiti)
[![Windows 10 / 11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?logo=windows&logoColor=white)](#requisiti)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

[English](README.md) · **Italiano**

Ripristina l'icona classica di **Microsoft Edge** quando Windows mostra, al suo
posto, l'icona generica di **file bianco** nella barra delle applicazioni.

Script PowerShell senza dipendenze (PowerShell 5.1, Windows 10/11) che corregge la
**causa reale** — il puntatore `IconLocation` rotto dentro il collegamento pinnato —
invece di svuotare la cache delle icone, e che puo' registrarsi come attivita'
pianificata all'avvio di Windows perche' il problema non si ripresenti dopo un
aggiornamento di Edge o un reset del profilo.

> Verificato su una macchina reale: il pinnato puntava a un `Edge Profile.ico`
> cancellato. Dopo la riparazione l'icona corretta e' comparsa **subito**, senza
> riavviare Esplora risorse e senza toccare la cache delle icone.

---

## Il problema

Il pulsante di Edge nella barra delle applicazioni mostra l'icona "foglio bianco"
(quella dei file senza programma associato), sia da chiuso sia da aperto. Il resto
del sistema e' a posto: la voce del menu Start, il collegamento sul desktop e
l'eseguibile mostrano la normale icona colorata di Edge.

## La vera causa (verificata, non ipotizzata)

La spiegazione piu' diffusa — *"e' la cache delle icone, cancella `iconcache_*.db`"* —
**non** e' la causa. Il progetto nasce da una diagnosi fatta su una macchina che
aveva il difetto:

```
Microsoft Edge.lnk   (%APPDATA%\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar)
  TargetPath   : C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe   ✅ esiste
  Arguments    : --profile-directory=Default
  IconLocation : C:\Users\<utente>\AppData\Local\Microsoft\Edge\User Data\Default\Edge Profile.ico,0
                 ^^^ quel file non esiste piu'                                   ❌
```

* Un pulsante pinnato nella taskbar non e' altro che un file `.lnk` in
  `%APPDATA%\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar`.
* Quel collegamento **non** usa l'icona dell'eseguibile: punta a un file `.ico`
  separato che Edge genera per il collegamento "profilo"
  (`--profile-directory=...`) e che in seguito rimuove (pulizia del profilo, reset,
  reinstallazione, migrazione del profilo).
* Quando la shell non riesce a risolvere `IconLocation` ripiega sull'icona generica
  di file. `msedge.exe` ha invece la risorsa icona ancora valida
  (`ExtractAssociatedIcon` restituisce l'immagine 32×32 attesa).
* La cache delle icone viene consultata *dopo* la risoluzione di `IconLocation`:
  svuotarla rigenera lo stesso risultato sbagliato, perche' il puntatore rotto va
  corretto **dentro il collegamento**.

Diagnosi completa, comandi e output: [docs/analisi-causa.md](docs/analisi-causa.md).

## Cosa fa lo script

1. **Trova `msedge.exe`** tramite le chiavi di registro `App Paths` e le cartelle
   standard (`Program Files`, `Program Files (x86)`, `%LOCALAPPDATA%`, `EdgeCore`),
   quindi funziona anche con installazioni per-utente.
2. **Analizza i collegamenti** in:
   * `...\Quick Launch\User Pinned\TaskBar` (pinnati della barra delle applicazioni)
   * `...\Quick Launch\User Pinned\StartMenu`
   * menu Start dell'utente
   * desktop dell'utente
   * con `-IncludeSystemShortcuts`: anche menu Start di tutti gli utenti e desktop pubblico
3. **Valida ogni `IconLocation`**: il file esiste? e' davvero un `.ico` valido
   (firma, numero di immagini, lunghezza delle directory)? Gli eseguibili e le DLL
   vengono considerati affidabili.
4. **Ripara cio' che e' rotto** impostando `IconLocation = <msedge.exe>,0`
   (icona classica di Edge, sempre presente, sopravvive agli aggiornamenti) e
   ricostruisce il `TargetPath` quando il target salvato non esiste piu'.
5. **Non tocca mai app/PWA di Edge** (`msedge_proxy.exe`): hanno bisogno della loro
   icona, quindi vengono solo segnalate nel log.
6. **Notifica alla shell** il refresh (`SHChangeNotify` + `ie4uinit.exe -show`) cosi'
   l'icona nuova compare subito; `-RestartExplorer` resta disponibile per le
   macchine che hanno bisogno del refresh piu' pesante.
7. **Se non c'e' nulla da riparare non fa nulla**: al logon si limita a validare.

## Requisiti

* Windows 10 o Windows 11
* Windows PowerShell 5.1 (gia' presente nel sistema)
* Nessun privilegio di amministratore per l'uso normale (solo
  `-IncludeSystemShortcuts`, che scrive in `%ProgramData%` e `%PUBLIC%`, puo'
  richiederlo)

## Installazione

```powershell
git clone https://github.com/AndreaLama2412/EdgeIconFix.git
cd EdgeIconFix
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Registra l'attivita' pianificata `EdgeTaskbarIconFix` (trigger al logon, 15 secondi
di ritardo, finestra nascosta, utente standard) e ne stampa lo stato. Per riparare
subito, senza aspettare il prossimo avvio:

```powershell
# sola diagnosi, non modifica nulla (exit code 1 = c'e' qualcosa da riparare)
powershell -ExecutionPolicy Bypass -File .\src\Repair-EdgeIcon.ps1 -Check

# riparazione
powershell -ExecutionPolicy Bypass -File .\src\Repair-EdgeIcon.ps1
```

## Uso

```powershell
.\src\Repair-EdgeIcon.ps1 [-Check] [-RestartExplorer] [-ClearIconCache]
                          [-IncludeSystemShortcuts] [-EdgePath <percorso>]
                          [-RegisterStartup | -UnregisterStartup]
                          [-Quiet] [-LogDirectory <percorso>] [-WhatIf]
```

| Parametro | Significato |
|---|---|
| `-Check` | Solo diagnosi, non scrive nulla. Exit code 1 se serve una riparazione. |
| `-RestartExplorer` | Riavvia Esplora risorse dopo la riparazione (di solito non serve). |
| `-ClearIconCache` | Elimina `iconcache*.db` / `IconCache.db` e riavvia Esplora risorse. Ultima spiaggia. |
| `-IncludeSystemShortcuts` | Analizza anche menu Start di tutti gli utenti e desktop pubblico. |
| `-EdgePath <percorso>` | `msedge.exe` esplicito. Percorso non valido = errore netto (exit 2). |
| `-RegisterStartup` | Registra l'attivita' pianificata `EdgeTaskbarIconFix`. |
| `-UnregisterStartup` | Rimuove l'attivita' pianificata. |
| `-Quiet` | Nessun output a console; il log viene comunque scritto. |
| `-LogDirectory <percorso>` | Cartella dei log (default `%LOCALAPPDATA%\EdgeIconFix\logs`). |
| `-WhatIf` | Prova a vuoto, stesso comportamento di `-Check`. |

### Codici di uscita

| Codice | Significato |
|---|---|
| `0` | Niente da fare, oppure tutto riparato |
| `1` | Errori in scrittura, oppure `-Check` ha trovato collegamenti da riparare |
| `2` | Errore fatale: Edge non trovato, `-EdgePath` non valido, parametri in conflitto |

## Perche' e' sicuro

* **Costo zero quando non c'e' niente da riparare**: i collegamenti sani vengono
  saltati ed Esplora risorse non viene toccato (esecuzione al logon verificata:
  `0 broken, 0 repaired`, exit 0).
* **Nessun privilegio di amministratore**: l'attivita' gira come utente standard
  (`RunLevel Limited`) e scrive solo nel profilo dell'utente.
* **Modifica solo collegamenti di Edge**, e solo quando `IconLocation` e'
  dimostrabilmente rotto. Gli argomenti come `--profile-directory=Default` vengono
  preservati.
* **Non crea nulla** fuori da `%LOCALAPPDATA%\EdgeIconFix\logs`.
* **Reversibile**: `uninstall.ps1` rimuove l'attivita'; i collegamenti riparati non
  hanno bisogno di rollback perche' diventano corretti.

Verifica dello stato dell'attivita':

```powershell
Get-ScheduledTask -TaskName EdgeTaskbarIconFix | Select-Object TaskName, State
Get-ScheduledTaskInfo -TaskName EdgeTaskbarIconFix | Select-Object LastRunTime, LastTaskResult
```

## Log

Un file al giorno in `%LOCALAPPDATA%\EdgeIconFix\logs\repair-YYYY-MM-DD.log`, con gli
ultimi 30 giorni conservati. Una riparazione reale ha questo aspetto:

```
[INFO ] === Repair-EdgeIcon: start (user Andrea) ===
[INFO ] Edge: C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe (version 156.0.4314.58)
[INFO ] Scanning: ...\Quick Launch\User Pinned\TaskBar
[WARN ] broken Microsoft Edge.lnk -> icon file does not exist: ...\Edge Profile.ico
[OK   ] fix   Microsoft Edge.lnk -> icon = C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe,0
[INFO ] Summary: 1 broken, 1 repaired, 0 app shortcuts skipped, 0 errors.
[OK   ] Shell notified (SHChangeNotify + ie4uinit -show).
[INFO ] === Repair-EdgeIcon: end (exit 0) ===
```

## Disinstallazione

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

Rimuove l'attivita' pianificata. I collegamenti gia' riparati restano corretti.

## Test

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\Test-RepairEdgeIcon.ps1
```

Nessuna dipendenza esterna: ogni test crea collegamenti `.lnk` finti in una cartella
temporanea e invoca lo script con `-Path`, quindi i collegamenti reali non vengono
mai toccati. Casi coperti: `.ico` mancante, `.ico` valido (nessuna modifica), `.ico`
corrotto, target inesistente, PWA non toccata, modalita' `-Check`, Edge non
installato (exit 2). Stato attuale: **7/7 superati**.

## Domande frequenti

**Serve davvero cancellare la cache delle icone?**
No. La cache viene consultata *dopo* aver risolto `IconLocation`: se il puntatore e'
rotto, svuotarla rigenera la stessa icona bianca. `-ClearIconCache` esiste solo come
ultima spiaggia.

**Perche' non ricreare `Edge Profile.ico` invece di puntare all'eseguibile?**
Perche' quel file e' gestito (e cancellato) da Edge stesso: `msedge.exe,0` e' stabile,
mostra l'icona classica e non si rompe piu'.

**Funziona con installazione per-utente o in `EdgeCore`?**
Si': `Resolve-EdgeExe` controlla le chiavi `App Paths` del registro e le cartelle
standard (`Program Files`, `Program Files (x86)`, `%LOCALAPPDATA%`, `EdgeCore`).

**Gli aggiornamenti di Edge cambiano il percorso?**
Il percorso `...\Edge\Application\msedge.exe` e' stabile tra gli aggiornamenti, e
l'esecuzione al logon rivalida il target ricostruendolo se e' sparito.

**Edge puo' ricreare il collegamento rotto?**
Si', se si ripinna Edge dal menu Start o se Edge rigenera il collegamento profilo.
E' esattamente il motivo per cui l'attivita' gira a ogni logon.

## Struttura della repo

```
EdgeIconFix/
├─ install.ps1                      registra l'attivita' al logon
├─ uninstall.ps1                    rimuove l'attivita' al logon
├─ src/Repair-EdgeIcon.ps1          lo script
├─ tests/Test-RepairEdgeIcon.ps1    test automatici senza dipendenze
├─ docs/cause-analysis.md           diagnosi tecnica con evidenze (EN)
├─ docs/analisi-causa.md            diagnosi tecnica con evidenze (IT)
├─ README.md / README.it.md         documentazione (EN / IT)
├─ CHANGELOG.md / CHANGELOG.it.md
└─ LICENSE (MIT)
```

## Crediti

Questo progetto **non** e' un esercizio generico: l'autore aveva esattamente questo
problema sulla propria macchina Windows 11 — un collegamento di Microsoft Edge
pinnato che mostrava l'icona di file bianco nella barra delle applicazioni — e il
solito consiglio "svuota la cache delle icone" non lo risolveva mai.

La diagnosi e il codice sono stati prodotti in questo stesso setup:

* **Visual Studio Code** come editor e terminale
* **[Cline](https://cline.bot)** come agente di coding AI dentro VS Code
* **DeepSeek V4 Flash** come modello dietro Cline

Tutto il contenuto di questa repo — analisi della causa, script, test, documentazione —
viene da quella sessione, poi verificato sulla macchina reale.

## Licenza

MIT — vedi [LICENSE](LICENSE).


