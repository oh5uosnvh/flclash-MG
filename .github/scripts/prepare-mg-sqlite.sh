#!/usr/bin/env bash
set -euo pipefail

asset() (
  local id=$1 filename=$2 checksum=$3 library=$4
  local cache=".dart_tool/hooks_runner/shared/sqlite3/build/download-${checksum:0:8}"
  local expected="sha256:$checksum"
  local download digest url attempt
  mkdir -p "$cache"
  if [[ -f "$cache/$library" ]]; then
    digest=$(sha256sum "$cache/$library")
    if [[ "sha256:${digest%% *}" == "$expected" ]]; then
      printf 'SQLite cache verified: %s\n' "$filename"
      return
    fi
  fi

  download=$(mktemp "$cache/.asset.XXXXXX")
  trap 'rm -f "$download"' EXIT
  # The sqlite3 hook independently verifies its cached asset against pub's pin.
  for attempt in 1 2; do
    for url in \
      "https://api.github.com/repos/simolus3/sqlite3.dart/releases/assets/$id" \
      "https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.7.0/$filename"; do
      if curl --fail --silent --show-error --location --retry 2 --retry-max-time 30 \
        --connect-timeout 10 --max-time 30 --header 'Accept: application/octet-stream' \
        --output "$download" "$url"; then
        digest=$(sha256sum "$download")
        if [[ "sha256:${digest%% *}" == "$expected" ]]; then
          mv -f "$download" "$cache/$library"
          printf 'SQLite download verified: %s\n' "$filename"
          return
        fi
        printf 'SQLite checksum mismatch for %s (attempt %s): %s\n' \
          "$filename" "$attempt" "${digest%% *}" >&2
      fi
    done
  done
  printf 'Verified SQLite release asset unavailable: %s\n' "$filename" >&2
  return 1
)

case ${1:-} in
  android-arm64-v8a)
    asset 600688886 libsqlite3.x64.linux.so 0f947ebe629e8d9d02d7f408bef36e056bfc63ea47e02e0d45a7bae454f04ace libsqlite3.so
    asset 600688808 libsqlite3.arm64.android.so 0c2d3bfc8c87abceb21ed72a4bb49964121c5fe1a8ef3848d83ba907d01b6161 libsqlite3.so
    ;;
  windows-x64)
    asset 600689009 sqlite3.x64.windows.dll 98b4be674137b85ec111a7a29223e87aa41c3e964d61f73602471ddd7b9c56ce sqlite3.dll
    ;;
  *) printf 'Usage: %s {android-arm64-v8a|windows-x64}\n' "$0" >&2; exit 2 ;;
esac
