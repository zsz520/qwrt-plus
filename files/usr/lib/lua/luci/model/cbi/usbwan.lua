local m, s

-- 按 LuCI 当前语言选择显示语言，无需额外 .lmo 翻译文件
local lang = (luci.i18n.context and luci.i18n.context.lang) or "en"
local zh = lang:match("^zh") ~= nil
local function T(en, cn)
	return zh and cn or en
end

m = Map("usbwan",
	T("USB Sharing - IPv6 Relay / Priority", "USB 共享上网 - IPv6 中继 / 优先级"),
	T("Hands the IPv6 prefix announced by the USB-tethered phone down to LAN clients "
		.. "(odhcpd relay), and prefers USB over the wired WAN.",
	  "把手机 USB 共享链路通过 RA 通告的 IPv6 前缀中继给 LAN 设备（odhcpd relay），"
		.. "并实现 USB 优先、有线兜底的默认路由优先级。"))

s = m:section(NamedSection, "settings", "settings", T("Settings", "设置"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", T("Enable", "启用"))
o.default = 1
o.rmempty = false

o = s:option(Value, "device", T("USB interface", "USB 网卡"))
o.default = "usb0"
o.rmempty = false
o.description = T("For example usb0 / wwan0 / rmnet_mhi0.1 — list them with `ip link`.",
	"例如 usb0 / wwan0 / rmnet_mhi0.1，可用 `ip link` 查看实际网卡名。")

o = s:option(Value, "lan", T("LAN interface", "LAN 接口"))
o.default = "lan"

o = s:option(Flag, "usb_priority", T("Prefer USB (fall back to wired)", "USB 优先（无 USB 时走有线）"))
o.default = 1
o.description = T("Pushes the wired WAN to the metric below so USB wins while present; "
	.. "falls back to wired automatically once USB disappears.",
	"勾选后把有线 WAN 的 metric 调大，USB 在位时自动优先；USB 拔出后默认路由消失，"
	.. "自动回落到有线，无需 mwan3。")

o = s:option(Value, "metric_wan", T("Wired WAN route metric", "有线 WAN 路由 metric"))
o.default = 20
o.datatype = "uinteger"
o.description = T("Larger = lower priority. USB stays at metric 0.",
	"数值越大优先级越低；USB 侧保持 metric 0，因此有 USB 时必然优先。")

m.on_after_commit = function()
	luci.sys.call("/etc/init.d/usbwan apply >/dev/null 2>&1")
end

return m
