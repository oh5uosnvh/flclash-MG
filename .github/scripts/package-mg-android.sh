#!/usr/bin/env bash
set -euo pipefail

keystore=
trap 'if [[ -n "$keystore" ]]; then rm -f "$keystore"; fi' EXIT
release_args=()
signing=debug
fingerprint=
if [[ "${GITHUB_REF_TYPE:-}" == tag ]]; then
  release_args=(--env stable --tag "$GITHUB_REF_NAME")
  if [[ -z "$MG_ANDROID_KEYSTORE_BASE64" ]]; then
    echo 'A stable MG APK requires a release keystore.' >&2
    exit 1
  fi
fi
if [[ -n "$MG_ANDROID_KEYSTORE_BASE64$MG_ANDROID_KEY_ALIAS$MG_ANDROID_STORE_PASSWORD$MG_ANDROID_KEY_PASSWORD" ]]; then
  if [[ -z "$MG_ANDROID_KEYSTORE_BASE64" || -z "$MG_ANDROID_KEY_ALIAS" ||
        -z "$MG_ANDROID_STORE_PASSWORD" || -z "$MG_ANDROID_KEY_PASSWORD" ]]; then
    echo 'Configure all four Android signing secrets or none of them.' >&2
    exit 1
  fi
  umask 077
  keystore=$(mktemp "$RUNNER_TEMP/mg-keystore.XXXXXX")
  printf '%s' "$MG_ANDROID_KEYSTORE_BASE64" | base64 --decode > "$keystore"
  export MG_ANDROID_KEYSTORE_PATH="$keystore"
  fingerprint=$(keytool -exportcert -keystore "$keystore" -alias "$MG_ANDROID_KEY_ALIAS" \
    -storepass:env MG_ANDROID_STORE_PASSWORD | sha256sum | cut -d ' ' -f 1)
  signing=release
fi
unset MG_ANDROID_KEYSTORE_BASE64
if [[ "$signing" == release && "${GITHUB_REF_TYPE:-}" == tag &&
      "$fingerprint" != "${MG_ANDROID_RELEASE_CERT:-}" ]]; then
  echo 'The MG release keystore certificate does not match the pinned certificate.' >&2
  exit 1
fi

dart tool/package.dart android --mg --arch arm64 --targets apk \
  --build-number "$GITHUB_RUN_NUMBER" "${release_args[@]}"
python3 .github/scripts/verify-mg-package.py android-arm64-v8a "$signing" "$fingerprint"
