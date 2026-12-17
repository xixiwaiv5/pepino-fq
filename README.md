# pepino-fq

[![Linux 测试](https://github.com/xixiwaiv5/pepino-fq/actions/workflows/check.yml/badge.svg)](https://github.com/xixiwaiv5/pepino-fq/actions/workflows/check.yml)

面向小内存 Linux VPS 的 sing-box 一键部署脚本。可多选协议，独立设置订阅地址、代理出口和服务器地址优先级。日常管理使用 `sb`，无需运行 Web 面板。

## 安装

在有 Bash 和 curl 的 Linux 服务器以 root 执行。建议先查看 [install.sh](./install.sh)。下面通过 GitHub API 下载主分支的安装脚本。

```bash
code=$(curl -fsSL -H 'Accept: application/vnd.github.raw+json' https://api.github.com/repos/xixiwaiv5/pepino-fq/contents/install.sh) && bash -c "$code"
```

启动时会显示脚本版本。首次安装会先补齐缺少的依赖，打印 `jq` 版本后再询问节点名称。已安装的服务器重新执行命令会更新管理脚本，保留原有端口和密码。可在 `sb → 8 → 7` 单独添加 SOCKS5。

如遇 GitHub API 限流或下载缓存，可使用固定版本 **v0.3.0**。

```bash
code=$(curl -fsSL https://raw.githubusercontent.com/xixiwaiv5/pepino-fq/f97f6f5f3b28ce33f60d81b38183a3df92846f21/install.sh) && bash -c "$code"
```

适用于使用 systemd 的 Debian、Ubuntu、Fedora、RHEL 系发行版和使用 OpenRC 的 Alpine。Alpine 精简系统请先执行 `apk add bash curl ca-certificates`。安装时会调用系统包管理器，并下载 [sing-box v1.14.9](https://github.com/SagerNet/sing-box/releases/tag/v1.14.9)，按架构核对 SHA-256。支持 amd64、arm64、armv7、armv6、386 和 riscv64。

1. 输入节点名称，再选择节点和订阅使用的公网地址。例如输入 `香港01`，客户端将显示 `ss-香港01`、`hy2-香港01` 等。留空默认使用 `ss`、`hy2`、`tuic`、`reality`、`anytls`、`socks5`。自动探测会分别向 api64.ipify.org 和备用的 icanhazip.com 发出请求。NAT、端口映射和多 IP 主机请核对入站地址。
2. 输入协议编号，例如 `1 2 4`。直接回车会安装全部六种协议，包含 SOCKS5。默认端口按所选顺序从 8700 起分配，跳过已用端口。每个端口都可以在提示行手动指定。
3. 在云安全组和防火墙放行对应端口。脚本不会更改防火墙。复制链接到兼容的客户端，后续执行 `sb` 或 `pepino-fq`。已有同名 `sb` 命令时保留原命令。

| 编号 | 协议 | 全选时的默认端口（空闲时） | 说明 |
| --- | --- | --- | --- |
| 1 | Shadowsocks | 8700 TCP、UDP | 可选 2022-blake3-aes-128-gcm 或 aes-128-gcm |
| 2 | Hysteria2 | 8701 UDP | 自签证书 |
| 3 | TUIC | 8702 UDP | 自签证书，QUIC 使用 BBR |
| 4 | VLESS Reality | 8703 TCP | Vision 流控 |
| 5 | AnyTLS Reality | 8704 TCP | 客户端需支持 AnyTLS 与 Reality 组合 |
| 6 | SOCKS5 | 8705 TCP，支持 UDP 转发 | 用户名 `pepino`，随机生成密码 |

**SOCKS5 提醒**　[账号密码认证使用明文](https://www.rfc-editor.org/rfc/rfc1929.html#section-3)，建议只允许可信来源连接。只选 `6` 时默认端口为 8700。菜单 **1** 可查看 `socks5://用户名:密码@地址:端口`。若客户端不识别该链接，可手动填写各项。

Hysteria2 和 TUIC 的分享链接使用 `insecure=1`，客户端会跳过证书验证。需要验证服务器身份时，请配置可信证书并在客户端开启验证。Reality 握手域名需从服务器可达，支持 TLS 1.3。

## 地址怎么选

例如，客户端只有 IPv4，希望代理访问双栈网站时优先用 IPv6。用菜单 **2** 选择 IPv4，再用 **3** 选择 IPv6 优先即可。普通服务器程序保持原有设置。

| 菜单 | 作用 |
| --- | --- |
| 2 更换订阅地址 | 选 **1** 使用 IPv4，选 **2** 使用 IPv6，选 **3** 手动填写 IP 或域名。直接回车优先选择探测到的 IPv4，其次 IPv6。同步更新节点与订阅 URL，IPv6 自动加方括号。旧 URL 需要在客户端手动更换。 |
| 3 代理上网 | 手机或电脑连上代理后，代理访问网站时优先用哪种 IP。支持默认、IPv4 优先、IPv6 优先、仅 IPv4、仅 IPv6。优先模式针对域名，单栈模式还拒绝另一地址族的 IP 直连。 |
| 4 服务器自身上网 | 服务器上的程序下载文件、更新软件时优先用哪种 IP。只影响遵循 glibc 地址排序的程序。通过 `/etc/gai.conf` 设置，可撤销，已有自定义 precedence 时保留原设置。Alpine 的 musl 不支持此项。 |
| 8 → 4 刷新公网 IP | 重新探测公网地址，保留原有订阅地址。 |
| 8 → 5 指定代理使用的本机 IP | 例如服务器有两个 IPv4，可指定代理从其中一个发出连接。每种只有一个地址时通常无需设置。输入 0 解除绑定。地址必须有可用路由，NAT 后的公网地址由上游决定。 |

菜单顶部显示当前配置的协议和端口、服务状态、代理出口和服务器偏好、公网与网卡 IP、TCP 拥塞算法与默认队列。地址族按代理偏好排序，同族优先展示绑定地址。未设置代理偏好时参考本脚本设置的系统偏好。实际连接还取决于目标、路由和网络可达性。

指定 IPv4 或 IPv6 偏好后，策略后面会显示该地址族的绑定地址，未绑定时显示探测到的公网 IP。窄屏时地址另起一行。NAT 或双栈回退可能让目标网站看到不同的地址。

面板按终端宽度调整列距，绿色表示运行中，红色表示已停止，黄色标出端口和内核参数。运行 `NO_COLOR=1 sb` 可关闭颜色，输出到文件时自动使用纯文本。

## 订阅与管理

- **1** 查看分享链接。每行一条链接，整组前后各用一行星号分隔，宽度随终端调整。明文节点和 Base64 订阅保存在 `/etc/pepino-fq/nodes.txt`、`/etc/pepino-fq/sub.txt`，均含凭据。Base64 可以直接解码。
- **5** 启用系统 TCP BBR 和 FQ，或恢复原值。首次安装成功后自动尝试启用，更新脚本或打开菜单不会重设参数。系统不支持或容器权限不足时会提示，仍可使用代理服务。设置写入 `/etc/sysctl.d/99-zz-pepino-fq.conf`。已有接口可能要重启网卡或服务器才会采用默认队列。
- **6** 修改协议端口。通过 `sing-box check` 后才重启，启动失败自动回退。
- **7** 修改节点名称。输入新名称或留空恢复协议名。改名后刷新客户端订阅或重新导入链接即可，无需重启服务。
- **8** 进入高级设置。日常使用可以保留默认设置。
- **9** 进入服务设置。选 **1** 启动、**2** 停止、**3** 重启、**4** 查看状态、版本和配置路径。主服务名为 `pepino-fq`，订阅服务为 `pepino-fq-sub`，独立管理。
- **10** 常用脚本。选 **1** [NQ 测试](https://run.NodeQuality.com)、**2** [TQ 测试](https://raw.githubusercontent.com/ibsgss/TcpQuality/main/runTcpQuality.sh)、**3** [融合怪测试](https://gitlab.com/spiritysdx/za/-/raw/main/ecs.sh)。选定后离开管理菜单，通过 HTTPS 下载并以 root 运行第三方脚本，结束后回到终端。脚本由第三方维护，可能消耗大量流量，请确认信任来源后再选。
- **11** **立即卸载，无二次确认。** 删除本脚本的配置、密钥、服务和程序。若有备份，会先恢复首次启用 BBR + FQ 前的 TCP 拥塞算法和默认队列。原来已是 `bbr + fq` 的服务器卸载后仍为 `bbr + fq`。
- **0** 在子菜单返回主菜单，在主菜单退出。

### 高级设置

- **8 → 1** 开关可选 HTTP 订阅。仅启用时需要 Python 3。服务监听所有可用地址，随机路径相当于密码，关闭再开启会更换路径。HTTP 明文传输，建议通过可信网络或 HTTPS 反代访问，限制源站端口。默认关闭。
- **8 → 2** 手动编辑配置并检查。请保留脚本生成的协议结构、单用户、密钥以及出站与 DNS 标签。
- **8 → 3** 已选 Shadowsocks 时生成 `/etc/pepino-fq/relay.sh`。安全传输到另一台空白服务器，以 root 执行 `bash relay.sh`，建立 VLESS Reality 入站及指向本机的 SS 出站。文件含凭据，出口端口或密码变化后需同步修改中转配置。
- **8 → 4、5** 刷新公网地址或指定代理使用的本机 IP，详见上方地址表。
- **8 → 6** 重新下载安装脚本指定版本的 sing-box，保留配置并重启服务。适合修复程序，不会自动查找最新版。重新执行一键命令可更新管理脚本。
- **8 → 7** 添加或移除 SOCKS5，同步刷新节点与订阅并重启服务。再次添加时会生成新密码。

配置位于 `/etc/pepino-fq/config.json`，内核位于 `/usr/local/lib/pepino-fq/sing-box`。本项目独立安装，不接管其他脚本创建的服务。请避免端口冲突，勿将配置、私钥和订阅上传到仓库。

## 测试与参考

在已安装 sing-box、jq、OpenSSL、Python 3 的环境运行 `bash tests/check.sh`。GitHub Actions 另在 Ubuntu 的独立网络命名空间中启动内核和订阅服务。BBR 与系统地址排序测试使用模拟参数和临时文件。

界面和部署流程参考 [caigouzi121380/singbox-deploy](https://github.com/caigouzi121380/singbox-deploy)，双栈出口选项参考 [yonggekkk/sing-box-yg](https://github.com/yonggekkk/sing-box-yg)，另参考 [233boy/sing-box](https://github.com/233boy/sing-box)。脚本独立编写。配置依据 [sing-box 拨号字段](https://sing-box.sagernet.org/configuration/shared/dial/)、[Shadowsocks SIP002](https://shadowsocks.org/doc/sip002.html) 和 [gai.conf](https://man7.org/linux/man-pages/man5/gai.conf.5.html)。
