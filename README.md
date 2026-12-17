<h1 align="center">pepino-fq</h1>

<p align="center">面向小内存 Linux VPS 的 sing-box 部署脚本，支持六种协议、双栈出口和 BBR + FQ。</p>

<p align="center">
  <a href="./install.sh">脚本 v0.4.5</a> ·
  <a href="https://github.com/SagerNet/sing-box/releases/tag/v1.14.9">sing-box v1.14.9</a> ·
  <a href="https://github.com/xixiwaiv5/pepino-fq/actions/workflows/check.yml">Linux 测试</a>
</p>

<p align="center">
  <a href="#安装与更新">安装与更新</a> ·
  <a href="#协议与端口">协议与端口</a> ·
  <a href="#菜单速查">菜单速查</a> ·
  <a href="#地址选择">地址选择</a> ·
  <a href="#代理出口检测">代理出口检测</a> ·
  <a href="#高级设置">高级设置</a>
</p>

## 安装与更新

在已安装 Bash 和 curl 的 Linux 服务器上，以 **root** 执行以下命令。

```bash
code=$(curl -fsSL -H 'Accept: application/vnd.github.raw+json' https://api.github.com/repos/xixiwaiv5/pepino-fq/contents/install.sh) && bash -c "$code"
```

**安装后输入 `sb` 打开菜单。** 如果系统已有同名命令，请用 `pepino-fq`。以后选择 `12) 更新脚本`，即可从 GitHub 的 `main` 分支更新管理脚本并打开新版菜单。更新会保留节点、端口和密码，不更换 sing-box 内核，也不重启服务。

> **v0.4.0 和 v0.4.1 的第 12 项会直接卸载。** 请先执行上方命令升级，确认菜单显示 `12) 更新脚本` 后再使用。

<details>
<summary>支持的系统、CPU 架构与备用安装命令</summary>

| 环境 | 支持范围 |
| --- | --- |
| systemd | Debian、Ubuntu、Fedora、使用 dnf 的 RHEL 系发行版 |
| OpenRC | Alpine，精简系统先执行 `apk add bash curl ca-certificates` |
| CPU | amd64、arm64、armv7、armv6、386、riscv64 |

脚本会补装缺少的依赖，校验 sing-box 的 SHA-256，并在替换程序前检查能否启动。Alpine 的 x86_64 和 aarch64 服务器分别使用 `amd64-musl` 和 `arm64-musl`。

如果旧版在首次安装时提示 sing-box 文件存在却无法执行，可直接运行下面的 **v0.4.5** 命令重新安装，无需先卸载。若已完成安装，只需更新管理脚本后选择 `11 → 6` 重装内核。

```bash
code=$(curl -fsSL https://raw.githubusercontent.com/xixiwaiv5/pepino-fq/a7d8e1bfcacf05de63b0c435acfd9e3a0670ba55/install.sh) && bash -c "$code"
```

</details>

### 首次配置

1. **填写节点名称。** 输入 `香港01` 会生成 `ss-香港01`、`hy2-香港01` 等名称。留空只显示协议名。
2. **选择连接地址。** 输入 `1` 选 IPv4，`2` 选 IPv6，`3` 手动填写 IP 或域名。回车自动探测，优先 IPv4。
3. **选择协议和端口。** 多选用空格分隔，例如 `1 2 4`。直接回车会安装全部六种协议，包括 SOCKS5。按提示选择代理出口并确认各协议端口。
4. **放行端口并导入节点。** 按面板显示的端口和传输方式配置云安全组与防火墙。输入 `sb` 后选 `1` 复制节点链接。

## 协议与端口

脚本按选择顺序从 `8700` 起分配端口，自动跳过已占用的端口。下表以全选且端口均空闲为例。若只选 SOCKS5，默认端口就是 `8700`。

| 编号 | 协议 | 端口 | 传输方式 | 配置说明 |
| :---: | --- | ---: | --- | --- |
| 1 | Shadowsocks | 8700 | TCP / UDP | 默认 `2022-blake3-aes-128-gcm`，可选 `aes-128-gcm` |
| 2 | Hysteria2 | 8701 | UDP | 自签证书 |
| 3 | TUIC | 8702 | UDP | 自签证书，QUIC 使用 BBR |
| 4 | VLESS Reality | 8703 | TCP | Vision 流控 |
| 5 | AnyTLS Reality | 8704 | TCP | 客户端需支持 AnyTLS 与 Reality 组合 |
| 6 | SOCKS5 | 8705 | TCP / UDP | 用户名 `pepino`，随机密码，明文认证 |

<details>
<summary>客户端导入、证书与认证</summary>

- **Hysteria2 和 TUIC** 的链接默认带有 `insecure=1`，客户端会跳过证书验证。需要验证服务器身份时，请配置可信证书并在客户端开启验证。
- **Reality** 的握手域名默认为 `addons.mozilla.org`。自定义域名需支持 TLS 1.3 且服务器可访问。
- **SOCKS5** 的[账号密码认证使用明文](https://www.rfc-editor.org/rfc/rfc1929.html#section-3)，建议限制连接来源。若客户端无法识别 `socks5://` 链接，可手动填写地址、端口、用户名和密码。

</details>

## 菜单速查

输入 `sb` 打开菜单。例如，重启服务时依次输入 `9` 和 `3`，下文记作 `9 → 3`。

| 编号 | 功能 | 操作 |
| :---: | --- | --- |
| 1 | 节点与订阅 | 查看节点链接、Base64 文件路径和已开启的 HTTP 订阅地址 |
| 2 | 订阅地址 | 更换客户端连接服务器用的 IP 或域名 |
| 3 | 代理出口 | 设置代理访问网站时优先用 IPv4 还是 IPv6 |
| 4 | 服务器联网 | 设置服务器自身的地址偏好 |
| 5 | BBR + FQ | `1` 启用 · `2` 恢复原值 |
| 6 | 协议端口 | 选择协议并修改端口 |
| 7 | 节点名称 | 输入新名称，留空恢复协议名 |
| 8 | [代理出口检测](#代理出口检测) | 输入域名，查看连接使用的 IP 版本、本机源 IP 和目标 IP |
| 9 | 服务设置 | `1` 启动 · `2` 停止 · `3` 重启 · `4` 查看状态、版本和配置路径 |
| 10 | [常用脚本](#常用脚本) | 网络测试、TCP 调优、Swap 虚拟内存配置和科技 Lion 面板 |
| 11 | [高级设置](#高级设置) | 管理 HTTP 订阅、中转、SOCKS5 等 |
| 12 | [更新脚本](#安装与更新) | 仅更新管理脚本。已是最新版时保留当前文件 |
| 13 | **卸载** | **立即删除配置、密钥、服务和程序，无二次确认** |
| 0 | 返回或退出 | 子菜单返回上一级，主菜单退出 |

<details>
<summary>BBR + FQ、卸载恢复与面板颜色</summary>

首次安装成功后，脚本会尝试启用系统 TCP BBR 和 FQ。内核不支持或权限不足时会提示。已有网卡可能需要重启后才采用新的默认队列。

菜单 `5 → 2` 或卸载时，脚本会根据备份恢复首次启用前的拥塞算法和队列。例如原来是 `cubic + fq_codel`，卸载后就恢复为这一组。

面板用绿色表示运行中，红色表示已停止，黄色标注端口和内核参数。使用 `NO_COLOR=1 sb` 可关闭颜色。

</details>

### 常用脚本

在菜单 `10` 选定项目后，pepino-fq 会退出面板，以 root 运行第三方脚本。测速可能消耗大量流量。

| 路径 | 脚本 | 用途 |
| --- | --- | --- |
| `10 → 1` | [NQ](https://run.NodeQuality.com) | 节点质量测试 |
| `10 → 2` | [TQ](https://raw.githubusercontent.com/ibsgss/TcpQuality/main/runTcpQuality.sh) | TCP 质量测试 |
| `10 → 3` | [融合怪](https://gitlab.com/spiritysdx/za/-/raw/main/ecs.sh) | 服务器综合测试 |
| `10 → 4` | [TCPFit](https://github.com/Kylin010/tcpfit) | 打开网络调优菜单 |
| `10 → 5` | [Swap 虚拟内存配置](https://www.moerats.com/usr/shell/swap.sh) | 添加或删除 Swap。大小按 MB 输入，例如 `1024` 表示 1 GB |
| `10 → 6` | [科技 Lion 面板](https://kejilion.pro/kejilion.sh) | 打开面板后可自行选择 BBR3 + FQ 加速，启用 BBR3 可能需要升级内核 |

## 地址选择

**手机只有 IPv4，想让代理优先用 IPv6 访问网站？** 先选 `2 → 1` 让手机通过 IPv4 连接节点，再选 `3 → 2` 让代理优先使用 IPv6。服务器上的其他程序可沿用原设置。

| 设置 | 可选项 | 适用范围 |
| --- | --- | --- |
| `2` 订阅地址 | `1` IPv4 · `2` IPv6 · `3` 自定义 | 节点和订阅 URL。更换后需在客户端更新地址 |
| `3` 代理出口 | `1` IPv4 优先 · `2` IPv6 优先 · `3` 仅 IPv4 · `4` 仅 IPv6 · `0` 默认 | 优先模式用于域名，单栈模式还会拒绝另一地址族的 IP 直连 |
| `4` 服务器联网 | `1` IPv4 优先 · `2` IPv6 优先 · `0` 恢复默认 | 遵循 glibc 地址排序的程序，例如部分软件更新工具 |

<details>
<summary>多 IP、NAT 和公网地址探测</summary>

- 脚本通过 `api64.ipify.org` 探测公网 IP，备用服务为 `icanhazip.com`。使用 NAT 或端口映射时，请核对客户端能访问的地址。
- 面板按出口偏好排列 IP，优先显示绑定地址。未绑定时显示探测到的公网 IP。NAT 或双栈回退可能使网站看到不同的地址。
- 同一台服务器有多个 IPv4 或 IPv6 时，可用 `11 → 5` 指定本机源地址。输入 `0` 解除绑定。
- 菜单 `4` 通过 `/etc/gai.conf` 设置地址顺序。检测到已有自定义 `precedence` 规则时会停止修改。Alpine 的 musl 不支持此项。

</details>

## 代理出口检测

在主菜单选择 `8) 代理出口检测`。

输入域名，例如 `www.google.com`，无需填写 `https://` 或路径。可以连续检测多个域名，直接回车返回主菜单。

下面的示例中，代理优先尝试 IPv6，本次实际通过 IPv4 建立连接。

```text
  检测域名      www.google.com
  出口策略      IPv6 优先
  实际连接      IPv4
  本机源 IP     192.0.2.10
  目标 IP       203.0.113.20
```

检测会临时启动独立的 sing-box，沿用当前 DNS、直连出口和源地址绑定，向目标发起一次 TCP 443 连接。无需开启 SOCKS5，不会重启主服务。客户端自行解析域名或使用 HTTP/3 时，连接结果可能不同。

**本机源 IP** 是服务器发出连接时使用的地址。经过 NAT 后，网站看到的公网 IP 可能不同。使用 SS 中转时，请在最终出口机上检测。

## 高级设置

> **旧版 v0.3.1 的第 11 项会直接卸载。** 请先[更新脚本](#安装与更新)，确认菜单显示 `11) 高级设置` 再选择。

| 路径 | 功能 | 使用说明 |
| --- | --- | --- |
| `11 → 1` | HTTP 订阅 | 默认关闭。按需安装 Python 3，关闭后再开启会更换链接 |
| `11 → 2` | 编辑配置 | 保存后执行 `sing-box check`，服务启动失败时自动回退 |
| `11 → 3` | 生成中转脚本 | 需要已部署 Shadowsocks，生成 `relay.sh` |
| `11 → 4` | 刷新公网 IP | 重新探测地址，保留当前订阅地址 |
| `11 → 5` | 绑定出口 IP | 指定代理使用的本机网卡地址 |
| `11 → 6` | 重装 sing-box | 安装脚本指定的版本，保留配置并重启服务 |
| `11 → 7` | 添加或移除 SOCKS5 | 同步刷新订阅并重启服务。再次添加会生成新密码 |

<details>
<summary>订阅、中转和文件位置</summary>

**订阅**　修改名称或端口后，刷新客户端订阅或重新导入链接。HTTP 订阅监听所有可用地址，随机路径相当于密码。建议使用可信网络或 HTTPS 反向代理，并限制源站端口。

**中转**　将 `relay.sh` 私密传到另一台空白服务器，以 root 执行 `bash relay.sh`。中转机通过 VLESS Reality 接收连接，再通过原服务器的 Shadowsocks 出口访问网络。出口端口或密码变化后需同步修改中转配置。

| 文件 | 路径 |
| --- | --- |
| 主配置 | `/etc/pepino-fq/config.json` |
| 节点链接 | `/etc/pepino-fq/nodes.txt` |
| Base64 订阅 | `/etc/pepino-fq/sub.txt` |
| 中转脚本 | `/etc/pepino-fq/relay.sh` |
| sing-box 程序 | `/usr/local/lib/pepino-fq/sing-box` |
| BBR + FQ 设置 | `/etc/sysctl.d/99-zz-pepino-fq.conf` |

主服务为 `pepino-fq`，订阅服务为 `pepino-fq-sub`。脚本独立管理自己的安装目录。手动编辑配置时，请保留单用户结构、密钥、出站和 DNS 标签。配置、订阅和中转脚本含有凭据，请勿公开。

</details>

<details>
<summary>测试与参考项目</summary>

已安装 sing-box、jq、OpenSSL 和 Python 3 的环境可运行 `bash tests/check.sh`。[GitHub Actions](https://github.com/xixiwaiv5/pepino-fq/actions/workflows/check.yml) 在精简 Debian 和 Ubuntu 上检查依赖与安装流程，在独立网络命名空间中验证双栈连接。BBR 和系统地址排序使用模拟参数或临时文件。

部署流程参考 [caigouzi121380/singbox-deploy](https://github.com/caigouzi121380/singbox-deploy)，双栈出口选项参考 [yonggekkk/sing-box-yg](https://github.com/yonggekkk/sing-box-yg)，另参考 [233boy/sing-box](https://github.com/233boy/sing-box)。

配置文档 · [sing-box 拨号字段](https://sing-box.sagernet.org/configuration/shared/dial/) · [Shadowsocks SIP002](https://shadowsocks.org/doc/sip002.html) · [gai.conf](https://man7.org/linux/man-pages/man5/gai.conf.5.html)

</details>
