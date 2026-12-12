local m, s

local lang = (luci.i18n.context and luci.i18n.context.lang) or "en"
local zh = lang:match("^zh") ~= nil
local function T(en, cn)
	return zh and cn or en
end

local uci = require "luci.model.uci".cursor()

local function sh(cmd)
	local f = io.popen(cmd .. " 2>/dev/null")
	local r = f and f:read("*a") or ""
	if f then f:close() end
	return (r:gsub("%s+$", ""))
end

-- 以下都在页面渲染时取一次，只读
local is_ap   = sh("test -f /etc/qwrt-plus/ap.active && echo 1") == "1"
local uplink  = uci:get("qwrt-plus", "ap", "uplink") or "eth3"
local carrier = (sh("cat /sys/class/net/" .. uplink .. "/carrier 2>/dev/null") == "1")
local addr    = sh("ip -4 addr show br-lan | sed -n 's/.*inet \\([0-9.]*\\/[0-9]*\\).*/\\1/p' | head -1")
local dhcp_on = sh("uci -q get dhcp.lan.ignore") ~= "1"
local odhcpd  = sh("/etc/init.d/odhcpd enabled >/dev/null 2>&1 && echo on") == "on"
local backup  = sh("cat /etc/qwrt-plus/ap-backup/timestamp 2>/dev/null")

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

local mode = st:option(DummyValue, "_mode", "")
mode.rawhtml = true
mode.cfgvalue = function()
	return is_ap
		and T("<b style=\"color:#c00\">AP (access point)</b>", "<b style=\"color:#c00\">AP（接入点）</b>")
		or T("<b>Router</b>", "<b>路由</b>")
end

local rows = st:option(DummyValue, "_rows", "")
rows.rawhtml = true
rows.cfgvalue = function()
	local t = {
		{ T("br-lan address", "br-lan 地址"), (addr ~= "" and addr) or T("(none)", "（无）") },
		{ T("Uplink", "上联口"), string.format("%s %s", uplink,
			carrier and T("· link up", "· 已连通") or T("· <span style=\"color:#c00\">no link</span>", "· <span style=\"color:#c00\">未连通</span>")) },
		{ T("Local DHCP", "本机 DHCP"), dhcp_on and T("on", "开启") or T("off (AP mode)", "关闭（AP 模式）") },
		{ T("odhcpd", "odhcpd"), odhcpd and T("running", "运行中") or T("disabled", "已停用") },
		{ T("Backup", "备份"), (backup ~= "" and backup) or T("none", "无") },
	}
	local out = "<table style=\"font-size:95%\">"
	for _, r in ipairs(t) do
		out = out .. "<tr><td style=\"padding-right:12px;color:#666\">" .. r[1]
			.. "</td><td>" .. r[2] .. "</td></tr>"
	end
	return out .. "</table>"
end

s = m:section(NamedSection, "ap", "ap", T("Settings", "设置"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", T("Enable AP mode", "启用 AP 模式"))
o.default = 0
o.rmempty = false
o.description = T("Saving with this on applies AP mode immediately; the management IP will change. "
	.. "Saving with it off restores the router mode from the backup (WiFi settings are kept).",
	"勾选保存 = 立即切换为 AP（管理 IP 会变）；取消勾选保存 = 从备份恢复路由模式（不动 WiFi 设置）。")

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
o.description = T("If the upstream gives no lease within 60s, the fallback address below is added.",
	"若 60 秒内上级没下发地址，会自动补下面的保底地址，避免失联。")

o = s:option(Value, "failsafe_ip", T("Fallback address", "保底地址"))
o.datatype = "ip4addr"
o.default = "192.168.9.1"
o.description = T("Only used when the upstream gives no DHCP lease. Pick a subnet away from your main router.",
	"仅在上游没给地址时使用。选一个与主路由不同网段的地址，例如 192.168.9.1。")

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

local pv = m:section(NamedSection, "ap", "ap", T("What will change", "将要执行的改动"))
pv.anonymous = true
pv.addremove = false

local prev = pv:option(DummyValue, "_preview", "")
prev.rawhtml = true
prev.cfgvalue = function()
	local txt = sh("/etc/init.d/qwrt-ap preview")
	return "<pre style=\"white-space:pre-wrap;font-size:90%;line-height:1.5\">"
		.. txt:gsub("&", "&amp;"):gsub("<", "&lt;") .. "</pre>"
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
