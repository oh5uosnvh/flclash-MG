#!/usr/bin/env bash
set +x
set -euo pipefail
umask 077

fail() {
  printf '%s\n' "$1" >&2
  exit 1
}

[[ -n ${MG_RELEASE_KEYSTORE:-} && -n ${MG_RELEASE_STORE_PASSWORD:-} ]] ||
  fail 'The MG signing keystore and password are required.'
expected_cert=${MG_ANDROID_RELEASE_CERT:-}
expected_cert=${expected_cert//:/}
expected_cert=${expected_cert,,}
[[ $expected_cert =~ ^[[:xdigit:]]{64}$ ]] || fail 'Set MG_ANDROID_RELEASE_CERT to a SHA-256 fingerprint.'
[[ ${EXPECTED_VERSION_CODE:-} =~ ^[1-9][0-9]{0,9}$ ]] || fail 'Missing or invalid expected versionCode.'
(( EXPECTED_VERSION_CODE > 2032 && EXPECTED_VERSION_CODE <= 2100000000 )) ||
  fail 'The expected versionCode is outside the candidate range.'

alias=flclash-rs-mg
tools="$ANDROID_HOME/build-tools/$BUILD_TOOLS"
unsigned="$RUNNER_TEMP/mg-unsigned"
shopt -s nullglob
packages=("$unsigned"/*.apk)
(( ${#packages[@]} == 1 )) || fail 'Expected exactly one unsigned candidate APK.'

scratch=$(mktemp -d "$RUNNER_TEMP/mg-signing.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
trap 'exit 1' HUP INT TERM
keystore="$scratch/keystore.jks"
printf '%s' "$MG_RELEASE_KEYSTORE" | base64 -d > "$keystore" || fail 'Invalid MG signing keystore encoding.'
unset MG_RELEASE_KEYSTORE

cert=$(keytool -exportcert -keystore "$keystore" -alias "$alias" \
  -storepass:env MG_RELEASE_STORE_PASSWORD 2>/dev/null | sha256sum) ||
  fail 'Cannot read the MG signing certificate.'
[[ ${cert%% *} == "$expected_cert" ]] || fail 'MG keystore certificate does not match the pinned fingerprint.'

"$tools/zipalign" -P 16 -f 4 "${packages[0]}" "$scratch/aligned.apk" 1>&2
apk_name=FlClash-MG-v0.9.7-candidate-upstream-core-arm64.apk
apk="$scratch/$apk_name"
"$tools/apksigner" sign --ks "$keystore" --ks-key-alias "$alias" \
  --ks-pass env:MG_RELEASE_STORE_PASSWORD --key-pass env:MG_RELEASE_STORE_PASSWORD \
  --v4-signing-enabled false --out "$apk" "$scratch/aligned.apk" >/dev/null 2>&1 ||
  fail 'APK signing failed; check the MG key and store password.'
unset MG_RELEASE_STORE_PASSWORD
rm -f -- "$keystore"

signers=$("$tools/apksigner" verify --verbose --print-certs -Werr "$apk") || fail 'APK signature verification failed.'
[[ $(printf '%s\n' "$signers" | rg '^Number of signers: ') == 'Number of signers: 1' ]] ||
  fail 'Expected exactly one APK signer.'
digest=$(printf '%s\n' "$signers" | rg -or '$1' '^V3\.0 Signer: certificate SHA-256 digest: ([[:xdigit:]]{64})$') ||
  fail 'APK v3 signer digest was not found.'
[[ ${digest,,} == "$expected_cert" ]] || fail 'APK signer certificate does not match the pinned fingerprint.'
"$tools/zipalign" -c -P 16 4 "$apk"

badging=$("$tools/aapt2" dump badging "$apk") || fail 'Cannot read the candidate APK manifest.'
[[ $badging == "package: name='com.follow.clash.rs' versionCode='$EXPECTED_VERSION_CODE' versionName='0.9.7'"* ]] ||
  fail 'Candidate APK package or version does not match.'
python3 - "$apk" <<'PY'
import sys
from zipfile import ZipFile

with ZipFile(sys.argv[1]) as apk:
    libs = {name for name in apk.namelist() if name.startswith('lib/') and name.endswith('.so')}
    expected = {'lib/arm64-v8a/' + name for name in ('libapp.so', 'libflutter.so',
                'libconcord.so', 'libconcord_tsnet.so', 'libcore_jni.so')}
    if not expected <= libs or any(not name.startswith('lib/arm64-v8a/') for name in libs):
        raise SystemExit('APK is missing ARM64 libraries or includes an unexpected ABI')
    if any(apk.getinfo(name).file_size == 0 for name in expected) or apk.testzip() is not None:
        raise SystemExit('APK contains an empty required library or corrupt entry')
PY

mkdir dist-candidate
mv -- "$apk" "dist-candidate/$apk_name"
(cd dist-candidate && sha256sum "$apk_name" > SHA256SUMS && sha256sum -c SHA256SUMS)
printf 'Verified com.follow.clash.rs 0.9.7 (versionCode %s), ARM64, MG signer.\n' "$EXPECTED_VERSION_CODE"
