-- qwrt/ui.lua - QWRT 增强 · 三个页面共用的排版工具
-- 只用 table + 行内间距，不依赖 flex/grid：
--   LuCI 各主题会对外层容器设 display，flex/grid 子项在部分主题下会被压成一行，
--   table 的列宽由内容决定，跨主题稳定。
local M = {}

local i18n = require "luci.i18n"
local lang = (i18n.context and i18n.context.lang) or "en"
M.zh = lang:match("^zh") ~= nil

function M.T(en, cn)
	return M.zh and cn or en
end

function M.esc(x)
	return (tostring(x or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

function M.sh(cmd)
	local f = io.popen(cmd .. " 2>/dev/null")
	local r = f and f:read("*a") or ""
	if f then f:close() end
	return (r:gsub("%s+$", ""))
end

-- 颜色取中间调，浅色/深色主题都能读
local KIND = {
	ok    = "#2fa84f",
	bad   = "#e05252",
	warn  = "#cf8a00",
	muted = nil,
}

function M.pill(text, kind)
	local c = KIND[kind or "muted"]
	local style = "display:inline-block;padding:0 8px;border-radius:9px;font-size:86%;"
		.. "font-weight:500;line-height:1.75;background:rgba(128,128,128,.16);white-space:nowrap"
	if c then
		style = style .. ";color:" .. c
	end
	return "<span style=\"" .. style .. "\">" .. text .. "</span>"
end

-- 状态卡片：rows = { {标签, 值}, ..., { group = "分组标题" }, ... }
-- 整个表格只用一个 <table>，分组标题做成整行，因此不会被外层容器的
-- display:flex/grid 拆成两列（这是之前两张卡片被挤到一行的原因）。
function M.card(rows, title)
	local out = ""
	if title and title ~= "" then
		out = out .. "<div style=\"font-weight:600;font-size:94%;opacity:.85;margin:0 0 4px\">"
			.. title .. "</div>"
	end

	out = out .. "<div style=\"overflow-x:auto\"><table style=\"width:auto;border-collapse:collapse;"
		.. "font-size:93%;line-height:1.65\">"

	local i = 1
	while i <= #(rows or {}) do
		local r = rows[i]
		if r.group then
			out = out .. "<tr><td colspan=\"4\" style=\"padding:10px 0 3px;font-weight:600;"
				.. "font-size:94%;opacity:.85;border-bottom:1px solid rgba(128,128,128,.28)\">"
				.. r.group .. "</td></tr>"
			i = i + 1
		else
			local a, b = r, rows[i + 1]
			if b and b.group then b = nil end
			out = out .. "<tr>"
				.. "<td style=\"padding:2px 12px 2px 0;white-space:nowrap;opacity:.62;"
				.. "vertical-align:top\">" .. a[1] .. "</td>"
				.. "<td style=\"padding:2px 32px 2px 0;word-break:break-all;"
				.. "vertical-align:top\">" .. a[2] .. "</td>"
			if b then
				out = out .. "<td style=\"padding:2px 12px 2px 0;white-space:nowrap;opacity:.62;"
					.. "vertical-align:top\">" .. b[1] .. "</td>"
					.. "<td style=\"padding:2px 0;word-break:break-all;"
					.. "vertical-align:top\">" .. b[2] .. "</td>"
			else
				out = out .. "<td></td><td></td>"
			end
			out = out .. "</tr>"
			i = i + (b and 2 or 1)
		end
	end

	return out .. "</table></div>"
end

-- 卡片上方的纯文字说明
function M.note(text)
	return "<div style=\"opacity:.62;font-size:92%;line-height:1.55;margin:0 0 8px\">" .. text .. "</div>"
end

-- 等宽预览块
function M.pre(text)
	return "<pre style=\"margin:0;padding:8px 10px;border-radius:6px;background:rgba(128,128,128,.10);"
		.. "font-size:90%;line-height:1.55;white-space:pre-wrap;word-break:break-all;"
		.. "overflow-x:auto\">" .. M.esc(text) .. "</pre>"
end

return M
