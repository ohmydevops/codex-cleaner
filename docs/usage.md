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

The menu opens on a read-only scan. Press **2** to toggle the largest five sessions, **3** to choose how old files must be for cleanup (10 means older than 10 days), and **4** to review paths. Close Codex before cleanup. Option **5** rescans and prints the current plan. Type **DELETE** to permanently remove eligible files. Any other answer cancels. There is no undo.

| Task | PowerShell | Bash |
|---|---|---|
| Report only | `.\codex-cleaner.ps1 scan -Top` | `bash codex-cleaner.sh scan --top` |
| Preview 60+ days | `.\codex-cleaner.ps1 list -Days 60` | `bash codex-cleaner.sh list --days 60` |
| Preview with pasted images | `.\codex-cleaner.ps1 list -Clipboard` | `bash codex-cleaner.sh list --clipboard` |
| Interactive removal | `.\codex-cleaner.ps1 clean` | `bash codex-cleaner.sh clean` |
| Plain report | `.\codex-cleaner.ps1 scan -Plain` | `bash codex-cleaner.sh scan --plain` |

Redirecting the default menu yields a plain report. The scripts respect `NO_COLOR`. File lists can contain private paths and chat identifiers. Redact them before sharing.

## What can change

| Data | Behavior |
|---|---|
| Codex browser data | Only individual Chromium cache entries matching a 16-digit hex key and suffix `_0` or `_1` in recognized Cache_Data, js or wasm directories. Cookies, indexes, site storage and login data are excluded. |
| Desktop logs | Only matching `codex-desktop-*.log` files in the logs folder or its date hierarchy. |
| Pasted images | Manual opt-in via **6** or the clipboard flag. Only old `codex-clipboard-<UUID>.png` files in the temp folder. Older conversations may still refer to these files. Save anything important first. |
| Everything else | Sessions, archived chats, databases, worktrees, settings, generated images, attachments, skills and runtimes have no deletion action. The tool never calls a cloud API. |

**Scheduled use** · Preview with `list` first. The optional `auto` command permanently removes eligible cache entries and logs **without confirmation**. It requires at least 30 days and rejects the clipboard flag. Use your own scheduler with an absolute path, for example `powershell.exe -NoProfile -File "C:\Tools\codex-cleaner.ps1" auto -Days 60` or `/bin/bash "$HOME/tools/codex-cleaner.sh" auto --days 60`. No task is installed automatically.

## Coverage and limits

- The report covers selected local folders. It excludes the app installation, editor extensions, unrelated repositories and most system temp files. Windows uses logical file sizes. Unix summaries use disk blocks for directories and logical bytes for cleanup estimates. Free space can differ. The tool cannot cap chat growth.
- The scanner reads `CODEX_HOME` or `~/.codex`. Windows desktop locations are `%APPDATA%\Codex\web\Codex` and `%LOCALAPPDATA%\Codex\Logs`. macOS uses `~/Library/Application Support/Codex` and `~/Library/Logs/Codex`. Linux checks `$XDG_CONFIG_HOME/Codex` and `$XDG_STATE_HOME/codex/logs` with standard home defaults. Missing or differently named layouts may yield zero candidates.
- The age filter uses modification time and, on Windows, creation time too. Cleanup skips symbolic links, rechecks metadata and blocks when it detects Codex. Process detection is best effort. Keep Codex closed until cleanup finishes. Concurrent changes may cause partial cleanup.
- Run tests in a fresh shell with `powershell.exe -NoProfile -File tests/windows.ps1` or `bash tests/unix.sh`. Tests use generated files under `.fixtures/`. CI exercises synthetic layouts on all three platforms.

Independent community project. Inspired by the storage reviews and maintenance workflows in [Codex Local Data Cleanup Tool](https://github.com/yeh2017/codex-local-data-cleanup-tool), [Keep Codex Fast](https://github.com/ccycv/keep-codex-fast) and [Codex Cleaner Skill](https://github.com/daniel-p-green/codex-cleaner).
