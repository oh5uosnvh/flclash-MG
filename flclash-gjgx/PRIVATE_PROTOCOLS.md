# PRIVATE PROTOCOLS

构建产物内置的私有协议与开关一览，与管线校验脚本（`verify_private_protocols.py`）
的标记一一对应。

| 协议 | 入口 | 开关 / 识别 |
|---|---|---|
| x365 | `adapter/outbound/x365.go` + `transport/x365` | VLESS UUID 末尾 `#x365`；XHTTP 请求携带官方 Chrome UA |
| ViewTurbo | sing-shadowsocks2 分支 `shadowaead/vt_auth.go`（构建时由客户端工程 core 目录替换引入） | SS 密码末尾 `#vt`；固定内层 SS 密码 |
| FastUP | `adapter/outbound/trojan.go` | trojan 密码末尾 `#fastup`；强制 sing-mux h2mux + Chrome uTLS |
| Shanlian | `adapter/outbound/anytls.go` + `transport/anytls` | 无需开关；客户端/会话身份兼容 sing-anytls/0.0.11 |
| oppa | `adapter/outbound/oppa.go` + `transport/oppa` | 无需开关（NekoBoxYF oppa） |
| MG xhttp | `adapter/outbound/xhttp_private.go` + `transport/blackstonexhttp` | Clash `type: xhttp` 动态配置 |

- 无后缀一律走标准协议实现，显示类型保持标准名。
- 二进制标记校验：`.github/scripts/verify_private_protocols.py`；
  ViewTurbo 源码级校验：本目录 `verify_viewturbo.sh`。
- 内核以整仓提交提供，由统一工作流按引用检出；本文件不记录版本基线。
