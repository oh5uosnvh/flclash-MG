# 来源清单

| 文件夹 | 源仓库 | 分支 | commit |
|---|---|---|---|
| `flclash-365/` | oh5uosnvh/clash-meta-mods（transport/x365 + adapter/outbound/x365.go） | mods | aa07c2b |
| `flclash-xhttp/` | oh5uosnvh/clash-meta-mods（transport/blackstonexhttp + adapter/outbound/xhttp_private*） | mods | aa07c2b |
| `flclash-shanlian/` | oh5uosnvh/clash-meta-mods（transport/anytls + adapter/outbound/anytls.go + 测试） | mods | aa07c2b |
| `flclash-oppa/` | oh5uosnvh/clash-meta-mods（transport/oppa + adapter/outbound/oppa* + parser 测试） | mods | aa07c2b |
| `flclash-viewTurbo/` | 本仓库活动镜像；同步自 FlClash 客户端的 ViewTurbo 模块 | main | maintained |
| `flclash-fastup/adapter/outbound/trojan.go` | oh5uosnvh/clash-meta-mods | fastup-mux | 7caf1dc |
| `flclash-fastup/{core/go.mod, .gitmodules, .github/workflows/}` | oh5uosnvh/FlClash-fastup | main | 2204585 |
| `flclash-gjgx/PRIVATE_PROTOCOLS.md + .github/workflows/` | oh5uosnvh/flclash-private | main | 7979bf3 |
| `flclash-gjgx/integration-parser-adapters.patch` | clash-meta-mods mods 相对分叉点 8597778c 的注册块增量（parser/adapters） | mods | aa07c2b |
| `flclash-gjgx/patches-history/` | clash-meta-mods 全部 6 个魔改 commit 的 format-patch 存档 | mods | aa07c2b |

## 说明

- 内核接入方式：FlClash 的 `core/Clash.Meta` 指向 clash-meta-mods（通用包用 `mods`，
  FastUP 版用 `fastup-mux`）；ViewTurbo SS 走 `core/go.mod replace`。
- 协议在 Clash 配置中的类型：`x365`（非标准 VLESS）、`xhttp`（黑石官方字段直收）、
  `anytls`（#SL 后缀显式闪连）、`ss`（`USER_TOKEN#vt`，固定内层 password）、`trojan`（FastUP mpw）、`oppa`。
- `archive/` = 两个完整可构建 FlClash 工程的全量归档（flclash-private 通用四协议版、
  FlClash-fastup FastUP 版），内容与源仓库工作树字节一致。
- NekoBox 侧魔改见姊妹仓库 **Nekobox-MG**。

## 修复与管线现状

- **xhttp**：wire magic 按 key1 派生，修复位于 `flclash-xhttp/transport/blackstonexhttp/conn.go`，并有对应测试。
- **内核仓库**：`oh5uosnvh/clash-meta-mods` 的 `mods` 分支，包含协议补丁与 xhttp 修复。
- **构建管线**：`oh5uosnvh/flclash-private` 的统一工作流，构建后执行协议标记校验并发布平台产物。
- **UI 改动**：由 `oh5uosnvh/flclash-UI` 维护，最终客户端构建前执行联动校验。
