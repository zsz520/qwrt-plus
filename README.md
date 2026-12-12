# usbwan

**给 USB 共享上网的手机配 IPv6，并让 USB 优先、有线兜底。**

OpenWrt / QWRT 插件（LuCI + init.d + hotplug），用来替代 `luci-app-modemdata` 里三个**实际无效**的开关：
`Enable IPv6 negotiation`、`Enable IPv6 Relay`、`Network Failover`。

适用场景：路由器 USB 口插安卓/iPhone 手机，手机开「USB 共享网络」，想让**整网设备（含 WiFi）都能上网并拿到公网 IPv6**。

---

## 一、原插件的三个坑（实测结论）

| 原开关 | 它做什么 | 实测结果 |
|---|---|---|
| Enable IPv6 negotiation | 建 `network.wwan6`：`proto=dhcpv6` + `extendprefix=1` | 拿不到地址。安卓 USB 共享只发 **RA + SLAAC**，不跑 DHCPv6 服务；`odhcp6c` 等 15 秒零应答。`extendprefix` 还会把上游那个 **/64** 直接挂到 `br-lan`，造成同一 /64 出现在两个链路上，路由二义 |
| Enable IPv6 Relay | 把 `ra/dhcpv6/ndp=relay` 写进 `/etc/config/network` | **完全无效**。odhcpd 只读 `/etc/config/dhcp`，参数写错文件；同时它把 `lan` 的 IPv6 强制改成 relay，反而让下游拿不到地址 |
| Network Failover | 只往 UCI 存一个 `fallover` 值 | 全固件无任何消费方（`grep -rn fallover /etc /usr` 只有配置值和表单定义两行），纯占位 |

真正被忽略的根因是内核参数：

```sh
net.ipv6.conf.usb0.accept_ra = 0     # 路由器开了转发后默认不接受 RA
```

手机每 7 秒左右发一次 RA，路由器全部丢弃 → `usb0` 只剩 `fe80::`，下游自然没有任何 IPv6。

## 二、原理

手机作为 IPv6 路由器，在 `usb0` 上通告一个 **/64** 前缀（不做前缀委派 PD）。所以正确做法不是「要地址 + 拆子网」，而是 **odhcpd relay**：不换前缀、不拆子网，把上游 RA / DHCPv6 / NDP 原样中继给 `br-lan`，让下游设备与手机链路同处一个 /64，直接使用手机分配的公网地址。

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

关键三项：

```sh
sysctl -w net.ipv6.conf.usb0.accept_ra=2                  # 转发模式下也接受 RA
uci set network.wwan6=interface; uci set network.wwan6.device=usb0
uci set network.wwan6.proto=none                          # 关键：不能用 dhcpv6
uci set dhcp.wwan6.master=1                               # 上游锚点
uci set dhcp.wwan6.ra=relay; uci set dhcp.wwan6.dhcpv6=relay; uci set dhcp.wwan6.ndp=relay
uci set dhcp.lan.ra=relay;   uci set dhcp.lan.dhcpv6=relay;   uci set dhcp.lan.ndp=relay
uci commit; /etc/init.d/odhcpd restart
```

## 三、安装

### 方式 A：编译成 ipk

把本目录放进 OpenWrt 源码 `package/` 下（或 `feeds` 目录），然后：

```sh
make package/usbwan/compile V=s
# 产物在 bin/packages/<arch>/base/usbwan_1.0.0-1_all.ipk
opkg install usbwan_1.0.0-1_all.ipk
```

### 方式 B：手动安装（无需编译环境）

把整个目录传到路由器，执行安装脚本：

```sh
scp -r usbwan root@192.168.1.1:/tmp/
ssh root@192.168.1.1 'sh /tmp/usbwan/tools/install.sh'
```

安装完成后菜单在 **网络 → USB Sharing (IPv6)**。

> 注意：请到 `网络 → USB 移动数据（modemdata）` 页面把 `Enable IPv6 negotiation` 和 `Enable IPv6 Relay` 两个勾**去掉**，
> 否则它会在每次应用时覆盖 `/etc/config/network`。

## 四、用法

```sh
/etc/init.d/usbwan apply    # 重新应用（改配置 / 换设备后）
/etc/init.d/usbwan status   # 查看现状（地址、默认路由、odhcpd 模式）
/etc/init.d/usbwan stop     # 回退：lan 恢复 server，删除 wwan6
/etc/init.d/usbwan start    # 恢复
```

配置 `/etc/config/usbwan`：

| 选项 | 默认 | 说明 |
|---|---|---|
| `enabled` | 1 | 总开关 |
| `device` | `usb0` | USB 网卡名，`ip link` 里看到的那个 |
| `lan` | `lan` | 下游接口 |
| `usb_priority` | 1 | 1 = USB 优先、有线兜底；0 = 有线优先 |
| `metric_wan` | 20 | 有线 WAN 的 metric；USB 保持默认 0，因此在位时必然优先 |

## 五、验证

路由器侧：

```sh
ip -6 addr show usb0 | grep 'scope global'     # 应出现 2408:... 前缀
ip -6 route show default                      # 应有 via fe80::... dev usb0
uci get dhcp.lan.ra                            # relay
logread | grep usbwan                          # 切换日志
```

客户端侧（Windows）：

```powershell
Get-NetIPAddress -AddressFamily IPv6          # 出现与 usb0 相同前缀的 /64 地址
ping -6 2400:3200::1                           # 阿里 IPv6 DNS
```

## 六、故障转移说明

不需要 mwan3：

- USB 在位 → `wwan` 默认路由 metric `0`，优先；
- 有线也在 → 有线 `wan` 被抬到 `metric_wan`（默认 20），排队在后；
- USB 拔出 → `wwan` 接口消失，默认路由随之撤销，netifd 自动回落到有线。

这就是 netifd 原生行为，秒级、无额外守护进程。

## 七、自愈与兼容

- 重启 `modemdata` 服务会删掉 `network.wwan6`；`/etc/hotplug.d/iface/99-usbwan` 会在 `wwan` 状态变化后 2 秒自动补回。
- 手机换型号/换口导致网卡名变化（如 `wwan0`、`rmnet_mhi0.1`），改 `device` 后 `apply` 即可。
- 与 `luci-app-modemdata` 共存：关闭它那两个 IPv6 勾即可，其余功能不受影响。
- 已在 **QWRT 25.12.2 (r48212)** + 小米 15 Pro(Android, RNDIS) 实测：LAN 客户端获得 `2408:.../64`，`ping 2400:3200::1` 0% 丢包，`https://ipv6.baidu.com` 200。

## 八、卸载

```sh
opkg remove usbwan          # 走 ipk 安装
# 或手动：
/etc/init.d/usbwan disable; /etc/init.d/usbwan stop
rm -f /etc/config/usbwan /etc/init.d/usbwan \
      /etc/hotplug.d/iface/99-usbwan /etc/hotplug.d/net/99-usbwan \
      /usr/lib/lua/luci/controller/usbwan.lua /usr/lib/lua/luci/model/cbi/usbwan.lua
rm -rf /tmp/luci-*
```

## License

MIT
