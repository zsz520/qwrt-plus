local m, s

local ui = require "luci.model.cbi.qwrt.ui"
local T, esc, sh, card, pill = ui.T, ui.esc, ui.sh, ui.card, ui.pill

-- 与 qwrt-usb 的探测保持一致：usb0 优先，其次任意 USB 网卡（名字不写死）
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
		.. "echo \"usbrev=$(cat $pdev/version 2>/dev/null | tr -d ' ')\"; "
		.. "echo \"port=$(echo $idev | sed -n 's#.*/\\([0-9]\\+-[0-9.]*\\)/[0-9]*-[0-9.]*:[0-9.]*$#\\1#p')\"; "
		.. "echo \"mac=$(cat /sys/class/net/$d/address 2>/dev/null)\"; "
		.. "echo \"mtu=$(cat /sys/class/net/$d/mtu 2>/dev/null)\"; "
		.. "echo \"carrier=$(cat /sys/class/net/$d/carrier 2>/dev/null)\"; "
		.. "echo \"state=$(cat /sys/class/net/$d/operstate 2>/dev/null)\"; "
		.. "echo \"usbspeed=$(cat $pdev/speed 2>/dev/null)\"; "
		.. "echo \"usb3port=$(for r in /sys/bus/usb/devices/usb*; do s=$(cat $r/speed 2>/dev/null); "
		.. "case $s in 5000|10000|20000) echo 1; exit 0;; esac; done)\"; "
		.. "echo \"usb3off=$(uci -q get qwrt-plus.usb.usb3_off)\"; "
		.. "echo \"v4=$(ip -4 addr show $d 2>/dev/null | sed -n 's/.*inet \\([0-9.]*\\/[0-9]*\\).*/\\1/p' | head -1)\"; "
		.. "echo \"gw4=$(ip route show default dev $d 2>/dev/null | sed -n 's/.*via \\([0-9.]*\\).*/\\1/p' | head -1)\"; "
		.. "echo \"v6=$(ip -6 addr show $d 2>/dev/null | grep -m1 'scope global' | sed 's/.*inet6 //;s/ .*//')\"; "
		.. "echo \"gw6=$(ip -6 route show default dev $d 2>/dev/null | sed -n 's/.*via \\([0-9a-f:]*\\).*/\\1/p' | head -1)\"; "
		.. "echo \"wwan=$(ubus call network.interface.wwan status 2>/dev/null | grep -q '\\\"up\\\": true' && echo up || echo down)\"; "
		.. "echo \"uptime=$(ubus call network.interface.wwan status 2>/dev/null | sed -n 's/.*\\\"uptime\\\": \\([0-9]*\\).*/\\1/p' | head -1)\"; "
		.. "echo \"metric=$(ip route show default dev $d 2>/dev/null | sed -n 's/.*metric \\([0-9]*\\).*/\\1/p' | head -1)\"; "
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
	T("Plug a phone into the USB port with a data cable and every device behind this router "
		.. "goes online through it — wired and WiFi alike. The router creates the line "
		.. "automatically and prefers it over the wired WAN; unplug the phone and it falls back "
		.. "to the cable by itself, no manual switching. If the phone hands out public IPv6, "
		.. "that is passed down to your devices too. "
		.. "Nothing to configure in the network pages — this module does it for you. "
		.. "It replaces the USB tethering part of luci-app-modemdata.",
	  "手机用数据线插到路由器的 USB 口，全屋设备就能走手机流量上网（有线的、WiFi 的都行）。"
		.. "路由器会自动把这条线路建好，并且优先走手机 —— 手机会自动抢在网线前面；"
		.. "拔掉手机后自动切回网线，不用手动操作。手机如果带公网 IPv6，也会一并分给下挂设备。"
		.. "不用自己进网络设置里加接口，这里勾上就行。"
		.. "它可以完全替代 luci-app-modemdata 的 USB 共享功能。"))

local st = m:section(NamedSection, "usb", "usb", T("Live status", "当前状态"))
st.anonymous = true
st.addremove = false

local live = st:option(DummyValue, "_live", "")
live.rawhtml = true
live.cfgvalue = function()
	if dev == "" then
		return "<div style=\"padding:10px 12px;border-radius:6px;background:rgba(200,0,0,.10)\">"
			.. T("No USB interface detected — plug in a phone or a USB dongle.",
				"未检测到 USB 网卡 —— 请插上手机或随身 WiFi。")
			.. "</div>"
	end

	local up = tonumber(info.uptime or "")
	local uptime_s = up and string.format("%d %s %d %s",
		math.floor(up / 3600), T("h", "时"), math.floor((up % 3600) / 60), T("m", "分")) or "-"

	-- USB 链路速率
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

		-- 仅当「设备本身支持 USB 3.x」却只跑到 480 Mbps 时才提示
		local uver = tonumber(info.usbrev or "")
		if uver and uver >= 3.0 and us < 5000 then
			local hint
			if info.usb3port == "1" then
				hint = T("(USB 3.x device at 480 Mbps — use a USB 3.0 port and cable)",
					"（设备支持 USB 3.x，当前只跑 480 Mbps：插 USB 3.0 口并换线可提速）")
			else
				hint = T("(USB 3.x device, but this board has no USB 3.0 port)",
					"（设备支持 USB 3.x，但本机没有 USB 3.0 口）")
			end
			usb_rate_s = usb_rate_s .. " <span style=\"opacity:.6\">" .. hint .. "</span>"
		end
	end

	local link_ok = (info.carrier == "1")

	local rows = {
		{ group = T("USB device", "USB 设备") },
		{ T("Interface", "网卡"), esc(dev) },
		{ T("Driver", "驱动"), esc(info.drv ~= "" and info.drv or "-") },
		{ T("Model", "型号"), esc(info.prod ~= "" and info.prod or "-") },
		{ T("Vendor", "厂商"), esc(info.vend ~= "" and info.vend or "-") },
		{ "VID:PID", esc(pair(info.vid, info.pid)) },
		{ T("Serial", "序列号"), esc(info.serial ~= "" and info.serial or "-") },
		{ T("USB port", "USB 端口"), esc(info.port ~= "" and info.port or "-") },
		{ T("USB spec", "USB 规格"), esc(info.usbrev ~= "" and info.usbrev or "-") },
		{ T("Link speed", "链路速率"), usb_rate_s },
		{ T("USB 3.0 bus", "USB 3.0 总线"), (info.usb3port ~= "1")
			and T("not present on this board", "本机没有 3.0 总线")
			or ((info.usb3off == "1")
				and pill(T("off — USB2 only, no 2.4G interference", "已关闭（只跑 USB2，无 2.4G 干扰）"), "warn")
				or pill(T("on — 5 Gbps available", "已开启（可用 5 Gbps）"), "ok")) },
		{ T("MAC", "MAC"), esc(info.mac ~= "" and info.mac or "-") },
		{ "MTU", esc(info.mtu ~= "" and info.mtu or "-") },
		{ T("Selection", "选择方式"), (info.mode == "auto")
			and T("auto (detected)", "自动探测") or T("manual", "手动指定") },
		{ T("Link state", "链路状态"), pill((link_ok and T("link up", "已连通") or T("no link", "未连通"))
			.. " · " .. esc(info.state ~= "" and info.state or "-"), link_ok and "ok" or "bad") },

		{ group = T("Network", "网络状态") },
		{ T("IPv4", "IPv4"), esc(info.v4 ~= "" and info.v4 or T("(waiting for DHCP)", "（等待 DHCP）")) },
		{ T("IPv4 gw", "IPv4 网关"), esc(info.gw4 ~= "" and info.gw4 or "-") },
		{ T("IPv6", "IPv6"), esc(info.v6 ~= "" and info.v6 or T("(none)", "（无）")) },
		{ T("IPv6 gw", "IPv6 网关"), esc(info.gw6 ~= "" and info.gw6 or "-") },
		{ T("Uptime", "运行时长"), esc(uptime_s) },
		{ T("Route metric", "路由 metric"), esc(info.metric ~= "" and info.metric or "0") },
		{ T("IPv6 relay", "IPv6 中继"), (info.ra == "relay") and T("on", "已开启") or T("off", "关闭") },
		{ T("Firewall zone", "防火墙 wan 区"), esc(info.zone ~= "" and info.zone or "-") },
		{ T("AP mode", "AP 模式"), (info.ap == "on") and T("on", "已开启") or T("off", "关闭") },
		{ T("wwan state", "wwan 状态"), pill((info.wwan == "up") and T("up", "已上线")
			or T("down", "未上线"), (info.wwan == "up") and "ok" or "bad") },
	}

	return card(rows)
end

s = m:section(NamedSection, "usb", "usb", T("Settings", "设置"))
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

o = s:option(Flag, "usb3_off", T("Turn off USB 3.0 (reduce 2.4G interference)",
	"关闭 USB 3.0 超速链路（降低 2.4G 干扰）"))
o.default = 0
o.rmempty = false
o.description = T("Unbinds the SuperSpeed root hub, so USB 3.x devices fall back to USB 2.0 "
	.. "high-speed (480 Mbps). Only 5 Gbps links cause the broadband noise that hurts 2.4 GHz WiFi. "
	.. "A USB 2.0 device (like most tethering dongles) is unaffected either way. "
	.. "After switching, re-plug the USB device once.",
	"解绑 USB3 超速根集线器，USB 3.x 设备只能以 USB2 高速（480 Mbps）枚举。"
	.. "只有 5 Gbps 链路才会产生干扰 2.4G 无线的宽带噪声；本身就是 USB2.0 的设备（多数随身 WiFi）不受影响。"
	.. "切换后需重新插拔一次 USB 设备。")

o = s:option(Flag, "usb3_prefer", T("Prefer the fastest link (multiple NICs)",
	"多网卡时优先最快链路"))
o.default = 1
o.rmempty = false
o.description = T("Only decides which NIC to use when several USB NICs are plugged in "
	.. "(the 5 Gbps one wins). It does NOT change any link speed. A single NIC is unaffected.",
	"只在同时插了多块 USB 网卡时决定用哪块（5 Gbps 的优先），不会改变任何链路的速率；"
	.. "只插一块时无任何影响。")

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
