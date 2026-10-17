# flclash-MG

FlClash 魔改协议源码与构建管线汇总。活动目录只保留当前可构建、可验证的协议基线；旧实现仅在 archive/history 中保留，不作为构建来源。

**ViewTurbo 当前基线：** `USER_TOKEN#vt`；`#vt` 只负责开关，USER_TOKEN 用于外层鉴权，固定 `password` 用于内层 Shadowsocks KDF。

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
