-- qwrt/ui.lua - QWRT 增强 · 三个页面共用的排版工具
-- 目标：状态卡片、字段行、标签、提示、代码块在三页里完全一致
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

-- 颜色都取中间调，浅色/深色主题下都能读
local KIND = {
	ok    = "#2fa84f",
	bad   = "#e05252",
	warn  = "#cf8a00",
	muted = nil,
}

-- 状态徽标
function M.pill(text, kind)
	local c = KIND[kind or "muted"]
	local style = "display:inline-block;padding:0 8px;border-radius:9px;font-size:86%;"
		.. "font-weight:500;line-height:1.75;background:rgba(128,128,128,.16);white-space:nowrap"
	if c then
		style = style .. ";color:" .. c
	end
	return "<span style=\"" .. style .. "\">" .. text .. "</span>"
end

-- 一行 标签 + 值
function M.row(k, v)
	return "<div style=\"display:flex;gap:10px;padding:1px 0;line-height:1.6\">"
		.. "<span style=\"flex:0 0 104px;opacity:.6;white-space:nowrap\">" .. k .. "</span>"
		.. "<span style=\"flex:1 1 auto;min-width:0;word-break:break-all\">" .. v .. "</span></div>"
end

-- 状态卡片：title 可带右侧徽标，rows = { {标签, 值}, ... }
function M.card(title, rows, badge)
	local head = "<div style=\"display:flex;align-items:center;gap:8px;font-size:94%;font-weight:600;"
		.. "opacity:.85;margin:0 0 5px;padding-bottom:4px;"
		.. "border-bottom:1px solid rgba(128,128,128,.28)\"><span>" .. title .. "</span>"
	if badge and badge ~= "" then
		head = head .. "<span style=\"margin-left:auto\">" .. badge .. "</span>"
	end
	head = head .. "</div>"

	local body = ""
	for _, r in ipairs(rows or {}) do
		body = body .. M.row(r[1], r[2])
	end

	return "<div style=\"margin:0 0 14px\">" .. head
		.. "<div style=\"display:grid;grid-template-columns:repeat(auto-fit,minmax(min(400px,100%),1fr));"
		.. "column-gap:28px\">" .. body .. "</div></div>"
end

-- 卡片之间的纯文字提示
function M.note(text)
	return "<div style=\"opacity:.62;font-size:92%;line-height:1.55;margin:0 0 12px\">" .. text .. "</div>"
end

-- 等宽预览块
function M.pre(text)
	return "<pre style=\"margin:0;padding:8px 10px;border-radius:6px;background:rgba(128,128,128,.10);"
		.. "font-size:90%;line-height:1.55;white-space:pre-wrap;word-break:break-all;"
		.. "overflow-x:auto\">" .. M.esc(text) .. "</pre>"
end

return M
