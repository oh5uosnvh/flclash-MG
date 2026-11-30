#!/usr/bin/env bash
set -euo pipefail

repository=${GITHUB_REPOSITORY:-}
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
   ${RUNNER_OS:-} == Linux && ${repository,,} == oh5uosnvh/flclash-mg ]]

workspace=${GITHUB_WORKSPACE:?}
arm64=aarch64-linux-android

require_free_gib() {
  local label=$1 minimum=$2 free_kib
  df -h "$workspace" "$RUNNER_TEMP" "$HOME"
  free_kib=$(df -k --output=avail "$workspace" | tail -1)
  [[ $free_kib =~ ^[[:space:]]*[0-9]+$ ]]
  if (( free_kib < minimum * 1024 * 1024 )); then
    printf '::error::%s: need %s GiB free on the build volume; have %s KiB\n' "$label" "$minimum" "$free_kib"
    exit 1
  fi
}

channel_in() {
  python3 -c 'import sys,tomllib; f=open(sys.argv[1], "rb"); print(tomllib.load(f)["toolchain"]["channel"])' "$1/rust-toolchain.toml"
}

case ${1:-} in
  disk)
    df -h "$workspace" "$RUNNER_TEMP" "$HOME"
    # This job installs its own SDK under RUNNER_TEMP and uses no desktop toolchains.
    for path in /usr/local/lib/android/sdk /usr/share/dotnet /usr/share/swift /usr/local/.ghcup /opt/ghc; do
      if [[ -d "$path" && ! -L "$path" ]]; then
        sudo rm -rf --one-file-system -- "$path"
      fi
    done
    require_free_gib 'After reclaiming unused hosted-runner SDKs' 16
    ;;
  rust)
    core="$workspace/concord"
    jni="$workspace/android/core/jni"
    plugin="$workspace/plugins/rust_api/rust"
    core_channel=$(channel_in "$core")
    plugin_channel=$(channel_in "$plugin")
    [[ $(channel_in "$jni") == "$core_channel" ]]
    [[ $core_channel =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $plugin_channel =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
    rustup toolchain install "$core_channel" --profile minimal --target "$arm64"
    rustup toolchain install "$plugin_channel" --profile minimal --target "$arm64"
    # Per-directory overrides select the pinned channel without installing the other release targets.
    rustup override set "$core_channel" --path "$core"
    rustup override set "$core_channel" --path "$jni"
    rustup override set "$plugin_channel" --path "$plugin"
    for path in "$core" "$jni" "$plugin"; do
      expected=$(channel_in "$path")
      actual=$(cd "$path" && rustc --version)
      [[ $actual == "rustc $expected "* ]]
      printf '%s: %s\n' "${path#"$workspace/"}" "$actual"
      rustup target list --installed --toolchain "$expected"
    done
    require_free_gib 'Before Flutter, Gradle and Concord compilation' 10
    ;;
  *)
    printf 'Usage: %s disk|rust\n' "$0" >&2
    exit 2
    ;;
esac
