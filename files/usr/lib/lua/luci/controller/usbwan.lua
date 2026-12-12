module("luci.controller.usbwan", package.seeall)

function index()
	if not nixio.fs.access("/etc/config/usbwan") then
		return
	end
	entry({"admin", "network", "usbwan"}, cbi("usbwan"), _("USB Sharing (IPv6)"), 61).dependent = true
end
