#!/bin/sh
# 手动安装（交叉编译环境不可用时）：在路由器上以 root 执行
# 用法：把 usbwan/ 整个目录传到路由器（例如 /tmp/usbwan），然后 sh /tmp/usbwan/tools/install.sh
set -e
SRC="$(cd "$(dirname "$0")/.." && pwd)/files"

install -d /etc/config /etc/init.d /etc/hotplug.d/iface /etc/hotplug.d/net /etc/uci-defaults
install -d /usr/lib/lua/luci/controller /usr/lib/lua/luci/model/cbi/qwrt

install -m 644 "$SRC/etc/config/qwrt-plus"                       /etc/config/qwrt-plus
install -m 755 "$SRC/etc/init.d/qwrt-usb"                        /etc/init.d/qwrt-usb
install -m 755 "$SRC/etc/hotplug.d/iface/99-qwrt-usb"            /etc/hotplug.d/iface/99-qwrt-usb
install -m 755 "$SRC/etc/hotplug.d/net/99-qwrt-usb"              /etc/hotplug.d/net/99-qwrt-usb
install -m 644 "$SRC/usr/lib/lua/luci/controller/qwrt.lua"       /usr/lib/lua/luci/controller/qwrt.lua
install -m 644 "$SRC/usr/lib/lua/luci/model/cbi/qwrt/usb.lua"    /usr/lib/lua/luci/model/cbi/qwrt/usb.lua
install -m 644 "$SRC/usr/lib/lua/luci/model/cbi/qwrt/wifi.lua"   /usr/lib/lua/luci/model/cbi/qwrt/wifi.lua

sh -n /etc/init.d/qwrt-usb
/etc/init.d/qwrt-usb enable
/etc/init.d/qwrt-usb apply
echo "installed. menu: 网络 -> QWRT 增强"
