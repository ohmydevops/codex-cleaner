<h1 align="center">Codex Cleaner</h1>

<p align="center" dir="rtl">فضای مصرفی کدکس را ببینید و پیش از ریست، فایل‌های قابل حذف را بررسی کنید.</p>

<p align="center" dir="rtl"><a href="README.md">English</a> &nbsp;·&nbsp; <a href="docs/usage.fa.md">راهنما</a> &nbsp;·&nbsp; <a href="docs/usage.fa.md#پاکسازی-معمولی">پاک‌سازی کش</a> &nbsp;·&nbsp; <a href="docs/usage.fa.md#بکاپ-و-بازیابی">بکاپ و بازیابی</a> &nbsp;·&nbsp; <a href="docs/usage.fa.md#مرور-گفتگوها">چت‌ها</a></p>

<h2 dir="rtl"><img src="docs/icons/windows11.svg" width="30" height="30" alt=""> ویندوز</h2>

<p dir="rtl"><a href="codex-cleaner.ps1">PowerShell 5.1 یا 7</a> · برای پیش‌نمایش، گزینهٔ <bdi>1 · Dry run</bdi> را انتخاب کنید.</p>

```powershell
$base = 'https://raw.githubusercontent.com'
$baseUrl = "$base/ohmydevops/codex-cleaner/main"
$script = curl.exe -fsSL "$baseUrl/codex-cleaner.ps1" | Out-String
if ($LASTEXITCODE -eq 0) { & ([scriptblock]::Create($script)) }
```

<h2 dir="rtl"><img src="docs/icons/apple.svg" width="30" height="30" alt=""> <img src="docs/icons/linux.svg" width="30" height="30" alt=""> مک و لینوکس</h2>

<p dir="rtl"><a href="codex-cleaner.sh"><bdi>Bash 3.2+</bdi></a> و پایتون ۳ با <code>sqlite3</code> · منو با پیش‌نمایش باز می‌شود. برای خروج <b>Q</b> را بزنید.</p>

```bash
base=https://raw.githubusercontent.com
repo=ohmydevops/codex-cleaner
url="$base/$repo/main/codex-cleaner.sh"
script=$(curl -fsSL "$url") &&
  bash -c "$script" codex-cleaner
```

<p dir="rtl">اگر مخزن را کلون کرده‌اید، در پوشهٔ آن <code dir="ltr">bash codex-cleaner.sh</code> را اجرا کنید.</p>

> [!WARNING]
> **ریست کامل چت‌های محلی را حذف می‌کند و ممکن است فایل‌های پروژه را هم پاک کند.** ابتدا فایل‌های مهم را از پوشه‌های چت در `Documents/Codex` بیرون ببرید.

<details>
<summary>از چه فایل‌هایی جداگانه بکاپ بگیرم؟</summary>

ریست فایل‌های `work` و `outputs` پوشه‌های چت را پاک می‌کند و `auth.json` را بدون بکاپ حذف می‌کند. در ویندوز برای حفظ ورک‌تری‌های تمیز و پوش‌شده **K** بزنید. از ورک‌تری‌های حذف‌شده و فایل‌های نادیده‌گرفته‌شدهٔ آن‌ها بکاپی تهیه نمی‌شود. [جزئیات ریست](docs/usage.fa.md#ریست-کامل)

</details>

![پیش‌نمایش فضای مصرفی در ویندوز](docs/preview.svg)
