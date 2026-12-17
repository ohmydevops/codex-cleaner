# Codex Cleaner

[![Shell tests](https://github.com/ohmydevops/codex-cleaner/actions/workflows/test.yml/badge.svg)](https://github.com/ohmydevops/codex-cleaner/actions/workflows/test.yml) · [راهنمای فارسی](README.fa.md)

A local disk dashboard for Codex. Find large conversations, review old desktop cache files and logs, and choose what to clear. The scripts use PowerShell on Windows and Bash on macOS and Linux. They run offline without package installation.

```text
  CODEX  /  CLEANER                                          SCAN
  ----------------------------------------------------------------
  4.30 GB scanned    315 MB eligible    184 files    30d+
  ----------------------------------------------------------------
  CATEGORY                 RELATIVE SIZE         TOTAL     ELIGIBLE
  Active chats             ████████████████     2.00 GB    protected
  Desktop web              ██████████░░░░░░     1.20 GB       300 MB
  Archived chats           ███████░░░░░░░░░      800 MB    protected
  Pasted images            ██░░░░░░░░░░░░░░      250 MB    protected
  Desktop logs             █░░░░░░░░░░░░░░░       50 MB        15 MB
  ----------------------------------------------------------------
  [1] Refresh       [2] Largest chats     [3] Change age
  [4] Review files  [5] Clean manually    [Q] Quit
  [6] Pasted images: protected
```

*Illustrative data. Bars compare each category with the largest one.*

> [!WARNING]
> **Run at your own risk.** Deletions are permanent. Back up important files, inspect the source and review the exact paths before confirming. The optional `auto` command skips confirmation.

## Run directly with curl

These commands download and execute [a pinned revision](https://github.com/ohmydevops/codex-cleaner/tree/fa51f6f2db6f400c7cb5c375f6621843f025b27a) in memory. They open the interactive menu with a read-only scan. Review the script before running it. Use a regular terminal so the menu can read your keyboard.

**Windows · PowerShell**

```powershell
$code = curl.exe -fsSL "https://raw.githubusercontent.com/ohmydevops/codex-cleaner/fa51f6f2db6f400c7cb5c375f6621843f025b27a/codex-cleaner.ps1" | Out-String; if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($code)) }
```

**macOS / Linux · Bash**

```bash
code=$(curl -fsSL "https://raw.githubusercontent.com/ohmydevops/codex-cleaner/fa51f6f2db6f400c7cb5c375f6621843f025b27a/codex-cleaner.sh") && bash -c "$code"
```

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

The menu opens on a read-only scan. Press **2** to toggle the largest five sessions, **3** to change the age threshold, and **4** to review paths. Close Codex before cleanup. Option **5** rescans and prints the current plan. Type **DELETE** to permanently remove eligible files. Any other answer cancels. There is no undo.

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
| Desktop web | Only individual Chromium cache entries matching a 16-digit hex key and suffix `_0` or `_1` in recognized Cache_Data, js or wasm directories. Cookies, indexes, site storage and login data are excluded. |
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
