# Codex Cleaner

[English](README.md)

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

در ویندوز با **۳** حذف را شبیه‌سازی کنید. **۱** پیش‌نمایش ریست، **۲** بازیابی بکاپ و **۴** پاکسازی انتخابی است. ریست می‌تواند چت‌های محلی، فهرست پروژه‌های نوار کناری و فایل ورود را حذف کند. بکاپ روی همان درایو تقریباً به اندازهٔ فضای آزادشده جا می‌گیرد.

تغییر فایل‌ها فقط با نسخهٔ ویندوز MSIX 26.1212.5555.0، نسخهٔ npm CLI 0.165.0، ابزار Node.js 24 یا جدیدتر و ساختار تأییدشدهٔ ۱۰ دیتابیس امکان‌پذیر است. سایر نسخه‌ها، مک و لینوکس فقط گزارش و شبیه‌سازی دارند.

[تنظیمات و اجرای دوره‌ای](docs/usage.fa.md)
