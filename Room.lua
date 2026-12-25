-- The rooms: your Battle.net group channels (and in-game community channels).
--
-- Every line goes through Battle.net, so everyone in the group sees it in the game's
-- own chat and in the Battle.net app, with or without Hangout. Hangout is the window
-- around it: tabs, emotes, item links, fading, alerts.
--
-- During boss fights and in battlegrounds the game hides chat from addons and won't
-- let them post. Your chat tab keeps the conversation going; lines typed in Hangout
-- wait and go out when the fight ends, and Hangout reads what it missed from the
-- group's history then.
--
-- Saved separately from 1.x's whisper rooms (HangoutCharDB.rooms), so going back to
-- 1.2.4 finds those untouched.

local _, ns = ...

local Room = {}
ns.Room = Room

local MAX_ROOMS = 8
local HISTORY = 200       -- lines kept per room
local FETCH = 100         -- lines asked from the group's history at a time
local SAME_LINE = 120     -- a chat-tab line and a group message this close together can be the same line
local LINE_BYTES = 250    -- the game takes up to 255 per message

Room.MAX_ROOMS = MAX_ROOMS

local CLUB_GUILD = (Enum and Enum.ClubType and Enum.ClubType.Guild) or 2
local CLUB_BNET = (Enum and Enum.ClubType and Enum.ClubType.BattleNet) or 0
local STREAM_GUILD = (Enum and Enum.ClubStreamType and Enum.ClubStreamType.Guild) or 1
local STREAM_OFFICER = (Enum and Enum.ClubStreamType and Enum.ClubStreamType.Officer) or 2
local P = (Enum and Enum.ClubMemberPresence) or {}
local ONLINE = { [P.Online or 1] = true, [P.OnlineMobile or 2] = true, [P.Away or 4] = true, [P.Busy or 5] = true }
local MOBILE = P.OnlineMobile or 2

local queue = {}          -- lines typed while the game won't let us post: { id, text }
local missed = {}         -- roomId (or "*") -> lines arrived that the game hid from us
local fromChatTab = setmetatable({}, { __mode = "k" })  -- history entries the chat tab already paired with
local askedAt = {}        -- roomId -> when we last asked the game for history
local lockNoticeAt = {}
local wasLocked = false
local focused             -- { clubId, streamId } we asked the game to keep fresh

-- Helpers ---------------------------------------------------------------------------

local function secret(v)
	return issecretvalue ~= nil and issecretvalue(v) and true or false
end

-- Call a C_Club function without letting a missing or refusing API break us.
local function club(fn, ...)
	local f = C_Club and C_Club[fn]
	if type(f) ~= "function" then return nil end
	local ok, a, b = pcall(f, ...)
	if ok then return a, b end
	ns.debug("C_Club.%s: %s", fn, tostring(a))
	return nil
end

local function idFor(clubId, streamId)
	if clubId == nil or streamId == nil or secret(clubId) or secret(streamId) then return nil end
	return ("c%ss%s"):format(tostring(clubId), tostring(streamId))
end
Room.idFor = idFor

local function classFile(classID)
	if type(classID) ~= "number" or secret(classID) then return nil end
	if C_CreatureInfo and C_CreatureInfo.GetClassInfo then
		local info = C_CreatureInfo.GetClassInfo(classID)
		if info and info.classFile then return info.classFile end
	end
	if GetClassInfo then
		local _, file = GetClassInfo(classID)
		return file
	end
	return nil
end

local function store()
	local c = ns.char
	if not c then return nil end
	c.groups = c.groups or {}
	c.groupOrder = c.groupOrder or {}
	c.groupHistories = c.groupHistories or {}
	return c
end

local function rooms()
	local c = store()
	return c and c.groups or {}
end

-- Rooms and the active tab ---------------------------------------------------------

function Room.count()
	local n = 0
	for _ in pairs(rooms()) do n = n + 1 end
	return n
end

function Room.activeId()
	local c = store()
	if not c then return nil end
	if c.groupActive and c.groups[c.groupActive] then return c.groupActive end
	c.groupActive = nil
	for _, id in ipairs(c.groupOrder) do
		if c.groups[id] then
			c.groupActive = id
			break
		end
	end
	if not c.groupActive then
		for id in pairs(c.groups) do
			c.groupActive = id
			break
		end
	end
	return c.groupActive
end

function Room.get(id)
	if id then return rooms()[id] end
	local active = Room.activeId()
	return active and rooms()[active] or nil
end

-- Ask the game to keep the room in front up to date, the way the Communities window
-- does for the channel you're looking at.
local function focus(r)
	if focused and r and focused.clubId == r.clubId and focused.streamId == r.streamId then return end
	if focused then club("UnfocusStream", focused.clubId, focused.streamId) end
	focused = nil
	if r then
		club("FocusStream", r.clubId, r.streamId)
		focused = { clubId = r.clubId, streamId = r.streamId }
	end
end

function Room.setActive(id)
	local c = store()
	if not c or not c.groups[id] then return false end
	c.groupActive = id
	focus(c.groups[id])
	return true
end

function Room.ordered()
	local c = store()
	local out = {}
	if not c then return out end
	local seen = {}
	for i = #c.groupOrder, 1, -1 do
		local id = c.groupOrder[i]
		if not c.groups[id] or seen[id] then table.remove(c.groupOrder, i) else seen[id] = true end
	end
	for _, id in ipairs(c.groupOrder) do out[#out + 1] = c.groups[id] end
	for id, r in pairs(c.groups) do
		if not seen[id] then
			c.groupOrder[#c.groupOrder + 1] = id
			out[#out + 1] = r
		end
	end
	return out
end

function Room.byName(name)
	if not ns.readable(name) then return nil end
	local want = strlower(strtrim(name))
	if want == "" then return nil end
	local list = Room.ordered()
	for _, r in ipairs(list) do
		if strlower(r.name) == want then return r end
	end
	for _, r in ipairs(list) do
		if strlower(r.name):sub(1, #want) == want then return r end
	end
	return nil
end

function Room.history(id)
	local c = store()
	if not c then return {} end
	id = id or Room.activeId()
	if not id then return {} end
	c.groupHistories[id] = c.groupHistories[id] or {}
	return c.groupHistories[id]
end

local function roomFor(clubId, streamId)
	local id = idFor(clubId, streamId)
	return id and rooms()[id] or nil
end

-- The groups you're in --------------------------------------------------------------

-- Every channel of every group and community you're in (not the guild's own chat):
-- { id, clubId, streamId, name, clubName, streamName, bnet, shown }.
local lastAvailable = {}

function Room.available()
	-- During a fight the game hides the list; use what we saw last.
	if ns.lockdown() then
		for _, a in ipairs(lastAvailable) do a.shown = rooms()[a.id] ~= nil end
		return lastAvailable
	end
	local out = {}
	for _, info in ipairs(club("GetSubscribedClubs") or {}) do
		local clubType = info.clubType
		if not secret(clubType) and clubType ~= CLUB_GUILD and ns.readable(info.name) then
			local streams = {}
			for _, s in ipairs(club("GetStreams", info.clubId) or {}) do
				if ns.readable(s.name) and not secret(s.streamType)
					and s.streamType ~= STREAM_GUILD and s.streamType ~= STREAM_OFFICER then
					streams[#streams + 1] = s
				end
			end
			local short = ns.readable(info.shortName) and strtrim(info.shortName) ~= "" and info.shortName or info.name
			for i, s in ipairs(streams) do
				local id = idFor(info.clubId, s.streamId)
				if id then
					out[#out + 1] = {
						order = i,
						id = id, clubId = info.clubId, streamId = s.streamId,
						name = #streams > 1 and (short .. " - " .. s.name) or info.name,
						clubName = info.name, streamName = s.name,
						bnet = clubType == CLUB_BNET, shown = rooms()[id] ~= nil,
					}
				end
			end
		end
	end
	-- Groups by name, each group's channels in the order the group has them.
	table.sort(out, function(a, b)
		if a.clubName ~= b.clubName then return strlower(a.clubName) < strlower(b.clubName) end
		return a.order < b.order
	end)
	lastAvailable = out
	return out
end

-- Keep the names we show in step with renames, and drop channels we've left.
local function refreshNames()
	local list = Room.available()
	if #list == 0 then return false end   -- not loaded yet (or hidden in a fight): change nothing
	local byId = {}
	for _, a in ipairs(list) do byId[a.id] = a end
	local changed = false
	for id, r in pairs(rooms()) do
		local a = byId[id]
		if a then
			if r.name ~= a.name or r.bnet ~= a.bnet or r.leftAt then
				r.name, r.bnet, r.leftAt = a.name, a.bnet, nil
				changed = true
			end
		elseif not r.leftAt then
			r.leftAt = ns.now()
			changed = true
		end
	end
	return changed
end

local loadHistory   -- below

function Room.add(id, quiet)
	local c = store()
	if not c then return nil end
	if c.groups[id] then
		Room.setActive(id)
		ns.UI.roomsChanged()
		return c.groups[id]
	end
	if Room.count() >= MAX_ROOMS then
		ns.print(("You have %d tabs already. Remove one first (right-click its tab)."):format(MAX_ROOMS))
		return nil
	end
	local found
	for _, a in ipairs(Room.available()) do
		if a.id == id then found = a end
	end
	if not found then
		ns.print("That group channel isn't available right now.")
		return nil
	end
	local r = { id = id, clubId = found.clubId, streamId = found.streamId, name = found.name, bnet = found.bnet }
	c.groups[id] = r
	c.groupOrder[#c.groupOrder + 1] = id
	if not quiet then
		c.groupActive = id
		focus(r)
		ns.print(("Added %s. Lines there go through Battle.net, so everyone in the group sees them."):format(r.name))
	end
	loadHistory(r)
	ns.UI.roomsChanged()
	return r
end

-- Take a tab away. You stay in the group: this only stops showing it in Hangout.
function Room.hide(id, quiet)
	local c = store()
	local r = id and c and c.groups[id]
	if not r then return end
	c.groups[id] = nil
	c.groupHistories[id] = nil
	for i = #c.groupOrder, 1, -1 do
		if c.groupOrder[i] == id then table.remove(c.groupOrder, i) end
	end
	if c.groupActive == id then c.groupActive = nil end
	if focused and focused.clubId == r.clubId and focused.streamId == r.streamId then focus(nil) end
	if not quiet then
		ns.print(("%s is no longer a tab. You're still in the group; |cffffffff/ho add|r brings it back."):format(r.name))
	end
	Room.activeId()
	ns.UI.roomsChanged()
end
Room.leave = Room.hide

local chatNumber   -- below

-- The first time, open tabs for the group channels you already have in your chat (the
-- ones the game shows as "1. gbb - lol"). If none are, open them all, as many as fit.
-- Waits for the chat channels to load after login.
local settled = false
local function setUpOnce()
	local c = store()
	if not c or c.groupSetup or not settled then return end
	local list = Room.available()
	if #list == 0 then return end
	c.groupSetup = true
	local inChat = {}
	for _, a in ipairs(list) do
		if chatNumber(a) then inChat[#inChat + 1] = a end
	end
	for _, a in ipairs(#inChat > 0 and inChat or list) do
		if Room.count() >= MAX_ROOMS then break end
		if not c.groups[a.id] then Room.add(a.id, true) end
	end
	local active = Room.get()
	if active then focus(active) end
	if Room.count() > 0 then
		ns.print(("your Battle.net group channels are tabs now: %s."):format((function()
			local names = {}
			for _, r in ipairs(Room.ordered()) do names[#names + 1] = r.name end
			return table.concat(names, ", ")
		end)()))
	end
	ns.UI.roomsChanged()
end
Room.setUpOnce = setUpOnce

-- Members ---------------------------------------------------------------------------

local lastMembers = {}

function Room.members(id)
	local r = Room.get(id)
	local list = {}
	if not r then return list end
	-- During a fight the game hides who's who; use what we saw last.
	if ns.lockdown() then return lastMembers[r.id] or list end
	for _, memberId in ipairs(club("GetClubMembers", r.clubId) or {}) do
		local m = club("GetMemberInfo", r.clubId, memberId)
		if m and ns.readable(m.name) then
			local presence = not secret(m.presence) and m.presence or nil
			local me = m.isSelf == true
			list[#list + 1] = {
				key = strlower(m.name), name = m.name, class = classFile(m.classID), me = me,
				online = me or (presence ~= nil and ONLINE[presence] == true),
				mobile = presence == MOBILE,
			}
		end
	end
	table.sort(list, function(a, b)
		if a.online ~= b.online then return a.online end
		return a.name < b.name
	end)
	lastMembers[r.id] = list
	return list
end

function Room.onlineCount(id)
	local n = 0
	for _, m in ipairs(Room.members(id)) do
		if m.online and not m.me then n = n + 1 end
	end
	return n
end

function Room.isOnline(key, id)
	for _, m in ipairs(Room.members(id)) do
		if m.key == key then return m.online end
	end
	return false
end

-- Lines -----------------------------------------------------------------------------

local function messageKey(r, messageId)
	return ("%s/%s/%s"):format(r.id, tostring(messageId.epoch), tostring(messageId.position))
end

-- A history entry from a group message. Returns nil, true when the game hides it from
-- addons (a boss fight or battleground).
local function entryFrom(r, info)
	if type(info) ~= "table" or info.destroyed then return nil end
	if not ns.readable(info.content) then return nil, true end
	local a = info.author or {}
	local id = info.messageId or {}
	local epoch = tonumber(id.epoch) or 0
	return {
		t = math.floor(epoch / 1000000), ep = epoch, po = tonumber(id.position) or 0,
		n = ns.readable(a.name) and a.name or "?", c = classFile(a.classID),
		x = (info.content:gsub("[\r\n]+", " ")), k = id.epoch and messageKey(r, id) or nil,
		me = a.isSelf == true or nil,
	}
end

local function sortHistory(h)
	table.sort(h, function(a, b)
		local ea, eb = a.ep or (a.t or 0) * 1000000, b.ep or (b.t or 0) * 1000000
		if ea ~= eb then return ea < eb end
		return (a.po or 0) < (b.po or 0)
	end)
	while #h > HISTORY do table.remove(h, 1) end
end

local function hasKey(h, k)
	if not k then return false end
	for i = #h, 1, -1 do
		if h[i].k == k then return true end
	end
	return false
end

-- The same line can reach us twice: as a group message (with its id) and as a line in
-- the chat tab (without one). These pair the two up, oldest first, so a line said twice
-- in a row still shows twice.

-- A group message: was it shown already from the chat tab? Then give that entry its id.
local function claimChatLine(h, e)
	for _, x in ipairs(h) do
		if not x.k and x.x == e.x and math.abs((x.t or 0) - (e.t or 0)) <= SAME_LINE then
			x.k, x.ep, x.po, x.c = e.k, e.ep, e.po, x.c or e.c
			if e.me then x.me = true end
			fromChatTab[x] = true
			return true
		end
	end
	return false
end

-- A line in the chat tab: was it shown already as a group message?
local function claimGroupLine(h, text, at)
	for _, x in ipairs(h) do
		if x.k and not fromChatTab[x] and x.x == text and math.abs((x.t or 0) - at) <= SAME_LINE then
			fromChatTab[x] = true
			return true
		end
	end
	return false
end

-- A line as it arrives: into the history and the window.
local function addLive(r, e)
	local h = Room.history(r.id)
	if hasKey(h, e.k) or claimChatLine(h, e) then return end
	h[#h + 1] = e
	sortHistory(h)
	ns.UI.chat(r.id, e.n, e.c, e.x, e.t, e.me)
end

-- Lines came in that the game hid from us: say so once per fight, catch up after.
local function hidden(r)
	missed[r and r.id or "*"] = true
	local key = r and r.id or "*"
	if GetTime() - (lockNoticeAt[key] or 0) < 120 then return end
	lockNoticeAt[key] = GetTime()
	local shown = Room.get()
	if shown and (not r or r.id == shown.id) then
		ns.UI.note(shown.id, "WoW hides group chat from addons during this fight. It keeps going in your chat tab, and shows up here when the fight ends.")
	end
	ns.UI.refresh()
end

-- Merge the group's recent history into ours. `live`: count new lines as unread and
-- show them (catching up after a fight); otherwise just redraw.
local function mergeHistory(r, messages, live)
	local h = Room.history(r.id)
	local added = {}
	for _, info in ipairs(messages or {}) do
		local e = entryFrom(r, info)
		if e and e.k and not hasKey(h, e.k) and not claimChatLine(h, e) then
			h[#h + 1] = e
			added[#added + 1] = e
		end
	end
	if #added == 0 then return 0 end
	sortHistory(h)
	if live then
		for _, e in ipairs(added) do ns.UI.chat(r.id, e.n, e.c, e.x, e.t, e.me, true) end
	end
	ns.UI.historyChanged(r.id)
	return #added
end

local function emptyRange(range)
	local o, n = range.oldestMessageId, range.newestMessageId
	if not o or not n then return true end
	return n.epoch < o.epoch or (n.epoch == o.epoch and n.position < o.position)
end

-- Read the group's recent history, asking the game to fetch it if it hasn't yet. An
-- empty channel stays empty, so ask at most once a minute (and never in answer to the
-- game saying it has fetched some: that would go round in circles).
function loadHistory(r, live, noAsking)
	if not r or ns.lockdown() then return false end
	local ranges = club("GetMessageRanges", r.clubId, r.streamId)
	local last = type(ranges) == "table" and ranges[#ranges] or nil
	if not last or emptyRange(last) then
		if not noAsking and GetTime() - (askedAt[r.id] or -1000) >= 60 then
			askedAt[r.id] = GetTime()
			club("RequestMoreMessagesBefore", r.clubId, r.streamId, nil, FETCH)
		end
		return false
	end
	local messages = club("GetMessagesBefore", r.clubId, r.streamId, last.newestMessageId, FETCH)
	mergeHistory(r, messages, live)
	return true
end
Room.loadHistory = function(id, live) return loadHistory(Room.get(id), live) end

-- Incoming --------------------------------------------------------------------------

ns.on("CLUB_MESSAGE_ADDED", function(clubId, streamId, messageId)
	if secret(clubId) or secret(streamId) then return hidden(nil) end
	local r = roomFor(clubId, streamId)
	if not r then return end
	if ns.lockdown() then return hidden(r) end
	local info = club("GetMessageInfo", clubId, streamId, messageId)
	local e, isHidden = entryFrom(r, info)
	if isHidden then return hidden(r) end
	if e then addLive(r, e) end
end)

ns.on("CLUB_MESSAGE_HISTORY_RECEIVED", function(clubId, streamId)
	local r = not secret(clubId) and not secret(streamId) and roomFor(clubId, streamId) or nil
	if r then loadHistory(r, false, true) end
end)

-- The same lines also reach the normal chat when the channel is in a chat tab. If the
-- game didn't tell us about a line any other way, take it from there.
local function myAccountId()
	if not BNGetInfo then return nil end
	local ok, id = pcall(BNGetInfo)
	return ok and id or nil
end

ns.on("CHAT_MSG_COMMUNITIES_CHANNEL", function(text, sender, _, _, _, _, _, _, channelBase, _, _, _, bnSenderID)
	if not ns.readable(text) or not ns.readable(channelBase) then
		if text ~= nil and not ns.readable(text) then hidden(nil) end
		return
	end
	local clubId, streamId = channelBase:match("(%d+):(%d+)")
	local r = clubId and rooms()[("c%ss%s"):format(clubId, streamId)]
	if not r then return end
	local clean = text:gsub("[\r\n]+", " ")
	local at = ns.now()
	local me = ns.key(sender) == ns.meKey
	if not me and bnSenderID ~= nil and not secret(bnSenderID) and bnSenderID ~= 0 then
		me = bnSenderID == myAccountId()
	end
	-- Give the group message a moment to arrive with its id; it usually comes first.
	C_Timer.After(1, function()
		local h = Room.history(r.id)
		if claimGroupLine(h, clean, at) then return end
		local name = ns.readable(sender) and (Ambiguate and Ambiguate(sender, "none") or sender) or "?"
		local e = { t = at, n = name, x = clean, me = me or nil }
		h[#h + 1] = e
		sortHistory(h)
		ns.UI.chat(r.id, e.n, e.c, e.x, e.t, e.me)
	end)
end)

for _, event in ipairs({ "CLUB_MEMBER_PRESENCE_UPDATED", "CLUB_MEMBER_ADDED", "CLUB_MEMBER_REMOVED", "CLUB_MEMBERS_UPDATED" }) do
	ns.on(event, function() ns.UI.refresh() end)
end

for _, event in ipairs({ "CLUB_ADDED", "CLUB_REMOVED", "CLUB_UPDATED", "CLUB_STREAM_ADDED", "CLUB_STREAM_REMOVED", "CLUB_STREAM_UPDATED" }) do
	ns.on(event, function()
		if not ns.char then return end
		setUpOnce()
		if refreshNames() then ns.UI.roomsChanged() end
	end)
end

-- Outgoing --------------------------------------------------------------------------

-- Long lines go out as several messages, split between words and never inside a link.
local function split(text)
	if #text <= LINE_BYTES then return { text } end
	local links = {}
	local masked = text:gsub("|c%x%x%x%x%x%x%x%x|H.-|h.-|h|r", function(l)
		links[#links + 1] = l
		return "\1" .. #links .. "\1"
	end)
	masked = masked:gsub("|H.-|h.-|h", function(l)
		links[#links + 1] = l
		return "\1" .. #links .. "\1"
	end)
	local function unmask(s) return (s:gsub("\1(%d+)\1", function(n) return links[tonumber(n)] end)) end
	local out, cur = {}, ""
	for word in masked:gmatch("%S+") do
		local piece = unmask(word)
		local candidate = cur == "" and piece or (cur .. " " .. piece)
		if #candidate > LINE_BYTES and cur ~= "" then
			out[#out + 1] = cur
			cur = piece
		else
			cur = candidate
		end
		while #cur > LINE_BYTES and not cur:find("|H", 1, true) do
			out[#out + 1] = cur:sub(1, LINE_BYTES)
			cur = cur:sub(LINE_BYTES + 1)
		end
	end
	if cur ~= "" then out[#out + 1] = cur end
	return out
end
Room.split = split

-- The chat number of the group channel, if it's in your chat (for "/3 text").
function chatNumber(r)
	if not GetChannelName then return nil end
	local ok, n = pcall(GetChannelName, ("Community:%s:%s"):format(tostring(r.clubId), tostring(r.streamId)))
	if ok and type(n) == "number" and n > 0 then return n end
	return nil
end

-- Is this tab's channel in your chat, where the game shows its lines itself?
function Room.inChat(id)
	local r = Room.get(id)
	return r ~= nil and chatNumber(r) ~= nil
end

local function holdNotice(r)
	local t = GetTime()
	if t - (lockNoticeAt["send/" .. r.id] or 0) < 60 then return end
	lockNoticeAt["send/" .. r.id] = t
	local n = chatNumber(r)
	local where = n and (" To send it right away, type it in your normal chat with |cffffffff/%d|r."):format(n) or ""
	local _, kind = IsInInstance()
	local fight = (kind == "pvp" or kind == "arena") and "in this battleground" or "during this fight"
	ns.UI.note(r.id, ("WoW won't let addons post %s. Your line goes out when it ends.%s"):format(fight, where))
	ns.UI.refresh()
end

-- Returns "sent", "wait" (the game won't let addons post right now) or "refused".
local function post(r, text)
	if ns.lockdown() then return "wait" end
	local f = C_Club and C_Club.SendMessage
	if type(f) ~= "function" then return "refused", "this client has no group chat" end
	local ok, err = pcall(f, r.clubId, r.streamId, text)
	if ok then return "sent" end
	ns.debug("SendMessage refused: %s", tostring(err))
	-- The lockdown can start between the check and the call.
	if ns.lockdown() then return "wait" end
	return "refused", err
end

local function refused(r, text)
	local short = #text > 40 and (text:sub(1, 37) .. "...") or text
	ns.UI.note(r.id, ("Battle.net didn't take that line (\"%s\"). Check you're still in %s, then try again."):format(short, r.name))
	ns.UI.refresh()
end

local function flush()
	while #queue > 0 do
		local q = queue[1]
		local r = rooms()[q.id]
		if not r then
			table.remove(queue, 1)
		else
			local result = post(r, q.text)
			if result == "wait" then return false end
			table.remove(queue, 1)
			if result == "refused" then refused(r, q.text) end
		end
	end
	return true
end

function Room.queued()
	return #queue
end

function Room.blocked()
	return ns.lockdown() or #queue > 0
end

function Room.say(text, id)
	local r = Room.get(id)
	if not r then
		ns.print("No group channel to talk in yet. Press + in the Hangout window, or |cffffffff/ho add|r.")
		return
	end
	if not ns.readable(text) then return end
	text = text:gsub("[\r\n]+", " ")
	text = strtrim(text)
	while true do
		local rest = text:match("^/hh%s+(.+)$")
		if not rest then break end
		text = strtrim(rest)
	end
	if text == "" then return end
	if #text > 2000 then
		ns.print("That message is too long.")
		return
	end
	if r.leftAt then
		ns.print(("%s isn't one of your group channels any more. Right-click its tab to remove it."):format(r.name))
		return
	end
	if #queue > 0 then flush() end
	for _, piece in ipairs(split(text)) do
		local result = #queue > 0 and "wait" or post(r, piece)
		if result == "wait" then
			queue[#queue + 1] = { id = r.id, text = piece }
			holdNotice(r)
		elseif result == "refused" then
			refused(r, piece)
		end
	end
	ns.UI.talkedHere()
end

-- The fight is over: send what waited, read what we missed.
local function unlocked()
	local hadQueue = #queue > 0
	flush()
	local all = missed["*"]
	for _, r in ipairs(Room.ordered()) do
		if all or missed[r.id] then loadHistory(r, true) end
	end
	missed = {}
	lockNoticeAt = {}
	local shown = Room.get()
	if shown and hadQueue and #queue == 0 then
		ns.UI.note(shown.id, "Chat is working again. Anything you typed has gone out.")
	end
	ns.UI.refresh()
end

local function tick()
	local locked = ns.lockdown()
	if not locked and (wasLocked or next(missed)) then unlocked() end
	if not locked and #queue > 0 then
		if flush() then ns.UI.refresh() end
	end
	wasLocked = locked
end

for _, event in ipairs({ "PLAYER_REGEN_ENABLED", "ENCOUNTER_END", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
	ns.on(event, function()
		if ns.char then C_Timer.After(0.5, tick) end
	end)
end

ns.on("HANGOUT_LOGIN", function()
	C_Timer.NewTicker(1, tick)
	-- Groups load a moment after login; look again a few times.
	local function settle(last)
		if last then settled = true end
		setUpOnce()
		if refreshNames() then ns.UI.roomsChanged() end
		for _, r in ipairs(Room.ordered()) do loadHistory(r, false) end
		focus(Room.get())
		ns.UI.refresh()
	end
	C_Timer.After(2, settle)
	C_Timer.After(10, function() settle(true) end)
end)
