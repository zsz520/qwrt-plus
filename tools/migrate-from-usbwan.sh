#!/bin/sh
# 从旧包 usbwan (<= 1.1.0) 迁移到 qwrt-plus
set -e
[ "$(id -u)" = "0" ] || { echo "请用 root 运行"; exit 1; }

if [ -f /etc/config/usbwan ]; then
	echo ">> 迁移 /etc/config/usbwan -> /etc/config/qwrt-plus"
	for k in enabled device lan ipv6 usb_priority metric_wan; do
		v=$(uci -q get usbwan.settings.$k || true)
		[ -n "$v" ] && uci set qwrt-plus.usb.$k="$v"
	done
	uci commit qwrt-plus
	mv /etc/config/usbwan /etc/config/usbwan.migrated
fi

if [ -x /etc/init.d/usbwan ]; then
	echo ">> 停用旧的 usbwan 服务"
	/etc/init.d/usbwan stop  >/dev/null 2>&1 || true
	/etc/init.d/usbwan disable >/dev/null 2>&1 || true
fi

if opkg list-installed 2>/dev/null | grep -q '^usbwan '; then
	echo ">> 卸载旧包 usbwan"
	opkg remove usbwan >/dev/null 2>&1 || true
fi

echo ">> 应用 qwrt-plus"
/etc/init.d/qwrt-usb enable
/etc/init.d/qwrt-usb apply
echo ">> 完成。菜单：网络 -> QWRT 增强"
