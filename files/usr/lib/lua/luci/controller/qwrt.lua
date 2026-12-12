module("luci.controller.qwrt", package.seeall)

local function lang_now()
	-- index() 早于 i18n.setlanguage 执行：context 可能已有上次的语言，其次看 dispatcher
	local l = luci.i18n and luci.i18n.context and luci.i18n.context.lang
	if not l or l == "" then
		l = _G.L and _G.L.dispatcher and _G.L.dispatcher.lang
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

	-- 一键 AP 放在「系统」菜单下
	entry({"admin", "system", "qwrt-ap"}, cbi("qwrt/ap"),
		T("One-click AP", "一键 AP 模式"), 95).dependent = true
end
