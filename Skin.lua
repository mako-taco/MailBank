-- Mail Bank: EllesmereUI look, through its public skinning API
-- (EllesmereUI\SKINNING_API.md). Without EllesmereUI, or with its third-party
-- skins turned off, nothing here runs and the window keeps the Blizzard style.

local _, ns = ...

local S -- EllesmereUI's skinning functions, once it hands them over

function ns.SkinRow(b)
	if not S then return end
	S.SquareIcon(b.icon, b)
	for _, key in ipairs({ "name", "count", "where", "expires" }) do S.Font(b[key]) end
	local highlight = b:GetHighlightTexture()
	highlight:SetColorTexture(1, 1, 1, 0.08)
	highlight:SetBlendMode("BLEND")
end

-- The mail window has its own switch in EllesmereUI.
function ns.MailWindowSkinned()
	return S ~= nil and EllesmereUI.GetBlizzWindowStyle ~= nil and EllesmereUI.GetBlizzWindowStyle("mail") == "eui"
end

function ns.SkinTab(tab, neighbour)
	if not ns.MailWindowSkinned() then return end
	S.Tab(tab)
	tab:SetHeight(neighbour:GetHeight())
end

-- EllesmereUI draws the selected tab from Blizzard's state, which doesn't know
-- about ours; nil hands Inbox and Send Mail back to it.
function ns.SkinTabSelection(tab, ours)
	if not (S and S.SetTabSelection) then return end
	S.SetTabSelection(tab, ours)
	local others = nil
	if ours then others = false end
	S.SetTabSelection(MailFrameTab1, others)
	S.SetTabSelection(MailFrameTab2, others)
end

function ns.SkinWindow(window)
	if not S or window.skinned then return end
	window.skinned = true
	S.Shell(window, { bottomBar = 28 })
	S.FadeNineSlice(window.NineSlice)
	S.Inset(window.Inset)
	S.CloseButton(window.CloseButton)
	local title = window.TitleContainer and window.TitleContainer.TitleText
	if title then
		title:ClearAllPoints()
		title:SetPoint("CENTER", window, "TOP", 0, -12)
		S.Font(title)
	end
end

function ns.SkinPanel(panel)
	if not S or panel.skinned then return end
	panel.skinned = true
	S.EditBox(panel.search)
	S.Dropdown(panel.scope)
	S.ScrollBar(panel.bar)
	S.Button(panel.take)
	S.StateButtonLabel(panel.take)
	S.Font(panel.status)
	S.Font(panel.empty)

	-- Column headers: white labels on a dark strip.
	local strip = CreateFrame("Frame", nil, panel)
	strip:SetPoint("TOPLEFT", panel.area, "TOPLEFT", 2, -3)
	strip:SetPoint("TOPRIGHT", panel.area, "TOPRIGHT", -2, -3)
	strip:SetHeight(21)
	local fill = strip:CreateTexture(nil, "BACKGROUND")
	fill:SetAllPoints()
	fill:SetColorTexture(0.02, 0.02, 0.02, 0.5)
	for _, h in ipairs(panel.headers) do
		S.Font(h.label, 1, 1, 1)
		local hover = h:CreateTexture(nil, "HIGHLIGHT")
		hover:SetAllPoints()
		hover:SetColorTexture(1, 1, 1, 0.1)
	end

	panel.list:ForEachFrame(ns.SkinRow) -- rows made before the skin arrived
end

if EllesmereUI and EllesmereUI.RegisterSkin then
	EllesmereUI.RegisterSkin("MailBank", function(skin)
		S = skin
		if ns.OnSkin then ns.OnSkin() end
	end)
end
