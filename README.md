# IPA Loader

macOS aplikácia (funguje na **macOS 11 Big Sur** a novších) pre automatické načítavanie a obnovovanie `.ipa` súborov do iPhonu a Apple TV – v duchu Sideloadly.

## Ako funguje
1. V záložke **Zdroje** pridáš ľubovoľný počet odkazov: priamy `.ipa`, GitHub repozitár (najnovší release s `.ipa`, aj nightly), alebo JSON zdroj (AltStore/SideStore).
2. V záložke **Zariadenia** pridáš iPhone/Apple TV (UDID; tlačidlo „Nájsť zariadenia v sieti“).
3. Pri každom spustení (a potom každých 15 min) app skontroluje plán. Ak uplynul interval (**deň / 3 dni / týždeň / mesiac**) a zariadenie je v rovnakej sieti, **stiahne a preinštaluje všetky IPA – aj keď nevyšiel nový build**. Ak zariadenie nie je dostupné, skúša znova, kým sa nepodarí.
4. Má ikonu v **Docku** aj v **hornej lište**; po zatvorení okna beží ďalej na pozadí a **spúšťa sa automaticky pri štarte Macu** (LaunchAgent, predvolene zapnuté; vypnúť sa dá v Nastaveniach). Po prebudení Macu zo spánku sa plán skontroluje znova. Menu v lište: Obnoviť teraz / Otvoriť okno / Ukončiť.

## Požiadavky (inštalácia nástrojov)
```
(iPhone: nič netreba – podpis, inštalácia aj hľadanie zariadení sú vstavané. Apple TV je experimentálne a vyžaduje `pip3 install pymobiledevice3`.)
```
- iPhone: raz spáruj káblom a v Finderi zapni „Zobraziť pri pripojení cez Wi‑Fi“.
- Apple TV: spáruj cez `pymobiledevice3` (tvOS 17+ vyžaduje tunel; presné príkazy si uprav v Nastaveniach).
- Príkazy inštalácie, hľadania zariadení a podpisu sú v **Nastaveniach** editovateľné (`{udid}`, `{ipa}`, `{out}`).

## Podpisovanie cez Apple ID
Appka obsahuje open-source nástroj [plumesign](https://github.com/khcrysalis/Impactor) (MIT; súčasť projektu Impactor), ktorý robí to isté čo Sideloadly: prihlási sa Apple ID, vyžiada bezplatný certifikát a profil, podpíše `.ipa` a nainštaluje ju do iPhonu. V Nastaveniach klikni **Prihlásiť** (zadáš heslo a 2FA kód v Termináli, appka heslo nevidí ani neukladá). Podpis platí 7 dní, bezplatný účet má limit 3 aktívne appky – obnova podľa intervalu to rieši. Apple TV zatiaľ ostáva cez `pymobiledevice3`.

## Dôležité obmedzenie
Apple TV (tvOS) nemá overené podpisovanie cez Apple ID. Pre iPhone ide o nepodpísané aj podpísané IPA; vlastný príkaz podpisu (napr. `zsign`) sa dá nastaviť v Nastaveniach. Predvolené príkazy inštalácie som nemohol otestovať na reálnom zariadení – skontroluj ich výstup v zázname.

## Aktualizácie
Appka sa sama aktualizuje: pri štarte a každých 6 hodín porovná číslo buildu s najnovším release na GitHube, stiahne novú verziu, vymení sa a reštartuje. Vypnúť sa dá v Nastaveniach.

## Build
`./scripts/build_app.sh` na Macu (Xcode/Swift 5.3+) → `build/IPALoader.app`. GitHub Actions workflow `Build` vyrobí `IPALoader.zip` ako artifact. Ikonu generuje `scripts/make_icon.py`.
Aplikácia je podpísaná ad-hoc – pri prvom spustení: pravý klik → Otvoriť.
