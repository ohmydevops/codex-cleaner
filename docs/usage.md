## Compatibility and recovery

Close Codex and its CLI before changing files. On Windows the home screen shows a read-only storage estimate. Run `check` for full schema validation. Windows uses the system library `winsqlite3.dll` via C# embedded in the PowerShell script. PowerShell must allow `Add-Type`. No additional installation is needed. macOS/Linux use Python 3 with `sqlite3`. A restore requires a verified manifest and valid destination paths.

On Windows, **1** runs a rehearsal (`simulate`) with the same backup choice and typed `RESET` confirmation as **2**. The rehearsal only estimates the work. It skips live database checks when Codex is running and never checkpoints a WAL, writes a backup or edits a file. Close Codex and its CLI before **2** (real reset) or **3** (restore). **Q** quits. Standalone `dry-run` lists individual targets, while `dry-run -Interactive` prints the storage summary.

**4** opens **My chats** while Codex is running or closed. Choose a section with **1–5**, use **N** and **P** to change pages, and **S** to search that section. An empty search clears the filter. **Enter** returns to the menu. Run `chats -Plain` to print the local list. The tool combines session filenames, indexed names, local SQLite metadata and automation definitions. Chats with identical or missing names show a short ID. In the classic Windows console, My chats temporarily uses Courier New and Windows ICU to display Persian names when available. Leaving the list restores the previous font. Search and `chats -Plain` use the original text. If your terminal shows boxes for Persian or other scripts, press **V** to open the full list in `Out-GridView`. Projects appear once when Codex links a legacy ID to a single current project. Linked or unavailable sources can leave gaps. Cloud-only chats are outside this list.

The Windows home screen shows total usage and potential savings. The bars compare the reset categories. Total usage includes Codex home, browser data, desktop logs, local tools, runtimes, matching temporary images and eligible chat work and outputs. Existing backups are excluded. The estimate uses logical sizes and skips linked paths. Savings are an upper bound because some rows and the database structure remain. Keeping a backup on the same drive reduces the space freed.

Reset preserves automation definitions and schedules and removes run history. The review warns when a local `automation.toml` points to a chat file in the reset plan. A task that needs the deleted chat may stop running. Check the next scheduled run before discarding your backup.

Restore verifies files individually. An interruption can leave a partial restore. Keep the backup until recovery is complete.

### Windows database handling

- A `-wal` file may contain committed changes. The `-shm` file indexes those changes. Leave both in place. During verification the cleaner checks exclusive access, copies the main file and WAL to temporary storage and asks SQLite to rebuild the index. The menu preview skips the copy. A busy file, orphan, rollback journal or unknown schema stops changes.
- After confirmation, SQLite checkpoints the original WAL. A requested backup then includes a standalone database. Even without backup you need working space for staging. The cleaner clears rows in copies, compacts them and checks schema, row counts, integrity and foreign keys before replacing any database.
- Reset keeps project names, paths, order, appearance, preferences, automation definitions and migration history. It clears thread data, automation runs, logs and recognized history and draft keys in SQLite and both desktop JSON files. Automation targets pointing to removed chats may need updating. A future schema requires review.
- Each file is replaced separately. An interruption can leave a partial reset. Keep a backup. This is not a secure erase.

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

Routine cleanup remains available from the command line. It defaults to browser cache, code cache and desktop logs over 30 days old. Use `paths` to see storage locations, `scan` to see disk usage and `list` to review files. The temporary directory entry only covers Codex clipboard PNGs.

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
| Pasted images | Manual opt-in via the clipboard flag. Only old `codex-clipboard-<UUID>.png` files in the temp folder. Known local filename matches are kept. Unreadable or compressed sessions block image cleanup. Other references can be missed. Save anything important first. |
| Everything else | Sessions, archived chats, databases, worktrees, settings, generated images, attachments, skills and runtimes have no deletion action. The tool never calls a cloud API. |

**Scheduled use** · Preview with `list` first. The optional `auto` command permanently removes eligible cache entries and logs **without confirmation**. It requires at least 30 days and rejects the clipboard flag. Use your own scheduler with an absolute path, for example `powershell.exe -NoProfile -File "C:\Tools\codex-cleaner.ps1" auto -Days 60` or `/bin/bash "$HOME/tools/codex-cleaner.sh" auto --days 60`. No task is installed automatically.

## Backup and local reset

- Manual cleanup and reset ask about backup first. Enter accepts the default **yes**. Free space must cover the selected bytes, 64 KiB per file and the larger of 5% or 64 MiB. If space is unknown or insufficient, the operation stops. `N` skips backup and its space check. The tool cannot undo unbacked changes. Working space for copying restored files or compacting SQLite can still be required. Confirm with `DELETE` for routine cleanup or `RESET` for local reset. Keep the app, CLI and related processes closed. Unattended `auto` has no prompts or backup.
- **Reset includes files of all ages.** It removes recognized local session files, archives, cache, logs, clipboard PNGs and recognized browser cache entries. Desktop and CLI can share these files. Windows preserves project definitions as described above. The Bash edition may remove database files and project references. OS keychain credentials and remote data are outside scope.
- **Sign-in** · Only a confirmed full reset removes the primary `auth.json`. Backup and restore always skip it. The tool leaves `auth.json.lock`, `auth.lock`, the installation ID (`installation_id`) and Windows sandbox capability IDs (`cap_sid`) in place and out of backups. Older backups are left unchanged and may still contain credentials. Filename filtering does not redact secrets in chats or other files.
- **Full reset includes work files and final deliverables** inside `Documents/Codex/YYYY-MM-DD/<chat>/{work,outputs}`. It skips the chat containing the working directory or script. Git repositories, worktrees, skills, plugins, Codex image and attachment folders, installed tools and `config.toml` are excluded. This is a local state reset, not an uninstall. Custom storage settings can block it.
- A backup in `~/.codex-cleaner-backups` records each original file path and SHA-256 digest. It can contain private chats and sensitive files in **unencrypted** form. Keep it private. Files are copied and verified before removal. A backup on the same drive takes up space.
- **3** on Windows (**2** in Bash) lists backups. Choose one and type `RESTORE`. The tool verifies files, offers to back up conflicts and restores the recorded paths. Keep the same account and storage layout. This is a file restore, not an atomic rollback. New unrelated files remain. Temporary files, locks or version changes can affect results.

On Windows, a successful operation that creates a backup displays its exact folder at the end. Once you have checked Codex and no longer need recovery, you can delete just that folder. Each backup is a dated, uncompressed folder. Numbered copies such as `0.bin` map to original paths and SHA-256 digests in `manifest.json` on Windows or `manifest` on macOS and Linux. Keep these files together with `manifest.sha256`. Choose **Restore** on the home screen and select a backup. At the final prompt, **V** lists every path marked **Create** or **Replace** before you confirm with `RESTORE`.

## Coverage and limits

- The report covers selected local folders. It excludes the app installation, editor extensions, unrelated repositories and most system temp files. Windows uses logical file sizes. Unix summaries use disk blocks for directories and logical bytes for cleanup estimates. Free space can differ. The tool cannot cap chat growth.
- The scanner reads `CODEX_HOME` or `~/.codex`. Windows desktop locations are `%APPDATA%\Codex\web\Codex` and `%LOCALAPPDATA%\Codex\Logs`. macOS uses `~/Library/Application Support/Codex` and `~/Library/Logs/com.openai.codex`. Linux checks `$XDG_CONFIG_HOME/Codex` and `$XDG_STATE_HOME/codex/logs` with standard home defaults. Missing or differently named layouts may yield zero candidates.
- The age filter uses modification time and, on Windows, creation time too. Cleanup skips symbolic links, rechecks metadata and blocks when it detects Codex. Process detection is best effort. Keep Codex closed until cleanup finishes. Concurrent changes may cause partial cleanup.
- Run `powershell.exe -NoProfile -File tests/database.ps1` and `powershell.exe -NoProfile -File tests/windows.ps1` in separate processes, or use `bash tests/unix.sh` on Unix. Tests use generated files under `.fixtures/`. CI exercises synthetic layouts on all three platforms.

See [Codex local state](https://developers.openai.com/codex/config-advanced/), [logs and transcripts](https://developers.openai.com/codex/app/troubleshooting/) and [authentication](https://developers.openai.com/codex/auth/). Desktop paths can vary across releases.

Independent community project. Inspired by the storage reviews and maintenance workflows in [Codex Local Data Cleanup Tool](https://github.com/yeh2017/codex-local-data-cleanup-tool), [Keep Codex Fast](https://github.com/ccycv/keep-codex-fast) and [Codex Cleaner Skill](https://github.com/daniel-p-green/codex-cleaner).
