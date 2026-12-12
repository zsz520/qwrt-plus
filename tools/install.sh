#!/bin/sh
# 手动安装（交叉编译环境不可用时）：在路由器上以 root 执行
# 用法：把 usbwan/ 整个目录传到路由器（例如 /tmp/usbwan），然后 sh /tmp/usbwan/tools/install.sh
set -e
SRC="$(cd "$(dirname "$0")/.." && pwd)/files"

install -d /etc/config /etc/init.d /etc/hotplug.d/iface /etc/hotplug.d/net /etc/uci-defaults
install -d /usr/lib/lua/luci/controller /usr/lib/lua/luci/model/cbi

install -m 644 "$SRC/etc/config/usbwan"                          /etc/config/usbwan
install -m 755 "$SRC/etc/init.d/usbwan"                          /etc/init.d/usbwan
install -m 755 "$SRC/etc/hotplug.d/iface/99-usbwan"              /etc/hotplug.d/iface/99-usbwan
install -m 755 "$SRC/etc/hotplug.d/net/99-usbwan"                /etc/hotplug.d/net/99-usbwan
install -m 644 "$SRC/usr/lib/lua/luci/controller/usbwan.lua"     /usr/lib/lua/luci/controller/usbwan.lua
install -m 644 "$SRC/usr/lib/lua/luci/model/cbi/usbwan.lua"      /usr/lib/lua/luci/model/cbi/usbwan.lua

sh -n /etc/init.d/usbwan
/etc/init.d/usbwan enable
/etc/init.d/usbwan apply
echo "installed. menu: 网络 -> USB Sharing (IPv6)"
