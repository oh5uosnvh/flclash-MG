#!/usr/bin/env bash
set -euo pipefail

sdk="${RUNNER_TEMP:?}/mg-android-sdk"
archive="${RUNNER_TEMP}/mg-android-commandline.zip"
version=14742923
revision=20.0
curl -fsSL --retry 3 --retry-all-errors --connect-timeout 15 --max-time 300 \
  "https://dl.google.com/android/repository/commandlinetools-linux-${version}_latest.zip" \
  -o "$archive"
printf '%s  %s\n' 04453066b540409d975c676d781da1477479dde3761310f1a7eb92a1dfb15af7 "$archive" | sha256sum --check -
mkdir -p "$sdk/cmdline-tools"
staging=$(mktemp -d "${RUNNER_TEMP}/mg-android-tools.XXXXXX")
trap 'rm -rf -- "$staging"; rm -f -- "$archive"' EXIT
unzip -q "$archive" -d "$staging"
mv -- "$staging/cmdline-tools" "$sdk/cmdline-tools/$revision"
manager="$sdk/cmdline-tools/$revision/bin/sdkmanager"
export ANDROID_HOME="$sdk" ANDROID_SDK_ROOT="$sdk"
licenses="$staging/licenses.log"
# sdkmanager stops reading once the last prompt is handled, which closes yes's pipe.
{ yes || true; } | "$manager" --sdk_root="$sdk" --licenses > "$licenses" 2>&1 || {
  tail -50 "$licenses" >&2
  exit 1
}
"$manager" --sdk_root="$sdk" --install 'platform-tools' 'platforms;android-37.0' \
  "build-tools;${ANDROID_BUILD_TOOLS:?}" "ndk;${ANDROID_NDK_VERSION:?}"
ndk="$sdk/ndk/$ANDROID_NDK_VERSION"
test -s "$sdk/platforms/android-37.0/android.jar"
test -x "$sdk/build-tools/$ANDROID_BUILD_TOOLS/aapt2"
test -x "$sdk/build-tools/$ANDROID_BUILD_TOOLS/apksigner"
test -x "$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android24-clang"
{
  printf 'ANDROID_HOME=%s\nANDROID_SDK_ROOT=%s\n' "$sdk" "$sdk"
  printf 'ANDROID_NDK_HOME=%s\nANDROID_NDK_ROOT=%s\n' "$ndk" "$ndk"
} >> "$GITHUB_ENV"
printf '%s\n' "$(dirname "$manager")" "$sdk/platform-tools" >> "$GITHUB_PATH"
