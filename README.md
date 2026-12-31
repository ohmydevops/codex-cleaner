<h1 align="center">Codex Cleaner</h1>

<p align="center">
  See where Codex uses disk space and preview what a local reset would remove.
</p>

<p align="center">
  <a href="README.fa.md">فارسی</a> ·
  <a href="docs/usage.md">User guide</a> ·
  <a href="docs/usage.md#macos-and-linux">macOS &amp; Linux</a>
</p>

## Quick start on Windows

Review the [PowerShell script](codex-cleaner.ps1), then run the latest version from `main` in PowerShell 5.1 or 7.

```powershell
$baseUrl = 'https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main'
$script = curl.exe -fsSL "$baseUrl/codex-cleaner.ps1" | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($script)) }
```

Choose **1 · Dry run** to preview the reset. You can leave Codex open. No files change.

## Quick start on macOS and Linux

Review the [Bash script](codex-cleaner.sh), then run the latest version from `main` in your terminal. You need Bash 3.2 or later and Python 3 with `sqlite3`.

```bash
base=https://raw.githubusercontent.com
repo=ohmydevops/codex-cleaner
url="$base/$repo/main/codex-cleaner.sh"
script=$(curl -fsSL "$url") &&
  bash -c "$script" codex-cleaner
```

The menu opens with a read-only preview. Press **Q** to quit. If you already cloned the repository, run `bash codex-cleaner.sh` from its directory.

**Full reset deletes local chats and can remove project files.**

<details>
<summary>What should I back up before a reset?</summary>

On Windows, reset offers to remove clean, pushed worktrees by default. Choose **K** to keep them. Worktrees and their ignored files have no backup.

Before a **[full reset](docs/usage.md#full-reset)**, move important projects out of `work` and `outputs` under `Documents\Codex`. A reset removes local chats and files in those folders. It deletes `auth.json` without a backup.

</details>

![Windows menu showing disk usage by folder and estimated space savings](docs/preview.svg)

[Clean up old cache and logs](docs/usage.md#routine-cleanup) · [Back up and restore](docs/usage.md#backup-and-restore) · [Browse chats](docs/usage.md#my-chats)
