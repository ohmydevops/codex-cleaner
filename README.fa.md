# Codex Cleaner

[English](README.md) · [دانلود ZIP](https://github.com/ohmydevops/codex-cleaner/archive/refs/heads/main.zip)

کش و لاگ‌های قدیمی را پاک کنید. تاریخچهٔ محلی چت‌های کدکس، تنظیمات، سورس پروژه‌ها و تغییرات کامیت‌نشده حفظ می‌شوند. ابزار به ChatGPT یا Codex Cloud وصل نمی‌شود.

![نمونهٔ داشبورد ترمینال](docs/preview.svg)

### اجرای مستقیم با curl

> [!WARNING]
> **با مسئولیت شخصی اجرا کنید.** این دستورها آخرین کد شاخهٔ `main` را اجرا می‌کنند. کد را بررسی کنید و از فایل‌های مهم بکاپ بگیرید. حذف دائمی است.

**Windows · PowerShell**

```powershell
$s = curl.exe -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.ps1 | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($s)) }
```

**macOS / Linux · Bash**

```bash
s=$(curl -fsSL https://raw.githubusercontent.com/ohmydevops/codex-cleaner/main/codex-cleaner.sh) && bash -c "$s"
```

با **۱** جدول را به‌روز کنید و با **۴** مسیرها را ببینید. برای حذف، کدکس را ببندید، **۵** را بزنید و `DELETE` تایپ کنید. گزینهٔ **۶** تصاویر قدیمی کلیپ‌بورد را هم اضافه می‌کند که شاید هنوز در چت‌ها لازم باشند. با **Q** خارج شوید.

[تنظیمات و اجرای دوره‌ای](docs/usage.fa.md)
