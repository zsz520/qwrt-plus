module("luci.controller.qwrt", package.seeall)

local function lang_now()
	-- index() 早于 i18n.setlanguage 执行，优先取 dispatcher 原始语言
	local l = _G.L and _G.L.dispatcher and _G.L.dispatcher.lang
	if not l then
		l = luci.i18n and luci.i18n.context and luci.i18n.context.lang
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

	entry({"admin", "network", "qwrt"}, firstchild(), T("QWRT Plus", "QWRT 增强"), 60).dependent = false

	entry({"admin", "network", "qwrt", "usb"}, cbi("qwrt/usb"),
		T("USB Tethering", "USB 网络共享"), 10)
	entry({"admin", "network", "qwrt", "wifi"}, cbi("qwrt/wifi"),
		T("WiFi Quick Setup", "WiFi 快捷设置"), 20)
end
