# Codex Cleaner

[راهنمای فارسی](README.fa.md)

Preview a local Codex reset on Windows. See what it would delete and how much space you could free, even while Codex is running.

![Example terminal dashboard](docs/preview.svg)

### Run in Windows PowerShell

Works with Windows PowerShell 5.1 and PowerShell 7. Uses the SQLite library included with Windows.

> [!WARNING]
> This command runs the latest [PowerShell script](codex-cleaner.ps1) from main. Review it first and save important files outside the chat folders.

```powershell
$s = curl.exe -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.ps1 | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($s)) }
```

### Preview, reset or restore

The preview opens automatically. **R** refreshes it. **Q** quits without making changes.

- **1 · Full reset** — Close Codex and its CLI first. Review the updated file count and choose whether to back up. Enter accepts the backup. Only typing `RESET` starts deletion.
- **2 · Restore backup** — Choose a backup, review the destination paths with **V** and type `RESTORE` to confirm.

> [!WARNING]
> A reset clears local chats, drafts, automation runs, cache, logs, pasted images and past chat files in `Documents\Codex\YYYY-MM-DD\<chat>\work` and `outputs`.
> A full reset deletes `auth.json` **without a backup**. You may need to sign in again. Restore skips old login files.

**Kept on reset** · Project names, paths, order and appearance, app preferences, automation definitions and database schemas. An automation linked to a deleted chat may need a new target.

A backup on the same drive usually frees almost no space. **N** skips the backup and makes deletion permanent. Git repositories, `config.toml`, skills and cloud data stay intact.

[Backup details and advanced commands](docs/usage.md)
