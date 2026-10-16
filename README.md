# flclash-MG

FlClash 魔改协议源码、集成脚本与历史归档。

## 当前稳定配套：FlClash A01

- 稳定分支 `release/A01`，基于已验收 MG 提交 `8ff8174155826f7478bb1d4aa7d2615e1841858a`。
- 实际内核固定 `clash-meta-mods@f9e57bed45849988d610ab37500123b4dff25b3c`，包含 OPPA 纯 IP 目标修复。
- `flclash-viewTurbo` 包含 token#vt 与固定 password KDF 分离；实际宿主通过 `core/go.mod replace` 使用该模块。
- `flclash-gjgx/apply_fixes.py <完整宿主> <内核>` 同步本轮修复；旧 archive 是历史参考，不作为最终打包入口。
- APK 与 Windows 便携包统一发布：[FlClash A01](https://github.com/oh5uosnvh/flclash-UI/releases/tag/A01)。
- [完整来源与测试边界](https://github.com/oh5uosnvh/flclash-UI/blob/release/A01/docs/A01.md)。
- 本次发布整理不再改协议实现，历史分支保留。

## 目录

| 文件夹 | 协议 | 来源 |
|---|---|---|
| `flclash-365` | 365 / 饿饭 | clash-meta-mods（mods 内核） |
| `flclash-shanlian` | 闪连 AnyTLS（#SL） | clash-meta-mods（mods 内核） |
| `flclash-viewTurbo` | ViewTurbo SS | sing-shadowsocks2-viewturbo |
| `flclash-fastup` | FastUP Trojan（mpw + h2mux） | clash-meta-mods（fastup-mux 内核）+ FlClash-fastup 集成面 |
| `flclash-xhttp` | 黑石 xhttp | clash-meta-mods（mods 内核） |
| `flclash-oppa` | oppa | clash-meta-mods（mods 内核） |
| `flclash-gjgx` | 构建管线 | flclash-private（CI + 协议说明）+ 内核注册补丁 |

精确来源（仓库 / 分支 / commit）见 `IMPORT.md`。

## 归档（完整可构建工程）

| 文件夹 | 内容 | commit |
|---|---|---|
| `archive/flclash-private` | 通用四协议版 FlClash 完整工程（x365 / 黑石 xhttp / ViewTurbo / 闪连 集成 + CI） | 7979bf3 |
| `archive/FlClash-fastup` | FastUP 版 FlClash 完整工程 | 2204585 |

NekoBox 侧魔改见姊妹仓库 **Nekobox-MG**。
