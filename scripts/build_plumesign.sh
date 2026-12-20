#!/bin/bash
# Zostaví `plumesign` (open-source, MIT, projekt Impactor) – podpisovanie cez Apple ID + inštalácia do iPhonu.
# Výsledok: Resources/bin/plumesign (universal, cieľ macOS 11+)
set -euo pipefail
cd "$(dirname "$0")/.."
SHA=2ba32ea43246bd4db0265eb3120d3c72e39f5b22
WORK=$(mktemp -d)
git clone --quiet https://github.com/khcrysalis/Impactor "$WORK/impactor"
git -C "$WORK/impactor" checkout --quiet "$SHA"
# Úpravy pre IPA Loader: skryté zadávanie hesla + voliteľný anisette server (PLUME_ANISETTE_URL)
python3 - "$WORK/impactor" <<'PY'
import sys, pathlib
root = pathlib.Path(sys.argv[1])
acc = root / "apps/plumesign/src/commands/account.rs"
s = acc.read_text()
old = """        print!("Enter password: ");
        std::io::stdout().flush()?;

        let mut input = String::new();
        std::io::stdin().read_line(&mut input)?;
        input.trim().to_string()"""
new = """        dialoguer::Password::new()
            .with_prompt("Heslo k Apple ID (pri písaní sa nezobrazuje)")
            .interact()?"""
assert old in s, "password patch failed"
acc.write_text(s.replace(old, new))
lib = root / "3rdparty/omnisette/src/lib.rs"
s = lib.read_text()
old = "anisette_url_v3: DEFAULT_ANISETTE_URL_V3.to_string(),"
new = "anisette_url_v3: std::env::var(\"PLUME_ANISETTE_URL\").ok().filter(|v| !v.trim().is_empty()).unwrap_or_else(|| DEFAULT_ANISETTE_URL_V3.to_string()),"
assert old in s, "anisette patch failed"
lib.write_text(s.replace(old, new))
print("plumesign patched")
PY
rustup target add aarch64-apple-darwin x86_64-apple-darwin
export MACOSX_DEPLOYMENT_TARGET=11.0
export CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 CARGO_PROFILE_RELEASE_DEBUG=0
export CARGO_PROFILE_RELEASE_STRIP=symbols CARGO_PROFILE_RELEASE_INCREMENTAL=false
cd "$WORK/impactor"
for T in aarch64-apple-darwin x86_64-apple-darwin; do
  cargo build --release -p plumesign --target $T
done
cd - >/dev/null
mkdir -p Resources/bin
lipo -create -output Resources/bin/plumesign \
  "$WORK/impactor/target/aarch64-apple-darwin/release/plumesign" \
  "$WORK/impactor/target/x86_64-apple-darwin/release/plumesign"
chmod +x Resources/bin/plumesign
lipo -info Resources/bin/plumesign
