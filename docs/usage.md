## Compatibility and recovery

Startup automatically checks storage. `check` repeats the reset check. Close Codex and its CLI before making changes. No exact desktop or CLI release is required. Routine cache and log cleanup checks its own paths. For reset, the tool checks the schemas of the Codex databases it finds. Unknown databases, SQLite sidecars or an unsupported schema block reset. Do not remove sidecars manually. Windows uses Node.js with `node:sqlite` and macOS/Linux use Python 3 with `sqlite3` for database verification. A restore requires a verified manifest and valid destination paths.

**1** previews the full reset with Codex open or closed. Press **Enter** to return without changes. Close Codex and its CLI and press **C** to recheck the files and review the backup options. If Codex is still running, you can retry in place. Type `RESET` to confirm deletion. The standalone `dry-run` command lists the files without offering to delete them.

**2** restores a backup. **3** opens selective cleanup. **R** refreshes the chart. The chart shows current usage. The preview estimates the space you could free. Estimates use logical sizes. Keeping the backup on the same drive typically frees almost nothing. Restore verifies files individually. An interruption can leave a partial restore. Keep the backup until recovery is complete.

The Windows `database` command offers a backup and trims old diagnostic logs in a staged copy of `logs_2.sqlite`. Chat and project databases stay intact.

## Download and run locally

[Download ZIP](https://github.com/ohmydevops/codex-cleaner/archive/refs/heads/main.zip), extract it and open a terminal in the extracted folder. Use your regular user account. You can also clone the repository.

```sh
git clone https://github.com/ohmydevops/codex-cleaner.git
cd codex-cleaner
```

**Windows** · Windows PowerShell 5.1 or PowerShell 7

```powershell
.\codex-cleaner.ps1
```

**macOS and Linux** · Bash 3.2+ and standard system utilities

```bash
bash codex-cleaner.sh
```

Selective cleanup starts with browser cache, code cache and desktop logs over 30 days old. Toggle groups with **1–4**, select all four with **A**, restore defaults with **D** or refresh with Enter. **T** changes the age, **V** pages through the plan and **C** starts manual cleanup. Close the app and CLI first. **Q** returns home.

**M** opens disk usage and storage paths. On Windows it also offers diagnostic log compaction. You can run `scan --top`, `paths`, `restore` and `reset` directly (PowerShell uses `-Top`).

| Task | PowerShell | Bash |
|---|---|---|
| Report only | `.\codex-cleaner.ps1 scan -Top` | `bash codex-cleaner.sh scan --top` |
| Preview 60+ days | `.\codex-cleaner.ps1 list -Days 60` | `bash codex-cleaner.sh list --days 60` |
| Preview with pasted images | `.\codex-cleaner.ps1 list -Clipboard` | `bash codex-cleaner.sh list --clipboard` |
| Interactive removal | `.\codex-cleaner.ps1 clean` | `bash codex-cleaner.sh clean` |
| Plain report | `.\codex-cleaner.ps1 scan -Plain` | `bash codex-cleaner.sh scan --plain` |

Redirecting the default menu yields a plain report. The scripts respect `NO_COLOR`. File lists can contain private paths and chat identifiers. Redact them before sharing.

## Routine cleanup

| Data | Behavior |
|---|---|
| Codex browser data | Only individual Chromium cache entries matching a 16-digit hex key and suffix `_0` or `_1` in recognized Cache_Data, js or wasm directories. Cookies, indexes, site storage and login data are excluded. |
| Desktop logs | Only matching `codex-desktop-*.log` files in the logs folder or its date hierarchy. |
| Pasted images | Manual opt-in via **4** or the clipboard flag. Only old `codex-clipboard-<UUID>.png` files in the temp folder. Known local filename matches are kept. Unreadable or compressed sessions block image cleanup. Other references can be missed. Save anything important first. |
| Everything else | Sessions, archived chats, databases, worktrees, settings, generated images, attachments, skills and runtimes have no deletion action. The tool never calls a cloud API. |

**Scheduled use** · Preview with `list` first. The optional `auto` command permanently removes eligible cache entries and logs **without confirmation**. It requires at least 30 days and rejects the clipboard flag. Use your own scheduler with an absolute path, for example `powershell.exe -NoProfile -File "C:\Tools\codex-cleaner.ps1" auto -Days 60` or `/bin/bash "$HOME/tools/codex-cleaner.sh" auto --days 60`. No task is installed automatically.

## Backup and local reset

- Manual cleanup and reset ask about backup first. Enter accepts the default **yes**. Free space must cover the selected bytes, 64 KiB per file and the larger of 5% or 64 MiB. If space is unknown or insufficient, the operation stops. `N` skips backup and its space check. The tool cannot undo unbacked changes. Working space for copying restored files or compacting SQLite can still be required. Confirm with `DELETE` for routine cleanup or `RESET` for local reset. Keep the app, CLI and related processes closed. Unattended `auto` has no prompts or backup.
- **Reset ignores age and selection.** It removes recognized local session files, archives, SQLite databases, app preferences, cache, logs, clipboard PNGs and recognized browser cache entries. Desktop and CLI can share these files. The sidebar can lose project references. OS keychain credentials and remote data are outside scope.
- **Sign-in** · Full reset deletes `auth.json` without a backup. Routine cleanup leaves it alone. Restore ignores this file in older backups, which may still contain credentials.
- **Full reset includes work files and final deliverables** inside `Documents/Codex/YYYY-MM-DD/<chat>/{work,outputs}`. It skips the chat containing the working directory or script. Git repositories, worktrees, skills, plugins, Codex image and attachment folders, installed tools and `config.toml` are excluded. This is a local state reset, not an uninstall. Custom storage settings can block it.
- A backup in `~/.codex-cleaner-backups` records each original file path and SHA-256 digest. It can contain private chats and sensitive files in **unencrypted** form. Keep it private. Files are copied and verified before removal. A backup on the same drive takes up space.
- **M → 3** lists backups. Choose one and type `RESTORE`. The tool verifies files, offers to back up conflicts and restores the recorded paths. Keep the same account and storage layout. This is a file restore, not an atomic rollback. New unrelated files remain. Temporary files, locks or version changes can affect results.

Each backup is a dated, uncompressed folder. Numbered copies such as `0.bin` map to original paths and SHA-256 digests in `manifest.json` on Windows or `manifest` on macOS and Linux. Keep these files together with `manifest.sha256`. Choose **2** on the home screen and select a backup. At the final prompt, **V** lists every path marked **Create** or **Replace** before you confirm with `RESTORE`.

## Coverage and limits

- The report covers selected local folders. It excludes the app installation, editor extensions, unrelated repositories and most system temp files. Windows uses logical file sizes. Unix summaries use disk blocks for directories and logical bytes for cleanup estimates. Free space can differ. The tool cannot cap chat growth.
- The scanner reads `CODEX_HOME` or `~/.codex`. Windows desktop locations are `%APPDATA%\Codex\web\Codex` and `%LOCALAPPDATA%\Codex\Logs`. macOS uses `~/Library/Application Support/Codex` and `~/Library/Logs/com.openai.codex`. Linux checks `$XDG_CONFIG_HOME/Codex` and `$XDG_STATE_HOME/codex/logs` with standard home defaults. Missing or differently named layouts may yield zero candidates.
- The age filter uses modification time and, on Windows, creation time too. Cleanup skips symbolic links, rechecks metadata and blocks when it detects Codex. Process detection is best effort. Keep Codex closed until cleanup finishes. Concurrent changes may cause partial cleanup.
- Run tests in a fresh shell with `powershell.exe -NoProfile -File tests/windows.ps1` or `bash tests/unix.sh`. Tests use generated files under `.fixtures/`. CI exercises synthetic layouts on all three platforms.

See [Codex local state](https://developers.openai.com/codex/config-advanced/), [logs and transcripts](https://developers.openai.com/codex/app/troubleshooting/) and [authentication](https://developers.openai.com/codex/auth/). Desktop paths can vary across releases.

Independent community project. Inspired by the storage reviews and maintenance workflows in [Codex Local Data Cleanup Tool](https://github.com/yeh2017/codex-local-data-cleanup-tool), [Keep Codex Fast](https://github.com/ccycv/keep-codex-fast) and [Codex Cleaner Skill](https://github.com/daniel-p-green/codex-cleaner).
