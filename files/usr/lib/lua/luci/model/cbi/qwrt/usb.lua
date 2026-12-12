local m, s

-- 按 LuCI 当前语言选择显示语言，无需额外 .lmo 翻译文件
local lang = (luci.i18n.context and luci.i18n.context.lang) or "en"
local zh = lang:match("^zh") ~= nil
local function T(en, cn)
	return zh and cn or en
end

local function sh(cmd)
	local f = io.popen(cmd .. " 2>/dev/null")
	local r = f and f:read("*a") or ""
	if f then f:close() end
	return (r:gsub("%s+$", ""))
end

-- 页面渲染时取一次实时状态（只读）
-- 与 qwrt-usb 的探测保持一致：先固定顺序，再任意 USB 网卡（如 cdc_ether 的 eth4）
local dev = sh("for d in rmnet_mhi0.1 wwan0.1 wwan0_1 wwan0 usb0; do "
	.. "[ -d /sys/class/net/$d ] && { echo $d; exit 0; }; done; "
	.. "for d in /sys/class/net/*; do n=${d##*/}; "
	.. "case $n in lo|br-*|ath*|wifi*|bond*|dummy*|teql*|ifb*|erspan*|gre*|gretap*|sit*|tunl*|ip6*|soc*) continue;; esac; "
	.. "r=$(readlink -f $d/device 2>/dev/null); case $r in */usb*) echo $n; exit 0;; esac; done")
local v4, v6, gw6 = "", "", ""
if dev ~= "" then
	v4  = sh("ip -4 addr show " .. dev .. " | sed -n 's/.*inet \\([0-9.]*\\/[0-9]*\\).*/\\1/p' | head -1")
	v6  = sh("ip -6 addr show " .. dev .. " | grep -m1 'scope global' | sed 's/.*inet6 //;s/ .*//'")
	gw6 = sh("ip -6 route show default | head -1 | sed 's/.*via \\([0-9a-f:]*\\).*/\\1/'")
end
local ra = sh("uci -q get dhcp.lan.ra")

m = Map("qwrt-plus",
	T("USB Tethering", "USB 网络共享"),
	T("Creates and maintains the USB-tethered WAN (IPv4) and hands its IPv6 /64 down to LAN "
		.. "clients via odhcpd relay. Also prefers USB over the wired WAN. "
		.. "Drop-in replacement for the USB tethering part of luci-app-modemdata.",
	  "自动创建并维护手机 USB 共享的 WAN（IPv4），同时把它的 IPv6 /64 通过 odhcpd relay 中继给 LAN，"
		.. "并让 USB 优先、有线兜底。可完全替代 luci-app-modemdata 的 USB 共享功能。"))

local st = m:section(NamedSection, "usb", "usb", T("Live status", "当前状态"))
st.anonymous = true
st.addremove = false

local live = st:option(DummyValue, "_live", "")
live.rawhtml = true
live.cfgvalue = function()
	if dev == "" then
		return T("<span style=\"color:#c00\">No USB interface detected</span>",
		         "<span style=\"color:#c00\">未检测到 USB 网卡</span>")
	end
	local rows = {
		{ T("Device", "设备"), dev },
		{ T("IPv4", "IPv4"), (v4 ~= "" and v4) or T("(waiting for DHCP)", "（等待 DHCP）") },
		{ T("IPv6", "IPv6"), (v6 ~= "" and v6) or T("(none)", "（无）") },
		{ T("IPv6 gateway", "IPv6 网关"), (gw6 ~= "" and gw6) or "-" },
		{ T("IPv6 relay", "IPv6 中继"), (ra == "relay") and T("on", "已开启") or T("off", "关闭") },
	}
	local out = "<table style=\"font-size:95%\">"
	for _, r in ipairs(rows) do
		out = out .. "<tr><td style=\"padding-right:12px;color:#666\">" .. r[1]
			.. "</td><td>" .. r[2] .. "</td></tr>"
	end
	return out .. "</table>"
end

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
o.description = T("auto = MHI/QMI module → wwan0 → usb0 → any other USB NIC "
	.. "(a USB dongle may show up as eth4, that works too).",
	"auto = 先找 MHI/QMI 模块 → wwan0 → usb0，再回退到任意 USB 网卡（随身 WiFi 常被识别成 eth4，同样支持）；也可手填网卡名。")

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
