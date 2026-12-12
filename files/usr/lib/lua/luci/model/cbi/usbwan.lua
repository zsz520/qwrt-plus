local m, s

m = Map("usbwan", translate("USB Sharing - IPv6 Relay / Priority"),
	translate("Hand out IPv6 from the USB-tethered phone to LAN clients (odhcpd relay) and prefer USB over wired WAN."))

s = m:section(NamedSection, "settings", "settings", translate("Settings"))
s.anonymous = true
s.addremove = false

s:option(Flag, "enabled", translate("Enable")).default = 1
s:option(Value, "device", translate("USB interface")).default = "usb0"
s:option(Value, "lan", translate("LAN interface")).default = "lan"

s:option(Flag, "usb_priority", translate("Prefer USB (fall back to wired)")).default = 1

local mw = s:option(Value, "metric_wan", translate("Wired WAN route metric"))
mw.default = 20
mw.datatype = "uinteger"
mw.description = translate("Larger value = lower priority. USB keeps metric 0, so USB wins while present.")

m.on_after_commit = function()
	luci.sys.call("/etc/init.d/usbwan apply >/dev/null 2>&1")
end

return m
