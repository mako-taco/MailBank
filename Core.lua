-- Mail Bank: what is in every character's mailbox.
--
-- The game only exposes the inbox of the character standing at a mailbox, so
-- each visit is saved to MailBankDB. Mail sent (or returned) to one of your own
-- characters is added to that character's record straight away, and mail that
-- runs out of time is moved back to its sender like the server does.
--
-- MailBankDB.chars[guid] = { name, class, mode, scanned, shown, total, mails = {
--   { sender, subject, expires, del, cod, gm, sent, items = { { key, id, link, name, q, n } } } } }
--   del:  the mail is deleted when it expires (otherwise it returns to sender)
--   sent: recorded by us and not yet seen in that character's inbox

local _, ns = ...

local DAY = 86400
local MAIL_DAYS, COD_DAYS = 30, 3
local TRANSIT = 65 * 60 -- item mail can take up to an hour to arrive
local WARN_DAYS = 3
local MAX_SLOTS = ATTACHMENTS_MAX_RECEIVE or 16

ns.open = false -- standing at a mailbox

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffMail Bank:|r " .. msg)
end

function ns.Changed()
	if ns.OnChanged then ns.OnChanged() end
end

---------------------------------------------------------------------------
-- Items and characters
---------------------------------------------------------------------------
-- Same key = same item for stacking purposes. Links also carry a unique ID and
-- the viewer's level, which differ between identical items, so those are left out.
function ns.ItemKey(id, link)
	local str = link and link:match("item:([%-%d:]+)")
	if not str then return tostring(id) end
	local f = { strsplit(":", str) }
	local key = f[1]
	local function add(tag, v)
		if v and v ~= "" and v ~= "0" then key = key .. tag .. v end
	end
	add("e", f[2])
	for i = 3, 6 do add("g", f[i]) end
	add("s", f[7])
	for i = 14, 13 + (tonumber(f[13]) or 0) do add("b", f[i]) end
	return key
end

local function MakeItem(name, id, count, quality, link)
	if link then
		id = id or tonumber(link:match("item:(%d+)"))
		name = name or link:match("%[(.-)%]")
	end
	if not id then return nil end
	if not quality or quality < 0 then
		quality = select(3, C_Item.GetItemInfo(link or id))
	end
	return { key = ns.ItemKey(id, link), id = id, link = link, name = name, q = quality or 1, n = count or 1 }
end

local function BaseName(name)
	return name and (name:match("^[^%-]+") or name):lower()
end

local function GameMode()
	local get = C_GameRules and C_GameRules.GetCurrentGameModeRecordID
	return get and get() or nil
end

-- One of your characters by name; nil when unknown or ambiguous.
function ns.FindChar(name, mode)
	local want, found, foundGuid = BaseName(name), nil, nil
	if not want then return nil end
	for guid, c in pairs(ns.db.chars) do
		if BaseName(c.name) == want and (not mode or not c.mode or c.mode == mode) then
			if found then return nil end
			found, foundGuid = c, guid
		end
	end
	return found, foundGuid
end

---------------------------------------------------------------------------
-- Reading the inbox
---------------------------------------------------------------------------
-- fn(mailIndex, slot, item, daysLeft) for every attachment that can be taken
-- without paying or opening the mail by hand. Reads the live inbox.
function ns.EachTakeable(fn)
	for i = 1, (GetInboxNumItems()) do
		local _, _, _, _, _, cod, daysLeft, itemCount, _, _, _, _, isGM = GetInboxHeaderInfo(i)
		if itemCount and itemCount > 0 and (cod or 0) == 0 and not isGM then
			for slot = 1, MAX_SLOTS do
				if HasInboxItem(i, slot) then
					local name, id, _, count, quality = GetInboxItem(i, slot)
					local item = MakeItem(name, id, count, quality, GetInboxItemLink(i, slot))
					if item then fn(i, slot, item, daysLeft or 0) end
				end
			end
		end
	end
end

local function Signature(mail)
	local parts = {}
	for i, it in ipairs(mail.items) do parts[i] = it.id .. "x" .. it.n end
	table.sort(parts)
	return (BaseName(mail.sender) or "") .. "|" .. table.concat(parts, ",")
end

local sawMail = false  -- the inbox has had mail in it since the mailbox was opened
local retry = false    -- a rescan is already scheduled
local retries = 0      -- rescans spent waiting for item data at this mailbox
local MAX_RETRIES = 40
ns.inbox = {}          -- mail index -> record, as of the last scan

local function RescanSoon(delay)
	if retry then return end
	retry = true
	C_Timer.After(delay, function()
		retry = false
		if ns.open then ns.Scan(true) end
	end)
end

function ns.Scan(settled)
	local me = ns.me
	if not me then return end
	local shown, total = GetInboxNumItems()
	total = math.max(total or shown, shown)

	-- An empty inbox may just mean the server hasn't answered yet. Don't throw
	-- away the saved record until it has stayed empty for a moment.
	if shown > 0 then
		sawMail = true
	elseif not sawMail and not settled and #me.mails > 0 then
		RescanSoon(2)
		return
	end

	local now = time()
	local mails, incomplete = {}, false
	wipe(ns.inbox)
	for i = 1, shown do
		local _, _, sender, subject, _, cod, daysLeft, itemCount, _, _, _, _, isGM = GetInboxHeaderInfo(i)
		if itemCount and itemCount > 0 then
			local mail = {
				sender = sender, subject = subject,
				expires = now + math.floor((daysLeft or 0) * DAY),
				del = InboxItemCanDelete(i) and true or nil,
				cod = (cod or 0) > 0 and cod or nil,
				gm = isGM and true or nil,
				items = {},
			}
			for slot = 1, MAX_SLOTS do
				if HasInboxItem(i, slot) then
					local name, id, _, count, quality = GetInboxItem(i, slot)
					local link = GetInboxItemLink(i, slot)
					local item = MakeItem(name, id, count, quality, link)
					if item then mail.items[#mail.items + 1] = item end
					if not (item and name and link) then incomplete = true end
				end
			end
			-- The header can arrive before the attachments do.
			if #mail.items < itemCount then incomplete = true end
			ns.inbox[i] = mail
			mails[#mails + 1] = mail
		end
	end

	-- Keep mail we know was sent here but that hasn't shown up yet.
	local seen = {}
	for _, mail in ipairs(mails) do
		local s = Signature(mail)
		seen[s] = (seen[s] or 0) + 1
	end
	for _, mail in ipairs(me.mails) do
		if mail.sent then
			local s = Signature(mail)
			if (seen[s] or 0) > 0 then
				seen[s] = seen[s] - 1
			elseif now - mail.sent < TRANSIT or total > shown then
				mails[#mails + 1] = mail
			end
		end
	end

	me.mails, me.shown, me.total, me.scanned = mails, shown, total, now
	if incomplete and retries < MAX_RETRIES then -- item data still loading
		retries = retries + 1
		RescanSoon(0.5)
	end
	ns.Changed()
end

-- What the game itself reports for mails matching some text, next to what we
-- recorded. Everything is also kept in MailBankDB.debug for a closer look.
function ns.Debug(text)
	text = text:lower()
	local shown, total = GetInboxNumItems()
	ns.Print(("The game has loaded %d of %d mails; %d with items are recorded."):format(shown, total or shown, #ns.me.mails))
	local dump, matches = { shown = shown, total = total, search = text }, 0
	for i = 1, shown do
		local _, _, sender, subject, _, cod, daysLeft, itemCount = GetInboxHeaderInfo(i)
		local entry = { sender = sender, subject = subject, cod = cod, days = daysLeft, count = itemCount, slots = {} }
		local hit = text ~= "" and (subject or ""):lower():find(text, 1, true)
		local slots = {}
		for slot = 1, MAX_SLOTS do
			local name, id, _, count, quality = GetInboxItem(i, slot)
			local has, link = HasInboxItem(i, slot), GetInboxItemLink(i, slot)
			if has or name or id or link then
				entry.slots[slot] = { has = has, name = name, id = id, n = count, q = quality, link = link }
				slots[#slots + 1] = ("%d:%s x%s%s"):format(slot, tostring(name or id), tostring(count), has and "" or " (not ready)")
				if text ~= "" and (name or ""):lower():find(text, 1, true) then hit = true end
			end
		end
		dump[i] = entry
		if hit then
			matches = matches + 1
			if matches <= 10 then
				ns.Print(("mail %d \"%s\": game says %s item(s), readable: %s; recorded: %d"):format(i, tostring(subject),
					tostring(itemCount), #slots > 0 and table.concat(slots, ", ") or "none", ns.inbox[i] and #ns.inbox[i].items or 0))
			end
		end
	end
	if text ~= "" then ns.Print(("%d loaded mail(s) match \"%s\"; the window lists %d item(s) for it."):format(matches, text, #ns.Collect(nil, text))) end
	ns.db.debug = dump
end

---------------------------------------------------------------------------
-- Mail that leaves for another of your characters
---------------------------------------------------------------------------
local function Deliver(char, sender, subject, items, days, extra)
	local now = extra and extra.sent or time()
	char.mails[#char.mails + 1] = {
		sender = sender, subject = subject, items = items, sent = now,
		expires = now + days * DAY, del = extra and extra.del, cod = extra and extra.cod,
	}
end

local outbox -- the mail being sent, until the server confirms it

hooksecurefunc("SendMail", function(to, subject)
	outbox = nil
	local char = ns.me and ns.FindChar(to, ns.me.mode)
	if not char or char == ns.me then return end
	local items = {}
	for slot = 1, ATTACHMENTS_MAX_SEND or 12 do
		if HasSendMailItem(slot) then
			local name, id, _, count, quality = GetSendMailItem(slot)
			items[#items + 1] = MakeItem(name, id, count, quality, GetSendMailItemLink(slot))
		end
	end
	if #items == 0 then return end
	local cod = GetSendMailCOD and GetSendMailCOD() or 0
	outbox = { char = char, subject = subject, items = items, cod = cod > 0 and cod or nil }
end)

hooksecurefunc("ReturnInboxItem", function(index)
	local mail = ns.me and ns.inbox[index]
	local char = mail and ns.FindChar(mail.sender, ns.me.mode)
	if char and char ~= ns.me then
		Deliver(char, ns.me.name, mail.subject, mail.items, MAIL_DAYS, { del = true })
		ns.Changed()
	end
end)

-- Expired mail goes back to its sender once, and is deleted the second time.
function ns.Rollover()
	local now = time()
	for _ = 1, 2 do -- a returned mail may itself have expired since
		for _, c in pairs(ns.db.chars) do
			for i = #c.mails, 1, -1 do
				local mail = c.mails[i]
				if mail.expires <= now then
					table.remove(c.mails, i)
					local to = not mail.del and ns.FindChar(mail.sender, c.mode)
					if to and to ~= c and (to.scanned or 0) < mail.expires then
						Deliver(to, c.name, mail.subject, mail.items, MAIL_DAYS, { del = true, sent = mail.expires })
					end
				end
			end
		end
	end
end

local function WarnExpiring()
	local limit = time() + WARN_DAYS * DAY
	for _, c in pairs(ns.db.chars) do
		local back, gone = 0, 0
		for _, mail in ipairs(c.mails) do
			if mail.expires < limit then
				if mail.del then gone = gone + 1 else back = back + 1 end
			end
		end
		if gone > 0 then
			ns.Print(("|cffff4040%s has %d mail(s) with items that will be DELETED within %d days.|r"):format(c.name, gone, WARN_DAYS))
		end
		if back > 0 then
			ns.Print(("%s has %d mail(s) with items that return to sender within %d days."):format(c.name, back, WARN_DAYS))
		end
	end
end

---------------------------------------------------------------------------
-- Searching
---------------------------------------------------------------------------
local haystacks = {}
local function Haystack(it)
	local h = haystacks[it.key]
	if not h then
		local _, itemType, subType, equipLoc = C_Item.GetItemInfoInstant(it.id)
		local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
		h = table.concat({ it.name or "", itemType or "", subType or "",
			type(slot) == "string" and slot or "", _G["ITEM_QUALITY" .. it.q .. "_DESC"] or "" }, " "):lower()
		if it.name then haystacks[it.key] = h end
	end
	return h
end

-- One row per distinct item. scope: a character's guid, or nil for everyone.
-- Every word of the search must match the name, type, slot or quality.
function ns.Collect(scope, text)
	local terms, rows, byKey = {}, {}, {}
	for word in (text or ""):lower():gmatch("%S+") do terms[#terms + 1] = word end

	for guid, c in pairs(ns.db.chars) do
		if not scope or scope == guid then
			for _, mail in ipairs(c.mails) do
				local takeable = ns.open and c == ns.me and not (mail.cod or mail.gm or mail.sent)
				for _, it in ipairs(mail.items) do
					local row = byKey[it.key]
					if row == nil then
						row = { key = it.key, id = it.id, link = it.link, name = it.name or ("item " .. it.id), q = it.q,
							total = 0, stacks = 0, here = 0, hereStacks = 0, where = {} }
						local h = Haystack(it)
						for _, word in ipairs(terms) do
							if not h:find(word, 1, true) then row = false break end
						end
						byKey[it.key] = row
						if row then rows[#rows + 1] = row end
					end
					if row then
						row.total, row.stacks = row.total + it.n, row.stacks + 1
						if takeable then row.here, row.hereStacks = row.here + it.n, row.hereStacks + 1 end
						if not row.expires or mail.expires < row.expires then row.expires, row.del = mail.expires, mail.del end
						local w = row.where[guid]
						if not w then w = { n = 0 } row.where[guid] = w end
						w.n = w.n + it.n
						if mail.sent then w.transit = (w.transit or 0) + it.n end
						if mail.cod then w.cod = (w.cod or 0) + it.n end
						if not w.expires or mail.expires < w.expires then w.expires, w.del = mail.expires, mail.del end
					end
				end
			end
		end
	end
	return rows
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("MAIL_SHOW")
f:RegisterEvent("MAIL_CLOSED")
f:RegisterEvent("MAIL_INBOX_UPDATE")
f:RegisterEvent("MAIL_SEND_SUCCESS")
f:RegisterEvent("MAIL_FAILED")
f:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_LOGIN" then
		MailBankDB = MailBankDB or {}
		ns.db = MailBankDB
		ns.db.chars = ns.db.chars or {}
		ns.db.opts = ns.db.opts or { sort = "name", asc = true }
		ns.guid = UnitGUID("player")
		local me = ns.db.chars[ns.guid] or { mails = {} }
		ns.db.chars[ns.guid] = me
		me.name = UnitName("player")
		me.class = select(2, UnitClass("player"))
		me.mode = GameMode() or me.mode
		ns.me = me
		ns.Rollover()
		C_Timer.After(5, WarnExpiring)
	elseif event == "MAIL_SHOW" then
		ns.open, sawMail, retries = true, false, 0
		ns.me.mode = GameMode() or ns.me.mode
		ns.Rollover()
		if ns.OnMailbox then ns.OnMailbox(true) end
		if GetInboxNumItems() > 0 then ns.Scan() end
		ns.Changed()
	elseif event == "MAIL_CLOSED" then
		if not ns.open then return end
		ns.open = false
		ns.StopWithdraw()
		if ns.OnMailbox then ns.OnMailbox(false) end
		ns.Changed()
	elseif event == "MAIL_INBOX_UPDATE" then
		if ns.open then ns.Scan() end
	elseif event == "MAIL_SEND_SUCCESS" then
		if outbox then
			Deliver(outbox.char, ns.me.name, outbox.subject, outbox.items, outbox.cod and COD_DAYS or MAIL_DAYS, { cod = outbox.cod })
			outbox = nil
			ns.Changed()
		end
	elseif event == "MAIL_FAILED" then
		outbox = nil
	end
end)
