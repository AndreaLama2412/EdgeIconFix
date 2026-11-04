# Changelog

Tutte le modifiche rilevanti a questo progetto vengono annotate in questo file.
Il formato segue [Keep a Changelog](https://keepachangelog.com/it/1.1.0/)
e il versionamento [Semantic Versioning](https://semver.org/lang/it/).
Versione inglese: [CHANGELOG.md](CHANGELOG.md).

## [1.1.0] - 2026-11-04

### Modificato

- `src/Repair-EdgeIcon.ps1` riscritto in forma piu' compatta e leggibile
  (da 593 a 374 righe) con lo stesso comportamento: parametri, codici di uscita,
  regole di validazione e log invariati.
- Codice, help e righe di log ora in inglese (la repo e' pubblica); la
  documentazione e' disponibile sia in inglese sia in italiano.
- `install.ps1`, `uninstall.ps1` e la suite di test in inglese, con la suite
  condensata (da 274 a 236 righe, sempre 7/7 superati).
- `IconLocation` scritto come `<msedge.exe>,0` senza virgolette, lo stesso formato
  usato da Esplora risorse e verificato sulla macchina di riferimento.
- Repository rinominata in **EdgeIconFix** (`github.com/AndreaLama2412/EdgeIconFix`)
  e spostata fuori dalla cartella di lavoro dell'editor in un percorso stabile:
  l'attivita' pianificata viene ri-registrata sul nuovo percorso, cosi' nulla punta
  piu' a una cartella temporanea.

### Aggiunto

- Documentazione bilingue: `README.md` (EN) + `README.it.md` (IT),
  `docs/cause-analysis.md` (EN) + `docs/analisi-causa.md` (IT),
  `CHANGELOG.md` (EN) + `CHANGELOG.it.md` (IT).
- Sezione crediti: il progetto e' nato per risolvere l'icona di Edge dell'autore,
  con Visual Studio Code + Cline + DeepSeek V4 Flash.

### Verificato

- Confermato su Windows 11 26H2 che il refresh della shell (`SHChangeNotify` +
  `ie4uinit -show`) basta: l'icona classica e' comparsa subito, senza riavviare
  Esplora risorse e senza riavviare il PC.
- Confermato che l'esecuzione al logon e' idempotente: la seconda esecuzione riporta
  `0 broken, 0 repaired`, exit code 0.

## [1.0.0] - 2026-11-04

### Aggiunto

- `src/Repair-EdgeIcon.ps1`: individua `msedge.exe`, analizza i collegamenti a Edge
  in barra delle applicazioni, menu Start e desktop, valida `IconLocation`
  (esistenza del file e header `.ico`) e ripara quelli rotti impostando
  `"<msedge.exe>",0`.
- Ricostruzione del `TargetPath` quando l'eseguibile di destinazione non esiste piu'.
- Gestione separata delle app/PWA (`msedge_proxy.exe`): segnalate, mai modificate.
- Refresh della shell (`SHChangeNotify` + `ie4uinit.exe -show`), opzione
  `-RestartExplorer` e `-ClearIconCache` come ultima spiaggia.
- Modalita' sola diagnosi `-Check` con codici di uscita documentati.
- Log giornaliero in `%LOCALAPPDATA%\EdgeIconFix\logs` con retention 30 giorni.
- Auto-registrazione come attivita' pianificata al logon
  (`-RegisterStartup` / `-UnregisterStartup`, nome task `EdgeTaskbarIconFix`).
- `install.ps1` e `uninstall.ps1` come entry point.
- `tests/Test-RepairEdgeIcon.ps1`: 7 test automatici senza dipendenze esterne.
- Documentazione: `README.md` e `docs/analisi-causa.md` con la diagnosi e le evidenze.

### Note

- Verificato su Windows 11 26H2 (build 26300) con Microsoft Edge 156.0.4314.58.
- Compatibile con Windows PowerShell 5.1; nessun privilegio di amministratore richiesto.
