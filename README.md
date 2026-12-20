# IPA Loader

macOS aplikácia (funguje na **macOS 11 Big Sur** a novších) pre automatické načítavanie a obnovovanie `.ipa` súborov do iPhonu a Apple TV – v duchu Sideloadly.

## Ako funguje
1. V záložke **Zdroje** pridáš ľubovoľný počet odkazov: priamy `.ipa`, GitHub repozitár (najnovší release s `.ipa`, aj nightly), alebo JSON zdroj (AltStore/SideStore).
2. V záložke **Zariadenia** pridáš iPhone/Apple TV (UDID; tlačidlo „Nájsť zariadenia v sieti“).
3. Pri každom spustení (a potom každých 15 min) app skontroluje plán. Ak uplynul interval (**deň / 3 dni / týždeň / mesiac**) a zariadenie je v rovnakej sieti, **stiahne a preinštaluje všetky IPA – aj keď nevyšiel nový build**. Ak zariadenie nie je dostupné, skúša znova, kým sa nepodarí.
4. Beží na pozadí ako ikona v **hornej lište** (bez ikony v Docku) a **spúšťa sa automaticky pri štarte Macu** (LaunchAgent, predvolene zapnuté; vypnúť sa dá v Nastaveniach). Po prebudení Macu zo spánku sa plán skontroluje znova. Menu v lište: Obnoviť teraz / Otvoriť okno / Ukončiť.

## Požiadavky (inštalácia nástrojov)
```
brew install libimobiledevice ideviceinstaller zsign
pip3 install pymobiledevice3
```
- iPhone: raz spáruj káblom a v Finderi zapni „Zobraziť pri pripojení cez Wi‑Fi“.
- Apple TV: spáruj cez `pymobiledevice3` (tvOS 17+ vyžaduje tunel; presné príkazy si uprav v Nastaveniach).
- Príkazy inštalácie, hľadania zariadení a podpisu sú v **Nastaveniach** editovateľné (`{udid}`, `{ipa}`, `{out}`).

## Dôležité obmedzenie
Aplikácia nepodpisuje cez Apple ID (to robí Sideloadly vlastným uzavretým kódom). Podporuje: už podpísané IPA, IPA podpísané tvojím certifikátom cez `zsign` (príkaz v Nastaveniach), alebo TrollStore/jailbreak. Predvolené príkazy inštalácie som nemohol otestovať na reálnom zariadení – skontroluj ich výstup v zázname.

## Build
`./scripts/build_app.sh` na Macu (Xcode/Swift 5.3+) → `build/IPALoader.app`. GitHub Actions workflow `Build` vyrobí `IPALoader.zip` ako artifact. Ikonu generuje `scripts/make_icon.py`.
Aplikácia je podpísaná ad-hoc – pri prvom spustení: pravý klik → Otvoriť.
