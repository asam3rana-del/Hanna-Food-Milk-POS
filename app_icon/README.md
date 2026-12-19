# Hanna Food Milk POS — app icon

Hanna Software Series ka Food Milk icon (HD, series ka andaaz): purple radial background (`#7B35B5 → #1B0733`),
patli gold ring, gold "H" ke sutoon (metallic gradient, halka saya), beech mein doodh ka qatra aur biryani
ka pyala. Har series app: apna rang + gold ring + gold H + beech mein product ka nishaan.
Android adaptive foreground mein ring + H 74% par (gol launcher par na kate).

- `hanna_food_icon.svg` — poora icon (master). `hanna_food_foreground.svg` — bina background (Android adaptive).
- `android/` — CI (`build.yml` › Set Android app icon) `android/app/src/main/res/` mein copy karta hai; adaptive background `#43166E`.
- `ios/icon_<px>.png` — CI AppIcon.appiconset ki har PNG ko usi size se badalta hai (alpha nahi, background `#43166E`).
- Windows: `../windows_assets/app_icon.ico` (16–256 px).
- App ke andar (About / License / Settings) wahi logo `lib/widgets/hanna_food_logo.dart` mein CustomPaint se.

Icon badalna ho to SVG badal kar ye PNG/ICO dobara banayein (rsvg-convert + ImageMagick).
