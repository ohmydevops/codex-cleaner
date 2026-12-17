# Codex Cleaner

[راهنمای فارسی](README.fa.md) · [دریافت فایل فشرده](https://github.com/ohmydevops/codex-cleaner/archive/refs/heads/main.zip) · [نتایج آزمون‌ها](https://github.com/ohmydevops/codex-cleaner/actions)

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

Use **1–4** to toggle categories, **T** to set the age and **V** to preview. **C** asks about a backup before cleanup. **M** opens disk usage, paths, restore and local reset. Reset removes local chats and file-based login data. Cloud chats are unaffected.

[Advanced options and automation](docs/usage.md)
