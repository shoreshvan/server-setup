# Server Setup Toolkit — راهنمای کامل

[English](README.md) &nbsp;|&nbsp; **فارسی**

نسخه راهنما: ۲.۶.۰

یک ابزار تعاملی (و در عین حال قابل‌اجرا با دستور) برای آماده‌سازی، امن‌سازی، راه‌اندازی و نگهداری سرورهای VPN روی **Ubuntu و Debian**. تمرکز اصلی روی **Remnawave** است (پنل، نود، صفحه اشتراک، Nginx + SSL)، ولی بیشتر بخش‌ها (فایروال، SSH، بکاپ، مانیتورینگ، سرعت) برای هر سروری مفیدند.

این سند یک کتاب راهنماست: از ساخت مخزن در گیت‌هاب تا نصب و به‌روزرسانی روی سرور، نصب بدون گیت‌هاب، و توضیح تک‌تک منوها و دستورها.

---

## فهرست

1. [این ابزار چیست و چه نیست](#1-این-ابزار-چیست-و-چه-نیست)
2. [پیش‌نیازها](#2-پیشنیازها)
3. [نصب و به‌روزرسانی](#3-نصب-و-بهروزرسانی)
   - [روش الف: گیت‌هاب خصوصی (پیشنهادی)](#روش-الف-گیتهاب-خصوصی-پیشنهادی)
   - [روش ب: گیت‌هاب عمومی](#روش-ب-گیتهاب-عمومی)
   - [روش پ: هر سرور HTTPS دیگر](#روش-پ-هر-سرور-https-دیگر)
   - [روش ت: بدون هیچ مخزن و میزبانی](#روش-ت-بدون-هیچ-مخزن-و-میزبانی)
   - [انتشار نسخه جدید](#انتشار-نسخه-جدید-برای-شما)
   - [برگشت به نسخه قبل و حذف ابزار](#برگشت-به-نسخه-قبل-و-حذف-ابزار)
4. [اولین اجرا و کار با محیط](#4-اولین-اجرا-و-کار-با-محیط)
5. [سناریوهای کامل (قدم به قدم)](#5-سناریوهای-کامل-قدم-به-قدم)
6. [مرجع کامل منوها](#6-مرجع-کامل-منوها)
   - [تب System](#تب-system)
   - [تب Remnawave](#تب-remnawave)
   - [تب Security](#تب-security)
   - [تب Backup](#تب-backup)
   - [تب Monitor](#تب-monitor)
   - [تب Manage](#تب-manage)
     - [bedolaga-bot](#61-bedolaga-bot)
     - [Cabinet (کابینت وب)](#62-cabinet-کابینت-وب)
   - [Doctor و Dry-run](#doctor-و-dry-run)
   - [تب More](#تب-more)
7. [دستورهای خط فرمان](#7-دستورهای-خط-فرمان)
8. [فایل‌ها، مسیرها و تایمرها](#8-فایلها-مسیرها-و-تایمرها)
9. [متغیرهای محیطی](#9-متغیرهای-محیطی)
10. [امنیت خود ابزار](#10-امنیت-خود-ابزار)
11. [عیب‌یابی](#11-عیبیابی)
12. [محدودیت‌های صادقانه](#12-محدودیتهای-صادقانه)
13. [سوالات متداول](#13-سوالات-متداول)
14. [برای توسعه‌دهنده: اضافه کردن قابلیت](#14-برای-توسعهدهنده-اضافه-کردن-قابلیت)

---

## 1. این ابزار چیست و چه نیست

**چیست:** یک فایل bash (`server-setup.sh`) که یک منوی تب‌دار با ماوس و کیبورد نشان می‌دهد. هر کاری که از منو می‌شود کرد، با یک دستور هم قابل اجراست، پس تایمرها و اسکریپت‌ها هم می‌توانند از آن استفاده کنند.

**اصول طراحی:**

- **هر تغییر خطرناک راه برگشت دارد.** فایروال و SSH با «تایمر برگشت خودکار» اعمال می‌شوند؛ اگر از یک ورود *جدید* تأیید نکنید، تنظیمات قبلی خودش برمی‌گردد.
- **قبل از تغییر، پشتیبان فایل‌ها گرفته می‌شود** (پسوند `.bak-<زمان>`).
- **هر چیز اختیاری خاموش است** تا خودتان روشنش کنید. هر مورد یک فایل جدا می‌نویسد و گزینه «Undo/Turn off» همان فایل را برمی‌دارد.
- **هیچ رمز یا توکنی روی خط فرمان نمی‌رود** (در `ps` دیده نمی‌شود؛ از stdin یا فایل با دسترسی 600 می‌گذرد).

**چه نیست:** جایگزین دانستن کار سرور نیست. تست‌های این ابزار روی محیط شبیه‌سازی‌شده بوده است؛ بخش [محدودیت‌های صادقانه](#12-محدودیتهای-صادقانه) را حتماً بخوانید.

---

## 2. پیش‌نیازها

| مورد | توضیح |
|---|---|
| سیستم‌عامل | Ubuntu یا Debian. بیشتر بخش‌ها فقط روی این خانواده کار می‌کنند. روی سیستم‌های دیگر (مثل RHEL) فقط بخش کوچکی از ابزار فعال است و بقیه پیغام «فقط Debian/Ubuntu» می‌دهند. |
| دسترسی | root (یا `sudo`). اگر با کاربر عادی اجرا کنید خودش با `sudo` دوباره اجرا می‌شود. |
| bash | نسخه 4.4 یا بالاتر (در هر Ubuntu/Debian جدیدی هست). |
| ابزارهای پایه | `curl`، `sha256sum`، `tar`، `awk`، `sed` (معمولاً از قبل نصب‌اند). |
| ترمینال | ترمینال UTF-8 با ۶۰ ستون یا بیشتر برای بهترین نمایش. در ترمینال خیلی ساده (`TERM=linux`) خودکار به حالت ASCII می‌رود. |
| اینترنت | برای نصب بسته‌ها، Docker، صدور SSL و به‌روزرسانی. |
| دامنه | برای پنل، صفحه اشتراک و (اختیاری) نود؛ رکورد A هر دامنه باید به IP همان سرور اشاره کند. |

---

## 3. نصب و به‌روزرسانی

ابزار از یک **منبع به‌روزرسانی** (Update source) می‌خواند: یک آدرس `https://` که `server-setup.sh` را می‌دهد، و کنارش فایل `server-setup.sh.sha256`. نصب‌کننده (`install.sh`) هر دو را می‌گیرد، **checksum و syntax را کنترل می‌کند** و فقط اگر درست بود نصب می‌کند.

> چک‌سام فقط جلوی دانلود ناقص یا خراب را می‌گیرد. اگر میزبان هک شود، هر دو فایل از همان‌جا می‌آیند. پس فایل‌ها را جایی بگذارید که خودتان کنترل دارید (مخزن خصوصی خودتان).

### روش الف: گیت‌هاب خصوصی (پیشنهادی)

**۱) ساخت مخزن**

1. در گیت‌هاب: New repository ← نام مثلاً `server-setup` ← **Private** ← Create.
2. در کامپیوترتان:

```bash
mkdir server-setup && cd server-setup
# فایل‌های این بسته را اینجا بگذارید:
#   server-setup.sh  server-setup.sh.sha256  install.sh  release.sh  README.md  .github/workflows/check.yml
git init -b main
git add -A
git commit -m "v2.1.0"
git remote add origin git@github.com:USER/server-setup.git
git push -u origin main
```

(به‌جای `USER` نام کاربری یا سازمان خودتان را بگذارید.)

**۲) ساخت توکن فقط‌خواندنی** (برای اینکه سرورها بتوانند از مخزن خصوصی بخوانند)

1. گیت‌هاب ← Settings ← Developer settings ← Personal access tokens ← **Fine-grained tokens** ← Generate new token.
2. Repository access: **Only select repositories** ← فقط همین مخزن.
3. Permissions ← Repository permissions ← **Contents: Read-only**. هیچ مجوز دیگری ندهید.
4. مدت اعتبار را مشخص کنید (مثلاً یک سال) و توکن را کپی کنید. توکن فقط یک بار نشان داده می‌شود.

**۳) نصب روی هر سرور**

**دستور یک‌خطی (روی هر سرور Debian/Ubuntu، به‌صورت root؛ در `sh`، `dash` و `bash` کار می‌کند).** `USER` را با نام کاربری گیت‌هاب خودتان عوض کنید؛ توکن را خود دستور می‌پرسد (چیزی نمایش داده نمی‌شود، در تاریخچه‌ی شل نمی‌ماند و در `ps` دیده نمی‌شود):

```sh
command -v curl >/dev/null 2>&1 || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates; }; printf 'GitHub Token: '; stty -echo 2>/dev/null; read -r T; stty echo 2>/dev/null; printf '\n'; T=$(printf %s "$T" | tr -d ' \r\t'); B=https://raw.githubusercontent.com/USER/server-setup/main; printf 'header = "Authorization: token %s"\n' "$T" | curl -K - -fsSL "$B/install.sh" | SS_TOKEN="$T" SS_BASE="$B" bash && PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin" server-setup; unset T
```

- اگر root نیستید، اول `sudo -i` بزنید و بعد دستور را paste کنید (توکن را روی خط فرمان `sudo` نگذارید).
- اگر شل شما `fish` یا `csh` است، اول `bash` را تایپ کنید.
- این دستور: در صورت نبودن، `curl` را نصب می‌کند؛ توکن را فقط از stdin به `curl` می‌دهد؛ فاصله و Enter اضافه‌ی توکن را حذف می‌کند.

**اگر می‌خواهید دستور و توکن را به کس دیگری بدهید:** توکن Fine-grained فقط برای همین مخزن بسازید (نه Classic)، برای هر نفر یک توکن جدا با تاریخ انقضای کوتاه (۱ تا ۳ روز)، و بعد از نصب revoke کنید. بعد از revoke، `--self-update` روی سرور او کار نمی‌کند تا توکن تازه‌ای با `sudo server-setup --set-update-token` ذخیره شود. او تا زمان revoke کل مخزن را می‌تواند بخواند؛ پس مطمئن شوید چیز خصوصی در آن نیست.

دستور بلندتر و قدیمی‌تر (برای کسی که `TOKEN` را مستقیم در خط می‌نویسد؛ توکن در تاریخچه‌ی شل و `ps` دیده می‌شود، پس پیشنهاد نمی‌شود):

```bash
curl -fsSL -H "Authorization: token TOKEN" \
  https://raw.githubusercontent.com/USER/server-setup/main/install.sh \
  | sudo SS_TOKEN=TOKEN SS_BASE=https://raw.githubusercontent.com/USER/server-setup/main bash
```

هر دو شکل این کارها را می‌کنند:

- `server-setup.sh` و `.sha256` را دانلود و تطبیق می‌دهد،
- فرمان `server-setup` را در `/usr/local/sbin` نصب می‌کند،
- آدرس منبع را در `/etc/server-setup` ذخیره می‌کند،
- توکن را فقط‌برای‌root در `/etc/server-setup/update.token` می‌گذارد (دسترسی 600).

بعد از نصب:

```bash
sudo server-setup
```

**۴) به‌روزرسانی روی سرورها** (بعد از اینکه نسخه جدید را به مخزن فرستادید)

```bash
sudo server-setup --check-update     # فقط نگاه می‌کند، چیزی نصب نمی‌کند
sudo server-setup --self-update      # نصب (قبل از آن از نسخه فعلی یک کپی برگشت می‌گیرد)
```

یا از منو: **More ← Toolkit ← Check for a new version / Install the new version**.

هیچ به‌روزرسانی خودکار پنهانی وجود ندارد؛ فقط وقتی شما بخواهید.

### روش ب: گیت‌هاب عمومی

اگر مخزن عمومی است، توکن لازم نیست:

```bash
curl -fsSL https://raw.githubusercontent.com/USER/server-setup/main/install.sh \
  | sudo SS_BASE=https://raw.githubusercontent.com/USER/server-setup/main bash
```

به‌روزرسانی مثل بالاست. (توجه: عمومی بودن یعنی همه می‌توانند اسکریپت شما را ببینند.)

### روش پ: هر سرور HTTPS دیگر

هر جایی که بتواند دو فایل را با HTTPS بدهد کافی است (Nginx خودتان، S3، GitLab، …). دو فایل کنار هم:

```
https://files.example.com/tools/server-setup.sh
https://files.example.com/tools/server-setup.sh.sha256
```

نصب:

```bash
curl -fsSL https://files.example.com/tools/install.sh | sudo SS_BASE=https://files.example.com/tools bash
# یا با دانلود دستی install.sh:
sudo bash install.sh https://files.example.com/tools
```

اگر آن میزبان رمز دارد، همان فرمت توکن (`Authorization: token ...`) پشتیبانی می‌شود. تغییر منبع بعداً: **More ← Toolkit ← Set update source** یا

```bash
sudo server-setup --set-update-url https://files.example.com/tools/server-setup.sh
echo 'TOKEN' | sudo server-setup --set-update-token     # فقط برای منبع خصوصی؛ از stdin می‌خواند
```

### روش ت: بدون هیچ مخزن و میزبانی

اصلاً نیازی به گیت‌هاب یا اینترنتِ آن‌چنانی نیست. فقط خود فایل را به سرور برسانید.

**۱) رساندن فایل به سرور** — هر یک از این‌ها:

```bash
# از کامپیوتر خودتان:
scp server-setup.sh root@SERVER_IP:/root/
# یا با sftp / FileZilla / WinSCP
```

یا محتوای فایل را در `nano /root/server-setup.sh` بچسبانید و ذخیره کنید. اگر هنگام کپی/پیست فاصله یا کاراکتر ویندوزی (CR) آخر خطوط بماند، اسکریپت خودش این را تشخیص می‌دهد، یک نسخه تمیز موقت می‌سازد و اجرا می‌کند (و روش ثابت تمیزکردن را چاپ می‌کند):

```bash
sed -i 's/[[:space:]]*$//' /root/server-setup.sh
```

**۲) اجرا یا نصب**

```bash
sudo bash /root/server-setup.sh               # فقط اجرا
sudo bash /root/server-setup.sh --install     # نصب دستور server-setup (برای تایمرها لازم است)
sudo server-setup
```

> تایمرهای بکاپ، مانیتورینگ و گزارش، دستور `server-setup` را صدا می‌زنند. اگر ابزار نصب نشده باشد، موقع فعال کردن تایمر خودش نصب را انجام می‌دهد (یا خطا می‌دهد که فایل از pipe خوانده شده و باید اول ذخیره شود).

**۳) به‌روزرسانی دستی**: فایل جدید را دوباره با `scp` روی سرور بگذارید و دوباره `--install` را اجرا کنید:

```bash
scp server-setup.sh root@SERVER_IP:/root/
ssh root@SERVER_IP 'bash /root/server-setup.sh --install'
```

**۴) چند سرور بدون گیت‌هاب:** وقتی سرورها را در **Remnawave ← Servers (fleet)** اضافه کنید، گزینه‌های «Open the toolkit on a server» و «Update all servers» خودشان اسکریپت را با `scp` برای سرورها می‌فرستند؛ لازم نیست دستی کاری بکنید ([جزئیات](#servers-fleet)).

### انتشار نسخه جدید (برای شما)

بعد از هر تغییر در `server-setup.sh`:

```bash
./release.sh 2.1.1
git add -A && git commit -m "v2.1.1" && git push
```

`release.sh` این کارها را می‌کند: syntax را بررسی می‌کند، CRLF را رد می‌کند، اگر `shellcheck` نصب باشد اجرایش می‌کند، `VERSION` را عوض می‌کند و `server-setup.sh.sha256` را دوباره می‌سازد. **اگر چک‌سام را به‌روز نکنید نصب‌کننده «CHECKSUM MISMATCH» می‌دهد و چیزی نصب نمی‌شود.** فایل `.github/workflows/check.yml` همین بررسی‌ها را روی هر push در GitHub Actions انجام می‌دهد.

### برگشت به نسخه قبل و حذف ابزار

- قبل از هر به‌روزرسانی یک کپی در `/var/lib/server-setup/script-backups` ذخیره می‌شود. برگشت: **More ← Toolkit ← Roll back to an earlier version**.
- حذف کامل ابزار (تنظیمات و بکاپ‌های شما را حذف نمی‌کند):

```bash
sudo rm -f /usr/local/sbin/server-setup
sudo rm -rf /usr/local/lib/server-setup
# تایمرها (اگر فعال کرده بودید):
for t in backup monitor report reboot; do
  sudo systemctl disable --now server-setup-$t.timer 2>/dev/null
  sudo rm -f /etc/systemd/system/server-setup-$t.{timer,service}
done
sudo systemctl daemon-reload
```

---

## 4. اولین اجرا و کار با محیط

```bash
sudo server-setup
```

بالای صفحه یک **سربرگ وضعیت** است: سیستم‌عامل، کرنل، IP، بار، آپتایم، و سه نوار برای CPU / RAM / دیسک (خط‌های نازک رنگی: سبز زیر ۶۰٪، زرد تا ۸۵٪، قرمز بالاتر). زیرش چراغ‌های وضعیت: Docker، UFW، SSH، Fail2ban، پنل، Nginx، صفحه اشتراک، نود.

زیر آن **تب‌ها** هستند: `System · Remnawave · Security · Backup · Monitor · Manage · More`. هر آیتم یک **نشان وضعیت** در کنارش دارد:

| نشان | معنی |
|---|---|
| ● سبز | فعال / سالم |
| ● زرد | فعال ولی ناقص، یا نیاز به توجه |
| ● قرمز | مشکل (مثلاً هشدار باز) |
| ○ خاکستری | خاموش / نصب‌نشده |

**کلیدها**

| کلید | کار |
|---|---|
| `←` `→` / `Tab` / `Shift+Tab` | جابجایی بین تب‌ها |
| `↑` `↓` / `k` `j` | حرکت در فهرست |
| `Enter` | انتخاب |
| `1` … `9` | رفتن مستقیم به آیتم شماره‌دار (شماره‌ها برای هر تب جداست) |
| ماوس | کلیک روی تب یا آیتم؛ چرخ ماوس اسکرول (در Display settings قابل خاموش شدن) |
| `y` / `n` / `←` `→` | پاسخ به سؤال‌های بله/خیر |
| `Space` / `a` | تیک زدن یک گزینه / همه |
| `q` / `Esc` | برگشت، یا خروج در صفحه اصلی |
| `?` | راهنمای کلیدها |
| `Ctrl+C` | قطع کار در حال اجرا |

**پیشرفت کار:** هر کار چندمرحله‌ای (نصب Docker، آپدیت، …) یک نوار پیشرفت زنده با مراحل `[۲/۸]`، زمان و لاگ نشان می‌دهد. لاگ کامل در `/var/log/server-setup.log` است (منو: **More ← View log**).

**اندازه پنجره:** با تغییر اندازه ترمینال، صفحه خودش دوباره چیده می‌شود. روی ترمینال‌های ساده یا SSH کند، جلوه‌ها خودکار کم می‌شوند.

**رنگ و نماد:** `NO_COLOR=1` رنگ را خاموش می‌کند. اگر نمادهای `●━╸` خراب دیده شدند: **More ← Display settings** (تست glyph، تم تیره/روشن، ماوس).

---

## 5. سناریوهای کامل (قدم به قدم)

### 5.۱ سرور پنل از صفر

۱. DNS: رکورد A دامنه پنل (مثلاً `panel.example.com`) و دامنه اشتراک (`sub.example.com`) به IP سرور.
۲. `sudo server-setup` ← **More ← System check**: ایرادهای پیش‌نیاز (دیسک، رم، ساعت، پورت‌ها) را نشان می‌دهد.
۳. **System ← Update & upgrade system**، بعد **Install Docker** (یا **More ← Run full setup** که هر دو را یک‌جا انجام می‌دهد).
۴. **System ← System tools**: کاربر sudo، منطقه زمانی، swap، BBR (بخش‌های مرجع پایین‌تر).
۵. **Security ← SSH & Fail2ban**: اول **Harden SSH** (اول مطمئن شوید کلید SSH دارید)، بعد **Install & configure Fail2ban**.
۶. **Security ← Firewall (UFW) ← Secure setup**.
۷. **Remnawave ← Remnawave Panel** ← دامنه را وارد کنید (یا Enter برای بعداً).
۸. **Remnawave ← Nginx Proxy + SSL**: گواهی با acme.sh و Nginx روی 443 با پیکربندی «پنل محافظت‌شده».
۹. در مرورگر پنل را باز کنید و ثبت‌نام اولیه را انجام دهید.
۱۰. **Remnawave ← Subscription Page**: دامنه اشتراک و توکن API (از پنل: Settings ← API Tokens).
۱۱. **Backup ← Settings ← Encryption** را روشن کنید، کلید را جای امن بگذارید، **Backup ← Schedule ← Every day**.
۱۲. **Monitor ← Telegram** (یا یکی از کانال‌های دیگر) و **Monitor ← Schedule ← Every 5 minutes**.

### 5.۲ سرور نود از صفر

۱. چهار مرحله اول مثل بالا (آپدیت، Docker، SSH، Fail2ban).
۲. **Remnawave ← Remnawave Node**: در پنل `Nodes ← Management ← +` را پر کنید و **Copy docker-compose.yml** بزنید؛ متن را در ابزار بچسبانید. اگر خواستید گواهی SSL برای نود هم می‌گیرد و پورت API نود را **فقط برای IP پنل** در UFW باز می‌کند.
۳. **Security ← Firewall ← Secure setup**: نود را تشخیص می‌دهد و IP پنل را می‌پرسد؛ پورت‌های Xray را در «Extra public ports» بدهید (مثلاً `443 2053`).
۴. اختیاری: **Remnawave ← Reality & selfsteal** برای انتخاب dest مناسب یا ساخت سایت پوششی.
۵. از سرور پنل با **Servers (fleet)** نود را اضافه کنید تا وضعیتش را یک‌جا ببینید.

**میان‌بر برای نود جدید:** از سرور پنل، **Remnawave ← Servers (fleet) ← Add a server** و بعد **Prepare a new node server**: آپدیت، Docker، UFW (پورت SSH حفظ می‌شود، 443 باز، پورت نود فقط برای IP پنل) و Fail2ban را از راه دور اجرا می‌کند. بعد **Open the toolkit on a server** و ادامه (نصب نود، SSL، سخت‌سازی SSH). *این بخش فقط با SSH جعلی تست شده؛ اول روی یک سرور آزمایشی امتحان کنید.*

### 5.۳ مهاجرت پنل به سرور جدید

راهنمای کامل: **Remnawave ← Reachability & migration ← Migration guide**. خلاصه: بکاپ رمزدار از سرور قدیم ← آماده‌سازی سرور جدید (آپدیت، Docker، فایروال، SSH) ← کپی بکاپ و **Backup ← Restore** ← عوض کردن DNS ← روی **هر نود**: **Change the panel IP on this node** ← تأیید با **Panel API ← Show the nodes** (همه باید connected باشند).

---

## 6. مرجع کامل منوها

برای هر آیتم: **چه می‌کند**، **چطور فعال می‌شود**، **چه فایلی می‌نویسد** و **چطور برمی‌گردد**.

### تب System

#### Update & upgrade system
- **چه می‌کند:** لیست بسته‌ها را تازه می‌کند و همه به‌روزرسانی‌ها را نصب می‌کند؛ اگر ریبوت لازم باشد می‌گوید.
- **نکته مهم:** پرسش‌های تعاملی dpkg (نگه‌داشتن فایل پیکربندی قدیمی) و `needrestart` خودکار بی‌صدا جواب داده می‌شوند (فایل‌های پیکربندی فعلی شما نگه داشته می‌شوند). اگر یک `apt` دیگر در حال اجراست تا ۵ دقیقه منتظر قفل می‌ماند.
- **فعال‌سازی:** انتخاب آیتم؛ فوری اجرا می‌شود.

#### Install Docker
- مخزن رسمی Docker را اضافه و Engine، CLI، containerd، buildx و compose را نصب می‌کند. اگر Docker از قبل هست می‌پرسد دوباره نصب شود یا نه. اختیاری: عضویت کاربر در گروه docker و اجرای کانتینر `hello-world` برای تست.

#### Login banner (MOTD)
- **چه می‌کند:** بعد از ورود SSH یک خلاصه کوتاه نشان می‌دهد: نام سرور، آپتایم، بار، RAM، دیسک، تعداد کانتینر در حال اجرا، و «reboot required» اگر لازم باشد.
- **فعال‌سازی:** Apply. فایل: `/etc/update-motd.d/99-server-setup` (Ubuntu) یا `/etc/profile.d/99-server-setup-motd.sh` (Debian). **برگشت:** Undo.

#### Scheduled reboot
- **چه می‌کند:** یک تایمر سیستمی که در ساعت دلخواه (شبانه یا هفتگی) فقط **اگر سیستم ریبوت لازم داشته باشد** ریبوت می‌کند (مثلاً بعد از به‌روزرسانی کرنل).
- **فعال‌سازی:** Every night / Once a week ← ساعت ۰ تا ۲۳ به وقت سرور (دقیقه ۳۰). کاربران حدود یک دقیقه قطع می‌شوند؛ ساعت کم‌تردد بگذارید.
- **فایل‌ها:** `/etc/systemd/system/server-setup-reboot.{service,timer}`. **برگشت:** Turn off.

#### Speed & network
زیرمنو با هشت مورد؛ نشان کلی «n/5 on» می‌گوید پنج مورد اول (ظرفیت، zram، vnstat، DNS، TRIM) چندتا روشن‌اند.

| آیتم | چه می‌کند | فایل / نکته | برگشت |
|---|---|---|---|
| **Connection capacity** | جدول conntrack و محدودیت فایل باز را بر اساس RAM بزرگ می‌کند (≈ ۶۴ اتصال به‌ازای هر MB، بین ۶۵٬۵۳۶ تا ۲٬۰۹۷٬۱۵۲)، همراه `somaxconn`، `tcp_max_syn_backlog`، keepalive، `nofile=1048576`. بدون این، سرور شلوغ VPN با خطای `nf_conntrack: table full` اتصال می‌اندازد. | `/etc/sysctl.d/99-server-setup-capacity.conf`، `/etc/systemd/system.conf.d/90-server-setup-limits.conf`، `/etc/security/limits.d/90-server-setup.conf`. سرویس‌ها بعد از ریستارت/ریبوت محدودیت فایل جدید را می‌گیرند. | Undo (حذف سه فایل) |
| **zram** | سواپ فشرده در RAM (۵۰٪ رم، الگوریتم zstd). روی سرورهای کوچک حافظه قابل‌استفاده را تقریباً دو برابر می‌کند و دیسک را فرسوده نمی‌کند. | بسته `zram-tools`؛ فایل `/etc/default/zramswap`. روی کانتینر (LXC/OpenVZ) کار نمی‌کند و ابزار می‌گوید. | Undo |
| **Traffic statistics (vnstat)** | نصب و راه‌اندازی vnstat؛ نمایش ترافیک روزانه و ماهانه؛ **تنظیم سهمیه ماهانه به GB** برای هشدار (۸۰٪ و ۱۰۰٪ توسط Monitor). | آمار از لحظه نصب شروع می‌شود (تاریخچه قبلی ندارد). سهمیه در `/etc/server-setup/monitor.conf`. | سهمیه ۰ = خاموش |
| **Speed, latency and MTU test** | دانلود از چند سرور (Cloudflare، OVH، Hetzner) با نوار، پینگ میانگین ۴ تایی به 1.1.1.1 / 8.8.8.8 / 9.9.9.9، و پیدا کردن MTU مسیر. اگر MTU زیر ۱۵۰۰ باشد هشدار می‌دهد تا برای تونل‌ها همان را بگذارید. | فقط می‌خواند و می‌سنجد، چیزی عوض نمی‌کند. | — |
| **DNS resolvers** | Cloudflare / Google / Quad9 را به‌عنوان DNS با کش از طریق systemd-resolved می‌گذارد. | فقط اگر `systemd-resolved` فعال باشد؛ فایل `/etc/systemd/resolved.conf.d/90-server-setup.conf`. | Undo |
| **IPv6 switch** | IPv6 را برای کل سرور خاموش یا روشن می‌کند. | فایل `/etc/sysctl.d/96-server-setup-ipv6.conf`. اگر با IPv6 به سرور وصل‌اید خاموش‌کردن را رد می‌کند (جلسه قطع می‌شد). | Turn IPv6 on |
| **Weekly TRIM** | تایمر `fstrim.timer` را روشن می‌کند تا دیسک‌های SSD/مجازی سریع بمانند. | روی کانتینر لازم نیست. | Undo |
| **Disk clean-up** | کش بسته‌ها، بسته‌های بی‌استفاده (`autoremove --purge`)، و ژورنال قدیمی‌تر از ۱۴ روز را پاک می‌کند و می‌گوید چقدر آزاد شد. ایمیج‌های Docker و داده‌ها لمس نمی‌شوند. | — | — |

دستورها: `server-setup --speedtest`، `server-setup --traffic`.

#### Speed profiles & latency
پروفایل‌های شبکه برای کم‌کردن پینگ یا بالابردن سرعت، با امکان تغییر دستی تک‌تک مقدارها. همه‌چیز در **یک فایل** نوشته می‌شود: `/etc/sysctl.d/99-zz-server-setup-tune.conf` (نام با `zz` عمداً بعد از فایل قدیمی BBR می‌آید تا مقدارهای این منو برنده شوند). بدون ریبوت اعمال می‌شود.

| آیتم | چه می‌کند | نکته |
|---|---|---|
| **Network profile** | یکی از سه پروفایل: **Balanced** (BBR + fq، بافر ۱۶ مگابایت، Fast Open، MTU probing)، **Low latency** (بافر ۸ مگابایت و `tcp_notsent_lowat=131072` برای کمترین تأخیر ترافیک تعاملی)، **High throughput** (بافر تا ۶۴ مگابایت برای لینک‌های دور و پرسرعت). | بافر بر اساس RAM محدود می‌شود (کمتر از ۱ گیگ ← ۸ مگ، کمتر از ۲ گیگ ← ۱۶ مگ، کمتر از ۴ گیگ ← ۳۲ مگ). انتخاب پروفایل مقدارهای دستی قبلی را پاک می‌کند و قبلش هشدار می‌دهد. |
| **Values by hand** | هر کلید جدا: `cc` (bbr/cubic/reno)، `qdisc` (fq/fq_codel/cake)، `tfo` (Fast Open ۰ تا ۳)، `idle` (slow start after idle)، `lowat`، `bufmax`، `mtuprobe`، `ecn`، `backlog`. کنار هر کلید می‌نویسد مقدار از «دستی» است یا «پروفایل». | هر مقدار قبل از نوشتن اعتبارسنجی می‌شود؛ اگر کرنل BBR/CAKE نداشته باشد یا `sysctl` مقداری را نپذیرد، فایل قبلی برمی‌گردد و مقدار دستی ذخیره نمی‌شود. |
| **Latency monitor** | پینگ ۱۰ تایی به **گیت‌وی** (روتر دیتاسنتر)، 1.1.1.1، 8.8.8.8، 9.9.9.9 و هر میزبانی که اضافه کنید (مثلاً نود یا IP کاربر)؛ میانگین، jitter، درصد loss و برچسب good/ok/poor با نوار. «Live graph» تأخیر هر ثانیه را ۳۰ ثانیه به‌صورت نمودار خطی نشان می‌دهد. | اگر گیت‌وی کند باشد مشکل از دیتاسنتر است نه تنظیمات شما. دستور: `server-setup --latency`. |
| **Show what is active** | مقدار فعلی کرنل در برابر مقدار موردنظر. | — |
| **Undo** | فایل را پاک می‌کند و پروفایل را فراموش می‌کند. | مقدارهای داخل حافظه تا ریبوت می‌مانند. |

#### Security & speed checklist
لیست زنده‌ی ابزارها و تنظیماتی که برای امنیت، سرعت و پینگ لازم‌اند، با وضعیت هر کدام روی همین سرور: ✔ برقرار، ✘ نیست (مورد اصلی)، ○ نیست (اختیاری)، – اینجا کاربرد ندارد. برای هر مورد که نیست، دلیل اهمیتش و **مسیر منویی که روشنش می‌کند** نوشته می‌شود. پایین صفحه نمره‌ی «موارد اصلی» می‌آید. بخش **Ping** فقط توصیه است (انتخاب دیتاسنتر نزدیک، نود واسطه، انتقال مناسب، MTU یکسان، کارهای سنگین خارج از اوج) چون هیچ ابزاری نمی‌تواند آن‌ها را بررسی کند. دستور: `server-setup --checklist`.

#### System tools
زیرمنو؛ هر مورد وضعیتش را نشان می‌دهد و آیتم آخر (**Show all settings**) همه را در یک صفحه خلاصه می‌کند.

| آیتم | کار |
|---|---|
| **Administrator (sudo) user** | کاربر غیر root با دسترسی sudo می‌سازد؛ کلید SSH عمومی شما را می‌گذارد (یا رمز، یا هیچ‌کدام برای ورود فقط با کلید). *قبل از بستن ورود root، در یک ترمینال دوم تست کنید.* |
| **Timezone & time sync (NTP)** | ساعت درست؛ لاگ‌ها، گواهی‌ها و 2FA به آن وابسته‌اند. |
| **Swap file** | ساخت، تغییر اندازه یا حذف فایل swap و تنظیم `swappiness`. |
| **Network tuning (BBR)** | کنترل ازدحام BBR، `fq`، صف‌های بزرگ‌تر و مجموعه‌ای امن از sysctl. |
| **OS security updates** | به‌روزرسانی امنیتی خودکار (unattended-upgrades). **به‌طور پیش‌فرض خاموش** است. |
| **Docker log limits** | چرخش لاگ کانتینرها تا دیسک را پر نکنند. |
| **Docker housekeeping** | تایمر هفتگی پاک‌سازی ایمیج‌های بی‌برچسب و کش build قدیمی (`--docker-prune`). |
| **Journal size limit** | سقف ژورنال systemd (پیش‌فرض ۵۰۰ مگابایت و یک ماه). |

---

### تب Remnawave

#### Remnawave Panel
- **چه می‌کند:** `/opt/remnawave` را با compose و `.env` می‌سازد، همه رمزها و رمز پایگاه‌داده را تولید می‌کند، دامنه‌ها را تنظیم می‌کند و پشته (پنل + PostgreSQL + Valkey) را بالا می‌آورد. آدرس اشتراک `دامنه/api/sub` می‌شود تا زمانی که صفحه اشتراک جدا نصب کنید.
- **فعال‌سازی:** انتخاب آیتم ← دامنه (یا Enter برای بعداً) ← تأیید. بدون دامنه پنل فقط روی `127.0.0.1:3000` کار می‌کند.
- **هشدار:** اگر فایل‌های قدیمی هست، رمزهای **جدید** می‌سازد (قدیمی‌ها `.bak-<زمان>` می‌شوند). اگر volume پایگاه‌داده از قبل با رمز قدیمی موجود باشد، پنل وصل نمی‌شود.

#### Nginx Proxy + SSL
- **چه می‌کند:** گواهی را با acme.sh می‌گیرد (پورت 8443 برای صدور/تمدید)، Nginx را روی 443 با پیکربندی «پنل محافظت‌شده» اجرا می‌کند و تمدید خودکار را تنظیم می‌کند. می‌پرسد 443 و 8443 در UFW باز شوند یا نه.
- **پیش‌نیاز:** پنل نصب و در حال اجرا؛ رکورد A دامنه درست؛ پورت 443 آزاد.
- **توجه:** ZeroSSL دامنه‌های `.ru/.su/.рф` را پشتیبانی نمی‌کند (هشدار داده می‌شود).
- **دامنه یا IP:** هر جا ابزار گواهی می‌خواهد (Nginx پنل، گواهی نود، تغییر دامنه‌ی پنل، نصب پنل) اول می‌پرسد: «دامنه» یا «آی‌پی همین سرور». جزئیات در بخش «SSL برای IP».

#### Subscription Page
- **چه می‌کند:** صفحه اشتراک را روی دامنه جدا (باید با دامنه پنل **فرق** داشته باشد) اجرا می‌کند، گواهی جدا می‌گیرد و به Nginx اضافه می‌کند؛ `SUB_PUBLIC_DOMAIN` پنل را به آن تغییر می‌دهد.
- **فعال‌سازی:** توکن API لازم است: در پنل Settings ← API Tokens بسازید و در ابزار بچسبانید. توکن در `/opt/remnawave/subscription/.env` ذخیره می‌شود.

#### Remnawave Node
- **چه می‌کند:** (برای **سرور نود**، نه سرور پنل.) compose را که از پنل کپی کرده‌اید می‌گیرد، در `/opt/remnanode` می‌گذارد؛ اختیاری: گواهی SSL در `/opt/remnanode/tls` و mount شدن آن به کانتینر؛ پورت API نود در UFW فقط برای IP پنل باز می‌شود.
- **بعد از آن:** در پنل `Next` ← Config Profile ← Create. پورت‌های inbound Xray را جدا در فایروال باز کنید.

#### Domains & SSL (add later)
- **Panel domain:** دامنه پنل را بدون نصب مجدد عوض یا تنظیم می‌کند (رمزها و داده‌ها دست نمی‌خورند؛ فقط `.env` و ریستارت پنل)، بعد پیشنهاد Nginx + SSL.
- **Node SSL:** برای نودی که بدون گواهی نصب شده؛ compose حفظ می‌شود (SECRET_KEY دست‌نخورده)، فقط mount مربوط به `tls/` اضافه می‌شود.
- **Domains & certificates:** همه دامنه‌ها، وضعیت گواهی و روزهای باقی‌مانده.
- **Validation method:** روش اعتبارسنجی گواهی **دامنه** (`auto` / `http` / `alpn`)؛ جزئیات در بخش «روش اعتبارسنجی گواهی دامنه» پایین‌تر. همان با `server-setup --acme-mode [auto|http|alpn]`.

#### Reality & selfsteal
زیرمنو با دو آیتم.

**Reality & SNI check** — برای انتخاب `dest` مناسب Reality. همه آزمایش‌ها **از دید همین سرور** انجام می‌شود.
- *Check one site:* دامنه (و اختیاری `:پورت`) را می‌گیرد و بررسی می‌کند: TLS 1.3؟ HTTP/2 (`h2`)؟ زمان handshake؟ امضای CDN (Cloudflare، CloudFront، Akamai، Fastly، Bunny)؟ روزهای باقی‌مانده گواهی؟ سازنده گواهی؟ اگر مناسب بود، خطوط `dest` و `serverNames` را برای چسباندن در Config Profile چاپ می‌کند.
- *Scan the built-in list:* حدود ۱۲ سایت معروف را می‌سنجد و آن‌هایی را که TLS 1.3 + h2 دارند و CDN نیستند، بر اساس سرعت handshake رتبه می‌دهد (حدود یک دقیقه).
- دستور: `server-setup --reality-check www.example.com[:443]`.

**Selfsteal site** — یک سایت ظاهراً معمولی که نود به بازدیدکننده نشان می‌دهد.
- *Install or change:* دامنه نود، یکی از سه قالب (صفحه شرکتی، وبلاگ شخصی، پورتال مستندات) و پورت محلی (پیش‌فرض 9443). یک کانتینر `ss-selfsteal` (nginx در Docker، `network_mode: host`) روی `127.0.0.1:پورت` اجرا می‌شود و از گواهی `/opt/remnanode/tls` استفاده می‌کند. **پیش‌نیاز:** اول Node SSL.
- *Show the Xray settings:* چاپ `"dest": "127.0.0.1:9443"`، `serverNames` و `xver`.
- *Remove:* کانتینر و پوشه `/opt/selfsteal` را حذف می‌کند.

#### Servers (fleet)
مدیریت چند سرور (نودها) از یک سرور مرکزی با SSH.
- **Add a server:** نام کوتاه، آدرس، پورت SSH و کاربر را می‌گیرد. یک کلید اختصاصی `ed25519` فقط برای همین ابزار می‌سازد (`/etc/server-setup/fleet_ed25519`). اگر کلید روی سرور مقصد نباشد، یک بار رمز آن سرور را می‌پرسد و کلید را کپی می‌کند (رمز ذخیره نمی‌شود). لیست در `/etc/server-setup/fleet.list` (دسترسی 600).
- **Status of all servers:** جدول زنده: وضعیت (online / reboot / down)، بار، RAM٪، دیسک٪، آپتایم، تعداد کانتینر Docker، وضعیت کانتینر `remnanode`، و نسخه ابزار روی آن سرور. سرور قطع‌شده دلیلش را نشان می‌دهد. دستور: `server-setup --fleet-status`.
- **Open the toolkit on a server:** اسکریپت را به سرور می‌فرستد، نصب می‌کند و ابزار را آنجا باز می‌کند (جلسه SSH تعاملی). با خروج به اینجا برمی‌گردید. برای SSL، فایروال و سخت‌سازی SSH روی نود از همین استفاده کنید.
- **Prepare a new node server:** (نیاز به کاربر root) آپدیت، Docker، UFW (پورت‌های SSH فعلی حفظ، 443 باز، پورت نود فقط برای IP پنل)، Fail2ban. **SSH را عوض نمی‌کند.**
- **Update all servers:** اسکریپت و `apt upgrade` را روی همه اجرا می‌کند.
- **Forget a server:** فقط از فهرست حذف می‌شود؛ کلید روی آن سرور می‌ماند.

#### Panel API (read-only)
- **چه می‌کند:** فقط می‌خواند: لیست نودها (نام، آدرس، connected/DISCONNECTED/disabled، Xray بالا یا پایین، کاربران آنلاین) و شمارنده کاربران. به پنل چیزی نمی‌نویسد.
- **فعال‌سازی:** *Set token and URL*: توکن از پنل (Settings ← API Tokens). اگر پنل روی همین سرور است آدرس لازم نیست (`http://127.0.0.1:3000`)؛ توکن Subscription Page هم خودکار استفاده می‌شود. توکن در `/etc/server-setup/panel-api.token` (600).
- **چک مانیتورینگ `nodes`:** اگر نودی از پنل قطع شود هشدار می‌دهد و با وصل شدن «recovered» می‌فرستد.
- دستور: `server-setup --panel-nodes`.
- *توجه:* مسیرهای API (`/api/nodes`، `/api/system/stats`) ممکن است در نسخه پنل شما فرق کنند؛ فیلدهای نود از مستندات تأیید شده‌اند، ولی روی پنل واقعی امتحان کنید.

#### Reachability & migration
- **Port reachability:** پورت را می‌پرسد و نشان می‌دهد: آیا چیزی گوش می‌دهد؟ (و کدام برنامه) — آیا UFW اجازه می‌دهد؟ — و از چند کشور از طریق check-host.net امتحان می‌کند که از اینترنت باز است یا نه.
- **Migration guide:** راهنمای مرحله‌ای انتقال پنل به سرور جدید (بخش 5.۳).
- **Change the panel IP on this node:** روی سرور **نود** اجرا شود: قاعده فایروال «Remnawave node API (panel only)» را با IP جدید پنل جایگزین می‌کند.

---

### تب Security

#### Firewall (UFW)
- **Secure setup (recommended):** پیش‌فرض deny، SSH محافظت‌شده (فقط از IPهایی که می‌دهید و rate-limit)، پورت‌های عمومی اضافه، و **بستن دور زدن UFW توسط Docker** (پورتی که با `-p 8080:80` منتشر شود حتی اگر UFW ببندد باز می‌ماند؛ این بخش آن را می‌بندد). اگر نود نصب باشد IP پنل را می‌پرسد. با **تایمر برگشت خودکار**: باید از یک ترمینال تازه تأیید کنید، وگرنه قواعد قبلی برمی‌گردند. قبل از هر کاری از قواعد فعلی پشتیبان می‌گیرد.
- **Rules by hand:** (همان منوی تب Security ← «Firewall rules (manual)») قواعد UFW را دستی مدیریت کنید: **Add a rule** (allow / limit / deny / reject، پورت یا بازه مثل `8000:8100`، tcp / udp / هر دو، فقط از یک IP یا محدوده، توضیح)، **Quick add** (وب ۸۰+۴۴۳، WireGuard، OpenVPN، Mosh، DNS، SMTP submission)، **Delete a rule** (انتخاب از فهرست شماره‌دار؛ اگر قاعده پورت SSH را پوشش دهد هشدار می‌دهد)، **Default policies** (incoming / outgoing / routed)، **Logging** (off تا full)، **Ping (ICMP)** (انداختن یا پاسخ‌دادن به ping با ویرایش `before.rules` و پشتیبان `.server-setup.bak`)، **Turn UFW on** (قبل از روشن‌کردن بررسی می‌کند پورت SSH فعلی قاعده‌ی allow/limit دارد و در صورت نبود می‌سازد) و **Reset UFW**. قاعده‌ای که SSH را برای همه ببندد رد می‌شود.
- **Status & audit:** قواعد، پورت‌های در حال گوش دادن و پورت‌های Docker که در معرض اینترنت‌اند.
- **Disable firewall:** خاموش کردن اضطراری.

#### SSH & Fail2ban
- **Harden SSH:** ورود فقط با کلید، root فقط با کلید، محدودیت brute-force (`MaxAuthTries 3`، `LoginGraceTime 30`)، خاموش کردن X11 و agent forwarding، قطع اتصال‌های مرده، و اختیاری **تغییر پورت** (پورت قدیمی تا تأیید باز می‌ماند). اگر هیچ کلید SSH نصب نباشد گزینه‌های مبتنی بر کلید را رد می‌کند. با تایمر برگشت خودکار.
- **Install & configure Fail2ban:** IPهایی را که چند بار ورود SSH را غلط می‌زنند از طریق UFW مسدود می‌کند؛ IP شما هرگز بن نمی‌شود.
- **Change SSH port:** تغییر مستقل پورت با همان سازوکار امن: پورت جدید کنار قدیمی باز می‌شود (UFW خودکار)، از یک ترمینال تازه وارد می‌شوید و تأیید می‌کنید، و فقط بعد (اگر خواستید) پورت قدیمی بسته می‌شود؛ بدون تأیید همه‌چیز برمی‌گردد. تنظیمات سخت‌سازی قبلی حفظ می‌شود. (همان منو در تب Security با نام «SSH port & settings».)
- **SSH settings (by hand):** هر گزینه‌ی sshd جدا و با اعتبارسنجی: `PasswordAuthentication`، `PermitRootLogin`، `PubkeyAuthentication`، `MaxAuthTries`، `LoginGraceTime`، `MaxStartups`، `MaxSessions`، `ClientAliveInterval/CountMax`، `X11Forwarding`، `AllowAgentForwarding`، `AllowTcpForwarding`، `UseDNS`، `LogLevel`، `Compression`، `AllowUsers`، `DenyUsers`، `AllowGroups`، `Banner`، و گزینه‌ی **Modern crypto only** (فقط Cipher/MAC/Kex مدرن). مقدارها در یک فایل جدا `sshd_config.d/00-manual-server-setup.conf` نوشته می‌شوند که **قبل** از فایل پیش‌تنظیم خوانده می‌شود، پس مقدار دستی شما برنده است؛ «Reset» همین فایل را پاک می‌کند. گزینه‌های پرخطر (رمز/کلید/root/چه کسی وارد شود/رمزنگاری) با پشتیبان، `sshd -t`، تایمر برگشت و «ورود از ترمینال دوم» اعمال می‌شوند؛ بقیه با پشتیبان و برگشت خودکار. ابزار جلوی خاموش‌کردن رمز بدون کلید، `PermitRootLogin no` وقتی فقط root کلید دارد، و `DenyUsers` خودتان را می‌گیرد.
- **Fail2ban (all options):** شش دسته: وضعیت jailها، **Quick setup** (همان سه سطح Balanced / Strict / Paranoid)، **Manual values** (`bantime`، `findtime`، `maxretry`، `bantime.increment/factor/maxtime`، روش بن: ufw / iptables / nftables، حالت فیلتر sshd: normal / ddos / aggressive)، **Whitelist** (`ignoreip`)، **Ban / unban** دستی (IP خودتان را بن نمی‌کند) و **Jails** (recidive با مقدارهای دلخواه). مقدارهای دستی در `jail.d/zz-server-setup-custom.local` نوشته می‌شوند که از پیش‌تنظیم قوی‌تر است؛ هر تغییر با `fail2ban-client -t` آزموده می‌شود و در صورت رد، فایل قبلی برمی‌گردد. «Reset» فقط مقدارهای دستی را پاک می‌کند.
- **Status & audit:** تنظیمات مؤثر SSH، کلیدها، jailها و بن‌ها.
- **Unban an IP:** رفع مسدودی.

#### SSH keys
- فهرست کلیدهای `/root/.ssh/authorized_keys` با اثر انگشت (`SHA256:`) و توضیح؛ **Add a key** (یک خط کلید عمومی؛ قالب و تکراری‌بودن بررسی می‌شود) و **Remove a key** (با شماره).
- **ایمنی:** آخرین کلید قابل حذف نیست (قفل‌شدن). قبل از هر تغییر یک `.bak-<زمان>` کنار فایل ساخته می‌شود.

#### Hardening & intrusion protection
نشان «n/6 on» تعداد موارد روشن را می‌گوید.

**تغییرات خطرناک (allow-list و 2FA) از «محافظ تغییر» می‌گذرند:** فایل‌ها پشتیبان می‌شوند، یک تایمر برگشت (۲ دقیقه) فعال می‌شود، و فقط وقتی تأیید می‌شود که از یک **ورود تازه** (ترمینال جدید) کار کند و در ابزار Enter بزنید؛ در غیر این صورت همه چیز خودکار برمی‌گردد.

| آیتم | چه می‌کند | نکته |
|---|---|---|
| **SSH only from my IPs** | SSH فقط از فهرستی از IPها یا محدوده‌ها (UFW). IP خودتان خودکار اضافه می‌شود. | نیاز به UFW فعال. «Remove the allow-list» دوباره SSH را با rate-limit باز می‌کند. |
| **SSH two-factor (TOTP)** | علاوه بر کلید، کد ۶ رقمی از برنامه احراز هویت (Google Authenticator، Aegis، 2FAS). | کاربرانی که راز TOTP ندارند هنوز با کلید وارد می‌شوند (`nullok`) تا همه قفل نشوند. «Turn off» = برگشت به فقط‌کلید. |
| **Panel login protection** | jail برای Fail2ban: IPی که پشت‌سرهم به ورود پنل 401/403/429 بگیرد (شش بار در ۱۰ دقیقه) یک ساعت بن می‌شود؛ لاگ را از کانتینر Nginx می‌خواند و قبل از پورت‌های Docker می‌بندد. | Fail2ban باید نصب باشد. فایل‌ها: `filter.d/server-setup-panel.conf`، `jail.d/server-setup-panel.local`. |
| **Block torrents** | بسته‌هایی با امضای BitTorrent (handshake، DHT، tracker) را در خروج می‌ریزد؛ بسیاری از هاست‌ها بعد از گزارش abuse سرور را تعلیق می‌کنند. | امضا را فقط در ترافیک رمزنشده می‌بیند. قاعده Xray برای شناسایی پروتکل هم نشان داده می‌شود تا در Config Profile بگذارید. سرویس `server-setup-torrent`. |
| **Kernel hardening** | مجموعه امن sysctl: SYN cookies، بدون redirect، `kptr_restrict`، `dmesg_restrict`، بستن BPF غیرمجاز و … | `ip_forward` و `rp_filter` سخت‌گیرانه عمداً دست نمی‌خورند (VPN لازم دارد). فایل `98-server-setup-hardening.conf`. دستور `--harden-kernel on|off|status`. |
| **CrowdSec (all options)** | منوی کامل (همان آیتم «CrowdSec (all options)» در تب Security): **Install / change bouncer** (موتور + bouncer نوع iptables یا nftables یا فقط موتور)، **Bans** (فهرست، بن IP یا محدوده با مدت دلخواه، رفع بن، پاک‌کردن همه؛ IP خودتان را نمی‌پذیرد)، **Whitelist** (فایل parser: IP و CIDR)، **Collections** (نصب/حذف بسته‌های قانون مثل nginx، sshd، base-http-scenarios، http-cve یا هر نام دلخواه، به‌روزرسانی hub)، **Log sources** (افزودن لاگ nginx، journal مربوط به SSH یا هر مسیر و نوع دلخواه)، **Default ban time** (مدت بن پیش‌فرض در `profiles.yaml` با پشتیبان)، **Alerts & metrics**، **Console & hub**، و **Restart / remove**. | *روی سرور واقعی تست نشده.* مخزن رسمی CrowdSec را اضافه می‌کند. هر تغییر فایل با `crowdsec -t` آزموده می‌شود و در صورت خطا برمی‌گردد. کلید Console را ابزار نمی‌گیرد؛ دستور را خودتان اجرا می‌کنید تا کلید در تاریخچه‌ی ابزار نماند. |
| **Scanners (Lynis, ClamAV)** | ممیزی Lynis و اسکن بدافزار ClamAV **فقط وقتی اجرا کنید**. | هیچ کار پس‌زمینه‌ای نمی‌سازد. |

دستور: `server-setup --torrent-block on|off|status`.

#### Audit & extra tools
- **Security score:** نمره امنیتی با راه رفع برای هر یافته. (`--security-score`)
- **Exposure report:** هر پورت در حال گوش دادن: فقط محلی، باز، یا مسدود با UFW؛ شامل پورت‌های Docker. (`--exposure`)
- **auditd:** ثبت تغییرات کاربران، sudo، SSH، Docker، `.env` پنل و فایروال.
- **rkhunter:** اسکن rootkit در صورت تقاضا (بدون cron).

---

### تب Backup

**چه چیزی بکاپ می‌شود** (قابل انتخاب): `db` (دامپ PostgreSQL)، `panel` (فایل‌های `.env` و compose)، `nginx` (پیکربندی و گواهی‌ها)، `sub` (صفحه اشتراک)، `node` (compose و tls)، `acme` (حساب و گواهی‌های acme.sh)، `system` (فقط مرجع). هر بکاپ یک آرشیو `srvbk-<host>-<زمان>.tar.gz` (با `.enc` اگر رمزگذاری شده) است به‌همراه `.sha256` و `.info` (خلاصه متنی بدون رمز). پوشه پیش‌فرض: `/var/backups/server-setup`.

**یکپارچگی:** checksum کل آرشیو، CRC فشرده‌سازی، `SHA256SUMS` تک‌تک فایل‌ها، و `pg_restore --list` برای دامپ.

| آیتم | کار |
|---|---|
| **Backup now** | یک بکاپ کامل، تأییدشده؛ اگر روشن باشد به سرور SSH و/یا تلگرام هم می‌فرستد و نتیجه را اطلاع می‌دهد (موفق یا ناموفق، روی همه کانال‌های اطلاع‌رسانی). دستور: `--backup`. |
| **Restore** | از همین سرور، از سرور SSH یا هر فایل. قبل از بازیابی یک **snapshot ایمنی** از وضعیت فعلی می‌گیرد؛ بازیابی پایگاه‌داده «همه یا هیچ» است. اگر بکاپ رمزدار است کلید لازم است (محتوای `backup.key` سرور مبدأ). دستور: `--restore FILE [--components db,panel,...] [--key-file F] --yes`. |
| **Backups** | فهرست همه بکاپ‌ها با تاریخ، اندازه و رمزگذاری؛ Verify (سریع یا `--deep`)، جزئیات، حذف. |
| **Schedule** | هر روز / دو بار در روز / هفتگی (یکشنبه‌ها) در ساعت دلخواه با تایمر `server-setup-backup`؛ *Run the scheduled job now* برای تست. خطاها اطلاع داده می‌شوند. |
| **Settings** | پوشه بکاپ؛ چه چیزی در بکاپ باشد؛ نگهداری (پیش‌فرض ۷ روزانه، ۴ هفتگی، ۳ ماهانه)؛ رمزگذاری؛ تلگرام؛ سرور SSH. |

**رمزگذاری:** `openssl AES-256-CBC` با PBKDF2 (۶۰۰٬۰۰۰ دور) و یک کلید تصادفی در `/etc/server-setup/backup.key`. **به‌شدت توصیه می‌شود.** از *Show the key* یک نسخه بیرون از این سرور نگه دارید؛ بدون کلید، بکاپ رمزدار قابل بازیابی نیست. *Create a new key* بکاپ‌های قدیمی را با کلید قدیمی نگه می‌دارد.

**سرور SSH:** بکاپ‌ها با `scp` به سرور دیگری که کنترل می‌کنید (storage box یا VPS دوم) کپی می‌شوند؛ ابزار کلید عمومی را نشان می‌دهد که باید در `~/.ssh/authorized_keys` آن سرور بگذارید.

**دستورها:** `--backup [--quiet] [--no-upload]`، `--list-backups`، `--verify [FILE|latest] [--deep]`، `--restore …`، `--prune-backups`.

> نکته: **بکاپ بدون آزمایش بازیابی بکاپ نیست.** `--verify --deep` را گاهی اجرا کنید و حداقل یک بار بازیابی را روی سرور آزمایشی تمرین کنید.

---

### تب Monitor

#### Live dashboard
داشبورد زنده با چهار نما: **Overview** (CPU کل و هر هسته، RAM بخش‌بخش شامل کش، swap، دیسک‌ها، شبکه، همه با نمودار روند)، **Processes** (پرمصرف‌ترین‌ها)، **Disks & network**، **Containers**. کلیدها: `Tab` تعویض نما، `p` توقف، `q` خروج. خروجی یک‌باره: `server-setup --stats`.

#### Check now
همه چک‌های فعال را یک بار اجرا می‌کند و چیزی نمی‌فرستد و تغییر نمی‌دهد؛ می‌گوید چه سالم است و چه نه.

#### Schedule
تایمر `server-setup-monitor`: هر ۱، ۵ (پیشنهادی)، ۱۵ یا ۳۰ دقیقه. روش هشدار: **یک بار هشدار، بعد پیام «recovered»**؛ هشدار باز طبق «تکرار» (پیش‌فرض هر ۲۴ ساعت) یادآوری می‌شود.

#### Telegram
ساخت بات با @BotFather، توکن را وارد کنید؛ ابزار توکن را با `getMe` تأیید می‌کند، @username را نشان می‌دهد و **chat id را خودکار پیدا می‌کند** (چت خصوصی، گروه، کانال؛ نام کانال با @ هم پذیرفته می‌شود). بعد از وارد کردن توکن، حتماً یک پیام به بات بدهید (یا بات را ادمین کانال کنید و در کانال پیام بگذارید). *Send a test message* برای آزمایش. تنظیمات مشترک بین بکاپ و مانیتور در `/etc/server-setup/notify.conf` است.

#### Checks & thresholds
**چک‌ها** (با Space روشن/خاموش):

| چک | چه چیزی را می‌پاید |
|---|---|
| `containers` | همه اجزای نصب‌شده باید running و healthy باشند |
| `docker` | خود سرویس Docker |
| `disk` | پر شدن دیسک ریشه (پیش‌فرض هشدار از ۸۵٪) |
| `memory` | RAM آزاد (هشدار زیر ۱۰٪) |
| `load` | بار CPU برای هر هسته (بالای ۲، سه بار پشت‌سرهم) |
| `certs` | روزهای باقی‌مانده گواهی‌ها (کمتر از ۱۴) |
| `ssh` | اطلاع از ورودهای موفق SSH |
| `bans` | بن‌های جدید Fail2ban |
| `reboot` | نیاز به ریبوت بعد از آپدیت |
| `backup` | آخرین بکاپ ناموفق یا قدیمی‌تر از ۴۸ ساعت |
| `traffic` | سهمیه ترافیک ماهانه (۸۰٪ و ۱۰۰٪؛ نیاز به vnstat و تعیین سهمیه) |
| `temp` | دمای CPU (پیش‌فرض ۸۵°C)؛ فقط جایی که سنسور هست، روی بیشتر VPSها چیزی نمی‌گوید |
| `inodes` | پر شدن inode (پیش‌فرض ۹۰٪) |
| `conns` | افت ناگهانی اتصال‌ها (زیر ۴۰٪ حد معمول؛ فقط وقتی میانگین ≥ ۳۰ باشد) |
| `nodes` | نودی که ارتباطش با پنل قطع شده (نیاز به توکن API پنل) |

**آستانه‌ها (Thresholds):** درصد دیسک، حداقل رم آزاد، بار هر هسته، روز گواهی، عمر بکاپ، فاصله یادآوری، دمای CPU، inode، و درصد افت اتصال. ذخیره در `/etc/server-setup/monitor.conf`.

> اگر قبلاً لیست چک‌ها را دستی ذخیره کرده بودید، چک‌های جدید (`traffic temp inodes conns nodes`) را از «Choose the checks» روشن کنید.

#### Recent alerts
آخرین هشدارها و بازیابی‌ها (`/var/lib/server-setup/monitor.log`).

#### Notification channels
هشدارهای مانیتور و پیام بکاپ به **همه** کانال‌های تنظیم‌شده می‌رود، کنار تلگرام. اگر یکی خراب باشد بقیه می‌رسند؛ فقط اگر **همه** شکست بخورند بعداً دوباره تلاش می‌شود.

| کانال | تنظیم |
|---|---|
| **ntfy** | برنامه ntfy را روی گوشی نصب کنید و روی یک نام موضوع (topic) سخت‌حدس مشترک شوید؛ همان نام یا آدرس کامل سرور خودتان را وارد کنید. توکن دسترسی اختیاری است. هشدارهای 🔴 با اولویت بالا می‌روند. |
| **Discord** | Channel settings ← Integrations ← Webhooks ← New webhook ← Copy URL. |
| **Webhook** | هر آدرس که JSON بپذیرد: `{"host":"…","text":"…","time":…}` (Uptime Kuma، n8n، Home Assistant، بات‌های Slack‑مانند). |
| **E-mail (SMTP)** | آدرس مثل `smtps://smtp.gmail.com:465` (یا `smtp://host:587` برای STARTTLS)، کاربر، رمز (برای Gmail «رمز برنامه»)، گیرنده و فرستنده. بدون نیاز به نصب MTA. |
| **Heartbeat (dead-man switch)** | یک آدرس ping از healthchecks.io یا Push monitor در Uptime Kuma؛ مانیتور در هر اجرا آن را صدا می‌زند و **اگر ping‌ها قطع شود، آن سرویس به شما هشدار می‌دهد**. تنها راه فهمیدن مرگ کل سرور یا تایمر. |
| **Send a test to every channel** | همه را تست می‌کند و برای هر کانال نتیجه را می‌گوید. دستور: `--notify-test`. |

رمزها و آدرس‌های webhook در `/etc/server-setup/notify.conf` (600) هستند و از stdin به curl می‌روند، نه خط فرمان.

#### Daily / weekly report
خلاصه وضعیت در ساعت دلخواه (به وقت سرور): CPU، RAM، دیسک‌ها، شبکه، تعداد کانتینر، ترافیک امروز و این ماه (نسبت به سهمیه)، تلاش‌های ناموفق SSH در ۲۴ ساعت، بن‌های Fail2ban، تعداد بسته‌های قابل ارتقا (و «REBOOT REQUIRED»)، وضعیت آخرین بکاپ. *Daily*، *Weekly (Mondays)*، *Preview* (فقط نمایش)، *Send now*. تایمر: `server-setup-report`. دستور: `server-setup --report [daily|weekly] [--print]`.

#### Connections per client
پورت را می‌پرسد (خالی = همه) و اتصال‌های برقرار را به تفکیک IP کلاینت با نوار نشان می‌دهد؛ اگر یک آدرس بیش از ۴۰٪ اتصال‌ها را داشته باشد (و جمعاً ≥ ۵۰) هشدار می‌دهد. برای پیدا کردن یک کلاینت پرمصرف یا حمله.

---

### تب Manage

(مدیریت اجزای نصب‌شده Remnawave)

| آیتم | کار |
|---|---|
| **Status overview** | وضعیت، سلامت و ایمیج هر جزء؛ خلاصه Docker و دیسک. `--status` |
| **Updates** | *Check*: مقایسه digest ایمیج‌ها با رجیستری، **چیزی pull نمی‌کند** (`--check-updates`). *Update components*: انتخاب اجزا، **بکاپ اول**، برگشت خودکار در صورت شکست (`--update [panel nginx sub node] [--no-backup] [--no-rollback] --yes`). *Roll back*: برگشت به ایمیج‌های قبل از آخرین آپدیت (`--rollback <جزء> --yes`). |
| **Start · stop · restart** | ترتیب امن: هنگام start اول پنل، هنگام stop آخر پنل. `--start/--stop/--restart` |
| **Logs** | مرور آخرین خطوط یا دنبال کردن زنده، برای هر کانتینر پشته. |
| **Resources & disk** | CPU، حافظه و شبکه هر کانتینر؛ مصرف دیسک Docker و آنچه پاک‌شدنی است. |
| **Uninstall a component** | اول بکاپ، بعد توقف و حذف. حجم‌های داده می‌مانند مگر بخواهید (`--volumes`)؛ فایل‌ها به پوشه «سطل» می‌روند نه نابودی کامل. `--uninstall <جزء> [--volumes] [--no-backup] --yes` |
| **bedolaga-bot** | ربات تلگرام Remnawave-Bot؛ نصب، تنظیم `.env`، اجرا، لاگ، آپدیت، بکاپ. توضیح کامل در [بخش ۶.۱](#61-bedolaga-bot). `--bedolaga` |

### 6.1 bedolaga-bot

منوی **Manage ‹ bedolaga-bot** ربات [Remnawave-Bot](https://github.com/shoreshvan/Remnawave-Bot) را دقیقاً با همان ترتیب دستی شما نصب و مدیریت می‌کند. نشان کنار منو یکی از این‌هاست: `not installed` / `installed, not started` / `running` / وضعیت دیگر کانتینر.

**نصب راهنما‌شده (Install guided)** — به همین ترتیب:

1. **پیش‌نیاز:** اگر Docker (با compose) یا git نباشد نصب را پیشنهاد می‌دهد.
2. **کلون:** پیش‌فرض `https://github.com/shoreshvan/Remnawave-Bot.git` در `/opt/bedolaga-bot` (هر دو را می‌توانید عوض کنید؛ فقط آدرس `https://`). اگر پوشه پر و کلون نباشد، چیزی را خراب نمی‌کند و رد می‌شود.
3. **ورود به پوشه و ساخت دایرکتوری‌ها:**
   `mkdir -p ./logs ./data ./data/backups ./data/referral_qr`
   `chmod -R 755 ./logs ./data`
   `sudo chown -R 1000:1000 ./logs ./data`
   (ابزار پوشه‌های `./uploads` و `./locales` را هم که compose مونت می‌کند اضافه می‌کند.)
4. **`cp .env.example .env`** — فقط اگر `.env` از قبل نباشد؛ فایل موجود هرگز بازنویسی نمی‌شود. دسترسی فایل ۶۰۰ است.
5. **ویزارد تنظیمات** (به‌جای `nano .env`؛ بعداً هم از «Settings wizard» قابل اجراست):
   `BOT_TOKEN` (ورودی مخفی)، `ADMIN_IDS`، `BOT_RUN_MODE` (webhook یا polling)، `WEBHOOK_URL` (مثلاً `https://hooks.domain.com`)، `WEBHOOK_PATH` (پیش‌فرض `/webhook`)، `WEBHOOK_SECRET_TOKEN` (خودکار ساخته می‌شود)، `WEB_API_ENABLED`، `WEB_API_PORT` (۸۰۸۰)، `WEB_API_ALLOWED_ORIGINS`، `WEB_API_DEFAULT_TOKEN` (خودکار)، `REMNAWAVE_API_URL`، `REMNAWAVE_API_KEY`.
   هر مقدار اعتبارسنجی می‌شود؛ رمزها هرگز کامل چاپ نمی‌شوند. اگر `.env.example` حاوی کلیدی باشد که ویزارد نمی‌شناسد، دست‌نخورده می‌ماند.
6. **اجرا:** `docker compose -f docker-compose.local.yml up -d --build` (فایل compose را از «Start · stop ‹ Compose file» می‌توانید به `docker-compose.yml` عوض کنید). بعد از اجرا پیشنهاد دیدن لاگ (`docker compose logs -f`) می‌دهد.

**بقیه آیتم‌ها**

| آیتم | کار |
|---|---|
| Status | پوشه، نسخه (git)، وضعیت کانتینرها، و تست `/health` با هدر `X-API-Key` (توکن فقط از stdin به curl می‌رود، نه آرگومان). |
| Cabinet (web) | زیرمنوی کابینت وب؛ بخش [۶.۲](#62-cabinet-کابینت-وب). |
| Edit .env by hand | تنظیم/جستجو/غیرفعال/بازگرداندن به مقدار نمونه‌ی هر کلید از حدود ۵۰۰ کلید `.env.example`، باز کردن ویرایشگر (با بررسی خطوط نامعتبر)، و بازگردانی از ۱۰ نسخه‌ی آخر `.env.bak-*`. کلید رمزی در نمایش ماسک می‌شود. |
| Start · stop · restart | build+start، restart، **Apply .env changes**، stop، down (داده‌ها می‌مانند). ⚠️ `docker compose restart` فایل `.env` را دوباره **نمی‌خواند**؛ بعد از هر تغییر در `.env` گزینه‌ی «Apply .env changes» (ساخت دوباره‌ی کانتینر bot) را بزنید. |
| Logs | دنبال کردن زنده، ۲۰۰ خط آخر، فقط سرویس bot. |
| Update | `git fetch` ← نمایش کامیت‌های جدید ← تأیید ← بکاپ `.env` ← `git pull --ff-only` ← rebuild. اگر حجم قدیمی PostgreSQL 15 باشد هشدار می‌دهد قبل از شروع `make pg-upgrade` را اجرا کنید. |
| Webhook & reverse proxy | وضعیت ثبت‌شده‌ی webhook در تلگرام (`getWebhookInfo`)، بلوک Nginx آماده‌ی کپی، **«Create the Nginx site for me»** (گواهی SSL + سرور بلاک در Nginx پنل، با تست قبل از اعمال)، تست Web API. |
| Backup | آرشیو `.env` + `data` + `uploads` + `locales` و dump پایگاه داده (`pg_dump`) در `/var/lib/server-setup/bedolaga-backups` (دسترسی ۷۰۰/۶۰۰). |
| Remove | کانتینرها را پایین می‌آورد؛ حجم‌های داده فقط اگر کلمه‌ی `DELETE` را تایپ کنید پاک می‌شوند. |

**وب‌هوک و دامنه:** ربات در حالت webhook همان وب‌سرور Web API را استفاده می‌کند و پورتش فقط روی `127.0.0.1` باز است. دامنه‌ی `hooks…` باید در DNS به این سرور اشاره کند؛ بعد «Webhook & reverse proxy › Create the Nginx site for me» گواهی SSL می‌گیرد، یک سرور بلاک (همه‌ی مسیرها به `remnawave_bot:PORT` روی شبکه‌ی `remnawave-network`) در Nginx پنل می‌گذارد، آن را در یک کانتینر موقت تست می‌کند و فقط بعد از موفق بودن تست Nginx را دوباره می‌سازد (چند ثانیه قطعی پنل). اگر Nginx پنل را دوباره نصب کنید، این سایت‌ها خودکار برمی‌گردند. اگر Nginx دیگری دارید، «Nginx block to copy» همان بلوک را چاپ می‌کند.

**هشدار امنیتی:** اگر `WEB_API_BIND=0.0.0.0` بگذارید، Docker پورت را از UFW رد می‌کند و Web API روی اینترنت باز می‌شود؛ «Settings wizard» و `bb_issues` این را گوشزد می‌کنند.


### 6.2 Cabinet (کابینت وب)

زیرمنوی **Manage ‹ bedolaga-bot ‹ Cabinet (web)** رابط وب [bedolaga-cabinet](https://github.com/BEDOLAGA-DEV/bedolaga-cabinet) را نصب می‌کند: **روش ب** مستندات (ساخت از سورس). همه‌چیز روی **یک سرور** است: پنل، ربات، و کابینت؛ Nginx پنل (`remnawave-nginx`) فایل‌های کابینت را سرو می‌کند و `/api/*` را به ربات می‌فرستد.

**معماری:** `مرورگر → remnawave-nginx → /api/* → remnawave_bot:8080` و `/* → /srv/cabinet` (فایل‌های ثابت). کابینت فقط فایل استاتیک است؛ خودش سرور ندارد.

**نصب راهنما‌شده (Install guided)** — به همین ترتیب:

| مرحله | کار |
|---|---|
| پیش‌نیاز | ربات باید نصب باشد (و نسخه‌اش ≥ v3.33.0). Docker و git را در صورت نبودن نصب می‌کند. هشدار اگر RAM کمتر از ۱٫۵ گیگ باشد (ساخت Node حافظه می‌خواهد). |
| سؤال‌ها | آدرس مخزن کابینت (پیش‌فرض مخزن رسمی؛ **هر `https://` دلخواه، مثلاً فورک خودتان**)، پوشه‌ی سورس (`/opt/bedolaga-cabinet`)، پوشه‌ی سرو (`/srv/cabinet`)، username ربات (از تلگرام با `getMe` پیشنهاد می‌شود)، نام و لوگو، دامنه‌ی کابینت، آیا دکمه‌ی mini app ربات به کابینت اشاره کند. |
| ۱ | `git clone` مخزن کابینت |
| ۲ | `cp .env.example .env` و تنظیم `VITE_API_URL=/api`، `VITE_TELEGRAM_BOT_USERNAME`، `VITE_APP_NAME`، `VITE_APP_LOGO` |
| ۳ | `docker compose build cabinet-frontend` (چند دقیقه) |
| ۴ | `docker compose create` ← `docker cp cabinet_frontend:/usr/share/nginx/html/. ./cabinet-dist/` ← `docker compose rm -sf` |
| ۵ | کپی `cabinet-dist` به `/srv/cabinet` (پوشه‌ی غیرخالی که ساخته‌ی این ابزار نیست رد می‌شود) |
| ۶ | گواهی SSL برای دامنه، سرور بلاک در `nginx.conf`، mount گواهی و `/srv/cabinet` در compose، تست در کانتینر موقت، ساخت دوباره‌ی Nginx |
| ۷ | `.env` ربات: `CABINET_ENABLED=true`، `CABINET_URL`، `CABINET_ALLOWED_ORIGINS`، `CABINET_JWT_SECRET` (تصادفی، فقط اگر خالی بود) و اختیاری `MINIAPP_CUSTOM_URL`؛ سپس کانتینر bot دوباره ساخته می‌شود |
| پایان | چک زنده‌ی `https://دامنه/` و `/api/cabinet/branding` و یادآوری BotFather |

**بعد از نصب، یک کار دستی لازم است:** در @BotFather: `Bot Settings › Domain` را روی دامنه‌ی کابینت بگذارید، وگرنه ورود با تلگرام کار نمی‌کند.

**بقیه‌ی آیتم‌ها**

| آیتم | کار |
|---|---|
| Status | مخزن، نسخه، تعداد فایل‌های منتشرشده و زمان ساخت، مقدارهای VITE، سایت Nginx و تاریخ انقضای گواهی، `CABINET_*` ربات (رمزها ماسک)، چک زنده. کد 502/504 یعنی ربات بالا نیست یا روی `remnawave-network` نیست؛ 404 یعنی `CABINET_ENABLED` فعال نیست یا ربات بعد از تغییر `.env` دوباره ساخته نشده. `--cabinet` |
| Update & rebuild | `git pull --ff-only` و ساخت دوباره، یا فقط ساخت دوباره. فایل‌های منتشرشده فقط بعد از موفق بودن ساخت جایگزین می‌شوند؛ اگر ساخت شکست بخورد سایت همان‌طور که بود می‌ماند. |
| Branding & bot username | تغییر مقدارهای VITE و ساخت دوباره. (نام و لوگو را ربات هم از پنل ادمین می‌خواند.) |
| Nginx site & SSL | ساخت یا تغییر سایت، چاپ سرور بلاک برای Nginx دیگر، حذف سایت. |
| Bot settings | نمایش `CABINET_*`، اعمال دوباره، رمز JWT جدید (همه‌ی کاربران خارج می‌شوند). |
| Remove | حذف سرور بلاک و گواهی، حذف فایل‌های منتشرشده؛ پوشه‌ی سورس فقط با تأیید. |

**ایمنی تغییرات Nginx:** هر تغییر بین دو مارکر `# >>> server-setup bedolaga … >>>` است، قبلش از `nginx.conf` و compose کپی گرفته می‌شود، در کانتینر موقت با `nginx -t` تست می‌شود، و در صورت خطا فایل‌ها برگردانده می‌شوند. آدرس ربات هنگام درخواست resolve می‌شود (`resolver 127.0.0.11`)، پس اگر کانتینر ربات خاموش باشد Nginx پنل بالا می‌آید و فقط `/api` خطای 502 می‌دهد.


### روش اعتبارسنجی گواهی دامنه

تا نسخه ۲.۵ گواهی دامنه فقط با `--alpn --tlsport 8443` (دستور مستندات Remnawave) گرفته می‌شد. مرجع صدور گواهی (CA) اعتبارسنجی TLS-ALPN را فقط روی پورت **۴۴۳** انجام می‌دهد؛ پس این روش فقط وقتی کار می‌کند که ۴۴۳ به پورت ۸۴۴۳ برسد. از نسخه ۲.۶.۰ سه حالت هست:

| حالت | رفتار |
|---|---|
| `auto` (پیش‌فرض) | اول `http-01` روی پورت **۸۰**؛ اگر پورت ۸۰ اشغال بود یا شکست خورد، `TLS-ALPN` روی ۸۴۴۳. فقط یکی از دو پورت باید آزاد باشد. |
| `http` | فقط `http-01` روی ۸۰ (با `socat`)؛ همه‌ی CAها پشتیبانی می‌کنند و قابل‌اتکاترین است. |
| `alpn` | رفتار قدیمی: فقط ۸۴۴۳. |

- UFW: در `auto` هر دو پورت (۸۰ و ۸۴۴۳) پیشنهاد باز شدن می‌شوند؛ در `http` فقط ۸۰؛ در `alpn` فقط ۸۴۴۳.
- تمدید خودکار همان روشی را که گواهی با آن صادر شده تکرار می‌کند (acme.sh آن را ذخیره می‌کند). برای عوض کردن روش یک گواهی موجود، همان را دوباره صادر کنید.
- گواهی **IP** به این تنظیم کاری ندارد و همیشه `http-01` روی ۸۰ است.
- تنظیم در `/etc/server-setup/main.conf` (کلید `acme_mode`) ذخیره می‌شود؛ متغیر محیطی `ACME_MODE` بر آن مقدم است.
- **روی سرور واقعی تست نشده:** اگر قبلاً گواهی با ۸۴۴۳ مشکل داشت، حالت `http` یا `auto` را امتحان کنید و خروجی `--doctor` را ببینید.

### SSL برای IP

از ژانویه ۲۰۲۶ Let's Encrypt برای **آدرس IP** هم گواهی می‌دهد. ابزار در هر جایی که گواهی لازم است می‌پرسد: **دامنه** (پیشنهادی) یا **IP همین سرور**. با IP:

| موضوع | رفتار |
|---|---|
| CA و پروفایل | فقط Let's Encrypt، پروفایل `shortlived` (`--server letsencrypt --certificate-profile shortlived`). |
| اعتبار و تمدید | حدود **۶ روز**؛ acme.sh با `--days 3` هر ۳-۴ روز تمدید می‌کند (cron روزانه). بعد از هر تمدید Nginx/نود ری‌لود/ری‌استارت می‌شود. |
| اعتبارسنجی | `http-01` روی پورت **80** (با `socat`). پورت 80 باید آزاد و باز بماند. در UFW فقط 80 (و 443) باز می‌شود، نه 8443. (گواهی دامنه روش خودش را دارد: بخش بالا.) |
| IP قابل قبول | IPv4 عمومی؛ بازه‌های خصوصی و رزرو (10/8، 172.16/12، 192.168/16، 127/8، CGNAT، 169.254/16 و ...) رد می‌شوند. IP پیشنهادی از اینترنت تشخیص داده می‌شود و می‌توانید عوضش کنید. اگر IP روی کارت شبکه نباشد (NAT) هشدار می‌دهد. |
| acme.sh قدیمی | اگر `--certificate-profile` را نشناسد، `acme.sh --upgrade` اجرا می‌شود؛ اگر باز هم نشناخت متوقف می‌شود. |

**Nginx پنل با IP:** مرورگر و کلاینت‌ها برای IP نام میزبان (SNI) نمی‌فرستند، پس سایت پنل `default_server` می‌شود و بلوک «رد کردن هر نام ناشناس» (پنل محافظت‌شده) **حذف** می‌شود: هر کس `https://IP/` را باز کند صفحه‌ی ورود پنل را می‌بیند. OCSP stapling هم برداشته می‌شود (گواهی IP ندارد). فقط **یک** سایت می‌تواند روی خود IP باشد؛ صفحه‌ی اشتراک، کابینت و webhook همیشه دامنه می‌خواهند و کنار آن کار می‌کنند.

**نود با IP:** گواهی در `/opt/remnanode/tls` با IP در SAN ساخته می‌شود؛ کلاینت باید به خود IP وصل شود تا نام تطبیق کند.

**وضعیت:** در «Domains & certificates» گواهی IP با عبارت «IP cert (short-lived)» و روزهای باقی‌مانده دیده می‌شود (کمتر از ۱ روز زرد، منقضی قرمز).


---

### Doctor و Dry-run

#### Doctor (`--doctor`)

یک گزارش **فقط‌خواندنی** از کل سرور (هیچ چیزی را تغییر نمی‌دهد و رازی چاپ نمی‌کند). هر خط `[ OK ]`، `[WARN]` یا `[FAIL]` است و زیر هر مشکل راه رفعش نوشته می‌شود.

| بخش | چه چیزی را می‌بیند |
|---|---|
| System | بار CPU، رم و swap، دیسک و inode، ریبوت معلق، ساعت، سرویس‌های failed، OOM kill در ۷ روز |
| Network | DNS، HTTPS به گیت‌هاب، IPv4 عمومی، IPv6 |
| Docker | daemon، افزونه‌ی compose، source اپتِ اشتباه (404)، `daemon.json` معتبر، محدودیت اندازه‌ی لاگ کانتینرها، ایمیج‌های بی‌صاحب |
| Containers | وضعیت هر کانتینر (unhealthy، crash loop، exited، تعداد ری‌استارت)، و نبودن کانتینرِ جزئی که پوشه‌اش نصب است |
| Nginx | `nginx -t` روی کانتینر زنده، حالت سایت (محافظت‌شده / IP) |
| Certificates | روزهای باقی‌مانده‌ی هر گواهی، cron تمدید، سرویس cron |
| Domain names | A رکورد هر دامنه (پنل، اشتراک، کابینت، webhook، نود) در برابر IP این سرور |
| Firewall and ports | UFW فعال، قفل نشدن SSH، پورت‌های عمومی، دیتابیس/Docker API بیرون‌مانده |
| Services | ssh، docker، fail2ban، crowdsec، cron، chrony |
| Logs | خطاهای journal و تلاش‌های ناموفق SSH در ۲۴ ساعت |
| Backups, alerts, secrets | سن آخرین بکاپ، تایمر، کانال اعلان، مانیتور، مجوز ۶۰۰ فایل‌های حاوی رمز |

```bash
sudo server-setup --doctor            # روی صفحه
sudo server-setup --doctor --save     # + ذخیره در /var/lib/server-setup/doctor-<زمان>.txt (بدون رنگ، مناسب پیوست گزارش باگ)
sudo server-setup --doctor --offline  # بدون تست اینترنت و DNS
```

کد خروج: `0` همه‌چیز خوب، `1` فقط هشدار، `2` مشکل جدی (برای cron یا اسکریپت). در منو: **More ← Doctor**. وقتی باگی گزارش می‌دهید، خروجی `--doctor --save` را هم بفرستید.

#### Dry-run (`--dry-run`)

پیش‌نمایش: **هیچ مرحله‌ای اجرا نمی‌شود**، فقط فهرست می‌شود.

```bash
sudo server-setup --dry-run              # منو؛ تسک‌های نصب فقط مراحلشان را نشان می‌دهند
sudo server-setup --dry-run --doctor     # دستورهای فقط‌خواندنی عادی اجرا می‌شوند
```

- مرحله‌های `run` (نصب Docker، پنل، Nginx + SSL، اشتراک، نود، دامنه‌ها، به‌روزرسانی سیستم، Full setup) فقط با `[dry-run] [3/8] …  (not executed)` نمایش داده می‌شوند. پرسش‌ها پرسیده می‌شوند (تا ببینید چه مسیری می‌رود) ولی خلاصه‌ی «نصب شد» و دنبال‌کردن لاگ نمایش داده نمی‌شود.
- ذخیره‌ی تنظیمات (`cfg_set` / `cfg_del`) انجام نمی‌شود.
- دستورهای تغییردهنده (`apt-get`، `dpkg`، `systemctl start/stop/restart/enable`، `ufw`، `docker run/exec/compose up…`، `sysctl -w`، `crontab`، `git clone`، ساخت کاربر، reboot) اگر بیرون از یک مرحله صدا زده شوند فقط چاپ می‌شوند؛ شکل فقط‌خواندنی‌شان (`ufw status`، `docker ps`، `systemctl is-active`…) عادی اجرا می‌شود.
- در **منو** فقط تسک‌های نصب باز هستند (Update، Docker، Panel، Nginx، Subscription، Node، Domains، Full setup، System check، Doctor). بقیه‌ی آیتم‌ها (SSH، UFW، کلیدها، بک‌آپ، bedolaga و…) تنظیم را مستقیم عوض می‌کنند، پس در dry-run یک پیام «پیش‌نمایش ندارد» می‌دهند.
- در **خط فرمان** فقط دستورهای فقط‌خواندنی کار می‌کنند (`--status`، `--doctor`، `--exposure`، `--checklist`، `--list-backups`، `--verify`، …). هر دستور دیگر (مثل `--restore`، `--update`) پیام «نمی‌شود پیش‌نمایش داد» می‌دهد و **هیچ کاری انجام نمی‌دهد**.
- محدودیت صادقانه: نوشتن مستقیم فایل (`cp`، `mv`، `sed -i`، `>`) بیرون از مرحله‌ها محافظت نمی‌شود؛ به همین دلیل منوی dry-run محدود به تسک‌های بالاست. پوشه‌ی تنظیمات و لاگ خود ابزار ممکن است ساخته شود. dry-run جای تست روی یک VM را نمی‌گیرد.
- متغیر محیطی `SS_DRY=1` همان `--dry-run` است.

---

### تب More

| آیتم | کار |
|---|---|
| **Run full setup** | آپدیت سیستم و نصب Docker با یک نمایش پیشرفت یکپارچه. |
| **Doctor (full diagnosis)** | تشخیص فقط‌خواندنی کل سرور؛ توضیح در بخش «Doctor» پایین‌تر. |
| **System check** | سیستم‌عامل، root، دیسک، رم، DNS، اینترنت، ساعت، ریبوت معلق، پورت‌های آزاد، وضعیت Docker؛ می‌گوید قبل از شروع چه چیزی را درست کنید. |
| **Toolkit: install & update** | *Check for a new version*؛ *Install the new version* (دانلود، sha256 + syntax، کپی برگشت، ریستارت)؛ *Roll back*؛ *Set update source* (آدرس https و توکن در صورت خصوصی بودن)؛ *Install to the system* (فرمان `server-setup`)؛ *Toolkit information*. |
| **View log** | آخرین خطوط `/var/log/server-setup.log`. |
| **Display settings** | رنگ تم، تست glyph و توصیه فونت، ماوس، تیره/روشن. |
| **Keys & tips** | همه کلیدها. |
| **Exit** | خروج. |

---

## 7. دستورهای خط فرمان

همه به‌صورت `sudo server-setup <دستور>` اجرا می‌شوند و بدون ترمینال هم کار می‌کنند (برای cron/تایمر).

| دستور | کار |
|---|---|
| *(بدون دستور)* | منوی تعاملی |
| `--help` / `--version` | راهنما / نسخه |
| `--dry-run` | پیش‌نمایش (بدون اجرا)؛ همراه منو یا یک دستور فقط‌خواندنی |
| `--doctor [--save] [--offline]` | تشخیص فقط‌خواندنی کل سرور؛ کد خروج 0/1/2 |
| `--acme-mode [auto\|http\|alpn]` | روش اعتبارسنجی گواهی دامنه (بدون آرگومان: نمایش) |
| `--install` | نصب فرمان `server-setup` در سیستم |
| `--check-update` / `--self-update [--force] [--yes]` | بررسی / نصب نسخه جدید ابزار |
| `--set-update-url URL` | ذخیره آدرس منبع |
| `--set-update-token` | ذخیره توکن منبع خصوصی (از stdin) |
| `--backup [--quiet] [--no-upload]` | بکاپ فوری |
| `--list-backups` | فهرست بکاپ‌ها |
| `--verify [FILE\|latest] [--deep]` | بررسی بکاپ |
| `--restore FILE [--components …] [--key-file F] --yes` | بازیابی |
| `--prune-backups` | اجرای قوانین نگهداری |
| `--status` | وضعیت اجزا |
| `--check-updates` | بررسی ایمیج‌های جدید |
| `--update [اجزا] [--no-backup] [--no-rollback] --yes` | آپدیت اجزا |
| `--rollback <جزء> --yes` | برگشت ایمیج |
| `--start` / `--stop` / `--restart` | کنترل اجزا |
| `--uninstall <جزء> [--volumes] [--no-backup] --yes` | حذف جزء |
| `--docker-prune` | پاک‌سازی Docker (تایمر هفتگی) |
| `--monitor-check` | اجرای چک‌ها (تایمر صدا می‌زند) |
| `--monitor-test` | پیام آزمایشی تلگرام |
| `--security-score` | نمره امنیتی |
| `--exposure` | گزارش پورت‌های در دسترس |
| `--stats` | اعداد CPU/RAM/دیسک/شبکه یک‌بار |
| `--motd` | خلاصه کوتاه برای بنر ورود |
| `--torrent-block on\|off\|status` | بلاک تورنت |
| `--harden-kernel on\|off\|status` | سخت‌سازی کرنل |
| `--report [daily\|weekly] [--print]` | ارسال یا چاپ گزارش |
| `--notify-test` | تست همه کانال‌ها |
| `--speedtest` | سرعت، تأخیر، MTU |
| `--latency` | پینگ، jitter و loss به گیت‌وی و resolverهای عمومی |
| `--checklist` | چک‌لیست امنیت و سرعت با وضعیت زنده |
| `--traffic` | ترافیک این ماه |
| `--reality-check HOST[:PORT]` | بررسی dest برای Reality |
| `--fleet-status` | جدول وضعیت سرورها |
| `--panel-nodes` | نودهای پنل (نیاز به توکن API) |
| `--bedolaga` | وضعیت bedolaga-bot (پوشه، نسخه، کانتینرها، سلامت Web API) |
| `--cabinet` | وضعیت کابینت وب (فایل‌ها، دامنه، سایت Nginx، چک زنده) |

---

## 8. فایل‌ها، مسیرها و تایمرها

**ابزار**

| مسیر | محتوا |
|---|---|
| `/usr/local/sbin/server-setup` | فرمان نصب‌شده (پیوند به فایل زیر) |
| `/usr/local/lib/server-setup/server-setup.sh` | خود اسکریپت نصب‌شده |
| `/var/log/server-setup.log` | لاگ کامل |
| `~/.config/server-setup/ui.conf` | تنظیمات ظاهر |

**تنظیمات و رمزها** — `/etc/server-setup/` (پوشه 700، فایل‌ها 600):
`backup.conf`، `backup.key`، `monitor.conf`، `notify.conf` (تلگرام و کانال‌ها)، `update.token`، `vpn.conf`، `panel-api.token`، `fleet.list`، `fleet_ed25519(.pub)`، `fail2ban.conf` (مقدارهای دستی Fail2ban)، `crowdsec.conf` (لیست سفید)، `ssh.conf` (مقدارهای دستی sshd)، `tune.conf` (پروفایل و مقدارهای دستی شبکه، هدف‌های پینگ)، `bedolaga.conf` (پوشه، مخزن و فایل compose ربات؛ مسیرها و دامنه‌ی کابینت و webhook).

**وضعیت** — `/var/lib/server-setup/`: `monitor.state`، `monitor.log`، `backup.last`، `script-backups/`، `h2/` (فایل‌های محافظ تغییر و لیست allow-list)، `rollback/`، `removed/` (سطل).

**bedolaga-bot:** `/opt/bedolaga-bot` (پیش‌فرض)، بکاپ‌ها `/var/lib/server-setup/bedolaga-backups`. **کابینت:** سورس `/opt/bedolaga-cabinet`، فایل‌های سرو‌شده `/srv/cabinet`؛ در `/opt/remnawave/nginx`: `bb_cabinet_*` و `bb_hooks_*` (گواهی‌ها)، `.bb-backup/` (نسخه‌ی قبل از آخرین تغییر). **Remnawave:** `/opt/remnawave` (پنل)، `/opt/remnawave/nginx`، `/opt/remnawave/subscription`، `/opt/remnanode` (نود، `tls/`)، `/opt/selfsteal` (سایت پوششی). **بکاپ‌ها:** `/var/backups/server-setup`.

**تایمرهای systemd** (فقط وقتی خودتان فعال کنید): `server-setup-backup`، `server-setup-monitor`، `server-setup-report`، `server-setup-reboot`، و تایمر هفتگی پاک‌سازی Docker.

**فایل‌هایی که ابزار در سیستم می‌نویسد** (هر کدام جدا و قابل حذف): `/etc/sysctl.d/99-server-setup-capacity.conf`، `96-server-setup-ipv6.conf`، `98-server-setup-hardening.conf`، `/etc/systemd/system.conf.d/90-server-setup-limits.conf`، `/etc/security/limits.d/90-server-setup.conf`، `/etc/systemd/resolved.conf.d/90-server-setup.conf`، `/etc/default/zramswap`، `/etc/fail2ban/filter.d/server-setup-panel.conf`، `/etc/fail2ban/jail.d/server-setup-panel.local`، `/etc/ssh/sshd_config.d/01-server-setup-2fa.conf`، `/etc/ssh/sshd_config.d/00-manual-server-setup.conf`، `/etc/sysctl.d/99-zz-server-setup-tune.conf`، `/etc/fail2ban/jail.d/zz-server-setup-custom.local`، `/etc/crowdsec/parsers/s02-enrich/server-setup-whitelist.yaml`، `/etc/crowdsec/acquis.d/server-setup-*.yaml`، `/etc/update-motd.d/99-server-setup`.

---

## 9. متغیرهای محیطی

| متغیر | اثر |
|---|---|
| `NO_COLOR=1` | رنگ خاموش |
| `SERVER_SETUP_ASCII=1` | فقط نمادهای ASCII (برای ترمینال‌های ساده) |
| `SERVER_SETUP_BG=light\|dark` | تعیین زمینه روشن/تیره (به‌جای تشخیص خودکار) |
| `SS_BASE`, `SS_TOKEN` | فقط برای `install.sh`: آدرس منبع و توکن |
| `ACME_MODE=auto\|http\|alpn` | روش اعتبارسنجی گواهی دامنه (بر تنظیم ذخیره‌شده مقدم است) |
| `SS_DRY=1` | مثل `--dry-run` |
| `DR_OFFLINE=1` | مثل `--doctor --offline` |
| `SERVER_SETUP_LOG`, `SERVER_SETUP_ETC`, `SERVER_SETUP_STATE`, `SERVER_SETUP_LIB`, `SERVER_SETUP_BIN`, `SERVER_SETUP_UNITS`, `SERVER_SETUP_RUN` | جابجایی مسیرها (برای تست یا نصب غیراستاندارد) |

---

## 10. امنیت خود ابزار

- **رمزها:** توکن‌ها (GitHub، تلگرام، API پنل، webhook، SMTP) در `/etc/server-setup` با دسترسی 600 می‌مانند و از stdin یا فایل به `curl` می‌روند؛ در خروجی `ps` یا تاریخچه شل ظاهر نمی‌شوند.
- **توکن گیت‌هاب را فقط‌خواندنی و محدود به همان مخزن بسازید.** اگر جایی لو رفت فوراً در گیت‌هاب Revoke کنید.
- **توکن تلگرام لو رفت؟** در BotFather با `/revoke` عوضش کنید و در ابزار دوباره وارد کنید. هرگز خروجی کامل `curl` شامل توکن را در چت یا انجمن نگذارید.
- **کلید fleet** فقط برای همین ابزار ساخته می‌شود؛ اگر سروری را «Forget» کنید، کلید عمومی آن روی همان سرور می‌ماند: اگر می‌خواهید دسترسی قطع شود آن را از `authorized_keys` سرور حذف کنید.
- **بکاپ‌ها** شامل رمزها و کلیدهای پنل‌اند؛ حتماً رمزگذاری را روشن کنید و کلید را جدا نگه دارید.
- **اجرای اسکریپت دانلودی با `| bash`:** قبل از اجرا آن را بخوانید، یا اول ذخیره کنید و بعد اجرا کنید.

---

## 11. عیب‌یابی

**قفل شدم (SSH یا فایروال).** اگر تأیید نکردید، تایمر برگشت خودکار تنظیمات را بعد از چند دقیقه برمی‌گرداند؛ صبر کنید. در بدترین حالت از کنسول وب (VNC/KVM) ارائه‌دهنده وارد شوید: `ufw disable`، و فایل‌های `.bak-*` کنار فایل‌های SSH را برگردانید. اگر هاست فایروال ابری دارد، پورت جدید SSH را آنجا هم باز کنید.

**آپدیت وسط کار گیر کرد.** این نسخه پرسش‌های dpkg و needrestart را خودکار جواب می‌دهد و stdin را می‌بندد. ابزار فقط وقتی صبر می‌کند که یک برنامه **واقعاً** قفل‌های apt (`/var/lib/dpkg/lock-frontend` و `/var/lib/apt/lists/lock`) را در دست داشته باشد (تا ۵ دقیقه)؛ سرویس همیشه‌روشن `unattended-upgrade-shutdown` دیگر به‌اشتباه «در حال آپدیت» حساب نمی‌شود. برای دیدن دارنده قفل: `fuser -v /var/lib/dpkg/lock-frontend`.

**نصب UFW / Fail2ban / بسته‌های دیگر:** ابزار اول بررسی می‌کند بسته نصب است یا نه؛ اگر نصب بود مستقیم سراغ تنظیمات می‌رود و فقط موارد نصب‌نشده را نصب می‌کند.

**تلگرام پیام نمی‌فرستد.**
۱) توکن درست است؟ (ابزار `getMe` را می‌زند و @username را نشان می‌دهد.)
۲) به همان بات `/start` فرستاده‌اید؟ برای کانال، بات باید ادمین باشد و یک پیام در کانال بگذارید.
۳) `{"ok":true,"result":[]}` یعنی بات هنوز هیچ پیامی دریافت نکرده یا بات دیگری را باز کرده‌اید. در آدرس API حتماً `bot` قبل از توکن باشد (`/bot<TOKEN>/getMe`).
۴) اگر webhook تنظیم شده باشد `getUpdates` کار نمی‌کند؛ ابزار این را تشخیص می‌دهد.

**«CHECKSUM MISMATCH» موقع نصب.** `server-setup.sh.sha256` با فایل نمی‌خواند: روی کامپیوتر خودتان `./release.sh X.Y.Z` را اجرا و هر دو را push کنید. اگر گیت‌هاب کش قدیمی می‌دهد چند دقیقه صبر کنید.

**روی مخزن خصوصی «Download failed».** توکن را ندادید یا مجوز Contents: Read-only ندارد یا به مخزن دیگری محدود است.

**گواهی صادر نمی‌شود.** برای دامنه: رکورد A باید به همین سرور اشاره کند و حداقل یکی از پورت‌های **80** یا **8443** باز و آزاد باشد (حالت پیش‌فرض `auto` اول 80 را امتحان می‌کند؛ CA فقط 80 و 443 را از بیرون می‌بیند). اگر با 8443 گیر کرد: `sudo server-setup --acme-mode http`. برای IP: پورت **80** باید باز و آزاد باشد (UFW و فایروال ابری). اول `sudo server-setup --doctor` را بزنید: DNS، پورت‌ها، UFW و cron تمدید را یک‌جا نشان می‌دهد.

**پنل بعد از نصب مجدد به پایگاه‌داده وصل نمی‌شود.** volume قدیمی رمز قدیمی را دارد؛ یا volume را در حذف جزء با `--volumes` پاک کنید یا `.env` قبلی (`.bak`) را برگردانید.

**نود در پنل «DISCONNECTED» است.** پورت API نود (معمولاً 2222) باید فقط برای **IP پنل** باز باشد: روی نود `ufw status`. اگر IP پنل عوض شده: Reachability & migration ← Change the panel IP. با **Port reachability** بررسی کنید پورت از بیرون باز است.

**نمادها خراب دیده می‌شوند.** فونت ترمینال را به یک فونت مونواسپیس با پوشش Unicode (مثل JetBrains Mono، Cascadia، Fira Code) عوض کنید، یا `SERVER_SETUP_ASCII=1` بگذارید.

**دستور `server-setup` پیدا نمی‌شود.** `sudo bash server-setup.sh --install` را اجرا کنید (یا More ← Toolkit ← Install to the system).

**تایمر کار نمی‌کند.** `systemctl list-timers 'server-setup-*'` و `journalctl -u server-setup-monitor.service -n 50`.

---

## 12. محدودیتهای صادقانه

- **تست‌ها روی شبیه‌ساز بوده‌اند.** هزاران بررسی خودکار روی ابزارهای جعلی (fake) اجرا شده‌اند، نه روی سرور واقعی. قبل از استفاده روی سرور حساس روی یک VM آزمایشی امتحان کنید و `shellcheck` را اجرا کنید.
- **بخش‌هایی که بیشتر به محیط واقعی وابسته‌اند:** مدیریت چند سرور از راه دور (SSH)، آماده‌سازی نود از راه دور، API پنل (مسیرها بین نسخه‌ها فرق می‌کند)، CrowdSec، چک دسترسی از اینترنت (وابسته به سرویس check-host.net)، قالب Selfsteal با Nginx در Docker.
- **پروفایل‌های سرعت** فقط مقدارهای معمول و شناخته‌شده‌ی کرنل را می‌گذارند؛ بهبود واقعی به مسیر شبکه، دیتاسنتر و پروتکل شما بستگی دارد و باید با «Latency monitor» و «Speed test» قبل و بعد اندازه بگیرید. هیچ تنظیمی جای انتخاب دیتاسنتر نزدیک به کاربر را نمی‌گیرد.
- **منوهای دستی SSH / UFW / Fail2ban / CrowdSec** هر تغییر را اعتبارسنجی و در صورت خطا برگردانی می‌کنند، اما وابسته به نسخه‌ی ابزار روی سرور شما هستند (نام گزینه‌ها و خروجی `cscli`، `ufw`، `fail2ban-client` بین نسخه‌ها کمی فرق می‌کند).
- **bedolaga-bot** روی Docker واقعی و سرور واقعی تست نشده (فقط با git/docker/curl جعلی). دامنه، DNS، گواهی و vhost وب‌هوک دستی است. پیش‌فرض مخزن فورک شماست (`shoreshvan`)؛ مخزن اصلی `BEDOLAGA-DEV/remnawave-bedolaga-telegram-bot` است و ممکن است کلیدها یا فایل‌های compose‌اش فرق کند.
- **گواهی IP (Let's Encrypt shortlived)** فقط با acme.sh جعلی تست شده؛ روی سرور واقعی اول یک بار امتحان کنید و `acme.sh --list` را ببینید. تمدید ۶ روزه یعنی قطع طولانی cron یا بسته شدن پورت 80 می‌تواند به گواهی منقضی ختم شود.
- **نصب Docker روی Debian/Ubuntu:** اگر از تلاش قبلی یک source اپت برای Docker با نام distro اشتباه (مثلاً `linux/ubuntu` روی Debian trixie) مانده باشد، `apt update` با 404 می‌شکست. از نسخه ۲.۴.۱ چنین فایل‌هایی قبل از نصب به `/var/lib/server-setup/docker-stale-repos/` منتقل می‌شوند (حذف نمی‌شوند).
- **کابینت وب و سایت‌های Nginx** (کابینت و webhook) فقط با docker/git/curl/acme جعلی تست شده‌اند و `nginx -t` واقعی روی سرور شما اجرا می‌شود (قبل از اعمال، خودکار). ساخت Node روی سرور کم‌حافظه ممکن است شکست بخورد. تنظیم Domain در BotFather دستی است. اگر مخزن کابینت را فورک کرده‌اید، همان آدرس را در نصب بدهید.
- **Doctor و Dry-run** فقط با دستورهای جعلی تست شده‌اند. Doctor فقط می‌خواند، ولی تشخیصش به خروجی ابزارهای سیستم (`ss`، `docker ps`، `systemctl`) وابسته است و روی توزیع/نسخه‌ی دیگر ممکن است یک خط را اشتباه سطح‌بندی کند. Dry-run مرحله‌ها و دستورهای رایج تغییردهنده را مهار می‌کند، نه هر نوشتن فایل (جزئیات در بخش Dry-run).
- **روش اعتبارسنجی گواهی دامنه** (`auto`/`http`) روی acme.sh و CA واقعی تست نشده؛ فرض بر این است که پورت ۸۰ از اینترنت قابل دسترسی است و فایروال/ارائه‌دهنده آن را نبسته. در `auto` اگر روش اول شکست بخورد روش دوم امتحان می‌شود و خروجی acme.sh در لاگ می‌ماند.
- **بلاک تورنت** با تطبیق رشته کار می‌کند و ترافیک رمزشده را نمی‌بیند.
- **فقط Debian/Ubuntu** برای بیشتر بخش‌ها.
- **اتصال‌ها و سایر چک‌ها** آستانه‌های پیش‌فرض عمومی‌اند؛ برای ترافیک سرور خودتان تنظیمشان کنید.
- **هیچ‌چیز جای بکاپ بیرونی و دانستن کار را نمی‌گیرد.**

---

## 13. سوالات متداول

**بدون گیت‌هاب می‌شود؟** بله؛ [روش ت](#روش-ت-بدون-هیچ-مخزن-و-میزبانی). فقط `scp` و `bash server-setup.sh --install`.

**آپدیت خودکار می‌شود؟** خیر. فقط وقتی `--self-update` یا از منو بزنید. (آپدیت امنیتی سیستم‌عامل جداست و پیش‌فرض خاموش است.)

**می‌شود مخزن خصوصی را عوض کنم؟** بله: `server-setup --set-update-url …` و `--set-update-token`.

**چند سرور دارم؛ همه را با هم آپدیت کنم؟** از **Remnawave ← Servers (fleet) ← Update all servers**.

**ابزار را بدون Remnawave هم می‌شود استفاده کرد؟** بله؛ تب‌های System، Security، Backup (بخش‌های سیستم)، Monitor و More مستقل‌اند. بخش‌های Remnawave فقط وقتی کارآمدند که پنل/نود نصب باشد.

**چطور بفهمم کدام فایل را تغییر داده؟** بخش [فایل‌ها](#8-فایلها-مسیرها-و-تایمرها)، و فایل‌های `.bak-<زمان>` کنار هر فایل تغییر‌یافته.

**ابزار روی چند سرور با تنظیمات یکسان؟** تنظیمات هر سرور جداست (`/etc/server-setup`). برای یکسان‌سازی، فایل‌های `monitor.conf` یا `notify.conf` را با خودتان کپی کنید.

---

## 14. برای توسعهدهنده: اضافه کردن قابلیت

کد به ماژول‌هایی بین `#<<MODULE:نام>>` و `#<<END:نام>>` تقسیم شده است. اضافه کردن یک قابلیت سه قدم دارد:

```bash
# ۱) تابع کار
task_myfeature() { section "Title"; steps_begin 2; run "Step one" cmd1; run "Step two" cmd2; finish $?; }

# ۲) قرار دادن در منو (تب جدید خودکار ساخته می‌شود)
#    register_task "نام تب" id "برچسب" "نکته۱;نکته۲;نکته۳" تابع [تابع_نشان] [pause 1|0]
register_module_myfeature() {
  register_task "System" myfeature "My feature" "what it does;how;limits" task_myfeature
  # ۳) اختیاری: دستور خط فرمان
  register_cli --my-cmd cli_myfeature "one line of help"
}
```

ابزارهای آماده: `sub_menu` (زیرمنو)، `choose` (انتخاب)، `ask_line` / `ask_secret` / `confirm` (ورودی)، `cfg_get` / `cfg_set` / `cfg_del` (تنظیمات کلید=مقدار)، `run` (اجرای یک مرحله با پیشرفت)، `pm_install` (نصب بسته)، `safety_arm` / `safety_disarm` (تایمر برگشت)، و برای تغییرهای پرخطر `h2_guard_begin` … `h2_guard_confirm`. اعلان‌ها: `mon_report` (هشدار با بازیابی)، `mon_event` (رویداد یک‌باره)، `notify_all` (ارسال به همه کانال‌ها).

قبل از انتشار: `bash -n server-setup.sh`، `shellcheck -S warning server-setup.sh`، و `./release.sh X.Y.Z`.
