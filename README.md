# usbwan

[![release](https://img.shields.io/github/v/release/zsz520/usbwan?label=ipk)](https://github.com/zsz520/usbwan/releases)
[![build](https://github.com/zsz520/usbwan/actions/workflows/release.yml/badge.svg)](https://github.com/zsz520/usbwan/actions/workflows/release.yml)
[![license](https://img.shields.io/github/license/zsz520/usbwan)](LICENSE)

**USB 网络共享 —— 手机插上路由器的 USB 口，整网（含有线 + WiFi）就能上网，并且拿到公网 IPv6。**

功能上**完全替代** `luci-app-modemdata` 的 USB 共享部分：自己创建 `wwan`、自己管防火墙区、自己拉起 DHCP，
再把手机通过 RA 通告的 IPv6 `/64` 中继给 LAN，最后加上「USB 优先、有线兜底」。

LuCI 界面中英双语（跟随 LuCI 语言设置），打 tag 自动构建 ipk 并发布 Release。

---

## 一、它比旧插件多修了什么

| 能力 | 旧插件 `luci-app-modemdata` | 本插件 |
|---|---|---|
| 创建 `network.wwan` + `proto=dhcp` | ✅ | ✅（`device=auto` 探测顺序完全一致）|
| 加入 `wan` 防火墙区（有 NAT）| ✅ 每次无条件覆盖成 `wan wan6 wwan wwan6` | ✅ 但只做「增删一个 token」，不动你手工加的其它接口 |
| `ifup wwan` / 热插拔重连 | ✅（`modem_hotplug`）| ✅（`/etc/hotplug.d/net` + `iface`，带锁与 stopped 标记）|
| 关闭开关后删除接口 | ✅ | ✅（同时还原 `lan` 的 RA 模式与防火墙区）|
| **IPv6 下发** | ❌ `Enable IPv6 negotiation` 建 `wwan6` 用 dhcpv6，安卓不发 DHCPv6 → 永远拿不到地址；`Enable IPv6 Relay` 把 relay 参数写进 **`/etc/config/network`**，而 odhcpd 只读 **`/etc/config/dhcp`** → 完全无效，还会把 LAN 的 IPv6 改坏 | ✅ `accept_ra=2` + `wwan6(proto none)` + 正确的 `odhcpd relay` 配置，LAN 设备直接拿到 `2408:.../64` |
| **故障转移** | ❌ `Network Failover` 只存了个 `fallover` 值，全固件无消费方 | ✅ USB 在位时 metric 0 优先，拔出自动回有线 |
| 4G/5G 模块拨号（quectel-CM、APN、AT 口）| ✅ | ➖ 不涉及：本插件只处理 RNDIS/NCM 手机共享 |

> 结论：如果你只用「手机 USB 共享」，装本插件后 **旧插件可以停用**（本插件不依赖它）。

## 二、原理

手机作为 IPv6 路由器，在 USB 网卡（如 `usb0`）上通告一个 **/64** 前缀（不做前缀委派 PD）。
所以正确做法不是「要地址 + 拆子网」，而是 **odhcpd relay**：不换前缀、不拆子网，把上游 RA / DHCPv6 / NDP
原样中继给 `br-lan`，下游设备与手机链路同处一个 /64，直接使用手机分配的公网地址。

```
手机 (RNDIS)  ── RA: 2408:xxxx:xxxx:xxxx::/64 ──▶  usb0
                                                    │  accept_ra=2
                                                    │  odhcpd relay (master)
                                                    ▼
                                              br-lan / ath0 / ath1
                                                    │  relayed RA + DHCPv6 + NDP
                                                    ▼
                                       LAN 客户端：2408:xxxx:xxxx:xxxx:xxxx:.../64
```

关键几步：

```sh
sysctl -w net.ipv6.conf.usb0.accept_ra=2                  # 转发模式下也接受 RA（默认 0，这是根因）
uci set network.wwan=interface; uci set network.wwan.device=usb0
uci set network.wwan.proto=dhcp                           # IPv4 由手机侧 DHCP 分配
uci set network.wwan6=interface; uci set network.wwan6.device=usb0
uci set network.wwan6.proto=none                          # 关键：不能用 dhcpv6
uci set dhcp.wwan6.master=1                               # 上游锚点
uci set dhcp.wwan6.ra=relay; uci set dhcp.wwan6.dhcpv6=relay; uci set dhcp.wwan6.ndp=relay
uci set dhcp.lan.ra=relay;   uci set dhcp.lan.dhcpv6=relay;   uci set dhcp.lan.ndp=relay
uci commit; /etc/init.d/odhcpd restart
```

## 三、安装

### 方式 A：直接装 Release 里的 ipk（最快）

到 [Releases](https://github.com/zsz520/usbwan/releases) 下载 `usbwan_<版本>_all.ipk`，传到路由器：

```sh
scp usbwan_1.1.0-1_all.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 'opkg install /tmp/usbwan_1.1.0-1_all.ipk'
```

依赖只有 `luci-base` 和 `odhcpd-ipv6only`，OpenWrt/QWRT 默认都有；装完自动 `enable` 并 `apply`。

### 方式 B：本地自己打包（无需 SDK、无需交叉编译）

`tools/mkipk.py` 是纯 Python 打包器，把 `files/` 树打成 OpenWrt 22.03+ 的 ipk 格式：

```sh
python3 tools/mkipk.py            # 版本默认取脚本内的值
python3 tools/mkipk.py 1.2.3-1    # 指定版本
python3 tools/verify.py           # 校验结构
# 产物：dist/usbwan_1.2.3-1_all.ipk
```

### 方式 C：走 OpenWrt 源码编译

把本目录放进 `package/`，然后 `make package/usbwan/compile V=s`，产物在 `bin/packages/<arch>/base/`。

### 方式 D：手动铺文件（连 opkg 都不想用）

```sh
scp -r usbwan root@192.168.1.1:/tmp/
ssh root@192.168.1.1 'sh /tmp/usbwan/tools/install.sh'
```

安装完成后菜单在 **网络 → USB 网络共享**（英文界面下为 `Network → USB Tethering`）。

## 四、从旧插件迁移（三步）

```sh
# 1. 停用并禁止旧插件开机自启（它的 Enable 关掉，后面全交给 usbwan）
uci set modemdata.@service[0].enabled='0'; uci commit modemdata
/etc/init.d/modemdata stop
/etc/init.d/modemdata disable

# 2. 装本插件（方式 A/B/D 任一），它会自己重建 wwan/wwan6
opkg install /tmp/usbwan_1.1.0-1_all.ipk

# 3. 校验
/etc/init.d/usbwan status
```

`/etc/init.d/usbwan stop` 会把 `wwan`、`wwan6`、防火墙区 token 一起撤掉，并把 `lan` 的 RA 还原成 `server`，
所以随时可以干净回退到旧插件。

## 五、用法与配置

```sh
/etc/init.d/usbwan apply      # 重新应用（改配置 / 换设备 / 换手机后）
/etc/init.d/usbwan status     # 现状：设备、IPv4/IPv6 地址、默认路由、odhcpd 模式
/etc/init.d/usbwan teardown   # 只拆不做，保留配置
/etc/init.d/usbwan stop       # 同上，并打上 stopped 标记（热插拔不再自动回填）
/etc/init.d/usbwan start      # 重新拉起
```

配置 `/etc/config/usbwan`：

| 选项 | 默认 | 说明 |
|---|---|---|
| `enabled` | 1 | 总开关。语义与旧插件 Enable 一致：开 → 建 `wwan` 并拉起；关 → 拆掉并还原 |
| `device` | `auto` | `auto` 按 `rmnet_mhi0.1 → wwan0.1 → wwan0_1 → wwan0 → usb0` 探测（与旧插件相同），也可手填 |
| `lan` | `lan` | 下游接口 |
| `ipv6` | 1 | 是否把手机的 IPv6 `/64` 中继给 LAN |
| `usb_priority` | 1 | 1 = USB 优先、有线兜底；0 = 有线优先 |
| `metric_wan` | 20 | 有线 WAN 的 metric；USB 默认 0，所以在位时必然优先 |

## 六、验证

路由器侧：

```sh
ip -4 addr show usb0 | grep 'inet '            # 10.x / 192.168.x 之类，来自手机 DHCP
ip -6 addr show usb0 | grep 'scope global'     # 应出现 2408:... 前缀
ip -6 route show default                       # via fe80::... dev usb0
uci get dhcp.lan.ra                            # relay
logread | grep usbwan                          # 切换日志
```

客户端侧（Windows）：

```powershell
Get-NetIPAddress -AddressFamily IPv6          # 出现与 usb0 相同前缀的 /64 地址
ping -6 2400:3200::1                           # 阿里 IPv6 DNS
```

## 七、故障转移说明

不需要 mwan3：

- USB 在位 → `wwan` 默认路由 metric `0`，优先；
- 有线也在 → 有线 `wan` 被抬到 `metric_wan`（默认 20），排队在后；
- USB 拔出 → `wwan` 接口消失，默认路由随之撤销，netifd 自动回落到有线。

这就是 netifd 原生行为，秒级、无额外守护进程。

## 八、仓库结构与自动发布

```text
usbwan/
├── Makefile                      OpenWrt 包定义（走 feed 编译时用）
├── files/                        实际安装到路由器的文件树
│   ├── etc/config/usbwan
│   ├── etc/init.d/usbwan
│   ├── etc/hotplug.d/iface/99-usbwan
│   ├── etc/hotplug.d/net/99-usbwan
│   ├── etc/uci-defaults/90-usbwan
│   └── usr/lib/lua/luci/{controller,model/cbi}/usbwan.lua
├── tools/
│   ├── mkipk.py                  纯 Python 打 ipk（不需要 SDK/工具链）
│   ├── verify.py                 ipk 结构校验
│   └── install.sh                裸铺文件安装
└── .github/workflows/release.yml 打 tag → 构建 → 发布 Release
```

发布新版本：

```sh
git tag v1.1.1 && git push origin v1.1.1
```

Actions 在 `ubuntu-latest` 上用 `tools/mkipk.py` 打出 `usbwan_1.1.1-1_all.ipk`，跑 `verify.py` 校验，
然后以 tag 建 Release 并附加该 ipk。也可以在 Actions 页面手动 `Run workflow`，只产出 artifact 不建 Release。

界面语言：插件按 LuCI 当前语言自动切换中英文（`zh*` 显示中文），不依赖 `.lmo` 翻译文件。

## 九、卸载

```sh
opkg remove usbwan          # 走 ipk 安装（会先 stop，还原 lan 与防火墙区）
# 或手动：
/etc/init.d/usbwan disable; /etc/init.d/usbwan stop
rm -f /etc/config/usbwan /etc/init.d/usbwan \
      /etc/hotplug.d/iface/99-usbwan /etc/hotplug.d/net/99-usbwan \
      /usr/lib/lua/luci/controller/usbwan.lua /usr/lib/lua/luci/model/cbi/usbwan.lua
rm -rf /tmp/luci-*
```

## 变更记录

### v1.1.0
- **完全接管 IPv4**：自己创建 `network.wwan`、维护 `wan` 防火墙区、`ifup`，不再依赖 `luci-app-modemdata`
- `device` 默认为 `auto`，探测顺序与旧插件一致
- 新增 `ipv6` 开关（可只做 IPv4）
- 关闭开关会完整还原（`wwan`/`wwan6`/防火墙区/`lan` 的 RA 模式）
- 热插拔加锁 + `stopped` 标记，避免与手动 `stop` 抢执行
- 界面改名为「USB 网络共享」

### v1.0.0
- 首版：IPv6 relay、USB 优先/有线兜底

## License

MIT
