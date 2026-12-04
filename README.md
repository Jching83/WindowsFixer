<p align="center"><img src="assets/WindowsFixer-256.png" width="96" alt="WindowsFixer icon"></p>

# WindowsFixer

<p align="center">
  <a href="https://github.com/Jching83/WindowsFixer/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Jching83/WindowsFixer?label=release&color=2563eb"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/github/license/Jching83/WindowsFixer?color=2563eb"></a>
  <img alt="Windows 10 and 11" src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6">
  <img alt="PowerShell 5.1" src="https://img.shields.io/badge/PowerShell-5.1-5391FE">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-16a34a">
  <a href="https://github.com/Jching83/WindowsFixer/commits/main"><img alt="Last commit" src="https://img.shields.io/github/last-commit/Jching83/WindowsFixer?color=2563eb"></a>
</p>

A lightweight Windows 10/11 debloater with a simple GUI. It removes bloatware, cuts telemetry and ads, simplifies
Start and the taskbar, and makes every change undoable. It uses only what already ships with Windows (PowerShell
5.1, WPF and the .NET Framework), so there is nothing to install and nothing extra to download.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
    <img src="docs/screenshot-light.png" width="900" alt="WindowsFixer's Privacy and ads page: each tweak shows Recommended and Applied labels and an Undo button, with Presets, a restore-point option and Apply at the bottom.">
  </picture>
</p>

**Requirements:** Windows 10 (1809 or newer) or Windows 11, and an administrator account.

## Download and run

1. Go to [**Releases**](https://github.com/Jching83/WindowsFixer/releases/latest) and download **`WindowsFixer-vX.Y.Z.zip`** (not "Source code").
2. Right-click the ZIP, choose **Properties**, tick **Unblock** and click **OK**. Windows otherwise treats every
   file from the internet with suspicion.
3. Extract the ZIP anywhere, for example to `C:\Tools\WindowsFixer`. Backups and logs are saved in that folder, so
   keep it.
4. Double-click **`WindowsFixer.exe`** and choose **Yes** on the administrator prompt.
5. To add a desktop shortcut, click **Create desktop shortcut** on the Backups & tools page.

**"Windows protected your PC"?** `WindowsFixer.exe` is not code-signed, because signing certificates cost money
every year. If you skipped step 2, SmartScreen may warn you: click **More info > Run anyway**. If you'd rather not
run the exe at all, these options work just as well:

- Double-click **`WindowsFixer.cmd`** instead.
- Build the exe yourself from the source with the C# compiler that's built into Windows:

  ```
  powershell -ExecutionPolicy Bypass -File build\Build-Launcher.ps1
  ```

Each release lists the SHA-256 checksum of its ZIP, so you can check it with `Get-FileHash`.

## How to use

1. Click **Presets** and choose **Minimal**, **Recommended** or **Aggressive**.
2. Look through the pages and tick or untick anything you want.
3. Click **Apply**. A System Restore point is created first, then every setting is backed up before it changes.

Some taskbar, Start and Explorer changes show only after Explorer restarts; WindowsFixer offers to do that.
Service changes take effect after you restart the PC.

The window follows your Windows light or dark mode.

## Pages

| Page | What it does |
|---|---|
| **Apps** | Removes preinstalled bloat. Only apps that are actually installed are listed. Store, security, codecs, drivers' control panels, WSL and other system parts are protected: they are never shown and never removed. **Show all removable apps** also lists everything else you can remove. You can also uninstall OneDrive here, whether it's the classic program or the newer Store package. |
| **Privacy & ads** | Telemetry, advertising ID, activity history, feedback pop-ups, sponsored app installs, tips and nags, lock-screen ads, Copilot, and Recall / Click to Do (shown only on Copilot+ PCs). |
| **Simplify** | **Start:** no Bing web results and no promotions. **Taskbar:** search icon, no Task View or Widgets. **File Explorer:** file extensions, classic right-click menu and more. Windows 10 gets its own equivalents (News and interests, Cortana button). |
| **Background & services** | Before/after numbers (processes, services, memory, startup apps). Also stops Edge running in the background, turns off update sharing and Game DVR, and sets unneeded services to **Manual**. |
| **Startup apps** | Registry and Startup-folder entries, Store apps, and scheduled tasks that run when you sign in. Changes apply immediately and can be reversed. |
| **Disk cleanup** | Temp files, Windows Update downloads, the Delivery Optimization cache, crash dumps, the thumbnail and shader caches, the Recycle Bin and the DISM component cleanup. Each item shows its size before you clean. |
| **Backups & tools** | Undo any Apply run, find removed apps in the Store again, create a restore point, restart Explorer, create a desktop shortcut and reset the "before" numbers. |

### Per-item undo

Every applied tweak has a button on its row:

- **Undo** puts back exactly what was there before WindowsFixer changed it. If you applied it several times, you
  still get the original value back.
- **Reset to default** appears when there is no backup, for example when another tool made the change. It
  restores the Windows default.

### When Windows undoes your changes

Big Windows updates sometimes reinstall apps or switch settings back on. Each time WindowsFixer opens, it checks
everything you applied. If something was reverted, a banner offers **Re-apply** or **Ignore**.

### Presets and saved selections

- **Minimal:** only ads, nags and preinstalled games or junk.
- **Recommended:** everything marked Recommended. It's safe for almost everyone.
- **Aggressive:** Recommended, plus error reporting, Game DVR, background Store apps, Start tracking, Phone Link,
  Quick Assist and similar. It still includes nothing that breaks Windows.

You can also use **Presets > Save selection to a file** and load that file on another PC.

### New user accounts

Tick **Also for new user accounts** before applying. Per-user settings are then also written to the default user
profile, so accounts created later start clean too. Removed apps are already removed for new accounts when
**Remove for all users** is ticked.

## Safety design

- **Conservative defaults.** Anything that could cost you a feature is marked **Caution** or is not recommended.
  Examples are Get Help (it runs the troubleshooters), Phone Link, Print Spooler and Search indexing.
- **Services go to Manual, not Disabled.** The only service that gets disabled is DiagTrack (telemetry).
- **All-or-nothing tweaks.** If one part of a tweak fails, the parts already done are rolled back, so nothing is
  left half-applied.
- **Automatic backups.** Before each change, the old state is written to `backups\backup-*.json`.
- **System Restore point** before every Apply.
- **Protected settings stay protected.** Newer Windows builds use a driver (UCPD) to block scripts from changing a
  few settings, such as the Widgets policy. WindowsFixer does not work around that driver. It explains what
  happened and shows an **Open Settings** button so you can change the setting yourself.
- **Safe cleanup.** Only folder contents are deleted. Files changed in the last 24 hours are kept in the temp
  folders. Junctions and symlinks are unlinked, never followed.
- **Insider aware.** On Windows Insider builds, the diagnostic data tweak is not recommended.
- **Hidden when irrelevant.** Tweaks that don't exist on your Windows version or hardware are hidden.
- **Not undoable:** app removal (use **Find in Store**), the OneDrive uninstall and disk cleanup. All three are
  clearly labelled.

Things it deliberately does **not** do, because they break Windows or updates: remove Edge, the Store, Defender or
Windows Update, take ownership of system files, edit the hosts file, or bypass Windows' own protections.

## Files

```
WindowsFixer.cmd        launcher (asks for admin rights)
WindowsFixer.exe        launcher with icon (in the release ZIP; built by build\Build-Launcher.ps1, not in the repo)
VERSION                 version number used by the app, the exe and releases
WindowsFixer.ps1        the window
src\Catalog.ps1         apps, tweaks, presets and cleanup targets (plain data, easy to extend)
src\Engine.ps1          apply / test / undo / cleanup logic
assets\                 icon
build\Build-Launcher.ps1  rebuilds WindowsFixer.exe and the icon
tests\                  automated tests (Pester 3.4, ships with Windows)
backups\  logs\         created as you use it
state.json              what you applied (used to spot changes Windows undid)
metrics.json            the "before" numbers
```

### Adding a tweak

Add an entry to `$Script:Tweaks` in `src\Catalog.ps1`:

```powershell
@{ Id = 'my-tweak'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $false; Explorer = $true
   MinBuild = 22000                             # optional: hide on older Windows (also MaxBuild, Requires)
   SettingsUri = 'ms-settings:taskbar'          # optional: adds an "Open Settings" button
   Title = 'Short title'
   Desc  = 'What it does and any downside.'
   Ops   = @(
        Reg 'HKCU:\Software\...' 'ValueName' 0      # registry value (DWord by default)
        Svc 'ServiceName' 'Manual'                  # or 'Disabled' (also add it to $Script:ServiceDefaults)
        Tsk '\Microsoft\Windows\Folder\TaskName'    # scheduled task -> disabled
   ) }
```

Undo, reset, state detection, change detection and the GUI row are all generated automatically.
Run the tests afterwards. They check that every catalog entry is well formed.

## Command-line

```
powershell -ExecutionPolicy Bypass -File WindowsFixer.ps1 -DryRun        # log what would change, change nothing
powershell -ExecutionPolicy Bypass -File WindowsFixer.ps1 -NoElevate     # open without admin (preview only)
powershell -ExecutionPolicy Bypass -File WindowsFixer.ps1 -Theme Light   # or Dark; default follows Windows
powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1             # run the test suite
powershell -ExecutionPolicy Bypass -File build\Build-Launcher.ps1        # rebuild the exe and icon
powershell -ExecutionPolicy Bypass -File WindowsFixer.ps1 -Screenshot docs\screenshot-dark.png -Showcase -Scale 2 -Page Privacy -Theme Dark   # README image
```

## Releasing a new version

Commit your changes, then run one command. It needs the GitHub CLI (`gh`), signed in with push access.

```
powershell -ExecutionPolicy Bypass -File build\New-Release.ps1 -Version 1.1.0
```

It runs these steps in order:

1. Bumps `VERSION`, then commits.
2. Runs the tests, and stops if any fail.
3. Builds the exe.
4. Packages `dist\WindowsFixer-v1.1.0.zip`.
5. Writes release notes from the commit messages since the last release, with install steps and the SHA-256.
6. Pushes and creates the GitHub release.
7. Downloads the ZIP again to check the checksum.

Options:

- **`-DryRun`:** builds the ZIP and notes locally, but doesn't commit, push or publish anything.
- **`-Draft`:** publishes a draft that you review on GitHub first.
- **`-NotesFile notes.md`:** uses your own text for the "What's new" part.

## Contributing

Bug reports and new tweaks are welcome. Before you open a pull request:

- Add tweaks as data in `src\Catalog.ps1`. Prefer settings Windows officially supports (registry policies,
  Settings values) over hacks, and put any downside in the description.
- Mark anything that can cost a feature as `Risk = 'Caution'` and leave it out of the Recommended preset.
- Run `tests\Run-Tests.ps1` and check that all tests pass.
- Don't add anything that removes Edge, the Store, Defender or Windows Update, or that bypasses Windows' own
  protections.

## Disclaimer

WindowsFixer changes system settings. It creates a restore point and a backup before every change, and it has been
written to avoid anything that breaks Windows. Even so, it is provided as is, without warranty: use it at your own
risk. WindowsFixer is not affiliated with or endorsed by Microsoft. Windows is a trademark of Microsoft Corporation.

## License

[MIT](LICENSE)
