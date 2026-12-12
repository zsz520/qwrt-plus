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

local function esc(x)
	return (tostring(x or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

-- 与 qwrt-usb 的探测保持一致：usb0 优先，其次任意 USB 网卡（如 cdc_ether 的 eth4）
local dev = sh("for d in usb0; do "
	.. "[ -d /sys/class/net/$d ] && { echo $d; exit 0; }; done; "
	.. "for d in /sys/class/net/*; do n=${d##*/}; "
	.. "case $n in lo|br-*|ath*|wifi*|bond*|dummy*|teql*|ifb*|erspan*|gre*|gretap*|sit*|tunl*|ip6*|soc*) continue;; esac; "
	.. "r=$(readlink -f $d/device 2>/dev/null); case $r in */usb*) echo $n; exit 0;; esac; done")

-- 一次性收集字段（每条 echo 一行，避免 printf 的转义问题）
local info = {}
if dev ~= "" then
	local raw = sh("d=" .. dev .. "; "
		.. "idev=$(readlink -f /sys/class/net/$d/device 2>/dev/null); pdev=$(dirname $idev); "
		.. "echo \"drv=$(basename $(readlink -f /sys/class/net/$d/device/driver 2>/dev/null) 2>/dev/null)\"; "
		.. "echo \"vend=$(cat $pdev/manufacturer 2>/dev/null)\"; "
		.. "echo \"prod=$(cat $pdev/product 2>/dev/null)\"; "
		.. "echo \"vid=$(cat $pdev/idVendor 2>/dev/null)\"; "
		.. "echo \"pid=$(cat $pdev/idProduct 2>/dev/null)\"; "
		.. "echo \"serial=$(cat $pdev/serial 2>/dev/null)\"; "
		.. "echo \"usbrev=$(cat $pdev/version 2>/dev/null)\"; "
		.. "echo \"mac=$(cat /sys/class/net/$d/address 2>/dev/null)\"; "
		.. "echo \"mtu=$(cat /sys/class/net/$d/mtu 2>/dev/null)\"; "
		.. "echo \"carrier=$(cat /sys/class/net/$d/carrier 2>/dev/null)\"; "
		.. "echo \"speed=$(cat /sys/class/net/$d/speed 2>/dev/null)\"; "
		.. "echo \"usbspeed=$(cat $pdev/speed 2>/dev/null)\"; "
		.. "echo \"usb3port=$(for r in /sys/bus/usb/devices/usb*; do s=$(cat $r/speed 2>/dev/null); "
		.. "case $s in 5000|10000|20000) echo 1; exit 0;; esac; done)\"; "
		.. "echo \"state=$(cat /sys/class/net/$d/operstate 2>/dev/null)\"; "
		.. "echo \"v4=$(ip -4 addr show $d 2>/dev/null | sed -n 's/.*inet \\([0-9.]*\\/[0-9]*\\).*/\\1/p' | head -1)\"; "
		.. "echo \"gw4=$(ip route show default 2>/dev/null | grep -m1 ' dev $d ' | sed 's/.*via \\([0-9.]*\\).*/\\1/')\"; "
		.. "echo \"v6=$(ip -6 addr show $d 2>/dev/null | grep -m1 'scope global' | sed 's/.*inet6 //;s/ .*//')\"; "
		.. "echo \"gw6=$(ip -6 route show default 2>/dev/null | grep -m1 ' dev $d ' | sed 's/.*via \\([0-9a-f:]*\\).*/\\1/')\"; "
		.. "echo \"wwan=$(ubus call network.interface.wwan status 2>/dev/null | grep -q '\\\"up\\\": true' && echo up || echo down)\"; "
		.. "echo \"uptime=$(ubus call network.interface.wwan status 2>/dev/null | sed -n 's/.*\\\"uptime\\\": \\([0-9]*\\).*/\\1/p' | head -1)\"; "
		.. "echo \"metric=$(ip route show default 2>/dev/null | grep -m1 ' dev $d ' | sed -n 's/.*metric \\([0-9]*\\).*/\\1/p')\"; "
		.. "echo \"zone=$(uci -q get firewall.@zone[1].network)\"; "
		.. "echo \"ra=$(uci -q get dhcp.lan.ra)\"; "
		.. "echo \"mode=$(uci -q get qwrt-plus.usb.device)\"; "
		.. "echo \"ap=$(test -f /etc/qwrt-ap.active && echo on || echo off)\"; "
	)
	for k, v in raw:gmatch("([%w_]+)=([^\n]*)") do info[k] = v end
end

local function pair(a, b)
	if (a == nil or a == "") and (b == nil or b == "") then return "" end
	if a == nil or a == "" then return b end
	if b == nil or b == "" then return a end
	return a .. ":" .. b
end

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
		return T("<span style=\"color:#c00\">No USB interface detected "
			.. "(plug in a phone or USB dongle)</span>",
			"<span style=\"color:#c00\">未检测到 USB 网卡（请插手机或随身 WiFi）</span>")
	end

	local up = tonumber(info.uptime or "")
	local uptime_s = up and string.format("%d %s %d %s",
		math.floor(up / 3600), T("h", "时"), math.floor((up % 3600) / 60), T("m", "分")) or "-"
	local us = tonumber(info.usbspeed or "")
	local usb_rate_s = "-"
	if us and us > 0 then
		local val, gen
		if us >= 1000 then
			val = string.format("%g Gbps", us / 1000)
			gen = (us >= 20000) and "USB 3.2" or ((us >= 10000) and "USB 3.1" or "USB 3.0")
		else
			val = string.format("%g Mbps", us)
			gen = (us >= 480) and "USB 2.0" or "USB 1.x"
		end
		usb_rate_s = val .. " · " .. gen

		-- 仅当「设备本身支持 USB 3.x」却只跑到 480 Mbps 时才提示，避免误导
		local uver = tonumber(info.usbrev or "")
		if uver and uver >= 3.0 and us < 5000 then
			local hint
			if info.usb3port == "1" then
				hint = T("(USB 3.x device, but linked at 480 Mbps — use a USB 3.0 port and a USB 3.0 cable)",
					"（设备支持 USB 3.x，当前只跑 480 Mbps：插到 USB 3.0 口并换 USB 3.0 线可提速）")
			else
				hint = T("(USB 3.x device, but this board has no USB 3.0 port)",
					"（设备支持 USB 3.x，但本机没有 USB 3.0 口）")
			end
			usb_rate_s = usb_rate_s .. " <span style=\"opacity:.6\">" .. hint .. "</span>"
		end
	end

	local groups = {
		{
			title = T("USB device", "USB 设备"),
			rows = {
				{ T("Interface", "网卡"), esc(dev) },
				{ T("Driver", "驱动"), esc(info.drv ~= "" and info.drv or "-") },
				{ T("Model", "型号"), esc(info.prod ~= "" and info.prod or "-") },
				{ T("Vendor", "厂商"), esc(info.vend ~= "" and info.vend or "-") },
				{ "VID:PID", esc(pair(info.vid, info.pid)) },
				{ T("Serial", "序列号"), esc(info.serial ~= "" and info.serial or "-") },
				{ T("USB ver.", "USB 版本"), esc(info.usbrev ~= "" and info.usbrev or "-") },
				{ T("Link speed", "链路速率"), usb_rate_s },
				{ T("MAC", "MAC"), esc(info.mac ~= "" and info.mac or "-") },
				{ T("Link", "链路"), ((info.carrier == "1")
					and T("<span style=\"color:#0a0\">up</span>", "<span style=\"color:#0a0\">已连通</span>")
					or T("<span style=\"color:#c00\">down</span>", "<span style=\"color:#c00\">未连通</span>"))
					.. " <span style=\"opacity:.55\">(" .. esc(info.state ~= "" and info.state or "-") .. ")</span>" },
				{ "MTU", esc(info.mtu ~= "" and info.mtu or "-") },
				{ T("Selection", "选择方式"), (info.mode == "auto")
					and T("auto (detected)", "自动探测") or T("manual", "手动指定") },
			},
		},
		{
			title = T("Network", "网络状态"),
			rows = {
				{ T("IPv4", "IPv4"), esc(info.v4 ~= "" and info.v4 or T("(waiting for DHCP)", "（等待 DHCP）")) },
				{ T("IPv4 gw", "IPv4 网关"), esc(info.gw4 ~= "" and info.gw4 or "-") },
				{ T("IPv6", "IPv6"), esc(info.v6 ~= "" and info.v6 or T("(none)", "（无）")) },
				{ T("IPv6 gw", "IPv6 网关"), esc(info.gw6 ~= "" and info.gw6 or "-") },
				{ "wwan", (info.wwan == "up")
					and T("<span style=\"color:#0a0\">up</span>", "<span style=\"color:#0a0\">已上线</span>")
					or T("<span style=\"color:#c00\">down</span>", "<span style=\"color:#c00\">未上线</span>") },
				{ T("Uptime", "运行时长"), esc(uptime_s) },
				{ T("Route metric", "路由 metric"), esc(info.metric ~= "" and info.metric or "-") },
				{ T("IPv6 relay", "IPv6 中继"), (info.ra == "relay") and T("on", "已开启") or T("off", "关闭") },
				{ T("Firewall zone", "防火墙 wan 区"), esc(info.zone ~= "" and info.zone or "-") },
				{ T("AP mode", "AP 模式"), (info.ap == "on") and T("on", "已开启") or T("off", "关闭") },
			},
		},
	}

	local function row(k, v)
		return "<div style=\"display:flex;gap:10px;padding:1px 0;line-height:1.6\">"
			.. "<span style=\"flex:0 0 104px;opacity:.6;white-space:nowrap\">" .. k .. "</span>"
			.. "<span style=\"flex:1 1 auto;min-width:0;word-break:break-all\">" .. v .. "</span></div>"
	end

	local out = ""
	for _, g in ipairs(groups) do
		local body = ""
		for _, r in ipairs(g.rows) do body = body .. row(r[1], r[2]) end
		out = out .. "<div style=\"margin:0 0 12px\">"
			.. "<div style=\"font-weight:600;font-size:94%;opacity:.8;margin:0 0 4px;"
			.. "padding-bottom:3px;border-bottom:1px solid rgba(128,128,128,.28)\">" .. g.title .. "</div>"
			.. "<div style=\"display:grid;grid-template-columns:repeat(auto-fit,minmax(min(400px,100%),1fr));"
			.. "column-gap:28px\">" .. body .. "</div></div>"
	end
	return out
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
o.description = T("auto = detect any NIC that sits on the USB bus. The name is assigned by the "
	.. "kernel and varies with the number of on-board ports (eth4 / eth5 / usb0 / wwan0 …), "
	.. "so nothing is hard-coded. You may also type a name.",
	"auto = 自动识别所有挂在 USB 总线上的网卡。名字由内核按本机网口数量分配"
	.. "（可能是 eth4 / eth5 / usb0 / wwan0，不固定），插件不依赖名字；也可手填网卡名。")

o = s:option(Flag, "usb3_prefer", T("Prefer the fastest USB link", "优先最快的 USB 链路"))
o.default = 1
o.rmempty = false
o.description = T("With several USB NICs plugged in (phone + dongle), pick the one whose USB link "
	.. "speed is highest (e.g. a 5 Gbps USB 3.0 port). A single NIC is unaffected.",
	"同时插了多块 USB 网卡（手机 + 随身 WiFi）时，选 USB 链路速率最高的那块"
	.. "（例如 USB 3.0 的 5 Gbps）；只插一块时无任何影响。")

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
