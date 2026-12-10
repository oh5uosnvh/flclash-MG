#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf 'MG release: %s\n' "$*" >&2
  exit 1
}

# GitHub repository names are case-insensitive; keep Actions' spelling in provenance URLs.
repo=${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}
host=github.com
tag=${GITHUB_REF_NAME:?GITHUB_REF_NAME is required}
sha=${GITHUB_SHA:?GITHUB_SHA is required}
run_id=${GITHUB_RUN_ID:?GITHUB_RUN_ID is required}
run_number=${GITHUB_RUN_NUMBER:?GITHUB_RUN_NUMBER is required}
attempt=${GITHUB_RUN_ATTEMPT:?GITHUB_RUN_ATTEMPT is required}
: "${GH_TOKEN:?GH_TOKEN is required}"

[[ ${repo,,} == oh5uosnvh/flclash-mg && ${GITHUB_SERVER_URL:-} == "https://$host" ]] ||
  fail "expected oh5uosnvh/flclash-MG on $host"
[[ ${GITHUB_REF_TYPE:-} == tag && ${GITHUB_REF:-} == "refs/tags/$tag" &&
   $tag =~ ^v0\.9\.5-rs\.mg\.[1-9][0-9]*$ ]] || fail 'expected a stable MG release tag'
[[ $sha =~ ^[0-9a-f]{40}$ && $run_id =~ ^[1-9][0-9]*$ &&
   $run_number =~ ^[1-9][0-9]*$ && $attempt =~ ^[1-9][0-9]*$ ]] ||
  fail 'invalid GitHub Actions commit or run coordinates'

label=${tag#v}
run_url="https://$host/$repo/actions/runs/$run_id/attempts/$attempt"
api="repos/$repo"
stage=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/publish-mg-release.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

sha256() {
  local result
  result=$(sha256sum < "$1") || return
  printf '%s\n' "${result%% *}"
}

checksum_name="FlClash-$label-SHA256SUMS"
assets=()
[[ -d release-input && ! -L release-input ]] || fail 'missing release-input directory'

stage_package() {
  local target=$1 platform=$2 arch=$3 form=$4 package=$5
  local input="release-input/FlClash-MG-$target-$run_number-$attempt"
  local provenance="FlClash-$label-$target-build-provenance.json"
  local file digest size

  [[ -d $input && ! -L $input ]] || fail "missing artifact directory: $input"
  for file in "$package" "$checksum_name" manifest.json build-provenance.json; do
    [[ -f $input/$file && ! -L $input/$file && -s $input/$file ]] ||
      fail "missing, empty, or invalid file: $input/$file"
  done

  cp -- "$input/$package" "$stage/$package"
  cp -- "$input/build-provenance.json" "$stage/$provenance"
  digest=$(sha256 "$stage/$package")
  size=$(stat -c '%s' -- "$stage/$package")
  printf '%s  %s\n' "$digest" "$package" > "$stage/package.sum"
  cmp -s -- "$input/$checksum_name" "$stage/package.sum" || fail "$target checksum mismatch"

  jq -es --arg name "$package" --arg sums "$checksum_name" --arg digest "$digest" \
    --argjson size "$size" --arg sha "$sha" --arg version "$label" \
    --arg os "$platform" --arg arch "$arch" --argjson form "$form" '
      . == [{checksums: $sums, artifacts: [{name: $name, sha256: $digest,
        size: $size, line: "rs", version: $version, channel: "stable",
        os: $os, arch: $arch, form: $form, commit: $sha}]}]
    ' "$input/manifest.json" >/dev/null || fail "$target manifest mismatch"

  jq -es --arg sha "$sha" --arg ref "$GITHUB_REF" --arg run "$run_url" \
    --argjson build "$run_number" --arg target "$target" --arg name "$package" \
    --arg digest "$digest" '
      length == 1 and (.[0] |
        .app_sha == $sha and .ref == $ref and .workflow_run == $run and
        .build_number == $build and .target == $target and
        .artifact == $name and .artifact_sha256 == $digest and
        .verification.application_label == "FlClash RS" and
        (if $target == "android-arm64-v8a" then
          .verification.signature == "release" and
          .verification.application_id == "com.follow.clash.rs" and
          (.verification.certificate_sha256 | test("^[0-9a-f]{64}$"))
        else
          .verification.format == "portable" and
          .verification.signature_status == {"FlClash-MG.exe": "NotSigned",
            "FlClashCore.exe": "NotSigned", "FlClashHelperService.exe": "NotSigned"}
        end))
    ' "$stage/$provenance" >/dev/null || fail "$target provenance or signing mismatch"

  cat "$stage/package.sum" >> "$stage/$checksum_name"
  assets+=("$stage/$package" "$stage/$provenance")
}

stage_package android-arm64-v8a android arm64 null "FlClash-$label-android-arm64.apk"
stage_package windows-x64 windows amd64 '"portable"' "FlClash-$label-windows-amd64-portable.zip"
assets+=("$stage/$checksum_name")

for asset in "${assets[@]}"; do
  digest=$(sha256 "$asset")
  jq -cn --arg name "${asset##*/}" --arg digest "sha256:$digest" \
    '{name: $name, digest: $digest, state: "uploaded"}'
done > "$stage/expected-assets.jsonl"

if [[ $tag == v0.9.5-rs.mg.10 ]]; then
  cat > "$stage/release-notes.md" <<'NOTES'
- 自定义排序和过滤可以分别设置是否应用于全局配置。
- 配置页搜索支持兼容字形；用普通字母也能找到数学花体标题。
- 归类预览先识别品牌，再在类内排列重复名称和编号变体，保留全部配置与原始名称。
NOTES
elif [[ $tag == v0.9.5-rs.mg.[789] ]]; then
  cat > "$stage/release-notes.md" <<'NOTES'
- 修复内核重连或重新应用配置后，统一延迟、TCP 并发、始终查找进程偶尔恢复为旧值的问题。
- Android ARM64 延续 MG.6 的包名和正式签名，支持覆盖安装。另附 Windows x64 便携包。
NOTES
elif [[ $tag == v0.9.5-rs.mg.6 ]]; then
  cat > "$stage/release-notes.md" <<'NOTES'
- 内置模板：初次打开停在半屏；点击输入框只展开到编辑档，键盘只调整输入区域。
- 打开或关闭齿轮菜单时，编辑弹窗的位置与大小保持不变。
- Android 延续 MG.5 的包名 `com.follow.clash.rs` 和 MG 正式签名。
NOTES
elif [[ $tag == v0.9.5-rs.mg.5 ]]; then
  cat > "$stage/release-notes.md" <<'NOTES'
- 内置模板编辑器统一紧凑顶栏，齿轮菜单提供重置与上传。
- 新增可手动启用的自定义排列和关键词过滤，命中的节点不参与延迟测试。
- 订阅、本地文件、新建配置都支持删除超时代理、清空分组代理和长按多选删除。操作仅作用于当前组。
- Android 正式包名改为 `com.follow.clash.rs`，Android 和 Windows 显示名均为 `FlClash RS`。这是独立签名的 MG 构建，并非上游原包。旧 MG 包需通过备份导入迁移；签名不同的同包名应用无法覆盖安装。
NOTES
elif [[ $tag == v0.9.5-rs.mg.4 ]]; then
  cat > "$stage/release-notes.md" <<'NOTES'
- 订阅配置隐藏节点导入、删除超时代理和清空全部代理入口。本地文件及新建配置保留这些操作。
- 各配置的节点按内置旗帜映射补全缺失的 Emoji，已有旗帜和原始节点名保持原样。
- 仪表盘启动按钮点击后立即顺时针匀速转动，去除启动时的短暂加速。
- 提供 Android ARM64 正式签名 APK、Windows x64 便携 ZIP 和 SHA256SUMS。
NOTES
elif [[ $tag == v0.9.5-rs.mg.3 ]]; then
  cat > "$stage/release-notes.md" <<'NOTES'
- 配置排序：长按拖动手柄，手指到达列表上缘或下缘时立即以相同的最高速度滚动，无需拖出弹窗。
- 配置页新增归类预览和正则搜索，排序弹窗关闭时顶栏按钮保持可见。
- 托管配置支持清空代理、删除当前分组中的超时代理和长按多选删除，删除前均有确认。
- Android ARM64 使用正式包名 `com.follow.clash.rs.mg` 和正式签名；Windows x64 提供便携 ZIP。随包提供 `SHA256SUMS`。
NOTES
else
  cat > "$stage/release-notes.md" <<'NOTES'
- 新增 Ninja 传输（仅 TCP）。保留 X365、Blackstone、ViewTurbo、Shanlian、Fastup 等既有 MG 功能。
- 延迟测试可选 12、24、36、64 并发，默认 12。真实网络下的高并发稳定性尚未验证。
- Android ARM64 首次使用正式签名的稳定包名 `com.follow.clash.rs.mg`；旧测试版 `com.follow.clash.rs.mg.dev` 需另行安装正式版，无法覆盖升级。
- Windows x64 提供便携 ZIP，未进行 Authenticode 签名。两端安装包均可用随附的 `SHA256SUMS` 校验。
NOTES
fi

check_tag_commit() {
  local remote_sha
  remote_sha=$(gh api --hostname "$host" "$api/commits/refs/tags/$tag" --jq .sha) ||
    fail "could not resolve remote tag $tag"
  [[ $remote_sha == "$sha" ]] || fail "remote tag $tag does not match the build commit"
}

releases_for_tag() {
  gh api --hostname "$host" --paginate --slurp "$api/releases?per_page=100" |
    jq -ce --arg tag "$tag" '[.[][] | select(.tag_name == $tag)]'
}

check_tag_commit
destination=$(gh api --hostname "$host" "$api" --jq .full_name)
[[ ${destination,,} == "${repo,,}" ]] || fail 'unexpected destination repository'
existing=$(releases_for_tag) || fail 'could not check for existing releases'
[[ $existing == '[]' ]] || fail "a release or draft already exists for $tag; leaving it untouched"

# An upload or verification failure leaves the new draft available for review.
draft_url=$(gh release create "$tag" --repo "$host/$repo" --verify-tag --draft \
  --title "FlClash ${label%-rs.mg.*} RS MG.${label##*.}" --notes-file "$stage/release-notes.md" "${assets[@]}") ||
  fail 'draft creation or upload failed; inspect the repository for a partial draft'
printf 'MG release draft: %s\n' "$draft_url"
drafts=$(releases_for_tag) || fail 'could not look up the newly created draft'
draft_id=$(jq -er --arg url "$draft_url" '
  select(length == 1) | .[0] |
  select(.draft == true and .prerelease == false and .html_url == $url) |
  .id | select(type == "number" and . > 0)
' <<< "$drafts") || fail 'could not uniquely identify the newly created draft'

# The REST digest is computed by GitHub from the uploaded bytes.
gh api --hostname "$host" --paginate --slurp "$api/releases/$draft_id/assets?per_page=100" |
  jq -e --slurpfile expected "$stage/expected-assets.jsonl" '
    ([.[][] | {name, digest, state}] | sort_by(.name)) == ($expected | sort_by(.name))
  ' >/dev/null || fail 'draft asset names, digests, or upload states do not match; draft retained'

check_tag_commit
# gh release edit selects by tag. Confirm it still resolves to this draft.
gh release view "$tag" --repo "$host/$repo" --json databaseId,isDraft |
  jq -e --argjson id "$draft_id" '.databaseId == $id and .isDraft == true' >/dev/null ||
  fail 'the tag no longer resolves to the verified draft'
if [[ $tag != v0.9.5-rs.mg.[789] && $tag != v0.9.5-rs.mg.10 ]]; then
  gh release edit "$tag" --repo "$host/$repo" --draft=false --latest
fi
