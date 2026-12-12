local m, s

local lang = (luci.i18n.context and luci.i18n.context.lang) or "en"
local zh = lang:match("^zh") ~= nil
local function T(en, cn)
	return zh and cn or en
end

local uci = require "luci.model.uci".cursor()
local is_ap = (uci:get("network", "lan", "proto") == "dhcp")

m = Map("qwrt-plus",
	T("One-click AP mode", "一键 AP 模式"),
	T("Turn this router into a plain wireless access point behind your main router (AC): "
		.. "the uplink port is bridged into the LAN, this box gets its management IP from the "
		.. "upstream DHCP, and local DHCP/NAT are switched off.",
	  "把本机变成上级主路由（AC）后面的纯无线接入点：上联口并入 LAN，管理地址由上级 DHCP 下发，"
		.. "关闭本机的 DHCP / NAT。适合「AC + 多台 AP」的组网。"))

local st = m:section(NamedSection, "ap", "ap", T("Status", "当前状态"))
st.anonymous = true
st.addremove = false

local mode = st:option(DummyValue, "_mode", T("Mode", "模式"))
mode.rawhtml = true
mode.cfgvalue = function()
	return is_ap and T("<b style=\"color:#c00\">AP (access point)</b>", "<b style=\"color:#c00\">AP（接入点）</b>")
		or T("Router", "路由")
end

local cur = st:option(DummyValue, "_addr", T("br-lan address", "br-lan 地址"))
cur.rawhtml = true
cur.cfgvalue = function()
	local a = luci.sys.exec("ip -4 addr show br-lan 2>/dev/null | sed -n 's/.*inet \\([0-9.]*\\/[0-9]*\\).*/\\1/p' | head -1")
	a = (a or ""):gsub("%s+$", "")
	return (a ~= "" and a) or T("(none)", "（无）")
end

s = m:section(NamedSection, "ap", "ap", T("Settings", "设置"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", T("Enable AP mode", "启用 AP 模式"))
o.default = 0
o.rmempty = false
o.description = T("Saving with this on applies AP mode immediately; the management IP will change. "
	.. "Saving with it off restores the router mode from the backup.",
	"勾选保存 = 立即切换为 AP（管理 IP 会变）；取消勾选保存 = 从备份恢复路由模式。")

o = s:option(Value, "uplink", T("Uplink port (to the main router)", "上联口（接主路由）"))
o.default = "eth3"
o.rmempty = false
o.description = T("The physical port plugged into the AC. It will be bridged into the LAN.",
	"插上级主路由的那个物理口，会被桥接进 LAN。常见是原 WAN 口 eth3。")

o = s:option(ListValue, "mgmt", T("Management address", "管理地址"))
o:value("dhcp", T("DHCP from upstream (recommended)", "由上级 DHCP 下发（推荐）"))
o:value("static", T("Static", "静态"))
o.default = "dhcp"
o.rmempty = false
o.description = T("If the upstream gives no lease within 60s, 192.168.1.1 is added as a fallback.",
	"若 60 秒内上级没下发地址，会自动补一个保底地址 192.168.1.1，避免失联。")

local ip = s:option(Value, "ip", T("IP address", "IP 地址"), T("e.g. 192.168.1.2", "例如 192.168.1.2"))
ip:depends("mgmt", "static")
ip.datatype = "ip4addr"
ip.default = "192.168.1.2"

local nm = s:option(Value, "netmask", T("Netmask", "子网掩码"), "255.255.255.0")
nm:depends("mgmt", "static")
nm.datatype = "ip4addr"
nm.default = "255.255.255.0"

local gw = s:option(Value, "gateway", T("Gateway", "网关"), T("main router IP", "主路由 IP"))
gw:depends("mgmt", "static")
gw.datatype = "ip4addr"
gw.rmempty = true

local dns = s:option(Value, "dns", T("DNS", "DNS"), T("optional", "可选"))
dns:depends("mgmt", "static")
dns.datatype = "ip4addr"
dns.rmempty = true

local note = s:option(DummyValue, "_note", "")
note.rawhtml = true
note.cfgvalue = function()
	return T("<span style=\"color:#a60\">What will be changed: uplink port bridged into br-lan, "
		.. "wan/wan6 removed, dnsmasq DHCP &amp; odhcpd disabled, firewall stopped, USB tethering module stopped.</span>",
	  "<span style=\"color:#a60\">将要改动：上联口并入 br-lan、删除 wan/wan6、关闭 dnsmasq 的 DHCP 与 odhcpd、"
		.. "停用防火墙、停用 USB 共享模块。原有配置会先备份到 /etc/qwrt-plus/ap-backup。</span>")
end

m.on_after_commit = function()
	local c = require "luci.model.uci".cursor()
	if c:get("qwrt-plus", "ap", "enabled") == "1" then
		luci.sys.call("/etc/init.d/qwrt-ap apply >/dev/null 2>&1")
	else
		luci.sys.call("/etc/init.d/qwrt-ap restore >/dev/null 2>&1")
	end
end

return m
