-- Mail Bank: the item list. At a mailbox it is a tab on the mail window; anywhere
-- else /mailbank shows it in a window of its own.

local _, ns = ...

local WIDTH, HEIGHT, ROW_H = 600, 500, 26
local COL = { name = 32, count = 270, where = 365, expires = 485 }
local COL_W = { name = 235, count = 80, where = 112, expires = 70 }

local panel, dirty -- panel: the list and its controls, moved between the two hosts below

---------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------
local function CharText(guid)
	local c = ns.db.chars[guid]
	local color = c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
	return color and color.WrapTextInColorCode and color:WrapTextInColorCode(c.name) or c.name
end

local function QualityText(row)
	local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[row.q]
	return color and color.hex and (color.hex .. row.name .. "|r") or row.name
end

local function TimeText(expires, del)
	local left = expires - time()
	local s
	if left <= 0 then s = "expired"
	elseif left < 3600 then s = "<1h"
	elseif left < 86400 then s = math.floor(left / 3600) .. "h"
	else s = math.floor(left / 86400) .. "d" end
	local color = left < 3 * 86400 and (del and "ffff4040" or "ffffa040") or "ffb0b0b0"
	return "|c" .. color .. s .. "|r"
end

-- This character first, then by amount.
local function SortedWhere(row)
	local list = {}
	for guid in pairs(row.where) do list[#list + 1] = guid end
	table.sort(list, function(a, b)
		if (a == ns.guid) ~= (b == ns.guid) then return a == ns.guid end
		if row.where[a].n ~= row.where[b].n then return row.where[a].n > row.where[b].n end
		return a < b
	end)
	return list
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function ShowTip(self)
	local row = self.row
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	if row.link then GameTooltip:SetHyperlink(row.link) else GameTooltip:SetText(row.name) end
	GameTooltip:AddLine(" ")
	for _, guid in ipairs(SortedWhere(row)) do
		local w = row.where[guid]
		local note = ""
		if w.transit then note = note .. (" |cff66ccff(%d just sent)|r"):format(w.transit) end
		if w.cod then note = note .. (" |cffffa040(%d C.O.D.)|r"):format(w.cod) end
		GameTooltip:AddDoubleLine(CharText(guid) .. note,
			("%d  |cff888888%s in|r %s"):format(w.n, w.del and "deleted" or "returns", TimeText(w.expires, w.del)), 1, 1, 1, 1, 1, 1)
	end
	if row.hereStacks > 0 then
		GameTooltip:AddLine("Click: withdraw one stack", 0.4, 1, 0.4)
		GameTooltip:AddLine(("Right-click: withdraw all here (%d)"):format(row.here), 0.4, 1, 0.4)
	elseif not ns.open then
		GameTooltip:AddLine("Open a mailbox to withdraw.", 0.6, 0.6, 0.6)
	elseif row.where[ns.guid] then
		GameTooltip:AddLine("Not available to withdraw here yet.", 0.6, 0.6, 0.6)
	else
		GameTooltip:AddLine("In another character's mailbox.", 0.6, 0.6, 0.6)
	end
	GameTooltip:Show()
end

local function OnRowClick(self, button)
	local row = self.row
	if IsModifiedClick() and row.link then
		HandleModifiedItemClick(row.link)
	elseif row.hereStacks > 0 then
		ns.Withdraw(row, button ~= "RightButton" and 1 or nil)
	end
end

local function BuildRow(b)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(ROW_H - 4, ROW_H - 4)
	b.icon:SetPoint("LEFT", 4, 0)
	for key, x in pairs(COL) do
		local fs = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", x, 0)
		fs:SetWidth(COL_W[key])
		fs:SetWordWrap(false)
		fs:SetJustifyH(key == "count" and "RIGHT" or "LEFT")
		b[key] = fs
	end
	b:SetScript("OnEnter", ShowTip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", OnRowClick)
	b.built = true
	ns.SkinRow(b)
end

local function InitRow(b, row)
	if not b.built then BuildRow(b) end
	b.row = row
	b.icon:SetTexture(C_Item.GetItemIconByID(row.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
	b.name:SetText(QualityText(row))
	if row.here > 0 and row.here < row.total then
		b.count:SetText(("|cff40ff40%d|r / %d"):format(row.here, row.total))
	else
		b.count:SetText(row.total)
	end
	local where = SortedWhere(row)
	b.where:SetText(CharText(where[1]) .. (#where > 1 and (" +" .. #where - 1) or ""))
	b.expires:SetText(TimeText(row.expires, row.del))
	b:SetAlpha((ns.open and row.hereStacks == 0) and 0.55 or 1)
	if GameTooltip:IsOwned(b) then ShowTip(b) end
end

---------------------------------------------------------------------------
-- Contents
---------------------------------------------------------------------------
local SORTS = {
	name = function(r) return r.name:lower() end,
	count = function(r) return r.total end,
	where = function(r) return ns.db.chars[SortedWhere(r)[1]].name:lower() end,
	expires = function(r) return r.expires end,
}

local function Refresh()
	local opts = ns.db.opts
	if opts.scope and not ns.db.chars[opts.scope] then opts.scope = nil end
	local text = panel.search:GetText()
	local rows = ns.Collect(opts.scope, text)

	local value = SORTS[opts.sort] or SORTS.name
	for _, r in ipairs(rows) do r.sortValue = value(r) end
	table.sort(rows, function(a, b)
		if a.sortValue ~= b.sortValue then
			if opts.asc then return a.sortValue < b.sortValue end
			return a.sortValue > b.sortValue
		end
		if a.name ~= b.name then return a.name < b.name end
		return a.key < b.key
	end)
	panel.rows = rows
	panel.list:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)

	local stacks, here = 0, 0
	for _, r in ipairs(rows) do stacks, here = stacks + r.stacks, here + r.hereStacks end
	local searching = text:find("%S") ~= nil
	local empty = ""
	if #rows == 0 then
		local hidden = ns.open and (ns.me.total or 0) - (ns.me.shown or 0) or 0
		empty = searching and ("Nothing in the mail matches that search." .. (hidden > 0
			and ("\n\nIt may be in the %d mails the game hasn't loaded yet.\nTake some mail out of this mailbox to see them."):format(hidden) or ""))
			or "No mail recorded yet.\n\nOpen a mailbox on each character once and\ntheir items will be listed here from then on."
	end
	panel.empty:SetText(empty)

	local pending = ns.Pending()
	local status = ("%d items, %d stacks"):format(#rows, stacks)
	if pending > 0 then
		status = ("Withdrawing, %d stacks to go"):format(pending)
	elseif ns.open and ns.me.total and ns.me.total > ns.me.shown then
		status = status .. ("  |cffffa040(%d more mails load as you empty this mailbox)|r"):format(ns.me.total - ns.me.shown)
	end
	panel.status:SetText(status)

	panel.take:SetText(pending > 0 and "Stop" or searching and here > 0 and ("Withdraw results (%d)"):format(here) or "Withdraw results")
	panel.take:SetEnabled(pending > 0 or (searching and here > 0))
end

-- Several events can land in one panel; redraw once.
function ns.OnChanged()
	if not panel or not panel:IsVisible() or dirty then return end
	dirty = true
	C_Timer.After(0, function()
		dirty = false
		if panel:IsVisible() then Refresh() end
	end)
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local function Header(key, label)
	local b = CreateFrame("Button", nil, panel)
	b:SetSize(COL_W[key], 18)
	b:SetPoint("TOPLEFT", panel.area, "TOPLEFT", COL[key] + 4, -5)
	local fs = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	fs:SetAllPoints()
	fs:SetJustifyH(key == "count" and "RIGHT" or "LEFT")
	fs:SetText(label)
	b.label = fs
	panel.headers[#panel.headers + 1] = b
	b:SetScript("OnClick", function()
		local opts = ns.db.opts
		if opts.sort == key then opts.asc = not opts.asc else opts.sort, opts.asc = key, key ~= "count" end
		Refresh()
	end)
end

local function BuildPanel()
	panel = CreateFrame("Frame", nil, UIParent)
	panel:Hide()
	panel.area = CreateFrame("Frame", nil, panel) -- the host's inset, below the search row

	panel.search = CreateFrame("EditBox", nil, panel, "SearchBoxTemplate")
	panel.search:SetSize(300, 22)
	panel.search:HookScript("OnTextChanged", ns.OnChanged)

	panel.scope = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
	panel.scope:SetWidth(200)
	panel.scope:SetPoint("TOPRIGHT", -12, -30)
	panel.scope:SetupMenu(function(_, root)
		local function isSet(guid) return (ns.db.opts.scope or false) == guid end
		local function set(guid)
			ns.db.opts.scope = guid or nil
			ns.Changed()
		end
		root:CreateRadio("All characters", isSet, set, false)
		local guids = {}
		for guid in pairs(ns.db.chars) do guids[#guids + 1] = guid end
		table.sort(guids, function(a, b)
			if (a == ns.guid) ~= (b == ns.guid) then return a == ns.guid end
			return ns.db.chars[a].name < ns.db.chars[b].name
		end)
		for _, guid in ipairs(guids) do root:CreateRadio(CharText(guid), isSet, set, guid) end
	end)

	panel.headers = {}
	Header("name", "Item")
	Header("count", "Amount")
	Header("where", "Mailbox")
	Header("expires", "Expires")

	panel.list = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
	panel.list:SetPoint("TOPLEFT", panel.area, "TOPLEFT", 4, -25)
	panel.list:SetPoint("BOTTOMRIGHT", panel.area, "BOTTOMRIGHT", -22, 4)
	local bar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
	panel.bar = bar
	bar:SetPoint("TOPLEFT", panel.list, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", panel.list, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(ROW_H)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(panel.list, bar, view)

	panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	panel.empty:SetPoint("CENTER", panel.area)

	panel.status = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	panel.status:SetPoint("BOTTOMLEFT", 12, 9)

	panel.take = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.take:SetSize(160, 22)
	panel.take:SetPoint("BOTTOMRIGHT", -6, 4)
	panel.take:SetScript("OnClick", function()
		if ns.Pending() > 0 then return ns.StopWithdraw() end
		for _, row in ipairs(panel.rows) do ns.Withdraw(row) end
	end)

	ns.SkinPanel(panel)
	panel:SetScript("OnShow", function()
		ns.Rollover()
		Refresh()
	end)
end

-- Put the panel in a window. searchX: room for the window's portrait, if any.
local function Host(host, searchX)
	if not panel then BuildPanel() end
	panel:Hide()
	panel:SetParent(host)
	panel:ClearAllPoints()
	panel:SetAllPoints(host)
	panel.area:ClearAllPoints()
	panel.area:SetPoint("TOPLEFT", host, "TOPLEFT", 4, -60)
	panel.area:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -6, 26)
	panel.search:ClearAllPoints()
	panel.search:SetPoint("TOPLEFT", panel, "TOPLEFT", searchX, -31)
	panel:Show()
end

---------------------------------------------------------------------------
-- Host 1: a tab on the mail window
---------------------------------------------------------------------------
-- Blizzard's own tab state is left alone: it still thinks Inbox or Send Mail is
-- selected, and switching to either one simply shows its page again.
local tab
local size -- the mail window's normal { width, height } while our tab is open

local function PaintTabs(ours)
	if ours then
		PanelTemplates_DeselectTab(MailFrameTab1)
		PanelTemplates_DeselectTab(MailFrameTab2)
		PanelTemplates_SelectTab(tab)
	else
		PanelTemplates_DeselectTab(tab)
	end
	ns.SkinTabSelection(tab, ours)
end

local function LeaveTab()
	if not size then return end
	panel:Hide()
	MailFrame:SetSize(size[1], size[2])
	size = nil
	PaintTabs(false)
end

local function SelectTab()
	if size then return end
	size = { MailFrame:GetWidth(), MailFrame:GetHeight() }
	if MailFrame.activeSubFrame then MailFrame.activeSubFrame:Hide() end
	SetSendMailShowing(false) -- or right-clicking a bag item would attach it to a mail
	ButtonFrameTemplate_ShowButtonBar(MailFrame)
	MailFrame.Inset:SetPoint("TOPLEFT", 4, -60)
	MailFrame:SetTitle("Mail Bank")
	MailFrame:SetSize(WIDTH, HEIGHT)
	PaintTabs(true)
	Host(MailFrame, ns.MailWindowSkinned() and 16 or 64)
end

local function BuildTab()
	tab = CreateFrame("Button", "MailBankTab", MailFrame, "PanelTabButtonTemplate")
	tab:SetText("Mail Bank")
	tab:SetPoint("LEFT", MailFrameTab2, "RIGHT", ns.MailWindowSkinned() and 1 or -8, 0)
	tab:OnShow() -- fits the tab to its text
	PanelTemplates_DeselectTab(tab)
	tab:SetScript("OnClick", function()
		ns.db.opts.tab = true
		PlaySound(SOUNDKIT.IG_SPELLBOOK_OPEN)
		SelectTab()
	end)
	ns.SkinTab(tab, MailFrameTab2)

	-- Blizzard lays out Send Mail from the window's width, so go back to the
	-- normal size before its click handlers run, not after.
	local function before() LeaveTab() end
	for _, b in ipairs({ MailFrameTab1, MailFrameTab2 }) do
		b:HookScript("PreClick", function()
			ns.db.opts.tab = nil
			LeaveTab()
		end)
	end
	OpenMailReplyButton:HookScript("PreClick", before)
	hooksecurefunc("MailFrameTab_OnClick", before) -- every other way to switch
end

---------------------------------------------------------------------------
-- Host 2: its own window, away from mailboxes
---------------------------------------------------------------------------
local window

local function Place()
	local pos = ns.db.opts.pos
	window:ClearAllPoints()
	if pos then
		window:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
	else
		window:SetPoint("CENTER")
	end
end

local function BuildWindow()
	window = CreateFrame("Frame", "MailBankFrame", UIParent, "ButtonFrameTemplate")
	window:Hide()
	ButtonFrameTemplate_HidePortrait(window)
	window:SetTitle("Mail Bank")
	window:SetSize(WIDTH, HEIGHT)
	window:SetToplevel(true)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:SetClampedToScreen(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint()
		ns.db.opts.pos = { point, relPoint, x, y }
	end)
	tinsert(UISpecialFrames, "MailBankFrame") -- closes with Escape
	ns.SkinWindow(window)
end

function ns.Toggle()
	if window and window:IsShown() then
		window:Hide()
	elseif tab and MailFrame:IsShown() then
		SelectTab()
	else
		if not window then BuildWindow() end
		Place()
		Host(window, 16)
		window:Show()
	end
end

---------------------------------------------------------------------------
-- Opening and closing
---------------------------------------------------------------------------
function ns.OnMailbox(isOpen)
	if not isOpen then return LeaveTab() end
	-- The mail window opens on Inbox, possibly after this event; wait for it.
	C_Timer.After(0, function()
		if not (ns.open and MailFrame and MailFrame:IsShown()) then return end
		if not tab then BuildTab() end
		if window then window:Hide() end
		if ns.db.opts.tab then SelectTab() end -- the tab used last time
	end)
end

-- The skin can be switched on after the frames were made.
function ns.OnSkin()
	if panel then ns.SkinPanel(panel) end
	if window then ns.SkinWindow(window) end
	if tab then ns.SkinTab(tab, MailFrameTab2) end
end

function MailBank_OnAddonCompartmentClick() ns.Toggle() end

SLASH_MAILBANK1, SLASH_MAILBANK2 = "/mailbank", "/mb"
SlashCmdList.MAILBANK = function(msg)
	local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = cmd:lower()
	if cmd == "" then
		ns.Toggle()
	elseif cmd == "debug" then
		ns.Debug(arg)
	elseif cmd == "reset" then
		ns.db.opts.pos = nil
		if window then Place() end
	elseif cmd == "forget" then
		local c, guid = ns.FindChar(arg)
		if not c or c == ns.me then
			ns.Print("Usage: /mailbank forget <name of another character>")
		else
			ns.db.chars[guid] = nil
			ns.Print("Forgot " .. c.name .. ".")
			ns.Changed()
		end
	else
		ns.Print("/mailbank - open or close  |  reset - window position  |  forget <name> - remove a character")
	end
end
