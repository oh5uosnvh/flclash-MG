#!/bin/sh
set -eu
cd "$(git rev-parse --show-toplevel)"
patch="$PWD/patches/concord-mg-v098.patch"
core="$PWD/concord"
expected=c6d556a108df6e2127832515b945c9c2cc086fa1
actual=$(git -C "$core" rev-parse HEAD)
if [ "$actual" != "$expected" ]; then
  printf 'Concord base mismatch: expected %s, got %s\n' "$expected" "$actual" >&2
  exit 1
fi
if git -C "$core" apply --index --reverse --check "$patch" >/dev/null 2>&1; then
  exit 0
fi
git -C "$core" apply --index --check "$patch"
# Index new files so HarmonyOS copies them with git ls-files --recurse-submodules.
git -C "$core" apply --index "$patch"
