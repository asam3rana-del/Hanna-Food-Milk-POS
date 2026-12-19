# Hanna Food Milk POS (Flutter) — Hanna Solutions

Food point aur milk shop ka POS: Android + Windows. Hanna Software Series ki **alag app**:
Android / iOS `com.hannasolutions.foodmilk`, Windows data `%APPDATA%\Hanna Solutions\Hanna Food Milk POS`,
installer `HannaFoodMilkPOS-Setup-<version>.exe` (apna AppId). Series ki baqi apps ke saath ek hi phone / PC par chal sakti hai.

## Modules
- **Counter:** button wala tez bill, poori / aadhi plate, tol ya rupay se doodh.
- **Ghar ka doodh:** subah / shaam delivery, naagha, mahine ka bill, WhatsApp / print.
- **Gawala se khareed:** seedha / fat / fat + LR rate, khata.
- **Aaj banaya:** dahi, khoya, ghee, biryani — stock aur laagat khud; recipes bhi.
- **Advance orders, wastage, khata, reports, backup.**

Tafseel: `docs/FOOD_MILK_GUIDE.md`. License (offline, device-bound, Ed25519 + 7 din trial): `docs/LICENSE_GUIDE.md`.

## Design — "Royal Purple" (HD premium)
- Gehri jamni surfaces + purple accent (light `#7A35B8`, dark `#C79BF2`), dark mode default.
  Error / "dena hai" ka laal orange-red rakha hai taake accent se na mile.
- Rang ek jagah: `lib/theme/theme_manager.dart` (`AppPalette` light/dark, `heroTop/heroBottom`, `gold` = gehre surfaces
  ka berry-rose accent, `onAccent`). Component theme: `lib/theme/app_theme.dart`.
- Premium parts: `lib/widgets/food_premium.dart` (hero, pills, KPI tiles), `premium_header.dart`, logo `hanna_food_logo.dart`.
- Dashboard: hero (aaj ki sale, aaj ke orders, order baqi, quick pills + search), Today's Bake Board, performance KPIs,
  dukaan ke button. PC par alag wide layout.
- App icon (HD, series ka andaaz: purple + gold ring + gold H + doodh ka qatra + pyala): `app_icon/` (SVG master + Android / iOS PNG) aur `windows_assets/app_icon.ico`.

## Folder structure
- `lib/` — app (screens, db, sync, backup, services, models, utils, widgets, theme, license, desktop)
- `test/` — Dart tests (`flutter test`)
- `firebase/` — Firestore rules / indexes (cloud sync) + `rules-tests/`
- `tools/` — `android_fix.sh` (CI: Android native hissa, signing), `license/` (license key generator), `import_zip.sh`,
  `check_root.sh`, `make_legacy_fixtures.py`, privacy / rules deploy scripts
- `docs/` — istemal ki guide, license, setup, cloud sync, device roles, backup, expiry, app rules
- `web_public/` — privacy policy page
- `.github/workflows/` — `build.yml` (analyze + test, Android APK/AAB, iOS, Windows exe), `import-zip.yml`, `firebase-rules-test.yml`

`android/`, `ios/`, `windows/` repo mein nahi; CI `flutter create` se banata hai.

## Build (GitHub Actions)
- **Build** workflow: Actions › Build › Run workflow (aur `main` par push). Pehle Analyze + Test, phir Android / iOS / Windows.
- Flutter version `build.yml` ke `FLUTTER_VERSION` mein (abhi 3.47.x).
- Android secrets: `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_PASSWORD` (alias `ahkey`) — inhi se update hoti rehti hai.
- `pubspec.lock` repo mein hai; CI lock check karta hai.

## Windows (PC)
- Artifact: `HannaFoodMilkPOS-Setup-<version>.exe` (installer) aur `Hanna-Food-Milk-POS-windows.zip` (portable).
- VC++ runtime bundle, Windows 10/11 64-bit, admin ki zaroorat nahi, ek waqt mein ek hi app (DB mehfooz).
- Data `%APPDATA%\Hanna Solutions\Hanna Food Milk POS` — uninstall / update par nahi mitta; naam **kabhi na badlein**.
- PC par: sidebar menu, text size (Ctrl + / −), shortcuts (F1). Bluetooth printer / notifications / background sync nahi.

## Code zip se update
Zip mein ek wrapper folder; repo root par `.zip` daalein to `import-zip.yml` unzip karke files add / overwrite karta hai
(`.github/` ko haath nahi lagata). Phir Build chalayein.

## Checks
`flutter analyze && flutter test`, aur `bash tools/check_root.sh`.
