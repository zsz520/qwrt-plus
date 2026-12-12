local m, s

local ui = require "luci.model.cbi.qwrt.ui"
local T, esc, sh, card, pill = ui.T, ui.esc, ui.sh, ui.card, ui.pill

local uci = require "luci.model.uci".cursor()

-- 本机所有 LED（不同设备名字完全不同，所以全部自动枚举）
local leds = {}
for name in (sh("ls /sys/class/leds 2>/dev/null") .. "\n"):gmatch("([^\n]+)") do
	leds[#leds + 1] = name
end

local function led_info(name)
	local trig = sh("sed -n 's/.*\\[\\([^]]*\\)\\].*/\\1/p' /sys/class/leds/" .. name .. "/trigger 2>/dev/null")
	local bri  = sh("cat /sys/class/leds/" .. name .. "/brightness 2>/dev/null")
	return (trig ~= "" and trig or "none"), (bri ~= "" and bri or "0")
end

-- 按通配依次找本机存在的 LED（和服务端 qwrt-led 的 pick_led 规则保持一致）
local function first_match(...)
	for _, pat in ipairs({ ... }) do
		for _, n in ipairs(leds) do
			if n:match(pat) then return n end
		end
	end
	return ""
end

local function present(v)
	if v == nil or v == "" then return false end
	for _, n in ipairs(leds) do
		if n == v then return true end
	end
	return false
end

-- 各机型 LED 命名完全不同：亚瑟 red:status/green:status，Cudy TR3000 red:power/white:status
local red_guess   = first_match("red", "power")
local green_guess = first_match("green", "white", "status")

local enabled = uci:get("qwrt-plus", "led", "enabled") or "1"
local red     = uci:get("qwrt-plus", "led", "red")
local green   = uci:get("qwrt-plus", "led", "green")
-- 配置里写的灯在本机不存在（换了机型、沿用默认 conffile）→ 显示实际会用的那个
if not present(red)   then red   = red_guess   end
if not present(green) then green = green_guess end
local state   = sh("cat /var/run/qwrt-led.state 2>/dev/null")
-- 进程命令行是 /bin/sh /usr/bin/qwrt-led，pidof 匹配不到，用 ps 匹配
local running = sh("ps w 2>/dev/null | grep -q '[q]wrt-led' && echo 1")

m = Map("qwrt-plus",
	T("LED", "LED 配置"),
	T("Drive the status LEDs by connectivity: red while offline, green while online. "
		.. "LED names differ per device — everything below is auto-detected from /sys/class/leds.",
	  "按联网状态驱动状态灯：离线时亮一个灯、在线时亮另一个。灯的颜色和名字各设备不同，本机有什么就选什么，"
		.. "下面的下拉都是本机 /sys/class/leds 实时枚举出来的。"))

local st = m:section(NamedSection, "led", "led", T("Status", "当前状态"))
st.anonymous = true
st.addremove = false

local live = st:option(DummyValue, "_live", "")
live.rawhtml = true
live.cfgvalue = function()
	local rows = {
		{ group = T("Connectivity", "联网状态") },
		{ T("Daemon", "守护进程"), (running == "1")
			and pill(T("running", "运行中"), "ok") or pill(T("stopped", "未运行"), "bad") },
		{ T("Link", "链路"), (state == "online")
			and pill(T("online", "已联网"), "ok")
			or ((state == "offline")
				and pill(T("offline", "未联网"), "bad")
				or pill(T("unknown yet", "尚未判定"), "muted")) },
		{ T("Offline LED", "离线指示灯"), esc(red ~= "" and red or T("(none)", "（未指定）")) },
		{ T("Online LED", "在线指示灯"), esc(green ~= "" and green or T("(none)", "（未指定）")) },
	}

	if #leds > 0 then
		rows[#rows + 1] = { group = T("LEDs on this device", "本机 LED") }
		for _, name in ipairs(leds) do
			local trig, bri = led_info(name)
			local on = tonumber(bri) and tonumber(bri) > 0
			rows[#rows + 1] = {
				esc(name),
				"trigger <b>" .. esc(trig) .. "</b> · "
					.. (on and pill(T("on", "亮"), "ok") or pill(T("off", "灭"), "muted")),
			}
		end
	end

	return card(rows)
end

s = m:section(NamedSection, "led", "led", T("Settings", "设置"))
s.anonymous = true
s.addremove = false

local o

o = s:option(Flag, "enabled", T("Enable", "启用"))
o.default = 1
o.rmempty = false
o.description = T("Starts the qwrt-led daemon; turning it off restores the original trigger "
	.. "and brightness of every LED it touched.",
	"启动 qwrt-led 守护进程；关闭时把它动过的 LED 的 trigger 与亮度还原成进入前的样子。")

o = s:option(ListValue, "red", T("LED when offline", "未联网时点亮的灯"))
o.default = present(red) and red or (red_guess ~= "" and red_guess or "red:status")
o.rmempty = false
for _, name in ipairs(leds) do
	o:value(name, name)
end
o.description = T("Lit while there is no default route (or the ping check fails). Any colour works — red is just the usual choice.",
	"没有默认路由（或 ping 探测失败）时点亮。颜色不限，红的只是最常见的选择。")

o = s:option(ListValue, "green", T("LED when online", "已联网时点亮的灯"))
o.default = present(green) and green or (green_guess ~= "" and green_guess or "green:status")
o.rmempty = false
for _, name in ipairs(leds) do
	o:value(name, name)
end
o.description = T("Lit while the WAN is up. Pick the same LED as above if the device has only one.",
	"有默认路由且探测通过时点亮。设备只有一个灯时，两个都选它即可（灯会按状态亮灭）。")

o = s:option(Value, "others", T("Other LEDs to keep off", "其它要强制熄灭的灯"))
o.rmempty = true
o.placeholder = "blue:status"
o.description = T("Space-separated names, e.g. “blue:status”. Leave empty to leave them alone.",
	"空格分隔，例如 blue:status。留空表示不干预。")

o = s:option(ListValue, "check", T("Online check", "联网判定"))
o:value("route", T("Default route exists (fast)", "有默认路由（快）"))
o:value("ping", T("Ping a host (accurate)", "ping 探测（准）"))
o.default = "route"
o.rmempty = false

o = s:option(Value, "host", T("Ping target", "探测目标"))
o.default = "223.5.5.5"
o:depends("check", "ping")

o = s:option(Value, "interval", T("Refresh interval (s)", "刷新间隔（秒）"))
o.default = "10"
o.datatype = "uinteger"
o.description = T("Minimum 3 seconds. Every round rewrites the LEDs, so other daemons "
	.. "changing them get corrected.",
	"最小 3 秒。每轮都会重写一次 LED，别的守护进程改了也会被拉回来。")

m.on_after_commit = function()
	local c = require "luci.model.uci".cursor()
	if c:get("qwrt-plus", "led", "enabled") == "1" then
		luci.sys.call("/etc/init.d/qwrt-led restart >/dev/null 2>&1")
	else
		luci.sys.call("/etc/init.d/qwrt-led stop >/dev/null 2>&1")
	end
end

return m
