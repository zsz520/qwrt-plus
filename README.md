# qwrt-plus · QWRT 增强

[![release](https://img.shields.io/github/v/release/zsz520/qwrt-plus?label=ipk)](https://github.com/zsz520/qwrt-plus/releases)
[![build](https://github.com/zsz520/qwrt-plus/actions/workflows/release.yml/badge.svg)](https://github.com/zsz520/qwrt-plus/actions/workflows/release.yml)
[![license](https://img.shields.io/github/license/zsz520/qwrt-plus)](LICENSE)

QWRT / OpenWrt 上的一堆「本该有但没有」的小功能，打包成一个插件，菜单统一放在 **网络 → QWRT 增强**。
界面中英双语，跟随 LuCI 语言设置；打 tag 自动构建 ipk 并发 Release。

## 模块一览

| 模块 | 菜单 | 状态 | 说明 |
|---|---|---|---|
| **USB 网络共享** | 网络 → QWRT 增强 → USB 网络共享 | ✅ 已发布 | 手机插 USB 口即可整网（含有线 + WiFi）上网，并把手机的 IPv6 `/64` 中继给 LAN；USB 优先、有线兜底。可完全替代 `luci-app-modemdata` 的 USB 共享部分 |
| **WiFi 快捷设置** | 网络 → QWRT 增强 → WiFi 快捷设置 | ✅ 已发布 | 勾选多个 SSID，一次批量改 WiFi 名/密码；「合并为同一名称」一键做 2.4G/5G 合一；开放网络设密码自动升级 WPA2 |
| 更多 | — | 规划中 | 想到再加，欢迎提 issue |

---

# 模块一：USB 网络共享

**手机插上路由器的 USB 口、开「USB 共享网络」，整网就能上网并拿到公网 IPv6。**

## 1.1 它比旧插件多修了什么

| 能力 | 旧插件 `luci-app-modemdata` | 本插件 |
|---|---|---|
| 创建 `network.wwan` + `proto=dhcp` | ✅ | ✅（`device=auto` 探测顺序完全一致）|
| 加入 `wan` 防火墙区（有 NAT）| ✅ 每次无条件覆盖成 `wan wan6 wwan wwan6` | ✅ 只做「增删一个 token」，不动你手工加的其它接口 |
| `ifup wwan` / 热插拔重连 | ✅（`modem_hotplug`）| ✅（`/etc/hotplug.d/net` + `iface`，带锁与 stopped 标记）|
| 关闭开关后删除接口 | ✅ | ✅（同时还原 `lan` 的 RA 模式与防火墙区）|
| **IPv6 下发** | ❌ `Enable IPv6 negotiation` 建 `wwan6` 用 dhcpv6，安卓不发 DHCPv6 → 永远拿不到地址；`Enable IPv6 Relay` 把 relay 参数写进 **`/etc/config/network`**，而 odhcpd 只读 **`/etc/config/dhcp`** → 完全无效，还会把 LAN 的 IPv6 改坏 | ✅ `accept_ra=2` + `wwan6(proto none)` + 正确的 `odhcpd relay`，LAN 设备直接拿到 `2408:.../64` |
| **故障转移** | ❌ `Network Failover` 只存了个 `fallover` 值，全固件无消费方 | ✅ USB 在位时 metric 0 优先，拔出自动回有线 |
| 4G/5G 模块拨号（quectel-CM、APN、AT 口）| ✅ | ➖ 不涉及：本模块只处理 RNDIS/NCM 手机共享 |

> 只用「手机 USB 共享」的话，装本插件后 **旧插件可以停用**（本插件不依赖它）。

## 1.2 原理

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

## 1.3 配置

`/etc/config/qwrt-plus` 的 `config usb 'usb'` 段：

| 选项 | 默认 | 说明 |
|---|---|---|
| `enabled` | 1 | 开 → 建 `wwan` 并拉起；关 → 拆掉并还原 |
| `device` | `auto` | `auto` 按 `rmnet_mhi0.1 → wwan0.1 → wwan0_1 → wwan0 → usb0` 探测（与旧插件相同），也可手填 |
| `lan` | `lan` | 下游接口 |
| `ipv6` | 1 | 是否把手机的 IPv6 `/64` 中继给 LAN |
| `usb_priority` | 1 | 1 = USB 优先、有线兜底；0 = 有线优先 |
| `metric_wan` | 20 | 有线 WAN 的 metric；USB 默认 0，所以在位时必然优先 |

命令：

```sh
/etc/init.d/qwrt-usb apply      # 重新应用
/etc/init.d/qwrt-usb status     # 设备、IPv4/IPv6 地址、默认路由、odhcpd 模式
/etc/init.d/qwrt-usb teardown   # 只拆不做，保留配置
/etc/init.d/qwrt-usb stop       # 拆掉并打 stopped 标记（热插拔不再回填）
```

---

# 模块二：WiFi 快捷设置

改 WiFi 名/密码要一个个接口点、2.4G/5G 还要改两遍 —— 这个页面就是干这个的。

- 页面自动列出所有 AP 模式的 SSID，标注 **频段 · 加密方式 · 是否停用**
- **勾选**要改的项（可多选），填新的名称和/或密码，保存即批量生效
- **合并为同一名称**：把勾选项统一成同一个 WiFi 名，等效于手动做「2.4G/5G 合一」；留空名称时自动取第一个的名字
- 原本是 **开放网络**（`encryption=none`）时，填密码会自动升级为 **WPA2-PSK**
- 保存后默认执行 `wifi reload`（可关），已连接设备会重连
- **密码不落地**：写入 `/etc/config/wireless` 后，表单里的明文会被立刻清空，不会留在 `/etc/config/qwrt-plus`

---

## 三、安装

### 方式 A：直接装 Release 里的 ipk（最快）

到 [Releases](https://github.com/zsz520/qwrt-plus/releases) 下载 `qwrt-plus_<版本>_all.ipk`：

```sh
scp qwrt-plus_2.0.0-1_all.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 'opkg install /tmp/qwrt-plus_2.0.0-1_all.ipk'
```

依赖只有 `luci-base` 和 `odhcpd-ipv6only`，OpenWrt/QWRT 默认都有；装完自动 `enable` 并 `apply`。

### 方式 B：本地自己打包（无需 SDK、无需交叉编译）

```sh
python3 tools/mkipk.py            # 版本默认 2.0.0-1
python3 tools/mkipk.py 2.0.1-1    # 指定版本
python3 tools/verify.py           # 校验结构
```

### 方式 C：走 OpenWrt 源码编译

把本目录放进 `package/`，`make package/qwrt-plus/compile V=s`。

### 方式 D：手动铺文件

```sh
scp -r qwrt-plus root@192.168.1.1:/tmp/
ssh root@192.168.1.1 'sh /tmp/qwrt-plus/tools/install.sh'
```

装完菜单在 **网络 → QWRT 增强**（英文界面 `Network → QWRT Plus`）。

## 四、迁移

### 4.1 从 `usbwan`（旧名，≤ v1.1.0）

```sh
opkg install /tmp/qwrt-plus_2.0.0-1_all.ipk      # 先装新的
sh /tmp/qwrt-plus/tools/migrate-from-usbwan.sh    # 搬家 + 卸掉旧包
```

### 4.2 从 `luci-app-modemdata`

```sh
uci set modemdata.@service[0].enabled='0'; uci commit modemdata
/etc/init.d/modemdata stop
/etc/init.d/modemdata disable
/etc/init.d/qwrt-usb apply
```

## 五、验证

```sh
ip -4 addr show usb0 | grep 'inet '            # 来自手机 DHCP
ip -6 addr show usb0 | grep 'scope global'     # 应出现 2408:... 前缀
ip -6 route show default                       # via fe80::... dev usb0
uci get dhcp.lan.ra                            # relay
logread | grep qwrt-usb                        # USB 模块日志
logread | grep qwrt-wifi                       # WiFi 模块日志
```

客户端（Windows）：

```powershell
Get-NetIPAddress -AddressFamily IPv6          # 出现与 usb0 相同前缀的 /64 地址
ping -6 2400:3200::1
```

## 六、仓库结构与自动发布

```text
qwrt-plus/
├── Makefile                       OpenWrt 包定义
├── files/
│   ├── etc/config/qwrt-plus       usb / wifi 两个段
│   ├── etc/init.d/qwrt-usb
│   ├── etc/hotplug.d/{iface,net}/99-qwrt-usb
│   ├── etc/uci-defaults/90-qwrt-plus
│   └── usr/lib/lua/luci/
│       ├── controller/qwrt.lua            菜单：网络 → QWRT 增强
│       └── model/cbi/qwrt/{usb,wifi}.lua  两个模块的页面
├── tools/{mkipk.py,verify.py,install.sh,migrate-from-usbwan.sh}
└── .github/workflows/release.yml  打 tag → 构建 ipk → 发 Release
```

发新版：

```sh
git tag v2.0.1 && git push origin v2.0.1
```

Actions 用 `tools/mkipk.py` 打出 `qwrt-plus_2.0.1-1_all.ipk`，跑 `verify.py` 校验，然后建 Release 并附加。
也可以手动 `Run workflow`，只产出 artifact 不发版。

## 七、路线图

- [x] USB 网络共享（IPv4 + IPv6 中继 + 主备）
- [x] WiFi 快捷设置（批量改名/改密码、2.4G/5G 合并）
- [ ] 更多：待定（欢迎开 issue 提需求）

## 八、卸载

```sh
opkg remove qwrt-plus     # prerm 会先 stop，还原 lan / 防火墙区
```

## 变更记录

### v2.0.0（项目更名 QWRT 增强 · qwrt-plus）
- 包名/服务名改为 `qwrt-plus` / `qwrt-usb`，配置文件合并为 `/etc/config/qwrt-plus`
- 新增 **WiFi 快捷设置** 模块：批量改 SSID / 密码、合并同名、开放网络升 WPA2、密码不落地
- 提供 `tools/migrate-from-usbwan.sh` 一键从 usbwan 迁移

### v1.1.0（原 usbwan）
- 完全接管 IPv4：自建 `network.wwan`、维护防火墙区、`ifup`
- `device=auto`，探测顺序与旧插件一致；新增 `ipv6` 开关；关闭时完整还原
- 热插拔加锁 + `stopped` 标记

### v1.0.0
- 首版：IPv6 relay、USB 优先/有线兜底

## License

MIT
