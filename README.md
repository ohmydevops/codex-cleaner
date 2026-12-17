# Codex Cleaner

[راهنمای فارسی](README.fa.md)

Review old caches and logs, reset local Codex data or restore a backup. Project files, skills and `config.toml` stay in place.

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

**Windows** · Start with **3** for a dry run. **1** previews reset, **2** restores a backup and **4** opens selective cleanup. Local chats, sidebar references and file-based login can be removed. A backup on the same drive uses roughly the space you recover.

Writes require Windows MSIX 26.1212.5555.0, npm CLI 0.165.0, Node.js 24+ and the verified ten-database layout. Other versions, macOS and Linux are read-only.

[Advanced options and automation](docs/usage.md)
