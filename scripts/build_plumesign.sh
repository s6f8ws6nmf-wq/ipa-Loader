#!/bin/bash
# Zostaví `plumesign` (open-source, MIT, projekt Impactor) – podpisovanie cez Apple ID + inštalácia do iPhonu.
# Výsledok: Resources/bin/plumesign (universal, cieľ macOS 11+)
set -euo pipefail
cd "$(dirname "$0")/.."
SHA=2ba32ea43246bd4db0265eb3120d3c72e39f5b22
WORK=$(mktemp -d)
git clone --quiet https://github.com/khcrysalis/Impactor "$WORK/impactor"
git -C "$WORK/impactor" checkout --quiet "$SHA"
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
