#!/bin/bash
# Zostaví IPALoader.app – universal (Intel + Apple Silicon), beží na macOS 11 Big Sur a novších.
set -euo pipefail
cd "$(dirname "$0")/.."
ARCHS="--arch arm64 --arch x86_64 -Xlinker -dead_strip_dylibs"
swift build -c release $ARCHS
BIN=$(swift build -c release $ARCHS --show-bin-path)/IPALoader
APP=build/IPALoader.app
EXE="$APP/Contents/MacOS/IPALoader"
FW="$APP/Contents/Frameworks"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$FW"
cp "$BIN" "$EXE"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUMBER:-1}" "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
if [ -f Resources/bin/plumesign ]; then
  mkdir -p "$APP/Contents/Resources/bin" && cp Resources/bin/plumesign "$APP/Contents/Resources/bin/plumesign"
fi

# --- Swift knižnice, ktoré macOS 11 v systéme nemá (napr. libswift_Concurrency) -> pribaliť ---
# Toto bola príčina pádov na Big Sur: "libswift_Concurrency.dylib could not be loaded".
BIGSUR_SWIFT="libswiftCore libswiftFoundation libswiftDispatch libswiftObjectiveC libswiftos libswiftDarwin
libswiftCoreFoundation libswiftXPC libswiftCoreImage libswiftIOKit libswiftCoreGraphics libswiftsimd
libswiftCoreLocation libswiftCoreData libswiftMetal libswiftCloudKit libswiftAppKit libswiftQuartzCore
libswiftUniformTypeIdentifiers libswiftAccelerate libswiftOSLog libswiftNetwork libswiftContacts
libswiftAVFoundation libswiftCoreAudio libswiftCoreMedia libswiftGLKit libswiftMetalKit libswiftModelIO
libswiftNaturalLanguage libswiftSceneKit libswiftSpriteKit libswiftVision libswiftGameplayKit"
TOOLCHAIN_LIB="$(dirname "$(dirname "$(xcrun --find swift)")")/lib"
deps() { for a in x86_64 arm64; do otool -arch "$a" -L "$1" | tail -n +2 | awk '{print $1}'; done | sort -u; }
echo "Závislosti IPALoader:"; deps "$EXE"
needed=$(deps "$EXE" | { grep '^@rpath/libswift' || true; } | sed 's#@rpath/##; s#\.dylib##' | sort -u)
for lib in $needed; do
  if echo "$BIGSUR_SWIFT" | tr ' ' '\n' | grep -qx "$lib"; then continue; fi
  src=$(find "$TOOLCHAIN_LIB" -path "*swift-5.*/macosx/$lib.dylib" 2>/dev/null | sort | tail -1)
  if [ -z "$src" ]; then echo "CHYBA: $lib.dylib nie je na macOS 11 a nenašiel som ho v toolchaine" >&2; exit 1; fi
  echo "Pribaľujem $lib.dylib z $src"
  cp "$src" "$FW/"
done
install_name_tool -add_rpath "@executable_path/../Frameworks" "$EXE"

# --- Kontrola: minimálna verzia macOS <= 11.0 pre appku aj plumesign ---
check_minos() {
  local f="$1"
  for a in x86_64 arm64; do
    local v
    v=$(otool -arch "$a" -l "$f" 2>/dev/null | awk '/LC_BUILD_VERSION/{b=1} b&&/minos/{print $2; exit} /LC_VERSION_MIN_MACOSX/{m=1} m&&/version/{print $2; exit}')
    [ -z "$v" ] && continue
    echo "$(basename "$f") [$a] minos=$v"
    if [ "$(printf '%s\n11.0\n' "$v" | sort -V | tail -1)" != "11.0" ]; then
      echo "CHYBA: $(basename "$f") [$a] vyžaduje macOS $v (> 11.0)" >&2; exit 1
    fi
  done
}
check_minos "$EXE"
[ -f "$APP/Contents/Resources/bin/plumesign" ] && check_minos "$APP/Contents/Resources/bin/plumesign"

# --- Kontrola: každá závislosť musí existovať na macOS 11 alebo byť pribalená ---
for dep in $(deps "$EXE"); do
  case "$dep" in
    /usr/lib/swift/*)
      n=$(basename "$dep" .dylib)
      if echo "$BIGSUR_SWIFT" | tr ' ' '\n' | grep -qx "$n"; then :; else
        # povolené len ak je slabo pripojená a appka z nej nepoužíva ani jeden symbol
        used=$(for a in x86_64 arm64; do nm -arch "$a" -m "$EXE" 2>/dev/null | grep "(from $n)" | grep -v 'weak external __swift_FORCE_LOAD_\$_' | wc -l | tr -d ' '; done | paste -sd+ - | bc)
        echo "Pozn.: $n má len nepoužitú značku __swift_FORCE_LOAD (slabú) – kontrolujem skutočné symboly"
        weak=$(otool -l "$EXE" | grep -B2 "name $dep " | grep -c LC_LOAD_WEAK_DYLIB || true)
        if [ "$used" = "0" ] && [ "$weak" != "0" ]; then echo "OK: $n je slabo pripojená a nepoužitá"; else
        echo "CHYBA: $dep na macOS 11 neexistuje (symbolov: $used, weak: $weak)" >&2
        for a in x86_64 arm64; do nm -arch "$a" -m "$EXE" | grep "(from $n)" | while read -r line; do
          echo "  [$a] $line"; sym=$(echo "$line" | awk '{print $NF}' | sed 's/^(from.*//'); done; done
        nm -arch x86_64 -m "$EXE" | grep "(from $n)" | awk '{for(i=1;i<=NF;i++) if($i ~ /^_\$s/) print $i}' | xargs -n1 xcrun swift-demangle 2>/dev/null || true
        exit 1; fi
      fi ;;
    /usr/lib/*|/System/Library/*) ;;
    @rpath/*)
      n=$(basename "$dep" .dylib)
      if [ -f "$FW/$n.dylib" ] || echo "$BIGSUR_SWIFT" | tr ' ' '\n' | grep -qx "$n"; then :; else
        echo "CHYBA: závislosť $dep nebude na macOS 11 dostupná" >&2; exit 1; fi ;;
    *) echo "CHYBA: neznáma závislosť $dep" >&2; exit 1 ;;
  esac
done
echo "Závislosti OK"
ls -la "$FW"

codesign --force --deep --sign - "$APP"
cd build && ditto -c -k --keepParent IPALoader.app IPALoader.zip
echo "{\"build\": ${BUILD_NUMBER:-1}}" > latest.json
cd ..
echo "Hotovo: build/IPALoader.app, build/IPALoader.zip"
