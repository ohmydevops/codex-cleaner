<h1 align="center">Codex Cleaner</h1>

<p align="center">Check disk usage and preview a reset before deleting local Codex data.</p>

<p align="center"><a href="README.fa.md">فارسی</a> &nbsp;·&nbsp; <a href="docs/usage.md">Guide</a> &nbsp;·&nbsp; <a href="docs/usage.md#routine-cleanup">Clear cache</a> &nbsp;·&nbsp; <a href="docs/usage.md#backup-and-restore">Backup &amp; restore</a> &nbsp;·&nbsp; <a href="docs/usage.md#my-chats">Chats</a></p>

<h2><img src="docs/icons/windows11.svg" width="30" height="30" alt=""> Windows</h2>

[PowerShell 5.1 or 7](codex-cleaner.ps1) · Choose **1 · Dry run** for a preview.

```powershell
$base = 'https://raw.githubusercontent.com'
$baseUrl = "$base/ohmydevops/codex-cleaner/main"
$script = curl.exe -fsSL "$baseUrl/codex-cleaner.ps1" | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($script)) }
```

<h2><img src="docs/icons/apple.svg" width="30" height="30" alt=""> <img src="docs/icons/linux.svg" width="30" height="30" alt=""> macOS &amp; Linux</h2>

[Bash 3.2+](codex-cleaner.sh) and Python 3 with `sqlite3` · Opens in preview mode. Press **Q** to quit.

```bash
base=https://raw.githubusercontent.com
repo=ohmydevops/codex-cleaner
url="$base/$repo/main/codex-cleaner.sh"
script=$(curl -fsSL "$url") &&
  bash -c "$script" codex-cleaner
```

Already cloned? Run `bash codex-cleaner.sh` in the repository.

> [!WARNING]
> **Full reset deletes local chats and can remove project files.** Move important files out of `Documents/Codex` chat folders first.

<details>
<summary>What needs a separate backup?</summary>

Reset clears `work` and `outputs` in chat folders and deletes `auth.json` without a backup. On Windows, press **K** to keep clean, pushed worktrees. Removed worktrees and ignored files have no backup. [Reset details](docs/usage.md#full-reset)

</details>

![Windows disk usage preview](docs/preview.svg)
