#!/usr/bin/env bash
set -euo pipefail

concord_pin=4d5893409d1aff1b7e068510190080052398dac1
prism_pin=cae9a43572bddb9b20b9350ef7fde3f434a758c7
patch=patches/concord-mg.patch
fixture=test/fixtures/mg/profile.yaml

[[ $(git rev-parse HEAD) == "$GITHUB_SHA" ]]
[[ $(git ls-tree HEAD -- concord) == "160000 commit $concord_pin"$'\t'concord ]]
[[ $(git ls-tree HEAD -- plugins/prism_ui) == "160000 commit $prism_pin"$'\t'plugins/prism_ui ]]
[[ $(git config -f .gitmodules --get submodule.concord.url) == https://github.com/concord-net/concord.git ]]
[[ $(git config -f .gitmodules --get submodule.plugins/prism_ui.url) == https://github.com/chen08209/prism_ui.git ]]
git ls-files --error-unmatch -- "$patch" "$fixture" >/dev/null
[[ -s "$patch" && -s "$fixture" ]]
git submodule sync -- concord plugins/prism_ui
GIT_TERMINAL_PROMPT=0 git -c credential.helper= -c core.autocrlf=false \
  -c protocol.allow=never -c protocol.https.allow=always \
  submodule update --init --checkout -- concord plugins/prism_ui
[[ $(git -C concord rev-parse HEAD) == "$concord_pin" ]]
[[ $(git -C plugins/prism_ui rev-parse HEAD) == "$prism_pin" ]]
[[ -z $(git -C concord status --porcelain --untracked-files=all) ]]
[[ -z $(git -C plugins/prism_ui status --porcelain --untracked-files=all) ]]
git -C concord apply --check --index --whitespace=error "../$patch"
git -C concord apply --index --whitespace=error "../$patch"
patched_tree=$(git -C concord write-tree)
[[ "$patched_tree" != "$(git -C concord rev-parse 'HEAD^{tree}')" ]]
git -C concord diff --cached --exit-code -- assets/ca-certificates.crt

ca=concord/assets/ca-certificates.crt
curl -fsSL --retry 3 -o "$ca" "https://curl.se/ca/$CA_BUNDLE"
printf '%s  %s\n' "$CA_BUNDLE_SHA256" "$ca" | sha256sum --check -
{
  printf 'concord_pin=%s\nprism_pin=%s\npatched_tree=%s\n' "$concord_pin" "$prism_pin" "$patched_tree"
  printf 'patch_sha=%s\n' "$(sha256sum "$patch" | cut -d ' ' -f 1)"
  printf 'fixture_sha=%s\n' "$(sha256sum "$fixture" | cut -d ' ' -f 1)"
} >> "$GITHUB_OUTPUT"
