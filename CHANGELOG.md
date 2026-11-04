# Changelog

All notable changes to this project are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and [Semantic Versioning](https://semver.org/).
Italian version: [CHANGELOG.it.md](CHANGELOG.it.md).

## [1.1.0] - 2026-11-04

### Changed

- `src/Repair-EdgeIcon.ps1` rewritten in a more compact, readable form
  (593 → 374 lines) with the same behaviour: identical parameters, exit codes,
  validation rules and logging.
- Code, comment-based help and log lines are now in English (the repository is
  public); documentation is available in both English and Italian.
- `install.ps1`, `uninstall.ps1` and the test suite are in English too, and the
  test suite was condensed (274 → 236 lines, still 7/7 passing).
- `IconLocation` is written as `<msedge.exe>,0` without quotes, the same format
  Explorer uses and the one verified on the reference machine.
- Repository renamed to **EdgeIconFix** (`github.com/AndreaLama2412/EdgeIconFix`)
  and moved out of the editor workspace into a stable folder: the logon task is
  re-registered against the new path, so nothing points to a temporary directory.

### Added

- Bilingual documentation: `README.md` (EN) + `README.it.md` (IT),
  `docs/cause-analysis.md` (EN) + `docs/analisi-causa.md` (IT),
  `CHANGELOG.md` (EN) + `CHANGELOG.it.md` (IT).
- Credits section: the project was created to fix the author's own Edge taskbar
  icon, using Visual Studio Code + Cline + DeepSeek V4 Flash.

### Fixed / verified

- Confirmed on Windows 11 26H2 that the shell refresh (`SHChangeNotify` +
  `ie4uinit -show`) is enough: the classic icon appeared immediately, without
  restarting Explorer and without rebooting.
- Confirmed the logon run is idempotent: second execution reports
  `0 broken, 0 repaired`, exit code 0.

## [1.0.0] - 2026-11-04

### Added

- `src/Repair-EdgeIcon.ps1`: locates `msedge.exe`, scans the Edge shortcuts in the
  taskbar, Start menu and desktop, validates `IconLocation` (file exists and `.ico`
  header is sound) and repairs broken ones by setting `<msedge.exe>,0`.
- Rebuild of `TargetPath` when the stored executable no longer exists.
- Separate handling of Edge apps/PWAs (`msedge_proxy.exe`): reported, never modified.
- Shell refresh (`SHChangeNotify` + `ie4uinit.exe -show`), `-RestartExplorer` and
  `-ClearIconCache` as a last resort.
- Diagnose-only mode `-Check` with documented exit codes.
- Daily log in `%LOCALAPPDATA%\EdgeIconFix\logs` with 30-day retention.
- Self-registration as a logon scheduled task
  (`-RegisterStartup` / `-UnregisterStartup`, task name `EdgeTaskbarIconFix`).
- `install.ps1` and `uninstall.ps1` entry points.
- `tests/Test-RepairEdgeIcon.ps1`: 7 dependency-free automated tests.
- Documentation: `README.md` and `docs/analisi-causa.md` with the diagnosis and the
  evidence.

### Notes

- Verified on Windows 11 26H2 (build 26300) with Microsoft Edge 156.0.4314.58.
- Compatible with Windows PowerShell 5.1; no administrator rights required.
