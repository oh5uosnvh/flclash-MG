# flclash-MG

FlClash 魔改协议源码与构建管线汇总。仅归类整理，文件内容与源仓库一致。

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
