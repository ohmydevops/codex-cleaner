# Codex Cleaner user guide

[Quick start](../README.md) · [فارسی](usage.fa.md)

[Run locally](#download-and-run-locally) · [Windows menu](#windows-menu) · [Full reset](#full-reset) · [Backup and restore](#backup-and-restore) · [Routine cleanup](#routine-cleanup) · [Compatibility](#compatibility)

## Download and run locally

[Download ZIP](https://github.com/ohmydevops/codex-cleaner/archive/refs/heads/main.zip), extract it and open a terminal in the extracted folder. Use your regular user account. You can also clone the repository.

```sh
git clone https://github.com/ohmydevops/codex-cleaner.git
cd codex-cleaner
```

### Windows

Use Windows PowerShell 5.1 or PowerShell 7.

```powershell
.\codex-cleaner.ps1
```

### macOS and Linux

Back up important files before a full reset.

Use Bash 3.2 or later, standard system utilities and Python 3 with `sqlite3`. Open a terminal in the [extracted folder](#download-and-run-locally).

```bash
bash codex-cleaner.sh
```

The Bash menu opens with a preview. Choose **1** to review a real reset, **2** to restore a backup, **R** to refresh or **Q** to quit. For a preview only, run `bash codex-cleaner.sh dry-run`. A full reset on macOS and Linux may remove database files and project references.

## Windows menu

The dashboard shows your Codex Desktop and CLI versions, disk usage by category and estimated savings. You can leave Codex open to preview a reset or browse chats.

| Key | Action | What happens |
| --- | --- | --- |
| **1** | Dry run | Rehearse a reset without changing files or creating a backup. |
| **2** | [Full reset](#full-reset) | Review files and backup options. Type `RESET` to apply changes. |
| **3** | [Restore](#backup-and-restore) | Select a backup and press **V** to review paths. `RESTORE` overwrites matching files. |
| **4** | [My chats](#my-chats) | Browse and search local chats, archives, automations, projects and agent tasks. |
| **I** | How does Codex store your data? | Follow a chat through files, attachments and SQLite tables. |
| **Q** | Quit | Exit Codex Cleaner. |

Close Codex and its CLI before **2** (real reset) or **3** (restore). The VS Code extension can also keep Codex running. If a process blocks either action, the Windows menu shows its PID and identifies the host app when possible. Close the listed apps or CLI sessions and press **R** to check again and resume the selected action with its usual confirmations. **Enter** returns to the menu and **Q** quits.

### How does Codex store your data?

Press **I** in either menu or run `./codex-cleaner.ps1 inside` on Windows or `bash codex-cleaner.sh inside` on macOS and Linux. The coffee example follows a two-turn CLI chat. Press Enter during typing to reveal the page immediately. On page two, **L** inspects the non-archived chat with the most indexed user messages, excluding subagents. Ties favor the most recently updated chat. The overview shows the chat title. Press **D** for storage details without the title, then **A** for all paths. The regular menu still runs its storage preview.

**Enter** advances, **P** goes back and **Q** exits the tour.

Page one compares a receipt with a sample menu link and saves the result. Page two traces both requests to the chat history, attachment records and output file. The [Codex App Server reference](https://developers.openai.com/codex/app-server/#turns) describes turns and image inputs. [Advanced configuration](https://developers.openai.com/codex/config-advanced/#config-and-state-locations) covers Codex home. The illustrated database tables and desktop folders are examples from a local installation and can change.

### Dry run

On Windows, **1** runs a rehearsal (`simulate`) with the same backup choice and typed `RESET` confirmation as **2**. The rehearsal only estimates the work. It skips live database checks when Codex is running and never checkpoints a WAL, writes a backup or edits a file. Standalone `dry-run` lists individual targets, while `dry-run -Interactive` prints the storage summary.

### My chats

**4** opens **My chats** while Codex is running or closed. Choose a section with **1–5**, use **N** and **P** to change pages, and **S** to search that section. An empty search clears the filter. **Enter** returns to the menu. Run `chats -Plain` to print the local list.

The tool combines session filenames, indexed names, local SQLite metadata and automation definitions. Chats with identical or missing names show a short ID.

In the classic Windows console, My chats temporarily uses Courier New and Windows ICU to display Persian names when available. Leaving the list restores the previous font. Search and `chats -Plain` use the original text. If your terminal shows boxes for Persian or other scripts, press **V** to open the full list in `Out-GridView`.

Projects appear once when Codex links a legacy ID to a single current project. Linked or unavailable sources can leave gaps. Cloud-only chats are outside this list.

### Storage estimates

The bars compare the reset categories. Total usage includes Codex home, browser data, desktop logs, local tools, runtimes, matching temporary images and eligible chat work and outputs. Existing backups are excluded. The estimate uses logical sizes and skips linked paths. Savings are an upper bound because some rows and the database structure remain. Keeping a backup on the same drive reduces the space freed.

## Full reset

On Windows, reset preserves the entire `.codex\memories` folder, including its Git history, and the separate `.codex\memories_1.sqlite` database and its sidecars. They count toward used space and are excluded from reset backups and deletion.

Reset recognizes plain and compressed chat files (`.jsonl` and `.jsonl.zst`) with a thread ID and an optional second rollout ID. Unrecognized ordinary files in `sessions`, `archived_sessions`, `cache`, `log` and `dictation-history` stay in place. Unknown databases, unsafe paths and unreadable folders in the reset scope still block changes.

Windows walks through storage, local data and automations, Git worktrees, backup and final confirmation. Run `./codex-cleaner.ps1 worktrees` to inspect only. Step 3 defaults to removing clean worktrees, including detached ones, when any locally cached remote branch contains the HEAD commit. No fetch runs. Press **Enter** for the DEFAULT column, **K** to keep all, or **A** then type `ALL` to include unpushed and dirty worktrees. KEEP* entries remain protected. Only typing `RESET` in a real reset applies changes. Git retains branches. All can force removal of dirty worktrees, losing local changes and untracked files. Detached commits may become unreachable. **Ignored files can be lost. Worktrees are excluded from backups.**

The inspector checks direct folders and one nested project level under `~/.codex/worktrees`. Locked and uncertain checkouts stay. Dangling flags include detached commits outside branches and tags, broken links, and stale registrations visible through a discovered repository. No pruning runs.

![Step 3 preview with default removal, keep all and remove all options](worktrees.svg)

> [!WARNING]
> Move projects and other important files out of chat folders first. A full reset deletes `auth.json` without a backup. You may need to sign in again.

Close Codex and its CLI, review the file list and choose whether to back up your data. Type `RESET` to confirm.

- **Reset includes files of all ages.** It removes recognized local session files, archives, cache, logs, clipboard PNGs and recognized browser cache entries. Desktop and CLI can share these files. Windows keeps project names, paths, order, appearance, app preferences and database schemas. It clears local drafts and history. The Bash edition may remove database files and project references. OS keychain credentials and remote data are outside scope.
- **Full reset includes work files and final deliverables** inside `Documents/Codex/YYYY-MM-DD/<chat>/{work,outputs}`. Reset removes subfolders that become empty after their reviewed files are deleted, including dependency folders such as `node_modules`. Protected files, links and new entries keep their enclosing folders in place. The `work` and `outputs` roots and pre-existing empty folders can remain. It skips the chat containing the working directory or script. Git repositories in chat folders, skills, plugins, Codex image and attachment folders, installed tools and `config.toml` (including MCP server settings) are excluded. Codex stays installed. Custom storage settings can block it.
- **Sign-in** · Only a confirmed full reset removes the primary `auth.json`. Backup and restore always skip it. The tool leaves `auth.json.lock`, `auth.lock`, the installation ID (`installation_id`) and Windows sandbox capability IDs (`cap_sid`) in place and out of backups. Older backups are left unchanged and may still contain credentials. Filename filtering does not redact secrets in chats or other files.

### Automations

When local automations exist, reset shows their count and up to three random examples with linked chat names where available.

- **K** or **Enter** keeps all definitions, schedules, linked session files, matching chat records and work folders identified by the chat working directory.
- **D** removes all local schedules, including paused and standalone tasks, and resets their chats.
- **Q** cancels.

On Windows, reset removes known local chat IDs from desktop search contexts, permission maps, output paths, workspace hints and local project migration lists. It keeps entries for retained automation chats. An old local search key can identify a chat even after its session is gone. Unknown IDs and unrecognized formats stay in place.

For desktop project migration, reset also checks `pendingThreadAssignmentIds` under the exact `local:<Codex home>` key. It leaves other homes and remote hosts alone. An ID left only in this list by an earlier reset cannot identify a deleted chat on its own.

Delete also removes the immediate folder of each deleted `automation.toml` if it is empty. Existing empty folders without a definition and folders with other files stay in place.

Both Keep and Delete clear run history. Keeping a task cannot recreate a chat lost in an earlier reset.

Windows simulation asks the same question. At the Windows automation prompt, press **V** to view the same examples in a separate window. Close it to return to the choice. In the classic console, the Persian font stays active until you choose. Standalone Windows dry-run assumes Keep. The Bash preview shows the maximum removal scope.

## Backup and restore

Manual cleanup and reset offer a backup before confirmation. Enter accepts the default **yes**. Free space must cover the selected bytes, 64 KiB per file and the larger of 5% or 64 MiB. If space is unknown or insufficient, the operation stops. `N` skips backup and its space check. The tool cannot undo unbacked changes. Working space for copying restored files or compacting SQLite can still be required. Confirm with `DELETE` for routine cleanup or `RESET` for local reset. Keep the app, CLI and related processes closed. Unattended `auto` has no prompts or backup.

Local backups in `~/.codex-cleaner-backups` are **unencrypted** and may contain private chats. Keep them private. New backups check file sizes and source metadata instead of hashing file contents. A same-size edit or corruption can go undetected. Older backups still use their original SHA-256 checks.

The Windows app prints the backup folder after a successful operation. Numbered copies like `0.bin` map to original paths and byte counts in `manifest.json` on Windows or `manifest` on macOS and Linux. Keep the entire folder together, including `manifest.sha256` for older backups. Check Codex and your scheduled tasks after a reset. When you no longer need the backup, delete only that dated folder.

### Restore a backup

**3** on Windows (**2** in Bash) lists backups. Review the overwrite count and press **V** for individual paths. **RESTORE overwrites matching files without creating another backup.** Unrelated files stay in place. Use the same account and storage layout. Only restore trusted backups.

Restore checks paths and sizes before copying. A failure during restore can leave some files replaced. Keep the backup until recovery is complete.

## Routine cleanup

Routine cleanup remains available from the command line. It defaults to browser cache, code cache and desktop logs over 30 days old. Use `paths` to see storage locations, `scan` to see disk usage and `list` to review files. The temporary directory entry only covers Codex clipboard PNGs.

| Task | PowerShell | Bash |
|---|---|---|
| Report only | `.\codex-cleaner.ps1 scan -Top` | `bash codex-cleaner.sh scan --top` |
| Preview 60+ days | `.\codex-cleaner.ps1 list -Days 60` | `bash codex-cleaner.sh list --days 60` |
| Preview with pasted images | `.\codex-cleaner.ps1 list -Clipboard` | `bash codex-cleaner.sh list --clipboard` |
| Interactive removal | `.\codex-cleaner.ps1 clean` | `bash codex-cleaner.sh clean` |
| Plain report | `.\codex-cleaner.ps1 scan -Plain` | `bash codex-cleaner.sh scan --plain` |

Redirecting the default menu yields a plain report. The scripts respect `NO_COLOR`. File lists can contain private paths and chat identifiers. Redact them before sharing.

| Data | Behavior |
|---|---|
| Codex browser data | Only individual Chromium cache entries matching a 16-digit hex key and suffix `_0` or `_1` in recognized Cache_Data, js or wasm directories. Cookies, indexes, site storage and login data are excluded. |
| Desktop logs | Only matching `codex-desktop-*.log` files in the logs folder or its date hierarchy. |
| Pasted images | Manual opt-in via the clipboard flag. Only old `codex-clipboard-<UUID>.png` files in the temp folder. Known local filename matches are kept. Unreadable or compressed sessions block image cleanup. Other references can be missed. Save anything important first. |
| Everything else | Sessions, archived chats, databases, worktrees, settings, generated images, attachments, skills and runtimes have no deletion action. The tool never calls a cloud API. |

**Scheduled use** · Preview with `list` first. The optional `auto` command permanently removes eligible cache entries and logs **without confirmation**. It requires at least 30 days and rejects the clipboard flag. Use your own scheduler with an absolute path, for example `powershell.exe -NoProfile -File "C:\Tools\codex-cleaner.ps1" auto -Days 60` or `/bin/bash "$HOME/tools/codex-cleaner.sh" auto --days 60`. No task is installed automatically.

## Compatibility

Close Codex and its CLI before changing files. On Windows the home screen shows a read-only storage estimate. Run `check` for full schema validation. Windows uses the system library `winsqlite3.dll` via C# embedded in the PowerShell script. PowerShell must allow `Add-Type`. No additional installation is needed. macOS/Linux use Python 3 with `sqlite3`. Restore checks the manifest and destination paths.

On macOS and Linux, `bash codex-cleaner.sh check` verifies temporary copies of the databases and WAL files. Allow space for the largest pair. Close Codex and its CLI before reset or restore. Only after you confirm `RESET` or `RESTORE` does SQLite merge committed WAL changes into the database and retire the WAL and SHM files. If you choose a backup, it captures the merged database. Never delete sidecars manually. Busy databases, unsupported schemas, orphan sidecars and changes since review stop the operation.

### Windows database handling

- A `-wal` file may contain committed changes. The `-shm` file indexes those changes. Leave both in place. During verification the cleaner checks exclusive access, copies the main file and WAL to temporary storage and asks SQLite to rebuild the index. The menu preview skips the copy. A busy file, orphan, rollback journal or unknown schema stops changes.
- After confirmation, SQLite checkpoints the original WAL. A requested backup then includes a standalone database. Even without backup you need working space for staging. The cleaner clears rows in copies, compacts them and checks schema, row counts, integrity and foreign keys before replacing any database.
- Windows reset keeps project names, paths, order, appearance, preferences and migration history. It clears unprotected thread data, automation runs, logs and recognized history and draft keys. A future schema requires review.
- Each file is replaced separately. An interruption can leave a partial reset. Keep a backup. Deleted data may still be recoverable.

The Windows `database` command offers a backup and trims old diagnostic logs in a staged copy of `logs_2.sqlite`. Chat and project databases stay intact.

## Coverage and limits

- The report covers selected local folders. It excludes the app installation, editor extensions, unrelated repositories and most system temp files. Windows uses logical file sizes. Unix summaries use disk blocks for directories and logical bytes for cleanup estimates. Free space can differ. The tool cannot cap chat growth.
- The scanner reads `CODEX_HOME` or `~/.codex`. Windows desktop locations are `%APPDATA%\Codex\web\Codex` and `%LOCALAPPDATA%\Codex\Logs`. macOS uses `~/Library/Application Support/Codex` and `~/Library/Logs/com.openai.codex`. Linux checks `$XDG_CONFIG_HOME/Codex` and `$XDG_STATE_HOME/codex/logs` with standard home defaults. Missing or differently named layouts may yield zero candidates.
- The age filter uses modification time and, on Windows, creation time too. Cleanup skips symbolic links, rechecks metadata and blocks when it detects Codex. Process detection is best effort. Keep Codex closed until cleanup finishes. Concurrent changes may cause partial cleanup.
- Run `powershell.exe -NoProfile -File tests/database.ps1` and `powershell.exe -NoProfile -File tests/windows.ps1` in separate processes, or use `bash tests/unix.sh` on Unix. Tests use generated files under `.fixtures/`. CI exercises synthetic layouts on all three platforms.

See [Codex local state](https://developers.openai.com/codex/config-advanced/), [logs and transcripts](https://developers.openai.com/codex/app/troubleshooting/) and [authentication](https://developers.openai.com/codex/auth/). Desktop paths can vary across releases.

Independent community project. Inspired by the storage reviews and maintenance workflows in [Codex Local Data Cleanup Tool](https://github.com/yeh2017/codex-local-data-cleanup-tool), [Keep Codex Fast](https://github.com/ccycv/keep-codex-fast) and [Codex Cleaner Skill](https://github.com/daniel-p-green/codex-cleaner).
