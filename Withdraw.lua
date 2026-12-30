-- Mail Bank: taking items out, one request at a time.
--
-- Mail indexes shift as mails empty, so nothing is remembered by position: each
-- step looks the item up again in the live inbox and takes the stack that is
-- closest to expiring.

local _, ns = ...

local MIN_DELAY = 0.15     -- same pace as the game's own Open All button
local NO_UPDATE_WAIT = 1.5 -- carry on without an inbox update after this long
local STUCK = 15           -- give up if the server never answers

local queue = {}   -- { key, name, left }
local inflight     -- { t, updated, failed, entry }

local runner = CreateFrame("Frame")
runner:Hide()

function ns.Pending()
	local n = inflight and 1 or 0
	for _, e in ipairs(queue) do n = n + e.left end
	return n
end

function ns.StopWithdraw(reason)
	wipe(queue)
	inflight = nil
	runner:Hide()
	if reason then ns.Print(reason) end
	ns.Changed()
end

-- stacks: how many to take; nil takes every stack in this mailbox.
function ns.Withdraw(row, stacks)
	if not ns.open or row.hereStacks == 0 then return end
	local entry
	for _, e in ipairs(queue) do
		if e.key == row.key then entry = e end
	end
	if not entry then
		entry = { key = row.key, name = row.name, left = 0 }
		queue[#queue + 1] = entry
	end
	entry.left = stacks and math.min(entry.left + stacks, row.hereStacks) or row.hereStacks
	runner:Show()
	ns.Changed()
end

-- With no free slot, a stack still fits if it can top up ones already in the bags.
local function Fits(item)
	if C_Container.CalculateTotalNumberOfFreeBagSlots() > 0 then return true end
	local max = select(8, C_Item.GetItemInfo(item.id)) or 1
	local room = 0
	for bag = 0, NUM_BAG_SLOTS or 4 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID == item.id then room = room + math.max(0, max - info.stackCount) end
		end
	end
	return room >= item.n
end

local function TakeNext()
	local best = {}
	ns.EachTakeable(function(mail, slot, item, daysLeft)
		local b = best[item.key]
		if not b or daysLeft < b.daysLeft then
			best[item.key] = { mail = mail, slot = slot, item = item, daysLeft = daysLeft }
		end
	end)
	for i = #queue, 1, -1 do
		if queue[i].left <= 0 or not best[queue[i].key] then table.remove(queue, i) end
	end
	if #queue == 0 then return ns.StopWithdraw() end
	for _, entry in ipairs(queue) do
		local b = best[entry.key]
		if Fits(b.item) then
			entry.left = entry.left - 1
			inflight = { t = 0, entry = entry }
			TakeInboxItem(b.mail, b.slot)
			return
		end
	end
	ns.StopWithdraw("Your bags are full.")
end

runner:SetScript("OnUpdate", function(_, dt)
	if inflight then
		inflight.t = inflight.t + dt
		if inflight.t > STUCK then
			return ns.StopWithdraw("The mail server stopped answering; try again in a moment.")
		end
		if inflight.t < MIN_DELAY or C_Mail.IsCommandPending() then return end
		if inflight.failed then
			ns.Print(("Couldn't take %s, skipping it."):format(inflight.entry.name))
			inflight.entry.left = 0
		elseif not inflight.updated and inflight.t < NO_UPDATE_WAIT then
			return
		end
		inflight = nil
	elseif C_Mail.IsCommandPending() then
		return
	end
	TakeNext()
end)

runner:RegisterEvent("MAIL_INBOX_UPDATE")
runner:RegisterEvent("MAIL_FAILED")
runner:SetScript("OnEvent", function(_, event)
	if not inflight then return end
	if event == "MAIL_FAILED" then inflight.failed = true else inflight.updated = true end
end)
