local m, s

local ui = require "luci.model.cbi.qwrt.ui"
local T, esc, sh, card, pill = ui.T, ui.esc, ui.sh, ui.card, ui.pill

local uci = require "luci.model.uci".cursor()

-- 所有 netifd 接口（上游 / 下游都从这里选，不写死 wan6/lan）
local ifaces = {}
for name in sh([[uci show network 2>/dev/null | sed -n "s/^network\.\([^.]*\)=interface$/\1/p"]]):gmatch("[^\n]+") do
	if name ~= "loopback" then
		ifaces[#ifaces + 1] = name
	end
end

local function has_v6(name)
	local dev = sh("uci -q get network." .. name .. ".device")
	if dev == "" then return false, "" end
	local out = sh("ip -6 addr show dev " .. dev .. " scope global 2>/dev/null | grep 'inet6 [23]' | head -1")
	return out ~= "", dev
end

-- 与服务端 detect_uplink() 一致的自动探测顺序
-- 与服务端 detect_uplink() 一致：
-- wwan(IPv4) 和 wwan6(IPv6) 是同一个 usb0，master 必须挂在 IPv6 那个接口上
local function detect_uplink()
	for _, n in ipairs(ifaces) do
		if n:match("6$") and has_v6(n) then return n end
	end
	for _, n in ipairs(ifaces) do
		if sh("uci -q get network." .. n .. ".proto") == "dhcpv6" and has_v6(n) then return n end
	end
	for _, n in ipairs(ifaces) do
		if has_v6(n) then return n end
	end
	return ""
end

local enabled  = (uci:get("qwrt-plus", "v6", "enabled") == "1")
local cfg_up   = uci:get("qwrt-plus", "v6", "uplink") or ""
local downlink = uci:get("qwrt-plus", "v6", "downlink") or "lan"
local aaaa     = (uci:get("qwrt-plus", "v6", "aaaa") == "1")

local auto_up  = detect_uplink()
local up       = (cfg_up ~= "" and cfg_up) or auto_up
local up_v6, up_dev = false, ""
if up ~= "" then up_v6, up_dev = has_v6(up) end

-- USB 共享是否正在做 IPv6 中继：它优先，本模块会主动让位（避免两个 master 打架）
local usb_on    = (uci:get("qwrt-plus", "usb", "enabled") == "1")
local usb_v6    = (uci:get("qwrt-plus", "usb", "ipv6") == "1")
local wwan6_dev = sh("uci -q get network.wwan6.device")
local usb_relay = usb_on and usb_v6
	and (sh("uci -q get dhcp.wwan6.master") == "1")
	and wwan6_dev ~= ""
	and (sh("test -e /sys/class/net/" .. wwan6_dev .. " && echo 1") == "1")

local mark     = (sh("test -f /etc/qwrt-plus/v6.active && echo 1") == "1")
local odhcpd   = (sh("/etc/init.d/odhcpd enabled >/dev/null 2>&1 && echo 1") == "1")
local dn_ra    = sh("uci -q get dhcp." .. downlink .. ".ra")
local dn_v6    = sh("uci -q get dhcp." .. downlink .. ".dhcpv6")
local f4       = sh("uci -q get 'dhcp.@dnsmasq[0].filter_aaaa'")

-- 其它 master（通常是 USB 共享的 wwan6）
local others = {}
for name in sh([[uci show dhcp 2>/dev/null | sed -n "s/^dhcp\.\([^.]*\)\.master='1'$/\1/p"]]):gmatch("[^\n]+") do
	if name ~= up then others[#others + 1] = name end
end

m = Map("qwrt-plus",
	T("IPv6 Relay", "IPv6 中继"),
	T("Relay the upstream IPv6 prefix (RA / DHCPv6 / NDP) down to the LAN, so clients get "
		.. "public IPv6 addresses without PD or NAT66. Works for a wired WAN, a phone over USB, "
		.. "a portable WiFi — any interface that already has IPv6.",
	  "把上游的 IPv6 前缀（RA / DHCPv6 / NDP）中继给 LAN，客户端能直接拿到公网 IPv6，"
		.. "不需要 PD，也不做 NAT66。有线 WAN、手机 USB 共享、随身 WiFi —— 只要上游口有 IPv6 都能用。"))

local st = m:section(NamedSection, "v6", "v6", T("Status", "当前状态"))
st.anonymous = true
st.addremove = false

local live = st:option(DummyValue, "_live", "")
live.rawhtml = true
live.cfgvalue = function()
	local rows = {
		{ group = T("Relay", "中继状态") },
		{ T("Relay", "中继"),
			mark and pill(T("active", "已启用"), "ok") or pill(T("inactive", "未启用"), "muted") },
		{ T("Upstream", "上游接口"), (up ~= "")
			and (esc(up) .. " "
				.. (up_v6 and pill(T("has public IPv6", "已拿到公网 IPv6"), "ok")
					or pill(T("no public IPv6 yet", "暂无公网 IPv6"), "bad")))
			or pill(T("(none detected)", "（未检测到）"), "bad") },
		{ T("Upstream device", "上游网卡"), esc(up_dev ~= "" and up_dev or "-") },
		{ T("Downstream", "下游接口"), esc(downlink) },
		{ T("USB tethering relay", "USB 共享中继"), usb_relay
			and pill(T("active — this module steps aside", "进行中 — 本模块让位"), "warn")
			or pill(T("not active", "未启用"), "muted") },

		{ group = T("odhcpd", "odhcpd 配置") },
		{ T("Downstream RA", "下游 RA"), pill(esc(dn_ra ~= "" and dn_ra or "-"),
			dn_ra == "relay" and "ok" or "muted") },
		{ T("Downstream DHCPv6", "下游 DHCPv6"), pill(esc(dn_v6 ~= "" and dn_v6 or "-"),
			dn_v6 == "relay" and "ok" or "muted") },
		{ T("odhcpd service", "odhcpd 服务"), odhcpd
			and pill(T("enabled", "已启用"), "ok") or pill(T("disabled", "已停用"), "bad") },
		{ T("AAAA filter", "AAAA 过滤"), (f4 == "1")
			and T("on — AAAA not resolved", "开 — 不解析 AAAA")
			or T("off — AAAA allowed", "关 — 允许 AAAA") },
	}

	if #others > 0 then
		rows[#rows + 1] = { group = T("Other masters", "其它 relay master") }
		rows[#rows + 1] = {
			esc(table.concat(others, " ")),
			pill(T("also master — may compete", "也是 master，可能互相争抢"), "warn"),
		}
	end

	return card(rows)
end

s = m:section(NamedSection, "v6", "v6", T("Settings", "设置"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", T("Enable IPv6 relay", "启用 IPv6 中继"))
o.default = 0
o.rmempty = false
o.description = usb_relay
	and T("USB tethering is relaying IPv6 right now, and it takes priority — saving with this "
		.. "on will turn it back off automatically. Unplug the USB device (or turn off IPv6 in "
		.. "USB tethering) first if you want this module to take over.",
		"USB 共享此刻正在做 IPv6 中继，它优先 —— 就算勾上保存，这里也会被自动关掉。"
		.. "想用本模块接管，请先拔掉 USB 设备，或在「USB 网络共享」里关掉 IPv6。")
	or T("Saving with this on writes the odhcpd relay config and restarts odhcpd; "
		.. "saving with it off restores whatever was there before.",
		"勾选保存 = 写入 odhcpd 中继配置并重启 odhcpd；取消勾选保存 = 还原成启用前的样子。")

o = s:option(ListValue, "uplink", T("Upstream interface", "上游接口"))
o:value("", T("auto detect (recommended)", "自动检测（推荐）"))
for _, n in ipairs(ifaces) do
	local ok6, dev = has_v6(n)
	o:value(n, n .. "　" .. dev .. (ok6 and T("  · has IPv6", "　· 有公网 IPv6") or ""))
end
o.default = ""
o.rmempty = true
o.description = T("The interface that already has IPv6 from upstream. Auto detect tries "
	.. "wan6 → wan → any interface with a public IPv6 address.",
	"已经能从上游拿到 IPv6 的那个接口。自动检测的顺序是 wan6 → wan → 任意有公网 IPv6 的接口。")

o = s:option(ListValue, "downlink", T("Downstream interface", "下游接口"))
for _, n in ipairs(ifaces) do
	o:value(n, n)
end
o.default = "lan"
o.rmempty = false
o.description = T("Where clients connect. Usually the LAN bridge.",
	"客户端所在的那一侧，通常就是 LAN 桥。")

o = s:option(Flag, "aaaa", T("Block AAAA records in DNS", "DNS 里屏蔽 AAAA 记录"))
o.default = 0
o.description = T("On: dnsmasq filters AAAA, so clients only see IPv4 addresses — useful when "
	.. "IPv6 is relayed but flaky. Off (default): let AAAA through.",
	"开：dnsmasq 过滤 AAAA，客户端只看到 IPv4 —— 中继能用但不稳时可以先这样。"
	.. "关（默认）：正常放行 AAAA。")

local pv = m:section(NamedSection, "v6", "v6", T("What will change", "将要执行的改动"))
pv.anonymous = true
pv.addremove = false

local prev = pv:option(DummyValue, "_preview", "")
prev.rawhtml = true
prev.cfgvalue = function()
	return ui.pre(sh("/etc/init.d/qwrt-v6relay preview"))
end

m.on_after_commit = function()
	local c = require "luci.model.uci".cursor()
	if c:get("qwrt-plus", "v6", "enabled") == "1" then
		luci.sys.call("/etc/init.d/qwrt-v6relay apply >/dev/null 2>&1")
	else
		luci.sys.call("/etc/init.d/qwrt-v6relay stop >/dev/null 2>&1")
	end
end

return m
