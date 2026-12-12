module("luci.controller.usbwan", package.seeall)

local function lang_now()
	-- index() 早于 i18n.setlanguage 执行，优先取 dispatcher 原始语言
	local l = _G.L and _G.L.dispatcher and _G.L.dispatcher.lang
	if not l then
		l = luci.i18n and luci.i18n.context and luci.i18n.context.lang
	end
	return (l or "en"):gsub("_", "-")
end

function index()
	if not nixio.fs.access("/etc/config/usbwan") then
		return
	end

	local title = lang_now():match("^zh") and "USB 共享（IPv6）" or "USB Sharing (IPv6)"

	entry({"admin", "network", "usbwan"}, cbi("usbwan"), title, 61).dependent = true
end
