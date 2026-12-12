local m, s

local ui = require "luci.model.cbi.qwrt.ui"
local T, esc, sh, card, pill = ui.T, ui.esc, ui.sh, ui.card, ui.pill

local uci = require "luci.model.uci".cursor()

-- 加密方式：从本机固件自带的无线页面里读，不同固件/机型支持的列表不一样，不能写死。
-- 只保留家用 AP 用得上的，过滤掉企业级 EAP（wpa/wpa2/wpa3…）和不安全的 WEP。
local CRYPTO = {
	["sae-mixed"] = { "WPA2-PSK/WPA3-SAE mixed (strong)", "WPA2-PSK/WPA3-SAE 混合（强安全性）" },
	["sae"]       = { "WPA3-SAE (strong)",                "WPA3-SAE（强安全性）" },
	["psk2"]      = { "WPA2-PSK (strong)",                "WPA2-PSK（强安全性）" },
	["psk-mixed"] = { "WPA-PSK/WPA2-PSK mixed (medium)",  "WPA-PSK/WPA2-PSK 混合（中等安全性）" },
	["psk"]       = { "WPA-PSK (weak)",                   "WPA-PSK（弱安全性）" },
	["owe"]       = { "OWE (open, but encrypted)",        "OWE（开放但加密）" },
	["none"]      = { "No encryption (open)",             "无加密（开放网络）" },
}

local CRYPTO_ORDER = { "sae-mixed", "psk2", "sae", "psk-mixed", "psk", "owe", "none" }

local function crypto_modes()
	local have = {}
	local raw = sh([[grep -o "crypto_modes.push(\['[^']*'" /www/luci-static/resources/view/network/wireless.js 2>/dev/null | sed "s/.*\['//;s/'$//"]])
	for v in raw:gmatch("[^\n]+") do
		have[v] = true
	end
	-- psk+psk2 是 psk-mixed 的别名
	if have["psk+psk2"] then have["psk-mixed"] = true end

	local out = {}
	for _, v in ipairs(CRYPTO_ORDER) do
		if have[v] then out[#out + 1] = v end
	end
	-- 读不到（固件结构变了）就按常见全集给，宁多勿少
	if #out == 0 then
		out = CRYPTO_ORDER
	end
	return out
end

local modes = crypto_modes()

local radios = {}
uci:foreach("wireless", "wifi-device", function(d)
	radios[d[".name"]] = d
end)

local function band_of(dev)
	local rd = radios[dev] or {}
	local band = rd.band or ""
	if band ~= "" then
		return band
	end
	local hw = rd.hwmode or ""
	if hw:match("a$") or hw:match("ac$") then
		return "5G"
	elseif hw:match("g$") or hw:match("b$") then
		return "2.4G"
	end
	local ch = tonumber(rd.channel or "")
	if ch then
		return (ch <= 14) and "2.4G" or "5G"
	end
	return "?"
end

-- 收集 AP 模式的 SSID
local list = {}
uci:foreach("wireless", "wifi-iface", function(sec)
	if sec.mode ~= "ap" then
		return
	end
	table.insert(list, {
		name = sec[".name"],
		ssid = sec.ssid or "",
		enc  = sec.encryption or "none",
		dev  = sec.device or "",
		off  = (sec.disabled == "1"),
	})
end)

table.sort(list, function(a, b)
	local ab, bb = band_of(a.dev), band_of(b.dev)
	if ab ~= bb then
		return ab == "2.4G"
	end
	return a.name < b.name
end)

m = Map("qwrt-plus",
	T("WiFi Quick Setup", "WiFi 快捷设置"),
	T("Tick the SSIDs you want to change, then fill in a new name and/or password. "
		.. "“Merge to one name” makes all ticked SSIDs share the same name.",
	  "勾选要修改的 SSID，填新的名称和/或密码即可批量生效。"
		.. "勾上「合并为同一名称」可把勾选项统一成同一个 WiFi 名（2.4G/5G 合一）。"))

local st = m:section(NamedSection, "wifi", "wifi", T("Overview", "无线概况"))
st.anonymous = true
st.addremove = false

local ov = st:option(DummyValue, "_ov", "")
ov.rawhtml = true
ov.cfgvalue = function()
	if #list == 0 then
		return ui.note(T("No SSID in AP mode was found in /etc/config/wireless.",
			"/etc/config/wireless 里没有 AP 模式的 SSID。"))
	end

	local rows, secured = {}, 0
	for _, it in ipairs(list) do
		local open = (it.enc == "none" or it.enc == "")
		if not open then secured = secured + 1 end
		rows[#rows + 1] = {
			band_of(it.dev) .. " · " .. it.name,
			esc(it.ssid ~= "" and it.ssid or T("(no SSID)", "（未命名）")) .. " "
				.. (open and pill(T("open", "开放"), "bad") or pill(esc(it.enc), "ok"))
				.. (it.off and (" " .. pill(T("disabled", "已停用"), "muted")) or ""),
		}
	end

	table.insert(rows, 1, { group = T("Current SSIDs", "当前 SSID") .. " "
		.. pill(string.format(T("%d SSID · %d secured", "%d 个 SSID · %d 个加密"), #list, secured), "muted") })

	return card(rows)
end

s = m:section(TypedSection, "wifi", T("Pick SSIDs", "选择 SSID"),
	T("Nothing is changed for unticked SSIDs.",
	  "没勾选的 SSID 不会被改动。"))
s.anonymous = true
s.addremove = false

for _, it in ipairs(list) do
	local open = (it.enc == "none" or it.enc == "")
	local label = string.format("%s　·　%s · %s%s",
		(it.ssid ~= "") and it.ssid or T("(no SSID)", "（未命名）"),
		band_of(it.dev),
		open and T("open", "开放") or (it.enc:match("^psk") and it.enc .. T(" (secured)", "（已设密码）") or it.enc),
		it.off and T(" · disabled", " · 已停用") or "")

	local o = s:option(Flag, "sel_" .. it.name, label)
	o.default = 0
	o.rmempty = true
end

local s2 = m:section(TypedSection, "wifi", T("What to change", "修改内容"))
s2.anonymous = true
s2.addremove = false

local ssid = s2:option(Value, "ssid", T("New SSID (WiFi name)", "新的 WiFi 名称"))
ssid.rmempty = true
ssid.datatype = "maxlength(32)"
ssid.description = T("Leave empty to keep current names (unless merging).",
	"留空表示不改名；勾了「合并」时留空会把勾选项统一成第一个的名字。")

local key = s2:option(Value, "password", T("New password", "新的 WiFi 密码"))
key.password = true
key.rmempty = true
key.datatype = "minlength(8)"
key.description = T("At least 8 characters. Leave empty to keep the current password. "
	.. "Open networks are upgraded to WPA2-PSK automatically when you set one.",
	"至少 8 位；留空表示不改密码。原本是开放网络的，设了密码会自动升级成 WPA2-PSK。")

local enc = s2:option(ListValue, "enc", T("Encryption", "加密方式"))
enc:value("keep", T("keep current", "保持不变"))
for _, v in ipairs(modes) do
	enc:value(v, T(CRYPTO[v][1], CRYPTO[v][2]))
end
enc.default = "keep"
enc.rmempty = false
enc.description = T("The list is read from this firmware's own wireless page, so it only shows "
	.. "modes this device supports. Applies to every ticked SSID. WPA3 needs client devices that "
	.. "support it; “mixed” keeps old devices working. Switching to an encrypted mode reuses the "
	.. "current password, or the new one if you filled it in — at least 8 characters. "
	.. "Choosing “Open” removes the password.",
	"列表是从本机固件自带的无线页面里读出来的，只显示这台设备支持的方式，对勾选的所有 SSID 生效。"
	.. "WPA3 需要客户端支持，「混合」可兼容老设备。切到加密方式时会沿用当前密码（填了新密码就用新的），"
	.. "密码至少 8 位；选「开放」会删掉密码。")

local merge = s2:option(Flag, "merge", T("Merge to one name", "合并为同一名称"))
merge.default = 0
merge.description = T("All ticked SSIDs share one name (2.4G/5G unification).",
	"勾选项统一成同一个 WiFi 名，适合手动做 2.4G/5G 合一。")

local reapply = s2:option(Flag, "reapply", T("Reload WiFi after saving", "保存后立即重载 WiFi"))
reapply.default = 1
reapply.description = T("Runs “wifi reload”. Connected clients will reconnect.",
	"执行 wifi reload，已连接的设备会重新连接。")

m.on_after_commit = function()
	local c = require "luci.model.uci".cursor()
	local picked = {}

	for _, it in ipairs(list) do
		if c:get("qwrt-plus", "wifi", "sel_" .. it.name) == "1" then
			table.insert(picked, it.name)
		end
	end

	if #picked == 0 then
		return
	end

	local new_ssid  = c:get("qwrt-plus", "wifi", "ssid") or ""
	local new_key   = c:get("qwrt-plus", "wifi", "password") or ""
	local want_enc  = c:get("qwrt-plus", "wifi", "enc") or "keep"
	local do_merge  = (c:get("qwrt-plus", "wifi", "merge") == "1")
	local do_reload = (c:get("qwrt-plus", "wifi", "reapply") ~= "0")

	if do_merge and new_ssid == "" then
		new_ssid = c:get("wireless", picked[1], "ssid") or ""
	end

	local changed = 0
	local enc_skip = 0

	for _, sec in ipairs(picked) do
		local cur_enc = c:get("wireless", sec, "encryption") or "none"
		local cur_key = c:get("wireless", sec, "key") or ""

		if new_ssid ~= "" then
			c:set("wireless", sec, "ssid", new_ssid)
			changed = changed + 1
		end

		-- 先写密码：开放网络设密码时顺手升级成 WPA2-PSK
		if new_key ~= "" then
			c:set("wireless", sec, "key", new_key)
			if cur_enc == "none" or cur_enc == "" then
				c:set("wireless", sec, "encryption", "psk2")
				cur_enc = "psk2"
			end
			changed = changed + 1
		end

		-- 再按用户选的加密方式覆盖（以它为准）
		if want_enc ~= "keep" and want_enc ~= "" then
			if want_enc == "none" then
				c:set("wireless", sec, "encryption", "none")
				c:delete("wireless", sec, "key")
				c:delete("wireless", sec, "key_mgmt")
				changed = changed + 1
			else
				-- 沿用当前密码，或刚填的新密码；不足 8 位就不能开加密，否则客户端连不上
				local k = (new_key ~= "") and new_key or cur_key
				if #k >= 8 then
					c:set("wireless", sec, "encryption", want_enc)
					-- key_mgmt 是早期版本写进去的无效项，顺手清掉
					c:delete("wireless", sec, "key_mgmt")
					changed = changed + 1
				else
					enc_skip = enc_skip + 1
				end
			end
		end
	end

	if changed > 0 then
		c:commit("wireless")
	end

	-- 不把明文密码留在 /etc/config/qwrt-plus
	if new_key ~= "" then
		c:set("qwrt-plus", "wifi", "password", "")
		c:commit("qwrt-plus")
	end

	if do_reload then
		luci.sys.call("wifi reload >/dev/null 2>&1")
	end

	luci.sys.call("logger -t qwrt-wifi applied_" .. #picked .. "_ssid_changed_" .. changed
		.. "_enc_" .. want_enc .. "_skipped_" .. enc_skip)

	if enc_skip > 0 then
		m.message = T(
			string.format("Encryption was not changed for %d SSID(s): the password is shorter than 8 characters.", enc_skip),
			string.format("有 %d 个 SSID 的加密方式没改：密码不足 8 位。", enc_skip))
	end
end

return m
