local m, s

-- 按 LuCI 当前语言选择显示语言，无需额外 .lmo 翻译文件
local lang = (luci.i18n.context and luci.i18n.context.lang) or "en"
local zh = lang:match("^zh") ~= nil
local function T(en, cn)
	return zh and cn or en
end

m = Map("qwrt-plus",
	T("USB Tethering", "USB 网络共享"),
	T("Creates and maintains the USB-tethered WAN (IPv4) and hands its IPv6 /64 down to LAN "
		.. "clients via odhcpd relay. Also prefers USB over the wired WAN. "
		.. "Drop-in replacement for the USB tethering part of luci-app-modemdata.",
	  "自动创建并维护手机 USB 共享的 WAN（IPv4），同时把它的 IPv6 /64 通过 odhcpd relay 中继给 LAN，"
		.. "并让 USB 优先、有线兜底。可完全替代 luci-app-modemdata 的 USB 共享功能。"))

s = m:section(NamedSection, "usb", "usb", T("USB tethering settings", "USB 共享设置"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", T("Enable", "启用"))
o.default = 1
o.rmempty = false
o.description = T("Creates network.wwan + firewall zone membership and brings it up; "
	.. "turning it off removes them (same semantics as the old plugin).",
	"打开后创建 network.wwan、加入 wan 防火墙区并拉起接口；关闭则一并删除（与旧插件 Enable 语义相同）。")

o = s:option(Value, "device", T("USB interface", "USB 网卡"))
o.default = "auto"
o.rmempty = false
o.description = T("auto = rmnet_mhi0.1 → wwan0.1 → wwan0_1 → wwan0 → usb0 (same order as the old plugin).",
	"auto 按 rmnet_mhi0.1 → wwan0.1 → wwan0_1 → wwan0 → usb0 顺序探测（与旧插件一致），也可手填网卡名。")

o = s:option(Value, "lan", T("LAN interface", "LAN 接口"))
o.default = "lan"

o = s:option(Flag, "ipv6", T("IPv6 relay to LAN", "IPv6 中继给 LAN"))
o.default = 1
o.description = T("Accept the phone's RA on the USB interface and relay its /64 down to LAN clients.",
	"在 USB 网卡上接受手机 RA，并把该 /64 通过 odhcpd relay 下发给 LAN 设备。")

o = s:option(Flag, "usb_priority", T("Prefer USB (fall back to wired)", "USB 优先（无 USB 时走有线）"))
o.default = 1
o.description = T("Raises the wired WAN metric so USB wins while present; falls back automatically.",
	"把有线 WAN 的 metric 调大，USB 在位时优先；USB 拔出后自动回落到有线，无需 mwan3。")

o = s:option(Value, "metric_wan", T("Wired WAN route metric", "有线 WAN 路由 metric"))
o.default = 20
o.datatype = "uinteger"
o.description = T("Larger = lower priority. USB stays at metric 0.",
	"数值越大优先级越低；USB 侧保持 metric 0，因此有 USB 时必然优先。")

m.on_after_commit = function()
	luci.sys.call("/etc/init.d/qwrt-usb apply >/dev/null 2>&1")
end

return m
