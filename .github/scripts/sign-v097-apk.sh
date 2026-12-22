#!/usr/bin/env bash
set +x
set -euo pipefail
umask 077
fail(){ printf '%s\n' "$1" >&2; exit 1; }
[[ -n ${MG_RELEASE_KEYSTORE:-} && -n ${MG_RELEASE_STORE_PASSWORD:-} ]] || fail 'Signing credentials missing.'
expected_cert=${MG_ANDROID_RELEASE_CERT:-}; expected_cert=${expected_cert//:/}; expected_cert=${expected_cert,,}
[[ $expected_cert =~ ^[[:xdigit:]]{64}$ ]] || fail 'Invalid MG_ANDROID_RELEASE_CERT.'
[[ ${EXPECTED_VERSION_CODE:-} =~ ^[1-9][0-9]{0,9}$ ]] || fail 'Invalid versionCode.'
(( EXPECTED_VERSION_CODE > 2032 && EXPECTED_VERSION_CODE <= 2100000000 )) || fail 'versionCode outside range.'
alias=flclash-rs-mg; tools="$ANDROID_HOME/build-tools/$BUILD_TOOLS"; unsigned="$RUNNER_TEMP/mg-unsigned"
shopt -s nullglob; packages=("$unsigned"/*.apk); (( ${#packages[@]} == 1 )) || fail 'Expected one APK.'
scratch=$(mktemp -d "$RUNNER_TEMP/sign.XXXXXX"); trap 'rm -rf -- "$scratch"' EXIT
keystore="$scratch/keystore.jks"; printf '%s' "$MG_RELEASE_KEYSTORE" | base64 -d > "$keystore" || fail 'Bad keystore.'; unset MG_RELEASE_KEYSTORE
cert=$(keytool -exportcert -keystore "$keystore" -alias "$alias" -storepass:env MG_RELEASE_STORE_PASSWORD 2>/dev/null | sha256sum) || fail 'Cannot read certificate.'
[[ ${cert%% *} == "$expected_cert" ]] || fail 'Certificate mismatch.'
"$tools/zipalign" -P 16 -f 4 "${packages[0]}" "$scratch/aligned.apk" >/dev/null
apk_name=FlClash-v0.9.7-signed-arm64.apk; apk="$scratch/$apk_name"
"$tools/apksigner" sign --ks "$keystore" --ks-key-alias "$alias" --ks-pass env:MG_RELEASE_STORE_PASSWORD --key-pass env:MG_RELEASE_STORE_PASSWORD --v4-signing-enabled false --out "$apk" "$scratch/aligned.apk" >/dev/null 2>&1 || fail 'APK signing failed.'
unset MG_RELEASE_STORE_PASSWORD; rm -f "$keystore"
signers=$("$tools/apksigner" verify --verbose --print-certs -Werr "$apk") || fail 'Signature verification failed.'
[[ $(printf '%s\n' "$signers" | rg '^Number of signers: ') == 'Number of signers: 1' ]] || fail 'Signer count mismatch.'
digest=$(printf '%s\n' "$signers" | rg -or '$1' '^V3\.0 Signer: certificate SHA-256 digest: ([[:xdigit:]]{64})$') || fail 'No signer digest.'
[[ ${digest,,} == "$expected_cert" ]] || fail 'Signer certificate mismatch.'
"$tools/zipalign" -c -P 16 4 "$apk"
badging=$("$tools/aapt2" dump badging "$apk") || fail 'Cannot inspect APK.'
[[ $badging == "package: name='com.follow.clash.rs' versionCode='$EXPECTED_VERSION_CODE' versionName='0.9.7'"* ]] || fail 'Package identity mismatch.'
python3 - "$apk" <<'PY'
import sys
from zipfile import ZipFile
with ZipFile(sys.argv[1]) as z:
    libs={n for n in z.namelist() if n.startswith('lib/') and n.endswith('.so')}
    expected={'lib/arm64-v8a/'+n for n in ('libapp.so','libflutter.so','libconcord.so','libconcord_tsnet.so','libcore_jni.so')}
    if not expected <= libs or any(not n.startswith('lib/arm64-v8a/') for n in libs): raise SystemExit('ABI/runtime mismatch')
    if any(z.getinfo(n).file_size == 0 for n in expected) or z.testzip() is not None: raise SystemExit('APK corrupt or empty library')
PY
mkdir -p dist-candidate; mv "$apk" "dist-candidate/$apk_name"; (cd dist-candidate && sha256sum "$apk_name" > SHA256SUMS && sha256sum -c SHA256SUMS)
printf 'Verified signed ARM64 APK versionCode %s\n' "$EXPECTED_VERSION_CODE"
