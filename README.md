# IPA Loader

macOS aplikácia (funguje na **macOS 11 Big Sur** a novších) pre automatické načítavanie a obnovovanie `.ipa` súborov do iPhonu a Apple TV – v duchu Sideloadly.

## Ako funguje
1. V záložke **Zdroje** pridáš ľubovoľný počet odkazov: priamy `.ipa`, GitHub repozitár (vždy naposledy nahraná `.ipa` z releases, aj nightly; drafty sa neberú), alebo JSON zdroj (AltStore/SideStore).
2. V záložke **Zariadenia** pridáš iPhone/Apple TV (UDID; tlačidlo „Nájsť zariadenia v sieti“).
3. Pri každom spustení (a potom každých 15 min) app skontroluje plán. Ak uplynul interval (**deň / 3 dni / týždeň / mesiac**) a zariadenie je v rovnakej sieti, **stiahne a preinštaluje všetky IPA – aj keď nevyšiel nový build**. Ak zariadenie nie je dostupné, skúša znova, kým sa nepodarí.
4. Žije iba v **hornej lište** (bez ikony v Docku); po zatvorení okna beží ďalej na pozadí a **spúšťa sa automaticky pri štarte Macu** (LaunchAgent, predvolene zapnuté; vypnúť sa dá v Nastaveniach). Po prebudení Macu zo spánku sa plán skontroluje znova. Menu v lište: Obnoviť teraz / Otvoriť / Nastavenia / O aplikácii / Skontrolovať aktualizácie / Ukončiť.

## Požiadavky (inštalácia nástrojov)
```
Nič netreba – podpis, inštalácia aj hľadanie zariadení sú vstavané (iPhone aj Apple TV).
```
- iPhone: raz spáruj káblom a v Finderi zapni „Zobraziť pri pripojení cez Wi‑Fi“.
- Apple TV: musí byť s Macom spárovaná (ak ju vidí Sideloadly, vidí ju aj IPA Loader). Inštalácia na Apple TV je zatiaľ neoverená.
- Príkazy inštalácie, hľadania zariadení a podpisu sú v **Nastaveniach** editovateľné (`{udid}`, `{ipa}`, `{out}`).

## Podpisovanie cez Apple ID
Appka obsahuje open-source nástroj [plumesign](https://github.com/khcrysalis/Impactor) (MIT; súčasť projektu Impactor), ktorý robí to isté čo Sideloadly: prihlási sa Apple ID, vyžiada bezplatný certifikát a profil, podpíše `.ipa` a nainštaluje ju do iPhonu. V Nastaveniach klikni **Prihlásiť** (zadáš heslo a 2FA kód v Termináli, appka heslo nevidí ani neukladá). Podpis platí 7 dní, bezplatný účet má limit 3 aktívne appky – obnova podľa intervalu to rieši.

## Dôležité obmedzenie
Apple TV (tvOS) nemá overené podpisovanie cez Apple ID. Pre iPhone ide o nepodpísané aj podpísané IPA; vlastný príkaz podpisu (napr. `zsign`) sa dá nastaviť v Nastaveniach. Predvolené príkazy inštalácie som nemohol otestovať na reálnom zariadení – skontroluj ich výstup v zázname.

## Aktualizácie
Appka sa sama aktualizuje: pri štarte a každých 6 hodín porovná číslo buildu s najnovším release na GitHube, stiahne novú verziu, vymení sa a reštartuje. Vypnúť sa dá v Nastaveniach.

## Build
`./scripts/build_app.sh` na Macu (Xcode/Swift 5.3+) → `build/IPALoader.app`. GitHub Actions workflow `Build` vyrobí `IPALoader.zip` ako artifact. Ikonu generuje `scripts/make_icon.py`.
Aplikácia je podpísaná ad-hoc – pri prvom spustení: pravý klik → Otvoriť.

## Druhý Mac (napr. v práci)

Nastavenia → **Exportovať nastavenia…** uloží zdroje, zariadenia, plán aj prihlásenie Apple ID do jedného .zip súboru.
Na druhom Macu nainštaluj IPA Loader a daj **Importovať nastavenia…**. Oba Macy potom používajú ten istý podpisový
certifikát (bezplatný účet má limit certifikátov), netreba sa znova prihlasovať a appky obnoví ten Mac,
pri ktorom je iPhone práve v sieti. Súbor obsahuje prihlásenie – nikomu ho neposielaj.
