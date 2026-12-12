include $(TOPDIR)/rules.mk

PKG_NAME:=usbwan
PKG_VERSION:=1.1.0
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=zsz520 <zsz520@users.noreply.github.com>

include $(INCLUDE_DIR)/package.mk

define Package/usbwan
  SECTION:=net
  CATEGORY:=Network
  TITLE:=USB tethering: WAN + IPv6 relay + USB-first routing
  DEPENDS:=+luci-base +odhcpd-ipv6only
  PKGARCH:=all
endef

define Package/usbwan/description
  Hand out the IPv6 prefix that an Android/iPhone USB-tethered phone
  announces over RA to LAN clients, by running odhcpd in relay mode.
  Also implements USB-first / wired-fallback default-route priority.
  Replaces the non-functional "Enable IPv6 negotiation",
  "Enable IPv6 Relay" and "Network Failover" options of
  luci-app-modemdata on QWRT/OpenWrt.
endef

define Build/Compile
endef

define Package/usbwan/conffiles
/etc/config/usbwan
endef

define Package/usbwan/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/usbwan $(1)/etc/config/usbwan

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/usbwan $(1)/etc/init.d/usbwan

	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_BIN) ./files/etc/hotplug.d/iface/99-usbwan $(1)/etc/hotplug.d/iface/99-usbwan

	$(INSTALL_DIR) $(1)/etc/hotplug.d/net
	$(INSTALL_BIN) ./files/etc/hotplug.d/net/99-usbwan $(1)/etc/hotplug.d/net/99-usbwan

	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/etc/uci-defaults/90-usbwan $(1)/etc/uci-defaults/90-usbwan

	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/controller
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/controller/usbwan.lua $(1)/usr/lib/lua/luci/controller/usbwan.lua

	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/model/cbi
	$(INSTALL_DATA) ./files/usr/lib/lua/luci/model/cbi/usbwan.lua $(1)/usr/lib/lua/luci/model/cbi/usbwan.lua
endef

define Package/usbwan/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	/etc/init.d/usbwan enable
	/etc/init.d/usbwan apply
}
exit 0
endef

define Package/usbwan/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /etc/init.d/usbwan stop
exit 0
endef

$(eval $(call BuildPackage,usbwan))
