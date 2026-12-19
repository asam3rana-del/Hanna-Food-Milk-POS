# Hanna Food Milk POS — customers ko update (app ke andar)

Series ki baqi apps wala hi tareeqa (`lib/services/app_update.dart`). App har 6 ghante mein ek dafa (internet ho to)
yeh public file dekhti hai: `https://raw.githubusercontent.com/asam3rana-del/hanna-updates/main/hanna-food-milk.json`
(`AppInfo.updateUrl`). Baqi apps ki files (hanna-pos.json, fitness.json …) usi repo mein alag hain.

Naya build ho to Dashboard par "Naya update aa gaya hai":
- **Mobile:** APK app ke andar download (progress + notification), phir Android ka "Update" parda. Data aur license wahi.
- **PC:** `HannaFoodMilkPOS-Setup.exe` khud download, SHA-256 milati hai, chup chaap install, app khud dobara khulti hai.
- Haath se: Settings › About › **Check for update**.

## Tareeqa 1 — Actions se (khud)
Ek dafa: is repo ke Settings › Secrets › Actions mein `UPDATES_TOKEN` (wahi token jo baqi apps mein hai — sirf
hanna-updates, Contents: Read and write).
Har update: Actions › **Build** › Run workflow › **publish_update** tick + **update_notes** › Run.
Release `foodmilk-<run>` aur `hanna-food-milk.json` khud ban jate hain.

## Tareeqa 2 — haath se (hanna-updates repo mein)
1. Actions ke green run se `android-apk` (aur `windows-installer`) artifact utaarein.
2. hanna-updates › Releases › New release: tag `foodmilk-<run>`, files `app-release.apk` aur `HannaFoodMilkPOS-Setup.exe`.
3. hanna-updates mein `hanna-food-milk.json` banayein / badlein:
```json
{
  "android": {"version": "1.0.<run>", "build": <run>,
              "url": "https://github.com/asam3rana-del/hanna-updates/releases/download/foodmilk-<run>/app-release.apk",
              "notes": "Kya naya hai"},
  "windows": {"version": "1.0.<run>", "build": <run>,
              "url": "https://github.com/asam3rana-del/hanna-updates/releases/download/foodmilk-<run>/HannaFoodMilkPOS-Setup.exe",
              "sha256": "<windows-installer ke sha256.txt wali value>", "notes": "Kya naya hai"},
  "min_build": 0
}
```
`build` = Actions run ka number (APK isi number ke saath bani hoti hai). App sirf us se **bara** build dekh kar update dikhati hai.

## Zaroori
- `"min_build": N` — N se purani app par dialog band nahi hota (zaroori update). Aam taur par 0.
- Android sirf usi signing key (secrets `KEYSTORE_*`) wali APK ko update maanta hai — key kabhi na badlein.
- Sirf `https://` link. PC Setup ka SHA-256 na mile to install nahi hota.
- Is feature se pehle wali builds (jin mein update check nahi) ko ek dafa haath se nayi APK deni hogi.
