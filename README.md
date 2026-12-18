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

The home screen shows your Codex Desktop and CLI versions, total usage, estimated savings and a breakdown by folder.

| Key | Action |
| --- | --- |
| **1** | **Dry run** · Try the same prompts, including `RESET`, even with Codex open. No files change and no backup is created. |
| **2** | **Full reset** · Close Codex and its CLI. Review the files, choose a backup and type `RESET` to apply the changes. |
| **3** | **Restore** · Select a backup. Use **V** to review paths. `RESTORE` overwrites matching files without another backup. |
| **4** | **My chats** · Browse local chats, archives, automations, projects and agent tasks. Press **S** to search, **V** to open a separate window for Persian and other languages, or **Enter** to go back. |
| **Q** | Quit |

> [!WARNING]
> **Move projects you want to keep out of the chat folders before resetting.** A full reset targets only local Codex data. Files in these folders can include your projects.
> A reset clears local chats, drafts, automation runs, cache, logs, pasted images and past chat files in `Documents\Codex\YYYY-MM-DD\<chat>\work` and `outputs`.
> A full reset deletes `auth.json` **without a backup**. You may need to sign in again. Restore skips old login files.

**Kept on reset** · Project names, paths, order and appearance, app preferences and database schemas.

If local automations exist, the tool shows their count and up to three random examples. **K** or **Enter** keeps all automations and their linked chats. **D** removes them. Both choices clear run history.

A local backup occupies space until you remove it. After a successful reset, check Codex and your scheduled tasks. If you no longer need the backup, delete only the dated folder shown at the end. **N** skips the backup and makes deletion permanent. `config.toml`, skills and cloud data stay intact.

[Backup details and advanced commands](docs/usage.md)
