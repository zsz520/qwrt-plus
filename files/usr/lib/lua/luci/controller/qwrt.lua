module("luci.controller.qwrt", package.seeall)

local function lang_now()
	-- index() 早于 i18n.setlanguage 执行，此时以上来源可能都为空，补一个请求头兜底
	local l = luci.i18n and luci.i18n.context and luci.i18n.context.lang
	if not l or l == "" then
		l = _G.L and _G.L.dispatcher and _G.L.dispatcher.lang
	end
	if not l or l == "" then
		local h = luci.http.getenv("HTTP_ACCEPT_LANGUAGE") or ""
		l = h:match("^([A-Za-z][A-Za-z])") or "en"
	end
	return (l or "en"):gsub("_", "-")
end

local function T(en, cn)
	return lang_now():match("^zh") and cn or en
end

function index()
	if not nixio.fs.access("/etc/config/qwrt-plus") then
		return
	end

	-- 所有功能统一挂在「系统 → QWRT 增强」
	entry({"admin", "system", "qwrt"}, firstchild(), T("QWRT Plus", "QWRT 增强"), 95).dependent = false

	entry({"admin", "system", "qwrt", "usb"}, cbi("qwrt/usb"),
		T("USB Tethering", "USB 网络共享"), 10)
	entry({"admin", "system", "qwrt", "wifi"}, cbi("qwrt/wifi"),
		T("WiFi Quick Setup", "WiFi 快捷设置"), 20)
	entry({"admin", "system", "qwrt", "v6"}, cbi("qwrt/v6"),
		T("IPv6 Relay", "IPv6 中继"), 25)
	entry({"admin", "system", "qwrt", "ap"}, cbi("qwrt/ap"),
		T("One-click AP", "一键 AP 模式"), 30)
	entry({"admin", "system", "qwrt", "led"}, cbi("qwrt/led"),
		T("LED", "LED 配置"), 40)
end
