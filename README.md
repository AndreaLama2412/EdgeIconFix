# Edge Taskbar Icon Fix

[![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-blue?logo=powershell&logoColor=white)](#requirements)
[![Windows 10 / 11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?logo=windows&logoColor=white)](#requirements)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**English** · [Italiano](README.it.md)

Restores the classic **Microsoft Edge** icon when Windows shows the generic
**blank-file** icon in the taskbar instead.

A dependency-free PowerShell script (PowerShell 5.1, Windows 10/11) that fixes the
actual cause — the broken `IconLocation` inside the pinned shortcut — instead of
clearing the icon cache, and that can install itself as a logon scheduled task so
the problem does not come back after an Edge update or a profile reset.

> Verified on a real machine: the pin pointed to a deleted `Edge Profile.ico`.
> After the repair the correct icon appeared **immediately**, without restarting
> Explorer and without touching the icon cache.

---

## The problem

The Edge button in the taskbar shows the blank-file icon (the one Windows uses for
files with no associated program) — both when Edge is closed and when it is running.
Everything else on the same machine is fine: the Start menu entry, the desktop
shortcut and the executable itself show the normal, coloured Edge icon.

## The real cause (verified, not assumed)

The advice found everywhere — *"it's the icon cache, delete `iconcache_*.db`"* —
is **not** the cause. This project was born from a diagnosis on a machine that had
the bug:

```
Microsoft Edge.lnk   (%APPDATA%\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar)
  TargetPath   : C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe   ✅ exists
  Arguments    : --profile-directory=Default
  IconLocation : C:\Users\<user>\AppData\Local\Microsoft\Edge\User Data\Default\Edge Profile.ico,0
                 ^^^ that file does not exist (any more)                          ❌
```

* A pinned taskbar button is just a `.lnk` file kept in
  `%APPDATA%\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar`.
* That shortcut does **not** use the executable icon: it points to a separate
  `.ico` file that Edge generates for the "profile" shortcut
  (`--profile-directory=...`) and later deletes (profile cleanup, reset,
  reinstall, profile migration).
* When the shell cannot resolve `IconLocation` it falls back to the generic
  blank-file icon. `msedge.exe` itself still contains a valid icon resource
  (`ExtractAssociatedIcon` returns the expected 32×32 image).
* The icon cache is consulted *after* `IconLocation` is resolved, so clearing it
  only re-primes the same wrong result: the broken pointer has to be fixed
  **inside the shortcut**.

Full diagnosis, commands and output: [docs/cause-analysis.md](docs/cause-analysis.md).

## What the script does

1. **Finds `msedge.exe`** through the `App Paths` registry keys and the standard
   install folders (`Program Files`, `Program Files (x86)`, `%LOCALAPPDATA%`,
   `EdgeCore`), so per-user installs are supported too.
2. **Scans the shortcuts** in:
   * `...\Quick Launch\User Pinned\TaskBar` (taskbar pins)
   * `...\Quick Launch\User Pinned\StartMenu`
   * user Start menu
   * user desktop
   * with `-IncludeSystemShortcuts`: all-users Start menu and public desktop
3. **Validates every `IconLocation`**: does the file exist, and is the `.ico`
   really a valid icon (header, image count, directory length)? Executables and
   DLLs are trusted.
4. **Repairs what is broken** by setting `IconLocation` to `<msedge.exe>,0`
   (the classic Edge icon, always present, survives updates) and rebuilds the
   `TargetPath` when the stored target no longer exists.
5. **Never touches Edge apps / PWAs** (`msedge_proxy.exe`): they need their own
   icon, so they are only reported in the log.
6. **Notifies the shell** (`SHChangeNotify` + `ie4uinit.exe -show`) so the new
   icon shows up right away; `-RestartExplorer` is available if a machine needs
   the heavier refresh.
7. **Does nothing when nothing is broken**: at logon it just validates and exits.

## Requirements

* Windows 10 or Windows 11
* Windows PowerShell 5.1 (already included in the system)
* No administrator rights for normal use (only `-IncludeSystemShortcuts`, which
  writes to `%ProgramData%` and `%PUBLIC%`, may require elevation)

## Install

```powershell
git clone https://github.com/AndreaLama2412/EdgeIconFix.git
cd EdgeIconFix
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

That registers the scheduled task `EdgeTaskbarIconFix` (logon trigger, 15 s delay,
hidden window, standard user) and prints its state. To repair now without waiting
for the next logon:

```powershell
# diagnose only, changes nothing (exit code 1 = something needs a repair)
powershell -ExecutionPolicy Bypass -File .\src\Repair-EdgeIcon.ps1 -Check

# repair
powershell -ExecutionPolicy Bypass -File .\src\Repair-EdgeIcon.ps1
```

## Usage

```powershell
.\src\Repair-EdgeIcon.ps1 [-Check] [-RestartExplorer] [-ClearIconCache]
                          [-IncludeSystemShortcuts] [-EdgePath <path>]
                          [-RegisterStartup | -UnregisterStartup]
                          [-Quiet] [-LogDirectory <path>] [-WhatIf]
```

| Parameter | Meaning |
|---|---|
| `-Check` | Diagnose only, nothing is written. Exit code 1 when a repair is needed. |
| `-RestartExplorer` | Restart Explorer after a repair (usually unnecessary). |
| `-ClearIconCache` | Delete `iconcache*.db` / `IconCache.db` and restart Explorer. Last resort. |
| `-IncludeSystemShortcuts` | Also scan all-users Start menu and public desktop. |
| `-EdgePath <path>` | Explicit `msedge.exe`. An invalid path is a hard error (exit 2). |
| `-RegisterStartup` | Register the logon scheduled task `EdgeTaskbarIconFix`. |
| `-UnregisterStartup` | Remove that scheduled task. |
| `-Quiet` | No console output; the log file is still written. |
| `-LogDirectory <path>` | Log folder (default `%LOCALAPPDATA%\EdgeIconFix\logs`). |
| `-WhatIf` | Dry run, same behaviour as `-Check`. |

### Exit codes

| Code | Meaning |
|---|---|
| `0` | Nothing to do, or everything repaired |
| `1` | Errors while writing, or `-Check` found shortcuts that need a repair |
| `2` | Fatal: Edge not found, invalid `-EdgePath`, conflicting switches |

## Why it is safe

* **Zero cost when nothing is broken**: healthy shortcuts are skipped and Explorer
  is left alone (the logon run is a no-op, verified: `0 broken, 0 repaired`, exit 0).
* **No admin rights**: the task runs as a standard user (`RunLevel Limited`) and
  only writes inside the user profile.
* **Only Edge shortcuts** are modified, and only when `IconLocation` is provably
  broken. Arguments such as `--profile-directory=Default` are preserved.
* **Nothing is created** outside `%LOCALAPPDATA%\EdgeIconFix\logs`.
* **Reversible**: `uninstall.ps1` removes the task; repaired shortcuts need no
  rollback because they become correct.

Check the task state:

```powershell
Get-ScheduledTask -TaskName EdgeTaskbarIconFix | Select-Object TaskName, State
Get-ScheduledTaskInfo -TaskName EdgeTaskbarIconFix | Select-Object LastRunTime, LastTaskResult
```

## Logs

One file per day in `%LOCALAPPDATA%\EdgeIconFix\logs\repair-YYYY-MM-DD.log`, the
last 30 days are kept. A real repair looks like this:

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

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

Removes the scheduled task. Shortcuts that were already repaired stay correct.

## Tests

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\Test-RepairEdgeIcon.ps1
```

No external dependency: each test builds fake `.lnk` files in a temporary folder and
runs the script with `-Path`, so the real shortcuts are never touched. Covered cases:
missing `.ico`, valid `.ico` (no change), corrupt `.ico`, stale target, PWA left
untouched, `-Check` mode, Edge not installed (exit 2). Current status: **7/7 passing**.

## FAQ

**Do I have to clear the icon cache?**
No. The cache is consulted *after* `IconLocation` is resolved: if the pointer is
broken, clearing the cache regenerates the very same blank icon. `-ClearIconCache`
exists only as a last resort.

**Why not recreate `Edge Profile.ico` instead of pointing to the executable?**
Because that file is owned (and deleted) by Edge itself. `msedge.exe,0` is stable,
shows the classic Edge icon and cannot break again.

**Does it work with a per-user or `EdgeCore` installation?**
Yes: `Resolve-EdgeExe` checks the `App Paths` registry keys and the standard folders
(`Program Files`, `Program Files (x86)`, `%LOCALAPPDATA%`, `EdgeCore`).

**Edge updates change the path?**
The `...\Edge\Application\msedge.exe` path is stable across updates, and the logon
run re-validates the target, rebuilding it if it disappeared.

**Can Edge recreate the broken shortcut?**
Yes, if you pin Edge again from the Start menu or if Edge regenerates the profile
shortcut. That is exactly why the task runs at every logon.

## Repository layout

```
EdgeIconFix/
├─ install.ps1                      registers the logon task
├─ uninstall.ps1                    removes the logon task
├─ src/Repair-EdgeIcon.ps1          the script
├─ tests/Test-RepairEdgeIcon.ps1    dependency-free test suite
├─ docs/cause-analysis.md           technical diagnosis with evidence (EN)
├─ docs/analisi-causa.md            technical diagnosis with evidence (IT)
├─ README.md / README.it.md         documentation (EN / IT)
├─ CHANGELOG.md / CHANGELOG.it.md
└─ LICENSE (MIT)
```

## Credits

This project was **not** a generic exercise: the author had this exact problem on
his own Windows 11 machine — a pinned Microsoft Edge shortcut showing the
blank-file icon in the taskbar — and the usual "clear the icon cache" advice never
fixed it.

The diagnosis and the code were made in that same setup:

* **Visual Studio Code** as editor and terminal
* **[Cline](https://cline.bot)** as AI coding agent inside VS Code
* **DeepSeek V4 Flash** as the model behind Cline

Everything in this repository — root cause analysis, script, tests, documentation —
comes from that session, then verified on the real machine.

## License

MIT — see [LICENSE](LICENSE).


