# qwrt-plus · QWRT 增强

[![release](https://img.shields.io/github/v/release/zsz520/qwrt-plus?label=ipk)](https://github.com/zsz520/qwrt-plus/releases)
[![build](https://github.com/zsz520/qwrt-plus/actions/workflows/release.yml/badge.svg)](https://github.com/zsz520/qwrt-plus/actions/workflows/release.yml)
[![license](https://img.shields.io/github/license/zsz520/qwrt-plus)](LICENSE)

QWRT / OpenWrt 上的一堆「本该有但没有」的小功能，打包成一个插件，菜单统一放在 **系统 → QWRT 增强**。
界面中英双语，跟随 LuCI 语言设置；打 tag 自动构建 ipk 并发 Release。

## 模块一览

| 模块 | 菜单 | 状态 | 说明 |
|---|---|---|---|
| **USB 网络共享** | 系统 → QWRT 增强 → USB 网络共享 | ✅ 已发布 | 手机插 USB 口即可整网（含有线 + WiFi）上网，并把手机的 IPv6 `/64` 中继给 LAN；USB 优先、有线兜底。可完全替代 `luci-app-modemdata` 的 USB 共享部分 |
| **WiFi 快捷设置** | 系统 → QWRT 增强 → WiFi 快捷设置 | ✅ 已发布 | 勾选多个 SSID，一次批量改 WiFi 名/密码；「合并为同一名称」一键做 2.4G/5G 合一；开放网络设密码自动升级 WPA2 |
| **LED 配置** | 系统 → QWRT 增强 → LED 配置 | ✅ 已发布 | 按联网状态驱动状态灯：未联网红灯、联网绿灯；红/绿灯从本机 `/sys/class/leds` 自动枚举，可指定其它灯常灭 |
| **一键 AP 模式** | 系统 → QWRT 增强 → 一键 AP 模式 | ✅ 已发布 | 上联口桥进 LAN，管理地址交给上级主路由（AC）下发，关本机 DHCP/NAT，一台路由器秒变 AP |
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
| `device` | `auto` | `auto` 自动识别**所有挂在 USB 总线上的网卡**。网卡名由内核按本机网口数量分配（`eth4` / `eth5` / `usb0` / `wwan0` …，**不固定**），判定依据是 `/sys/class/net/<dev>/device` 的 realpath 含 `/usb`，与名字无关；也可手填 |
| `usb3_prefer` | `1` | 多块 USB 网卡时选 **USB 链路速率最高**的那块；只插一块时无影响（不改变任何链路速率）|
| `failsafe_keep` | `0` | AP 模式下**常驻**保底地址（开：与上级地址并存，被冲掉自动补回；关：`br-lan` 连续 60 秒拿不到上级地址才临时补上，上级一恢复就自动摘掉——**中途拔线、上级重启也算**）|
| `usb3_off` | `0` | 关闭 **USB 3.0 超速总线**：解绑 SS 根集线器的 hub 驱动，USB 3.x 设备回落到 USB2 高速 480 Mbps，消除 5 Gbps 链路对 2.4GHz 无线的干扰。切换后需重新插拔一次设备；本身是 USB2.0 的设备不受影响 |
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

# 模块四：LED 配置

按联网状态驱动状态灯：**未联网红灯、联网绿灯**。不同设备的 LED 名字完全不同，所以红/绿灯都是页面里
从 `/sys/class/leds` 实时枚举出来的下拉，不写死任何名字。

菜单在 **系统 → QWRT 增强 → LED 配置**（英文 `System → QWRT Plus → LED`）。

## 4.1 判定与驱动

| 项 | 说明 |
|---|---|
| 联网判定 | `route`（有默认路由即算联网，快）或 `ping`（探测 `host`，准）|
| 驱动方式 | 先把 LED 的 `trigger` 置 `none` 抢控制权，再写 `brightness`；每轮重写，别的守护进程改了也会被拉回 |
| 刷新间隔 | 默认 10 秒（最小 3 秒）|
| 其它灯 | 可填 `blue:status` 之类，强制常灭 |
| 关闭开关 | 停掉守护进程，并把它动过的 LED 的 `trigger` 与亮度**还原**成进入前的值 |

本机（JDCloud AX1800 Pro / 亚瑟）实测 LED：`red:status`、`green:status`、`blue:status`、`mmc0::`。

## 4.2 命令

```sh
/etc/init.d/qwrt-led start|stop|restart
cat /var/run/qwrt-led.state        # online / offline
```

配置段 `/etc/config/qwrt-plus`：

| 项 | 默认 | 说明 |
|---|---|---|
| enabled | 1 | 总开关 |
| red | red:status | 未联网时点亮的灯 |
| green | green:status | 已联网时点亮的灯 |
| others | 空 | 强制常灭的灯，空格分隔 |
| check | route | `route` / `ping` |
| host | 223.5.5.5 | `check=ping` 时的探测目标 |
| interval | 10 | 刷新间隔（秒，最小 3）|

> 只有一个灯的设备：红绿选同一个即可，灯会按状态亮灭。
> 若固件里另有守护进程（例如 `qmodem_led`）也控同一批灯，本模块每轮重写会把它覆盖回来。

---

# 模块三：一键 AP 模式

把本机变成上级主路由（AC）后面的**纯无线接入点**，适合「AC + 多台 AP」的组网，也适合把闲置路由器当无线交换机用。

菜单在 **系统 → QWRT 增强 → 一键 AP 模式**（英文界面 `System → QWRT Plus → One-click AP`）。

## 3.1 它做了什么

| 步骤 | 具体改动 |
|---|---|
| 上联口并入 LAN | 把 `uplink`（默认原 WAN 口 `eth3`）加进 `br-lan` 的 `ports`，物理上变成「交换机 + AP」 |
| 去掉本机 WAN | 删除 `network.wan` / `network.wan6`，不再自己拨号 |
| 管理地址 | `mgmt=dhcp` → `lan.proto=dhcp`，由上级主路由分配；`mgmt=static` → 用你填的 IP/掩码/网关/DNS |
| 关掉本机 DHCP / RA | `dhcp.lan.ignore=1`、`ra/dhcpv6=disabled`，并 stop+disable `odhcpd` |
| 关掉 NAT | `firewall` stop + disable（AP 模式不需要 NAT，避免误拦） |
| 停掉 USB 共享 | `qwrt-usb stop`（AP 模式下它没有意义，也不会来抢 `wwan`） |
| 保底地址 | 由常驻看门狗 `qwrt-ap-wd` 维护：`mgmt=dhcp` 时 `br-lan` 连续 60 秒拿不到上级地址就补 `failsafe_ip`（默认 `192.168.9.1/24`），上级恢复下发地址后自动摘掉；勾选常驻则一直保留、被 `network restart` 冲掉后 5 秒内补回 |
| 先备份 | 改动前把 `network/dhcp/firewall/wireless` 备份到 `/etc/qwrt-plus/ap-backup/` |

**取消勾选「启用 AP 模式」并保存** = 从备份还原路由模式（并重新启用 firewall / odhcpd / USB 共享），
所以这是一个可逆的开关。

## 3.2 用法

1. 把上级主路由（AC）的 LAN 口 → 本机原来的 WAN 口，用网线接好
2. 打开 **系统 → QWRT 增强 → 一键 AP 模式**，确认「上联口」= 你插的那个口（默认 `eth3`）
3. 管理地址选 **由上级 DHCP 下发**，勾上「启用 AP 模式」，保存
4. 页面会跳一下，之后到上级主路由的客户端列表里找这台设备的新 IP 访问

命令行等价操作：

```sh
/etc/init.d/qwrt-ap preview   # 只打印将要做的改动，不执行（安心用）
/etc/init.d/qwrt-ap apply     # 切到 AP 模式
/etc/init.d/qwrt-ap status    # 看当前模式 / br-lan 地址 / 各服务状态
/etc/init.d/qwrt-ap restore   # 回退到路由模式
```

> 提示：切换的瞬间管理 IP 会变，SSH/Web 会断。建议**先接好上级网线再切**，
> 或者把 `mgmt` 设为 `static` 并用一个你确定不冲突的地址。

---

## 四、安装

### 方式 A：直接装 Release 里的 ipk（最快）

到 [Releases](https://github.com/zsz520/qwrt-plus/releases) 下载 `qwrt-plus_<版本>_all.ipk`：

```sh
scp qwrt-plus_1.0.0-1_all.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 'opkg install /tmp/qwrt-plus_1.0.0-1_all.ipk'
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

装完菜单在 **系统 → QWRT 增强**（英文界面 `System → QWRT Plus`）。

## 五、迁移

### 5.1 从 `usbwan`（旧名，≤ v1.1.0）

```sh
opkg install /tmp/qwrt-plus_1.0.0-1_all.ipk      # 先装新的
sh /tmp/qwrt-plus/tools/migrate-from-usbwan.sh    # 搬家 + 卸掉旧包
```

### 5.2 从 `luci-app-modemdata`

```sh
uci set modemdata.@service[0].enabled='0'; uci commit modemdata
/etc/init.d/modemdata stop
/etc/init.d/modemdata disable
/etc/init.d/qwrt-usb apply
```

## 六、验证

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

## 七、仓库结构与自动发布

```text
qwrt-plus/
├── Makefile                       OpenWrt 包定义
├── files/
│   ├── etc/config/qwrt-plus       usb / wifi / ap / led 四个段
│   ├── etc/init.d/qwrt-usb          USB 共享
│   ├── etc/init.d/qwrt-ap           一键 AP
│   ├── etc/init.d/qwrt-ap-wd        AP 保底地址看门狗（常驻）
│   ├── etc/init.d/qwrt-wd           USB 网卡 TX 挂死自愈
│   ├── etc/init.d/qwrt-led          LED 联网指示
│   ├── etc/hotplug.d/{iface,net}/99-qwrt-usb
│   ├── etc/hotplug.d/iface/98-qwrt-ap-failsafe
│   ├── etc/uci-defaults/90-qwrt-plus
│   ├── usr/bin/{qwrt-watch,qwrt-ap-wd,qwrt-led}
│   └── usr/lib/lua/luci/
│       ├── controller/qwrt.lua                   菜单：系统 → QWRT 增强
│       └── model/cbi/qwrt/{usb,wifi,ap,led}.lua   四个模块的页面
├── tools/{mkipk.py,verify.py,install.sh,migrate-from-usbwan.sh}
└── .github/workflows/release.yml  打 tag → 构建 ipk → 发 Release
```

发新版：

```sh
git tag vX.Y.Z && git push origin vX.Y.Z
```

Actions 用 `tools/mkipk.py` 打出 `qwrt-plus_X.Y.Z-1_all.ipk`，跑 `verify.py` 校验，然后建 Release 并附加。
也可以手动 `Run workflow`，只产出 artifact 不发版。

## 八、路线图

- [x] USB 网络共享（IPv4 + IPv6 中继 + 主备）
- [x] WiFi 快捷设置（批量改名/改密码、2.4G/5G 合并）
- [x] 一键 AP 模式（上联桥接 + 关闭本机 DHCP/NAT + 保底地址常驻看门狗）
- [ ] 更多：待定（欢迎开 issue 提需求）

## 九、卸载

```sh
opkg remove qwrt-plus     # prerm 会先 stop，还原 lan / 防火墙区
```

## 变更记录

### v1.0.0
- **模块一 USB 网络共享**：自建 `network.wwan(dhcp)` + 维护 `wan` 防火墙区 + `ifup`；
  `accept_ra=2` + `wwan6(proto none)` + `odhcpd relay` 把手机 IPv6 `/64` 中继给 LAN；
  USB 优先、有线兜底（netifd metric）
- **模块二 WiFi 快捷设置**：勾选多个 SSID 批量改名/改密码、2.4G/5G 合并同名、
  开放网络自动升 WPA2、密码不落地
- **模块三 一键 AP 模式**：上联口桥进 LAN、管理地址由上级 AC 下发、关本机 DHCP/NAT、
  60 秒无地址补保底地址（默认 `192.168.9.1`，常驻看门狗维护，中途掉线也会补）、可一键 restore
- **自愈**：`qwrt-wd` 看门狗检测 USB 网卡 TX 队列死锁（carrier=1 但发包计数停滞），
  自动 unbind/bind 复位端口并重新 DHCP
- 升级安全：`prerm` 不做 stop，`postinst` 清 `stopped` 标记与残留锁后再 `apply`


## License

MIT
