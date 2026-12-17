# Codex Cleaner

[راهنمای فارسی](README.fa.md)

Review old caches and logs, reset local Codex data or restore a backup. Git repositories, skills and `config.toml` stay in place.

![Example terminal dashboard](docs/preview.svg)

### Run with curl

> [!WARNING]
> **Run at your own risk.** These commands execute the latest code from `main`. Review the scripts and back up important files. Without a backup, deletion is permanent.

**Windows · PowerShell**

```powershell
$s = curl.exe -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.ps1 | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($s)) }
```

**macOS / Linux · Bash**

```bash
s=$(curl -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.sh) && bash -c "$s"
```

**1** previews a full reset, even while Codex is open. The chart shows current disk usage. The preview estimates how much space you could free with and without a backup. It skips unverified custom storage.

Press **Enter** to go back. To continue, close Codex and its CLI, then press **C** to scan again, review the updated totals and choose a backup. Only typing `RESET` starts the reset.

**2** restores a backup. **3** opens selective cleanup. **R** refreshes the chart.

Full reset clears local chats and sidebar references. It deletes `auth.json` **without backing it up**, even if you choose a backup. You may need to sign in again. A backup on the same drive uses roughly the space you recover.

The tool checks local storage at startup and again before changes. A version update alone does not block cleanup. If verification fails, the affected operation stops and reports why.

**Full reset also removes previous chat files**, including finished deliverables in `Documents/Codex/YYYY-MM-DD/<chat>/work` and `outputs`. Backups default to yes. `N` skips the backup and its space check.

[Advanced options and automation](docs/usage.md)
