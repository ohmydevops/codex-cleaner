# Codex Cleaner

[راهنمای انگلیسی](README.md) · [دریافت فایل فشرده](https://github.com/ohmydevops/codex-cleaner/archive/refs/heads/main.zip) · [نتایج آزمون‌ها](https://github.com/ohmydevops/codex-cleaner/actions)

کش و لاگ‌های قدیمی را بررسی کنید، داده‌های محلی کدکس را ریست کنید یا بکاپ را برگردانید. فایل‌های پروژه، اسکیل‌ها و `config.toml` حفظ می‌شوند.

![نمونهٔ داشبورد ترمینال](docs/preview.svg)

### اجرای مستقیم با curl

> [!WARNING]
> **با مسئولیت شخصی اجرا کنید.** این دستورها آخرین کد شاخهٔ `main` را اجرا می‌کنند. کد را بررسی کنید و از فایل‌های مهم بکاپ بگیرید. حذف بدون بکاپ دائمی است.

**Windows · PowerShell**

```powershell
$s = curl.exe -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.ps1 | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($s)) }
```

**macOS / Linux · Bash**

```bash
s=$(curl -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.sh) && bash -c "$s"
```

با **۱ تا ۴** دسته‌ها را انتخاب کنید. **T** برای سن فایل‌ها و **V** برای پیش‌نمایش است. **C** قبل از پاکسازی دربارهٔ بکاپ می‌پرسد. از **M** به گزارش حجم، مسیرها، بازیابی و ریست دسترسی دارید. ریست، چت‌ها و فایل ورود محلی را حذف می‌کند. چت‌های ابری تغییر نمی‌کنند.

[تنظیمات و اجرای دوره‌ای](docs/usage.fa.md)
