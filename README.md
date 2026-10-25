# flclash-MG

魔改协议独立源码镜像与构建资料仓库。各目录为一份协议/组件的完整源码，
与构建管线实际使用的输入保持一致。本仓库不参与构建，仅作源码维护、
单元测试与同步基准。

## 目录

| 目录 | 内容 |
|---|---|
| `flclash-365/` | x365 出站（VLESS 变体链路 + 官方 XHTTP UA） |
| `flclash-fastup/` | FastUP trojan（`#fastup` 后缀开关、强制 sing-mux） |
| `flclash-oppa/` | oppa 出站（NekoBoxYF oppa 协议） |
| `flclash-shanlian/` | Shanlian AnyTLS 兼容（客户端/会话身份） |
| `flclash-viewTurbo/` | ViewTurbo sing-shadowsocks2 分支（`#vt` 后缀开关） |
| `flclash-xhttp/` | MG 私有 xhttp（blackstonexhttp 传输） |
| `flclash-gjgx/` | 构建管线校验脚本与协议说明 |
| `archive/` | 历史工程归档，仅供查阅，不参与构建 |

## 同步规则

以上目录以构建管线实际输入为唯一基准：管线用哪份源码，本仓库就同步哪份。
不记录来源分支、提交或版本号。

## 构建管线（说明）

统一工作流在客户端工程仓库执行：

1. 校验活动文件（UI 镜像、协议校验脚本、内核挂载点）；
2. 检出协议内核（工作流入参指定引用，缺省为内核默认分支）；
3. `dart format` / `flutter analyze` / 定向 widget 测试 / Go wrapper 测试；
4. 协议源码单元测试（x365 / anytls / blackstonexhttp / oppa / snell /
   parser / convert / viewTurbo 全套）；
5. Android（arm64 / arm）与 Windows（amd64）打包；
6. 产物协议标记校验（`flclash-gjgx` 的 verify 脚本）；
7. 上传制品并发布预发布版本。

## 后缀开关

| 后缀 | 位置 | 效果 |
|---|---|---|
| `#x365` | VLESS UUID 末尾 | 走 x365 出站，显示类型仍为 VLESS |
| `#vt` | SS 密码末尾 | 走 ViewTurbo 握手，显示类型仍为 SS |
| `#fastup` | trojan 密码末尾 | 走 FastUP 握手，显示类型仍为 trojan |

无后缀一律走标准协议实现。
