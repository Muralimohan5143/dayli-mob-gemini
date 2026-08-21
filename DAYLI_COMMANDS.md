# DAYLI COMMANDS

## Laravel

### Start Laravel development server

```bash
php artisan serve
```

### Clear application caches

```bash
php artisan optimize:clear
```

### Run migrations

```bash
php artisan migrate
```

### Check routes

```bash
php artisan route:list
```

### Open Tinker

```bash
php artisan tinker
```

---

# Queue / Redis

### Start queue worker

```bash
php artisan queue:work
```

For development:

```bash
php artisan queue:work --tries=3
```

### Restart workers

```bash
php artisan queue:restart
```

### Redis CLI

```bash
redis-cli
```

Test Redis:

```bash
PING
```

Expected:

```text
PONG
```

---

# Milk Daily Orders

Daily order generation command:

```bash
php artisan dayli:generate-daily-orders
```

Scheduled cron:

```cron
0 5 * * * php artisan dayli:generate-daily-orders
```

---

# Historical Milk Import

```bash
php artisan milk:historical-import <excel-file>
```

Dry run first:

```bash
php artisan milk:historical-import <excel-file> --dry-run
```

Always use dry-run before importing production historical data.

---

# Reconciliation

Example:

```bash
php artisan dayli:reconcile-backfill \
  --from=YYYY-MM-DD \
  --to=YYYY-MM-DD \
  --zone=1 \
  --subtype=<subtype>
```

---

# Invoice / Report Outbox

Generate monthly report/outbox:

```bash
php artisan reports:generate-outbox --month=YYYY-MM
```

Scheduled monthly:

```cron
30 5 1 * * php artisan reports:generate-outbox
```

---

# Operational Outbox Dispatcher

```cron
* * * * * php artisan ops:dispatch-due
```

---

# Flutter

## Check installation

```bash
flutter doctor
```

## Get packages

```bash
flutter pub get
```

## Clean build

```bash
flutter clean
flutter pub get
```

## Run application

```bash
flutter run
```

## List devices

```bash
flutter devices
```

---

# Android Release APK

Build:

```bash
flutter build apk --release
```

Output:

```text
build/app/outputs/flutter-apk/app-release.apk
```

Install through ADB:

```bash
adb -s <DEVICE_ID> install -r build/app/outputs/flutter-apk/app-release.apk
```

Example test device previously used:

```bash
adb -s 10BE5504BE0007E install -r build/app/outputs/flutter-apk/app-release.apk
```

---

# Flutter API Base

Development API base varies depending on the local machine IP.

Previously used examples:

```text
http://192.168.1.7
http://192.168.1.14
```

Do not hard-code an old development IP without checking the current environment.

Production API:

```text
https://api.dayli.in/api
```

---

# Deployment

Known deployment scripts:

```text
deploy_dayli_api.sh
deploy_dayli_web.sh
```

Laravel production runtime uses PHP 8.3 FPM.

Admin:

```text
https://admin.dayli.in
```

API:

```text
https://api.dayli.in/api
```

---

# Important Laravel Areas

Typical locations:

```text
app/Http/Controllers/
app/Models/
app/Services/
app/Jobs/
app/Console/Commands/
app/Http/Middleware/
database/migrations/
routes/api.php
routes/web.php
config/
storage/logs/laravel.log
```

Important business logic should preferably live in services rather than duplicated inside controllers.

---

# Important Flutter Areas

Typical locations:

```text
lib/
lib/screens/
lib/services/
lib/models/
lib/widgets/
android/
pubspec.yaml
```

Before changing an API model, search all usages in Flutter.

---

# Logs

Laravel:

```text
storage/logs/laravel.log
```

Useful Linux command:

```bash
tail -f storage/logs/laravel.log
```

---

# Production Safety

Before destructive database work:

```bash
mysqldump ...
```

or use the existing production backup procedure.

Before deleting/rebuilding milk orders:

1. Backup database.
2. Confirm date range.
3. Confirm customer/zone.
4. Inspect affected orders.
5. Delete only intended rows.
6. Regenerate.
7. Reconcile.
8. Regenerate invoices.
9. Regenerate reports/outbox if affected.

Never run historical import or destructive regeneration blindly on production.
