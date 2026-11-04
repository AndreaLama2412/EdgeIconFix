# Root cause analysis

Diagnosis performed on a machine that had the bug, before writing a single line of
the script. Detected environment:

```
Windows 11 26H2 (build 26300)
Microsoft Edge 156.0.4314.58
Installed in: C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe
PowerShell 5.1
```

## 1. Symptom

The Microsoft Edge button in the taskbar shows the generic file icon. The Start menu
entry, the desktop shortcut and the public shortcut show the correct icon.

## 2. The pinned shortcut

```powershell
$sh = New-Object -ComObject WScript.Shell
$sh.CreateShortcut("$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar\Microsoft Edge.lnk")
```

```
TargetPath       : C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe
Arguments        : --profile-directory=Default
WorkingDirectory : C:\Program Files (x86)\Microsoft\Edge\Application
IconLocation     : C:\Users\User\AppData\Local\Microsoft\Edge\User Data\Default\Edge Profile.ico,0
Description      : Browse the web
```

The decisive field is `IconLocation`: it does **not** point to the executable but to a
separate `.ico`. Checking the file:

```powershell
Test-Path "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Edge Profile.ico"
# False
```

The file does not exist, so the shell cannot resolve the icon and falls back to the
generic one.

## 3. The executable is healthy

```powershell
[System.Drawing.Icon]::ExtractAssociatedIcon('C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe')
# OK -> 32x32
```

The other Edge shortcuts on the same machine use `IconLocation = msedge.exe,0` and
show the correct icon:

| Shortcut | IconLocation | Result |
|---|---|---|
| `%ProgramData%\...\Start Menu\Programs\Microsoft Edge.lnk` | `msedge.exe,0` | correct icon |
| `%PUBLIC%\Desktop\Microsoft Edge.lnk` | `msedge.exe,0` | correct icon |
| `%APPDATA%\...\User Pinned\TaskBar\Microsoft Edge.lnk` | `...\User Data\Default\Edge Profile.ico,0` | **blank icon** |

Same installation, same cache, same machine: only the pointer differs. That rules out
both the installation and the cache as the cause.

## 4. Why it is not the icon cache

* `%LOCALAPPDATA%\Microsoft\Windows\Explorer\iconcache_*.db` and
  `%LOCALAPPDATA%\IconCache.db` exist and are consistent; the 24-byte
  `iconcache_*.db` files are just unused sizes (normal).
* The cache **indexes the result of resolving `IconLocation`**: if the referenced file
  is missing, clearing the cache only regenerates the same generic icon.
* Logical proof: the other Edge shortcuts are drawn correctly by the **same** cache. A
  corrupted cache would break those too.

## 5. Why the file disappears

The pin is a "profile" shortcut (`--profile-directory=Default`): Edge creates
`Edge Profile.ico` inside the profile folder and references it from the `.lnk`. The
file can disappear because of:

* profile cleanup/reset, including the Edge "default profile" reset;
* profile reinstall or migration;
* manual deletion of the profile folder;
* restore of a partial `User Data` backup.

Note: the `User Data\Default` folder still exists and holds the rest of the profile,
only the `.ico` is missing, so the shortcut stays permanently broken.

## 6. Why the taskbar stays blank

The taskbar rebuilds its buttons from
`HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband` (binary
`Favorites`/`FavoritesResolve` blobs) and from the `.lnk` files in
`User Pinned\TaskBar`.

Fixing the `.lnk` is the durable solution. **Verified on this machine**
(Windows 11 26H2): after the repair the shell refresh alone
(`SHChangeNotify` + `ie4uinit.exe -show`) was enough — the classic icon appeared
immediately, without restarting Explorer and without rebooting Windows. On more
stubborn systems `-RestartExplorer` performs the full refresh; at the next logon the
taskbar reads the already fixed `.lnk` anyway.

## 7. Choosing the repair

| Option | Evaluation |
|---|---|
| Regenerate `Edge Profile.ico` | Fragile: Edge may delete it again; the path also depends on the profile |
| Set `IconLocation = <msedge.exe>,0` | **Chosen**: classic Edge icon, file always present, path stable across updates |
| Re-pin Edge from the taskbar | Manual and hard to automate (Windows 11 restricts the `TaskbarPin`/`TaskbarUnpin` verbs) and it does not help when Edge recreates the broken shortcut |
| Clear the icon cache | Useless when the pointer is broken (see point 4) |

## 8. Separate case: apps (PWA)

A second broken shortcut was found on `%USERPROFILE%\Desktop`:

```
Tubi - Free Movies & TV.lnk
  TargetPath   : ...\msedge_proxy.exe  --app-id=...
  IconLocation : ...\Web Applications\_crx__fehabnkmajokachfhgpobflpljindncg\Tubi - Free Movies & TV.ico,0
  icon file    : missing
```

For PWAs the icon belongs to the app: pointing it at `msedge.exe` would show the Edge
icon on an app, so the script **never** touches those shortcuts, it only reports them.
The correct remedy is reinstalling the app (or deleting the leftover shortcut).

## 9. Reproduce and verify

```powershell
# diagnose (no changes)
.\src\Repair-EdgeIcon.ps1 -Check

# repair (the shell refresh is enough for an immediate effect)
.\src\Repair-EdgeIcon.ps1

# only if the icon does not refresh: restart Explorer
.\src\Repair-EdgeIcon.ps1 -RestartExplorer

# verify the .lnk
(New-Object -ComObject WScript.Shell).CreateShortcut(
    "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar\Microsoft Edge.lnk"
).IconLocation
# expected: C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe,0
```

Observed result: the classic Edge icon was visible in the taskbar right after the run,
without restarting Explorer; the following run (scheduled task `EdgeTaskbarIconFix`)
reports `0 broken, 0 repaired`, exit 0 — that is, idempotent.

## 10. Tooling

Diagnosis and implementation were done in **Visual Studio Code** with
**[Cline](https://cline.bot)** (AI coding agent inside the editor) and the
**DeepSeek V4 Flash** model, on the author's own machine affected by the bug: no
artificial reproduction, the real problem had to be solved.

