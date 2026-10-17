# FlClash ViewTurbo SS 模块

当前唯一支持的配置语义：

```yaml
- name: ViewTurbo
  type: ss
  server: 203.0.113.10
  port: 15889
  cipher: chacha20-ietf-poly1305
  password: "USER_TOKEN#vt"
  udp: true
```

## 密码与握手

- `#vt` 是 ViewTurbo 开关，不是密码的一部分。
- `USER_TOKEN` 是外层 ViewTurbo 鉴权 token，每个节点可以不同。
- 内层标准 Shadowsocks AEAD 固定使用 `password` 派生密钥。
- 发送顺序：随机 ASCII 前缀、token 鉴权包、标准 SS 请求。
- 请求 salt 在发送时按协议翻转首字节；KDF 使用翻转前的 salt。
- 读取响应时跳过服务端明文头，直到 `\r\n\r\n`，再读取 SS 响应 salt。
- 普通 SS 不带 `#vt` 时完全走原生流程。

`#viewTurbo` 仅作为历史输入兼容别名；新配置统一使用 `#vt`。密码必须加引号，避免 YAML 将 `#` 解析为注释。

## 接入与校验

FlClash 的 `core/go.mod` 使用本地替换：

```go
replace github.com/metacubex/sing-shadowsocks2 => ./sing-shadowsocks2-viewturbo
```

模块测试：

```bash
go test ./...
```

构建校验应检查 `#vt`、固定内层密码 `password` 和协议代码实际进入最终核心；不再检查历史固定鉴权 token。

本目录是协议模块的活动镜像。旧固定 token、旧 `password#viewTurbo` 语义和旧 SHA 只保留在归档补丁中，不作为构建来源。
