<h1 align="center">Codex Cleaner</h1>

<p align="center" dir="rtl">
  ببینید کدکس چقدر از فضای دیسک را گرفته و با ریست محلی چه فایل‌هایی حذف می‌شوند.
</p>

<p align="center" dir="rtl">
  <a href="README.md">English</a> ·
  <a href="docs/usage.fa.md">راهنمای کامل</a> ·
  <a href="docs/usage.fa.md#مک-و-لینوکس">مک و لینوکس</a>
</p>

## شروع سریع در ویندوز

ابتدا [اسکریپت PowerShell](codex-cleaner.ps1) را بررسی کنید. سپس با دستور زیر آخرین نسخهٔ شاخهٔ `main` را در PowerShell نسخهٔ ۵.۱ یا ۷ اجرا کنید.

```powershell
$baseUrl = 'https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main'
$script = curl.exe -fsSL "$baseUrl/codex-cleaner.ps1" | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($script)) }
```

برای پیش‌نمایش، گزینهٔ **۱ (Dry run)** را انتخاب کنید. کدکس می‌تواند باز بماند و هیچ فایلی تغییر نمی‌کند.

## شروع سریع در مک و لینوکس

ابتدا [اسکریپت Bash](codex-cleaner.sh) را بررسی کنید. برای اجرای آخرین نسخهٔ شاخهٔ `main`، دستور زیر را در ترمینال بزنید. به Bash نسخهٔ ۳.۲ یا بالاتر و Python 3 با ماژول `sqlite3` نیاز دارید.

```bash
base=https://raw.githubusercontent.com
repo=ohmydevops/codex-cleaner
url="$base/$repo/main/codex-cleaner.sh"
script=$(curl -fsSL "$url") &&
  bash -c "$script" codex-cleaner
```

منو با پیش‌نمایش باز می‌شود و هیچ فایلی تغییر نمی‌کند. برای خروج **Q** را بزنید. اگر قبلاً مخزن را کلون کرده‌اید، در پوشهٔ آن `bash codex-cleaner.sh` را اجرا کنید.

**ریست کامل چت‌های محلی و فایل‌های پروژه را حذف می‌کند.**

<details>
<summary>پیش از ریست از چه چیزهایی بکاپ بگیرم؟</summary>

در ویندوز، حذف ورک‌تری‌های تمیز و پوش‌شده پیش‌فرض است. برای نگه داشتن آن‌ها **K** بزنید. ورک‌تری‌ها و فایل‌های ignore شدهٔ آن‌ها بکاپ ندارند.

پیش از **[ریست کامل](docs/usage.fa.md#ریست-کامل)**، پروژه‌های مهم را از پوشه‌های `work` و `outputs` زیر `Documents\Codex` بیرون ببرید. ریست، چت‌های محلی و فایل‌های این پوشه‌ها را حذف می‌کند. فایل ورود `auth.json` هم بدون بکاپ حذف می‌شود.

</details>

![منوی ویندوز با نمایش حجم هر پوشه و برآورد فضای قابل آزادسازی](docs/preview.svg)

[پاکسازی کش و لاگ‌ها](docs/usage.fa.md#پاکسازی-معمولی) · [بکاپ و بازیابی](docs/usage.fa.md#بکاپ-و-بازیابی) · [چت‌های من](docs/usage.fa.md#مرور-گفتگوها)
