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
login = root / "crates/plume_core/src/auth/account/login.rs"
s = login.read_text()
old = """        let hashed_password = Sha256::digest(password.as_bytes());

        let mut password_buf = [0u8; 32];
        pbkdf2::pbkdf2::<hmac::Hmac<Sha256>>(
            &hashed_password,"""
new = """        let hashed_password = Sha256::digest(password.as_bytes());
        // Apple pri novších/zmenených heslách vyberie protokol s2k_fo – vtedy sa do PBKDF2 posiela hash v hex tvare
        let sp = res.get("sp").and_then(|v| v.as_string()).unwrap_or("s2k").to_string();
        let hashed_input: Vec<u8> = if sp == "s2k_fo" {
            hashed_password.iter().map(|b| format!("{:02x}", b)).collect::<String>().into_bytes()
        } else {
            hashed_password.to_vec()
        };

        let mut password_buf = [0u8; 32];
        pbkdf2::pbkdf2::<hmac::Hmac<Sha256>>(
            &hashed_input,"""
assert old in s, "s2k_fo patch failed"
login.write_text(s.replace(old, new))
dev = root / "crates/plume_utils/src/device.rs"
s = dev.read_text()
old = ".find(|d| d.device_id.to_string() == device_id)"
new = ".find(|d| d.udid.eq_ignore_ascii_case(device_id) || d.device_id.to_string() == device_id)"
assert old in s, "udid patch failed"
dev.write_text(s.replace(old, new))
ses = root / "crates/plume_core/src/developer/session.rs"
s = ses.read_text()
old = """            Value::String(Uuid::new_v4().to_string().to_uppercase()),
        );

        let request_builder = self.client.post(url).headers(headers);"""
new = """            Value::String(Uuid::new_v4().to_string().to_uppercase()),
        );
        // Apple TV: požiadavky na Apple Developer musia niesť platformu tvOS (inak príde iOS profil)
        if std::env::var("PLUME_PLATFORM").map(|v| v.eq_ignore_ascii_case("tvos")).unwrap_or(false) {
            body.insert("DTDK_Platform".into(), Value::String("tvos".into()));
            body.insert("subPlatform".into(), Value::String("tvOS".into()));
        }

        let request_builder = self.client.post(url).headers(headers);"""
assert old in s, "tvos patch failed"
ses.write_text(s.replace(old, new))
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
