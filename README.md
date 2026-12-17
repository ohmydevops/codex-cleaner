# Codex Cleaner

[راهنمای فارسی](README.fa.md) · [Download ZIP](https://github.com/ohmydevops/codex-cleaner/archive/refs/heads/main.zip) · [Tests](https://github.com/ohmydevops/codex-cleaner/actions)

See what takes up space and clear old Codex cache files and logs. Chats, projects and settings stay untouched.

![Example terminal dashboard](docs/preview.svg)

### Run with curl

> [!WARNING]
> **Run at your own risk.** These commands execute the latest code from `main`. Review the scripts and back up important files. Deletion is permanent.

**Windows · PowerShell**

```powershell
$s = curl.exe -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.ps1 | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($s)) }
```

**macOS / Linux · Bash**

```bash
s=$(curl -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.sh) && bash -c "$s"
```

Press **1** to refresh, **4** to review paths and **5** to clean. Close Codex first and type `DELETE` to confirm. **6** includes old pasted images that chats may still need. **Q** quits.

[Advanced options and automation](docs/usage.md)
