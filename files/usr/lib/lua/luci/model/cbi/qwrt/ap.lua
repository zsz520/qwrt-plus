local m, s

local ui = require "luci.model.cbi.qwrt.ui"
local T, esc, sh, card, pill = ui.T, ui.esc, ui.sh, ui.card, ui.pill

local uci = require "luci.model.uci".cursor()

-- 以下都在页面渲染时取一次，只读
-- 上联口默认取原 WAN 口（不同机型叫法不同：亚瑟 eth3、Cudy TR3000 eth1）
local wan_dev = sh("uci -q get network.wan.device")
if wan_dev == "" then wan_dev = sh("uci -q get network.wan.ifname") end
if wan_dev == "" then wan_dev = "eth3" end

local is_ap   = sh("test -f /etc/qwrt-plus/ap.active && echo 1") == "1"
local uplink  = uci:get("qwrt-plus", "ap", "uplink")
if (uplink == nil) or (uplink == "") then uplink = wan_dev end
local carrier = (sh("cat /sys/class/net/" .. uplink .. "/carrier 2>/dev/null") == "1")
local addr    = sh("ip -4 addr show br-lan | sed -n 's/.*inet \\([0-9.]*\\/[0-9]*\\).*/\\1/p' | tr '\\n' ' '")
local dhcp_on = sh("uci -q get dhcp.lan.ignore") ~= "1"
local odhcpd  = sh("/etc/init.d/odhcpd enabled >/dev/null 2>&1 && echo on") == "on"
local backup  = sh("cat /etc/qwrt-plus/ap-backup/timestamp 2>/dev/null")
local mgmt    = uci:get("qwrt-plus", "ap", "mgmt") or "dhcp"
local fsip    = uci:get("qwrt-plus", "ap", "failsafe_ip") or "192.168.9.1"
local fkeep   = uci:get("qwrt-plus", "ap", "failsafe_keep") or "0"
local fs_on   = sh("ip -4 addr show br-lan 2>/dev/null | grep -qF ' " .. fsip .. "/' && echo 1") == "1"
local wd_on   = sh("ps w 2>/dev/null | grep -q '[q]wrt-ap-wd' && echo 1") == "1"

m = Map("qwrt-plus",
	T("One-click AP mode", "一键 AP 模式"),
	T("Turn this router into a plain WiFi access point managed by your main router. "
		.. "Use it when you already have a main router and just want to extend WiFi coverage "
		.. "with this box. After saving, the uplink port becomes a switch port, the management "
		.. "address is handed out by the upstream router, and this box stops doing DHCP and NAT. "
		.. "Note: the management address changes — you will need to open the new one.",
	  "把这台路由器变成一台单纯的无线接入点，由上级主路由统一管理。"
		.. "适合「家里已经有一台主路由，想再加一台机器扩大 WiFi 覆盖」的情况。"
		.. "保存后：插上级的那根网线口会变成交换机口，管理地址改由上级分配，"
		.. "本机的 DHCP 和 NAT 都会关掉。"
		.. "注意：切换后管理地址会变，需要用新地址重新打开这个页面（地址通常由上级路由下发）。"))

local st = m:section(NamedSection, "ap", "ap", T("Status", "当前状态"))
st.anonymous = true
st.addremove = false

local live = st:option(DummyValue, "_live", "")
live.rawhtml = true
live.cfgvalue = function()
	local rows = {
		{ group = T("Running mode", "运行模式") },
		{ T("Mode", "模式"), pill(is_ap and T("AP mode", "AP 模式") or T("Router", "路由模式"),
			is_ap and "warn" or "ok") },
		{ T("br-lan address", "br-lan 地址"), esc(addr ~= "" and addr or T("(none)", "（无）")) },
		{ T("Uplink", "上联口"), esc(uplink) .. " "
			.. pill(carrier and T("link up", "已连通") or T("no link", "未连通"), carrier and "ok" or "bad") },
		{ T("Management", "管理地址"), (mgmt == "static")
			and T("static", "静态") or T("DHCP from upstream", "由上级 DHCP 下发") },
		{ T("Fallback", "保底地址"), esc(fsip) .. " "
			.. pill(fs_on and T("in use", "已挂上") or T("standby", "待命"), fs_on and "warn" or "ok") },
		{ T("Fallback guard", "保底守护"), ((fkeep == "1") and T("always on", "常驻") or T("after 60s offline", "断开 60 秒才补，恢复即摘"))
			.. " " .. pill(wd_on and T("running", "运行中") or T("stopped", "未运行"), wd_on and "ok" or "bad") },
		{ T("Local DHCP", "本机 DHCP"), dhcp_on and T("on", "开启") or T("off (AP mode)", "关闭（AP 模式）") },
		{ T("odhcpd", "odhcpd"), odhcpd and T("running", "运行中") or T("disabled", "已停用") },
		{ T("Backup", "备份"), esc(backup ~= "" and backup or T("none", "无")) },
	}

	return card(rows)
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
o.default = wan_dev
o.rmempty = false
o.description = T("The physical port plugged into the AC. It will be bridged into the LAN. "
	.. "Defaults to this machine's original WAN port (" .. wan_dev .. ").",
	"插上级主路由的那个物理口，会被桥接进 LAN。默认就是本机原来的 WAN 口（" .. wan_dev .. "）。")

o = s:option(ListValue, "mgmt", T("Management address", "管理地址"))
o:value("dhcp", T("DHCP from upstream (recommended)", "由上级 DHCP 下发（推荐）"))
o:value("static", T("Static", "静态"))
o.default = "dhcp"
o.rmempty = false
o.description = T("If the upstream gives no lease for 60 seconds (including a mid-run cable pull), the fallback address below is added automatically.",
	"br-lan 连续 60 秒拿不到上级下发的地址，就会自动补下面的保底地址，避免失联（中途掉线也算）。")

o = s:option(Value, "failsafe_ip", T("Fallback address", "保底地址"))
o.datatype = "ip4addr"
o.default = "192.168.9.1"
o.description = T("Only used when the upstream gives no DHCP lease. Pick a subnet away from your main router.",
	"仅在上游没给地址时使用。选一个与主路由不同网段的地址，例如 192.168.9.1。")

o = s:option(Flag, "failsafe_keep", T("Keep the fallback address permanently",
	"保底地址常驻（关闭则断开 60 秒才补）"))
o.default = 0
o.rmempty = false
o.description = T("On: the fallback address stays on br-lan next to the upstream one, so you "
	.. "always have a fixed way back in. Off (default): a background guard adds it only after "
	.. "br-lan has had no upstream lease for 60 seconds — a mid-run cable pull or upstream reboot "
	.. "counts too — and removes it again as soon as the upstream hands out an address. "
	.. "It never hands out DHCP and never affects routing; pick a subnet that does not collide "
	.. "with your main router.",
	"开：上级地址之外再常驻这个固定地址，随时有备用入口；"
	.. "关（默认）：后台守护盯着 br-lan，连续 60 秒拿不到上级地址才临时补上（中途拔线、上级重启也算），"
	.. "上级一恢复下发地址就自动摘掉。"
	.. "它不发 DHCP、不影响默认路由；请选一个与主路由不冲突的网段。")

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
	return ui.pre(sh("/etc/init.d/qwrt-ap preview"))
end

m.on_after_commit = function()
	local c = require "luci.model.uci".cursor()
	local act = (c:get("qwrt-plus", "ap", "enabled") == "1") and "apply" or "restore"
	-- 切换会重启网络（管理 IP 会变，最长等 60 秒 DHCP），必须脱离 CGI 进程运行，
	-- 否则 HTTP 请求结束时脚本会被一起杀掉，留下未完成的配置和残留锁。
	luci.sys.call("/etc/init.d/qwrt-ap " .. act .. " >/dev/null 2>&1")
end

return m
