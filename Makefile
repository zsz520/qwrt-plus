include $(TOPDIR)/rules.mk

PKG_NAME:=qwrt-plus
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=zsz520 <zsz520@users.noreply.github.com>

include $(INCLUDE_DIR)/package.mk

define Package/qwrt-plus
  SECTION:=net
  CATEGORY:=Network
  TITLE:=QWRT Plus - USB tethering, WiFi quick setup, one-click AP, LED
  DEPENDS:=+luci-base +odhcpd-ipv6only
  PKGARCH:=all
endef

define Package/qwrt-plus/description
  A small toolkit for QWRT/OpenWrt:
   * USB Tethering: creates the USB-tethered WAN (network.wwan + firewall zone),
     relays the phone's IPv6 /64 to LAN clients via odhcpd, and prefers USB over
     the wired WAN. Replaces luci-app-modemdata's broken IPv6/Failover switches.
   * WiFi Quick Setup: change SSID and password of several SSIDs at once, with a
     merge switch to unify 2.4G/5G names.
endef

define Build/Compile
endef

define Package/qwrt-plus/conffiles
/etc/config/qwrt-plus
endef

define Package/qwrt-plus/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/qwrt-plus $(1)/etc/config/qwrt-plus

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/qwrt-usb $(1)/etc/init.d/qwrt-usb
	$(INSTALL_BIN) ./files/etc/init.d/qwrt-ap $(1)/etc/init.d/qwrt-ap
	$(INSTALL_BIN) ./files/etc/init.d/qwrt-ap-wd $(1)/etc/init.d/qwrt-ap-wd
	$(INSTALL_BIN) ./files/etc/init.d/qwrt-v6relay $(1)/etc/init.d/qwrt-v6relay
	$(INSTALL_BIN) ./files/etc/init.d/qwrt-wd $(1)/etc/init.d/qwrt-wd
	$(INSTALL_BIN) ./files/etc/init.d/qwrt-led $(1)/etc/init.d/qwrt-led

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/qwrt-watch $(1)/usr/bin/qwrt-watch
	$(INSTALL_BIN) ./files/usr/bin/qwrt-ap-wd $(1)/usr/bin/qwrt-ap-wd
	$(INSTALL_BIN) ./files/usr/bin/qwrt-led $(1)/usr/bin/qwrt-led

	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/99-qwrt-usb $(1)/etc/hotplug.d/iface/99-qwrt-usb

	$(INSTALL_DIR) $(1)/etc/hotplug.d/net
	$(INSTALL_BIN) ./files/etc/hotplug.d/net/99-qwrt-usb $(1)/etc/hotplug.d/net/99-qwrt-usb

	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/98-qwrt-ap-failsafe $(1)/etc/hotplug.d/iface/98-qwrt-ap-failsafe

	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/etc/uci-defaults/90-qwrt-plus $(1)/etc/uci-defaults/90-qwrt-plus

	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/controller
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/controller/qwrt.lua $(1)/usr/lib/lua/luci/controller/qwrt.lua

	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/model/cbi/qwrt
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/model/cbi/qwrt/ui.lua $(1)/usr/lib/lua/luci/model/cbi/qwrt/ui.lua
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/model/cbi/qwrt/usb.lua $(1)/usr/lib/lua/luci/model/cbi/qwrt/usb.lua
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/model/cbi/qwrt/wifi.lua $(1)/usr/lib/lua/luci/model/cbi/qwrt/wifi.lua
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/model/cbi/qwrt/ap.lua $(1)/usr/lib/lua/luci/model/cbi/qwrt/ap.lua
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/model/cbi/qwrt/v6.lua $(1)/usr/lib/lua/luci/model/cbi/qwrt/v6.lua
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/model/cbi/qwrt/led.lua $(1)/usr/lib/lua/luci/model/cbi/qwrt/led.lua
endef

define Package/qwrt-plus/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	rm -f /var/run/qwrt-usb.stopped
	rm -rf /var/run/qwrt-usb.lock
	[ -x /etc/init.d/qwrt-usb ] && /etc/init.d/qwrt-usb enable
	# AP 模式下不要拉起 USB 共享（会重建 wwan 并和桥接冲突）
	[ -f /etc/qwrt-plus/ap.active ] || { [ -x /etc/init.d/qwrt-usb ] && /etc/init.d/qwrt-usb apply >/dev/null 2>&1; }
	[ -x /etc/init.d/qwrt-wd ] && /etc/init.d/qwrt-wd enable
	[ -x /etc/init.d/qwrt-wd ] && /etc/init.d/qwrt-wd restart
	[ -x /etc/init.d/qwrt-led ] && /etc/init.d/qwrt-led enable
	[ -x /etc/init.d/qwrt-led ] && /etc/init.d/qwrt-led restart
	# AP 模式下把保底地址看门狗拉起来（路由模式下它只是空转，不留也行）
	[ -f /etc/qwrt-plus/ap.active ] && [ -x /etc/init.d/qwrt-ap-wd ] && {
		/etc/init.d/qwrt-ap-wd enable  >/dev/null 2>&1
		/etc/init.d/qwrt-ap-wd restart >/dev/null 2>&1
	}
	# IPv6 中继开着就重新落一次配置（升级后 odhcpd 配置可能被冲掉）
	[ "$$(uci -q get qwrt-plus.v6.enabled)" = "1" ] && [ -x /etc/init.d/qwrt-v6relay ] && {
		/etc/init.d/qwrt-v6relay apply >/dev/null 2>&1
	}
}
exit 0
endef

define Package/qwrt-plus/prerm
#!/bin/sh
# 升级时不要 stop，否则 stopped 标记会让 postinst 无法自愈
[ -n "$${IPKG_INSTROOT}" ] || {
	ifdown wwan  >/dev/null 2>&1
	ifdown wwan6 >/dev/null 2>&1
}
exit 0
endef

$(eval $(call BuildPackage,qwrt-plus))
