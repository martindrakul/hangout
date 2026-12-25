-- Offline simulation of several WoW clients running Hangout, talking through fake
-- Battle.net groups (C_Club). Run: lua5.1 sim.lua /path/to/Hangout

local ADDON_DIR = arg[1] or "../Hangout"
local FILES = { "Core.lua", "Room.lua", "UI.lua", "Channels.lua", "Commands.lua" }

---------------------------------------------------------------- clock & timers
local clock = 1000
local timers = {}
local function schedule(at, fn, interval) timers[#timers + 1] = { at = at, fn = fn, interval = interval } end
local function advance(dt)
	local target = clock + dt
	while true do
		local nextT, idx
		for i, t in ipairs(timers) do
			if not t.cancelled and t.at <= target and (not nextT or t.at < nextT) then nextT, idx = t.at, i end
		end
		if not idx then break end
		local t = timers[idx]
		clock = t.at
		if t.interval then t.at = t.at + t.interval else table.remove(timers, idx) end
		t.fn(t.handle)
	end
	clock = target
end

---------------------------------------------------------------- string helpers (WoW globals)
local function strtrim(s, chars)
	assert(type(s) == "string", "strtrim expects a string")
	assert(chars == nil or type(chars) == "string", "strtrim got a non-string second argument (gsub count leak?)")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end
local function wipe(t) for k in pairs(t) do t[k] = nil end return t end

---------------------------------------------------------------- server
local clients = {}       -- lowercase full name -> client
local server = { log = {} }

local function deliver(client, event, ...)
	local args = { ... }
	schedule(clock + 0.05, function() client.fire(event, unpack(args)) end)
end

---------------------------------------------------------------- Battle.net groups
-- What the game hands addons instead of the real thing during a boss fight or battleground.
local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
local groups = { clubs = {}, seq = 0 }
local CLASS_IDS = { WARRIOR = 1, MAGE = 8 }

-- streams: { { streamId, name, streamType }, ... }
local function newClub(id, name, short, clubType, streams)
	local cl = { id = id, name = name, short = short, clubType = clubType, streams = {}, order = {}, members = {}, messages = {} }
	for _, st in ipairs(streams) do
		cl.streams[st[1]] = { id = st[1], name = st[2], streamType = st[3] or 0 }
		cl.order[#cl.order + 1] = st[1]
		cl.messages[st[1]] = {}
	end
	groups.clubs[id] = cl
	return cl
end

-- key: the player's lower-case character name (their client may log in later);
-- shown: the name the group shows for them (a BattleTag name in Battle.net groups).
local function joinClub(cl, key, shown, class)
	cl.members[#cl.members + 1] = { key = key, memberId = #cl.members + 1, name = shown, class = class }
end

local function leaveClub(cl, key)
	for i, m in ipairs(cl.members) do
		if m.key == key then table.remove(cl.members, i) return end
	end
end

local function memberOf(cl, key)
	for _, m in ipairs(cl.members) do if m.key == key then return m end end
	return nil
end

local function presenceOf(m)
	local c = clients[m.key]
	if not c or not c.online then return 3 end
	return c.mobile and 2 or 1
end

-- A line said in a group: everyone online in it hears of it (CLUB_MESSAGE_ADDED), and
-- those with the channel in a chat tab see it there too.
function groups.post(cl, streamId, m, text)
	groups.seq = groups.seq + 1
	local msg = {
		epoch = (1800000000 + math.floor(clock)) * 1000000 + groups.seq, position = groups.seq,
		memberId = m.memberId, content = text,
	}
	table.insert(cl.messages[streamId], msg)
	for _, other in ipairs(cl.members) do
		local to = clients[other.key]
		if to and to.online then
			if not to.noClubEvents then
				local id = { epoch = msg.epoch, position = msg.position }
				schedule(clock + (to.clubDelay or 0.05), function() to.fire("CLUB_MESSAGE_ADDED", cl.id, streamId, id) end)
			end
			local num = to.chatChannels and to.chatChannels[cl.id .. ":" .. streamId]
			if num then
				schedule(clock + 0.05, function()
					to.fire("CHAT_MSG_COMMUNITIES_CHANNEL", to.lockdown and SECRET or text, m.name, "",
						num .. ". " .. (cl.short or cl.name), "", "", 0, num, "Community:" .. cl.id .. ":" .. streamId,
						0, 0, "", m.key == to.key and to.bnId or 77)
				end)
			end
		end
	end
	return msg
end

-- Tell everyone online in a group that something about it changed.
function groups.changed(cl, event)
	for _, m in ipairs(cl.members) do
		local to = clients[m.key]
		if to and to.online then deliver(to, event, cl.id) end
	end
end

-- Someone came online or went away: the others in their groups are told.
function groups.presence(client)
	for _, cl in pairs(groups.clubs) do
		local m = memberOf(cl, client.key)
		if m then
			for _, other in ipairs(cl.members) do
				local to = clients[other.key]
				if to and to ~= client and to.online then
					deliver(to, "CLUB_MEMBER_PRESENCE_UPDATED", cl.id, m.memberId, presenceOf(m))
				end
			end
		end
	end
end

---------------------------------------------------------------- frame stubs
local function newObject(client, kind)
	local o = { _scripts = {}, _shown = kind ~= "Frame-hidden", _lines = {}, _text = "", _focus = false, _events = {} }
	local mt = {}
	mt.__index = function(t, k)
		-- WoW widget methods are CamelCase; plain fields start lower-case and are nil until set
		if type(k) == "string" and k:match("^%u") then return function() end end
		return nil
	end
	setmetatable(o, mt)
	function o:SetScript(name, fn) self._scripts[name] = fn end
	function o:GetScript(name) return self._scripts[name] end
	function o:HookScript(name, fn)
		local prev = self._scripts[name]
		self._scripts[name] = prev and function(...) prev(...); fn(...) end or fn
	end
	function o:GetName() return self._name end
	function o:CreateTexture() return newObject(client, "Texture") end
	function o:SetAlpha(a) self._alpha = a end
	function o:SetFading(on) self._fading = on end
	function o:SetTimeVisible(secs) self._timeVisible = secs end
	function o:SetFadeDuration(secs) self._fadeDuration = secs end
	function o:ResetAllFadeTimes() self._wakes = (self._wakes or 0) + 1 end
	function o:IsMouseOver() return self._mouseOver or false end
	function o:GetStringWidth() return 40 end
	function o:GetFrameLevel() return self._level or 1 end
	function o:SetFrameLevel(level) self._level = level end
	function o:SetFont(file, size, flags) self._font = { file, size, flags } end
	function o:GetFont()
		local f = self._font or { "Fonts\FRIZQT__.TTF", 14, "" }
		return f[1], f[2], f[3]
	end
	function o:SetBackdropColor(r, g, b, a) self._backdropAlpha = a end
	function o:Show() self._shown = true end
	function o:Hide() self._shown = false end
	function o:IsShown() return self._shown end
	function o:AddMessage(text) table.insert(self._lines, 1, text) end
	function o:BackFillMessage(text) table.insert(self._lines, text) end
	function o:SetText(text) self._text = text end
	function o:GetText() return self._text end
	function o:Insert(text) self._text = self._text .. text end
	function o:HasFocus() return self._focus end
	function o:SetFocus() self._focus = true end
	function o:ClearFocus() self._focus = false end
	function o:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
	function o:GetWidth() return 430 end
	function o:GetHeight() return 250 end
	function o:CreateFontString() return newObject(client, "FontString") end
	function o:RegisterEvent(event)
		if event == "BOGUS_EVENT" then error("unknown event") end
		client.registered[event] = client.registered[event] or {}
		table.insert(client.registered[event], self)
	end
	return o
end

---------------------------------------------------------------- client factory
local function newClient(first, last, class, withTE, seed)
	local c = { withTE = withTE, name = first .. " " .. last, class = class, online = true, lockdown = false, instance = false,
		prefixes = {}, registered = {}, filters = {}, printed = {}, overrides = {}, frames = {} }
	c.key = c.name:lower()
	clients[c.key] = c

	local env = {}
	setmetatable(env, { __index = _G })
	c.env = env

	env.strtrim, env.strlower, env.strupper, env.wipe = strtrim, string.lower, string.upper, wipe
	env.format = string.format
	env._G = env   -- addon code that looks a frame up by name ("ChatFrame5") stays inside this client
	env.date = function(fmt, t) return "12:00" end
	env.GetTime = function() return clock end
	env.GetServerTime = function() return 1800000000 + math.floor(clock) end
	env.Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
	env.UnitName = function(unit)
		if unit == "player" then return first, last end
		if unit == "target" and c.target then return c.target[1], c.target[2] end
	end
	env.UnitIsPlayer = function(unit) return unit == "target" and c.target ~= nil end
	env.UnitClass = function() return class:sub(1, 1) .. class:sub(2):lower(), class end
	env.RegionalUniqueNamesEnabled = function() return true end
	env.IsInInstance = function()
		return c.instance, c.instance and (c.instanceType or "party") or "none"
	end
	env.IsShiftKeyDown = function() return false end
	env.RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb" }, WARRIOR = { colorStr = "ffc69b6d" } }
	env.ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
	env.SOUNDKIT = { TELL_MESSAGE = 1, IG_PLAYER_INVITE = 2 }
	env.PlaySound = function(id) c.sounds = (c.sounds or 0) + 1 end
	env.UIParent = newObject(c, "Frame")
	env.GameTooltip = newObject(c, "Frame")
	env.ChatFontNormal = {}
	env.SlashCmdList = {}
	env.SetItemRef = function() end
	env.GetPlayerLink = function(name, display) return "|Hplayer:" .. name .. "|h" .. display .. "|h" end
	env.hooksecurefunc = function(a, b, c)
		if type(a) == "table" then
			local orig = a[b]
			a[b] = function(...) local r = orig(...); c(...); return r end
		else
			-- hooksecurefunc("GlobalName", fn)
			local orig = env[a]
			env[a] = function(...)
				local r
				if orig then r = orig(...) end
				b(...)
				return r
			end
		end
	end
	env.GetChannelList = function()
		local out = {}
		for i, name in ipairs(c.channels or {}) do out[#out + 1] = i; out[#out + 1] = name; out[#out + 1] = false end
		return unpack(out)
	end
	env.LeaveChannelByName = function(name)
		for i, n in ipairs(c.channels or {}) do if n == name then table.remove(c.channels, i) break end end
	end
	env.DEFAULT_CHAT_FRAME = newObject(c, "Frame")
	c.chat = env.DEFAULT_CHAT_FRAME
	env.ChatFrame1 = env.DEFAULT_CHAT_FRAME
	env.ChatFrame1._name = "ChatFrame1"
	env.ChatFrame1.editBox = newObject(c, "EditBox")
	env.CHAT_FRAMES = { "ChatFrame1" }
	env.FlashClientIcon = function() c.flashes = (c.flashes or 0) + 1 end
	env.ChatFrame_OpenChat = function(text) c.openedChat = text end
	env.InCombatLockdown = function() return c.combat or false end
	-- Blizzard's parser: run the slash command if something registered it.
	env.ChatEdit_SendText = function(box)
		local text = box:GetText() or ""
		c.sentCommand = text
		local cmd, rest = text:match("^(%S+)%s*(.*)$")
		if not cmd then return end
		cmd = cmd:upper()
		for name, fn in pairs(env.SlashCmdList) do
			local i = 1
			while env["SLASH_" .. name .. i] do
				if env["SLASH_" .. name .. i]:upper() == cmd then
					fn(rest or "")
					return
				end
				i = i + 1
			end
		end
	end
	env.ColorPickerFrame = {
		GetColorRGB = function() local p = c.picked or {} return p[1], p[2], p[3] end,
		SetupColorPickerAndShow = function(_, info) c.colorInfo = info end,
	}
	env.SetOverrideBinding = function(_, _, key, command) c.overrides[key] = command end
	env.ClearOverrideBindings = function() c.overrides = {} end
	env.StaticPopupDialogs = {}
	env.StaticPopup_Show = function(which, a, b, data)
		local dialog = newObject(c, "Frame")
		dialog._name = "StaticPopup1"
		dialog.editBox = newObject(c, "EditBox")
		dialog.which, dialog.data = which, data
		c.popup = dialog
		return dialog
	end

	env.C_Timer = {
		After = function(d, fn) schedule(clock + d, fn) end,
		NewTicker = function(d, fn)
			local h = {}
			function h:Cancel() self.cancelled = true end
			schedule(clock + d, fn, d)
			timers[#timers].handle = h
			return h
		end,
	}
	env.C_ChatInfo = {
		RegisterAddonMessagePrefix = function(p) c.prefixes[p] = true return 0 end,
		SendAddonMessage = function() error("Hangout shouldn't send addon messages any more") end,
		SendAddonMessageLogged = function() error("Hangout shouldn't send addon messages any more") end,
		InChatMessagingLockdown = function() return c.lockdown end,
	}
	env.issecretvalue = function(v) return v == SECRET end
	env.C_CreatureInfo = {
		GetClassInfo = function(id)
			for file, cid in pairs(CLASS_IDS) do if cid == id then return { classFile = file } end end
		end,
	}
	env.GetChannelName = function(name)
		local key = type(name) == "string" and name:match("^Community:(.+)$")
		return key and c.chatChannels and c.chatChannels[key] or 0
	end
	c.bnId = #(function() local n = {} for k in pairs(clients) do n[#n + 1] = k end return n end)() + 100
	env.BNGetInfo = function() return c.bnId, "Tag#1234" end
	c.historyAsked, c.sent, c.secretReads, c.historyRequests = {}, {}, {}, 0
	local function memberInfo(cl, m)
		return {
			memberId = m.memberId, name = m.name, isSelf = m.key == c.key, presence = presenceOf(m),
			classID = CLASS_IDS[m.class], clubType = cl.clubType,
		}
	end
	local function infoFor(cl, msg)
		local m
		for _, x in ipairs(cl.members) do if x.memberId == msg.memberId then m = x end end
		m = m or { memberId = msg.memberId, name = "Someone Gone", key = "?" }
		return {
			messageId = { epoch = msg.epoch, position = msg.position }, content = msg.content,
			author = memberInfo(cl, m), destroyed = false, edited = false,
		}
	end
	local function myClub(clubId)
		local cl = groups.clubs[clubId]
		if cl and memberOf(cl, c.key) then return cl end
		return nil
	end
	local api = {
		GetSubscribedClubs = function()
			local out = {}
			for _, cl in pairs(groups.clubs) do
				if memberOf(cl, c.key) then
					out[#out + 1] = { clubId = cl.id, name = cl.name, shortName = cl.short, clubType = cl.clubType, memberCount = #cl.members }
				end
			end
			table.sort(out, function(a, b) return a.clubId < b.clubId end)
			return out
		end,
		GetStreams = function(clubId)
			local cl, out = myClub(clubId), {}
			if not cl then return out end
			for _, sid in ipairs(cl.order) do
				local st = cl.streams[sid]
				out[#out + 1] = { streamId = sid, name = st.name, streamType = st.streamType }
			end
			return out
		end,
		GetClubMembers = function(clubId)
			local cl, out = myClub(clubId), {}
			for _, m in ipairs(cl and cl.members or {}) do out[#out + 1] = m.memberId end
			return out
		end,
		GetMemberInfo = function(clubId, memberId)
			local cl = myClub(clubId)
			for _, m in ipairs(cl and cl.members or {}) do
				if m.memberId == memberId then return memberInfo(cl, m) end
			end
		end,
		GetMessageInfo = function(clubId, streamId, id)
			local cl = myClub(clubId)
			for _, msg in ipairs(cl and cl.messages[streamId] or {}) do
				if msg.epoch == id.epoch and msg.position == id.position then return infoFor(cl, msg) end
			end
		end,
		-- Like the game: nothing is known about a channel's history until someone asks.
		GetMessageRanges = function(clubId, streamId)
			local cl = myClub(clubId)
			local list = cl and cl.messages[streamId] or {}
			if not c.historyAsked[clubId .. ":" .. streamId] or #list == 0 then return {} end
			return { {
				oldestMessageId = { epoch = list[1].epoch, position = list[1].position },
				newestMessageId = { epoch = list[#list].epoch, position = list[#list].position },
			} }
		end,
		GetMessagesBefore = function(clubId, streamId, newest, count)
			local cl, out = myClub(clubId), {}
			for _, msg in ipairs(cl and cl.messages[streamId] or {}) do
				if msg.epoch < newest.epoch or (msg.epoch == newest.epoch and msg.position <= newest.position) then
					out[#out + 1] = infoFor(cl, msg)
				end
			end
			while #out > count do table.remove(out, 1) end
			return out
		end,
	}
	-- The functions the game marks as hidden during a fight: count any read, hand back a secret.
	env.C_Club = {}
	for name, fn in pairs(api) do
		env.C_Club[name] = function(...)
			if c.lockdown then
				c.secretReads[name] = (c.secretReads[name] or 0) + 1
				return SECRET
			end
			return fn(...)
		end
	end
	env.C_Club.RequestMoreMessagesBefore = function(clubId, streamId)
		c.historyRequests = c.historyRequests + 1
		c.historyAsked[clubId .. ":" .. streamId] = true
		deliver(c, "CLUB_MESSAGE_HISTORY_RECEIVED", clubId, streamId, {}, {})
		return false
	end
	env.C_Club.SendMessage = function(clubId, streamId, text)
		if c.lockdown then error("Chat is restricted during this fight") end
		if c.refuseSend then error("Battle.net is unavailable") end
		assert(#text <= 255, "group message too long: " .. #text)
		local cl = myClub(clubId)
		if not cl then error("You aren't a member of that community") end
		c.sent[#c.sent + 1] = text
		groups.post(cl, streamId, memberOf(cl, c.key), text)
	end
	env.C_Club.FocusStream = function(clubId, streamId) c.focused = clubId .. ":" .. streamId return true end
	env.C_Club.UnfocusStream = function() c.focused = nil end
	env.MenuUtil = {
		CreateContextMenu = function(owner, build)
			local menu = { owner = owner, items = {} }
			local root = {
				CreateTitle = function(_, text) menu.items[#menu.items + 1] = { text = text, title = true } end,
				CreateButton = function(_, text, fn) menu.items[#menu.items + 1] = { text = text, fn = fn } end,
			}
			build(owner, root)
			c.menu = menu
		end,
	}
	env.ChatFrameUtil = {
		AddMessageEventFilter = function(event, fn)
			c.filters[event] = c.filters[event] or {}
			table.insert(c.filters[event], fn)
		end,
		ProcessMessageEventFilters = function(frame, event, ...)
			local args = { ... }
			for _, fn in ipairs(c.filters[event] or {}) do
				local res = { fn(frame, event, unpack(args)) }
				if res[1] then return true, unpack(args) end
				if res[2] then args = { select(2, unpack(res)) } end
			end
			return false, unpack(args)
		end,
		InsertLink = function(text) return false end,
	}
	env.CreateFrame = function(kind, name, parent, template)
		local o = newObject(c, kind)
		o._name = name
		o._parent = parent
		c.frames[#c.frames + 1] = o
		if kind == "Frame" and name == "HangoutFrame" then o._shown = true end
		if kind == "ScrollingMessageFrame" then c.pane = o end
		if name then env[name] = o end
		return o
	end

	function c.fire(event, ...)
		for _, f in ipairs(c.registered[event] or {}) do
			local fn = f._scripts.OnEvent
			if fn then fn(f, event, ...) end
		end
		-- chat filters for system messages decide whether it shows in chat
		if event == "CHAT_MSG_SYSTEM" then
			local shown = true
			for _, fn in ipairs(c.filters[event] or {}) do
				if fn(c.chat, event, ...) then shown = false end
			end
			if shown then c.chat:AddMessage("SYSTEM: " .. (...)) end
		end
	end

	if c.withTE then
		env.TwitchEmotes_emoticons = { kekw = "KEKW", KEKW = "KEKW", Kekw = "KEKW", [":bruh:"] = ":bruh:" }
		env.AllTwitchEmoteNames = { "KEKW", ":bruh:" }
		env.EditBoxAutoCompleteBox = newObject(c, "Frame")
		env.Emoticons_Settings = { ENABLE_AUTOCOMPLETE = true }
		env.SetupAutoComplete = function(box, list, n, settings)
			box.settings = settings   -- the real library stores it on the edit box
			c.picker = { box = box, list = list, settings = settings }
		end
	end
	local ns = {}
	local knownGlobals = {}
	for k in pairs(env) do knownGlobals[k] = true end
	for _, file in ipairs(FILES) do
		local chunk = assert(loadfile(ADDON_DIR .. "/" .. file))
		setfenv(chunk, env)
		chunk("Hangout", ns)
	end
	c.newGlobals = {}
	for k in pairs(env) do
		if not knownGlobals[k] then c.newGlobals[#c.newGlobals + 1] = k end
	end
	table.sort(c.newGlobals)
	c.ns = ns
	if seed then env.HangoutCharDB = seed end
	c.fire("ADDON_LOADED", "Hangout")
	c.fire("PLAYER_LOGIN")
	return c
end

local function slash(c, cmd, msg) c.env.SlashCmdList[cmd](msg) end
local function window(c) return c.env.HangoutFrame end
local function lines(c) return c.env.HangoutFrame and c.ns and c.ns.UI and c.env.HangoutFrame end

-- the message pane is the first ScrollingMessageFrame created; find lines via UI.chat hook
local function spyChat(c)
	c.got = {}
	local orig = c.ns.UI.chat
	c.ns.UI.chat = function(roomId, name, class, text, t, mine)
		c.got[#c.got + 1] = { room = roomId, name = name, text = text, mine = mine }
		return orig(roomId, name, class, text, t, mine)
	end
	local origNote = c.ns.UI.note
	c.notes = {}
	c.ns.UI.note = function(roomId, text)
		c.notes[#c.notes + 1] = text
		return origNote(roomId, text)
	end
end

local function lastGotIn(c, roomName)
	local r = c.ns.Room.byName(roomName)
	if not r then return nil end
	for i = #c.got, 1, -1 do
		if c.got[i].room == r.id then return c.got[i] end
	end
	return nil
end

local function lastGot(c) return c.got[#c.got] end
local function roomId(c, name)
	local r = c.ns.Room.byName(name)
	return r and r.id
end
local function say(c, roomName, text) c.ns.Room.say(text, roomId(c, roomName)) end

local passed, failed = 0, 0
local function check(cond, label)
	if cond then passed = passed + 1; print("  ok   " .. label)
	else failed = failed + 1; print("  FAIL " .. label) end
end

---------------------------------------------------------------- scenarios
local function countGot(c, text, from)
	local n = 0
	for i = (from or 0) + 1, #c.got do if c.got[i].text == text then n = n + 1 end end
	return n
end
local function noted(c, text)
	for _, n in ipairs(c.notes) do if n:find(text, 1, true) then return true end end
	return false
end
local function said(c, text, lines)
	for i = 1, lines or 6 do
		if (c.chat._lines[i] or ""):find(text, 1, true) then return true end
	end
	return false
end

-- The Battle.net group "Vincit Omnia Veritas" (short name gbb) has two channels; Night
-- Owls is an in-game community with one; the guild's own chat must stay out of Hangout.
local GBB = newClub(101, "Vincit Omnia Veritas", "gbb", 0, { { 1, "General" }, { 2, "lol" } })
local OWLS = newClub(202, "Night Owls", "", 1, { { 1, "General" } })
local GUILD = newClub(303, "Stormwind Regulars", "", 2, { { 1, "Guild", 1 }, { 2, "Officer", 2 } })
joinClub(GBB, "moorwyn stormgaard", "Moorwyn", "MAGE")
joinClub(GBB, "ironfist dawncrusher", "Ironfist", "WARRIOR")
joinClub(GBB, "lyra brightwater", "Lyra", "MAGE")
joinClub(OWLS, "moorwyn stormgaard", "Moorwyn Stormgaard", "MAGE")
joinClub(OWLS, "lyra brightwater", "Lyra Brightwater", "MAGE")
joinClub(GUILD, "moorwyn stormgaard", "Moorwyn Stormgaard", "MAGE")
groups.post(OWLS, 1, OWLS.members[2], "see you all tonight")   -- said before anyone logged in
local OWL_NAME, GEN_NAME, LOL_NAME = "Night Owls", "gbb - General", "gbb - lol"

print("setup: three friends log in")
local A = newClient("Moorwyn", "Stormgaard", "MAGE")
local B = newClient("Ironfist", "Dawncrusher", "WARRIOR", true)
local C = newClient("Lyra", "Brightwater", "MAGE")
for _, c in ipairs({ A, B, C }) do spyChat(c) end
advance(12)

print("the addon keeps itself to itself")
-- A local that gets defined after its first use quietly becomes a global, which then
-- reads back as nil. Anything new here that isn't deliberate is that mistake.
local ALLOWED_GLOBALS = {
	SLASH_HANGOUT1 = true, SLASH_HANGOUT2 = true, SLASH_HANGOUTSAY1 = true,
	BINDING_HEADER_HANGOUT = true, BINDING_NAME_HANGOUT_TOGGLE = true,
	BINDING_NAME_HANGOUT_FOCUS = true,
	Hangout_Toggle = true, Hangout_Focus = true,
}
local strays = {}
for _, name in ipairs(A.newGlobals) do
	if not ALLOWED_GLOBALS[name] then strays[#strays + 1] = name end
end
check(#strays == 0, "no stray globals: " .. (#strays > 0 and table.concat(strays, ", ") or "none"))
check(next(A.prefixes) == nil, "no addon-message prefix: nothing goes through addon whispers any more")

print("your group channels become tabs")
check(A.ns.Room.count() == 3, ("A has a tab for each of the 3 group channels (%d)"):format(A.ns.Room.count()))
check(A.ns.Room.byName(GEN_NAME) and A.ns.Room.byName(LOL_NAME), "a group with two channels shows as gbb - General and gbb - lol")
check(A.ns.Room.byName(OWL_NAME) ~= nil, "a community with one channel goes by its own name")
local guildTab = false
for _, r in ipairs(A.ns.Room.ordered()) do if r.clubId == 303 then guildTab = true end end
check(not guildTab, "the guild's own chat isn't one of them")
check(B.ns.Room.count() == 2 and C.ns.Room.count() == 3, "everyone gets the channels they're in")
local toldTabs = false
for _, l in ipairs(A.chat._lines) do if l:find("group channels are tabs now", 1, true) then toldTabs = true end end
check(toldTabs, "and is told which")
check(A.ns.Room.get().name == OWL_NAME, "the first tab is in front")
check(A.focused == "202:1", "and the game is asked to keep that channel fresh")
check(A.ns.Room.get(A.ns.Room.byName(GEN_NAME).id).bnet and not A.ns.Room.get().bnet,
	"Battle.net groups are told apart from in-game communities")

print("only the channels you already have in your chat, when you have some")
joinClub(GBB, "quinn halloway", "Quinn", "MAGE")
joinClub(OWLS, "quinn halloway", "Quinn Halloway", "MAGE")
local Q = newClient("Quinn", "Halloway", "MAGE")
Q.chatChannels = { ["101:2"] = 1 }     -- "1. gbb - lol", like in the chat channel list
spyChat(Q)
advance(12)
check(Q.ns.Room.count() == 1 and Q.ns.Room.get().name == LOL_NAME, "Quinn starts with just gbb - lol")
Q.menu = nil
Q.ns.UI.addMenu()
check(Q.menu and #Q.menu.items == 3, "and + offers the other two")
Q.online = false
groups.presence(Q)
advance(1)

print("lines from before you logged in")
local owlHistory = C.ns.Room.history(C.ns.Room.byName(OWL_NAME).id)
check(#owlHistory == 1 and owlHistory[1].x == "see you all tonight", "the channel's recent history is read in")
check(owlHistory[1].n == "Lyra Brightwater" and owlHistory[1].me, "with who said it, and that it was you")
check(A.historyRequests <= 3, ("each channel's history is asked for once at login (%d asks)"):format(A.historyRequests))
local asks = A.historyRequests
advance(300)
check(A.historyRequests == asks, "and an empty channel isn't asked about over and over")

print("talking: the line goes through Battle.net to everyone in the group")
for _, c in ipairs({ A, B, C }) do c.ns.UI.selectRoom(c.ns.Room.byName(GEN_NAME).id) end
check(A.focused == "101:1", "switching tabs moves the game's attention to that channel")
local mark = #A.got
slash(A, "HANGOUTSAY", "hello gbb")
advance(1)
check(A.sent[#A.sent] == "hello gbb", "it went out as a group message")
check(lastGotIn(B, GEN_NAME).text == "hello gbb" and lastGotIn(C, GEN_NAME).text == "hello gbb", "B and C get it")
check(lastGotIn(B, GEN_NAME).name == "Moorwyn", "under the name the group knows A by")
check(countGot(A, "hello gbb", mark) == 1 and lastGotIn(A, GEN_NAME).mine, "A sees their own line once, when Battle.net has it")
check(lastGotIn(C, OWL_NAME) == nil, "and it stays in its own channel")

print("an item link, a quest link and a long line (sent in pieces)")
local link = "|cff1eff00|Hitem:2589::::::::12:::::::|h[Linen Cloth]|h|r"
local quest = "|cffffff00|Hquest:176:10|h[Wanted: \"Hogger\"]|h|r"
local long = "hey " .. link .. " and " .. quest .. " " .. string.rep("blah ", 80) .. " Kappa ünïcödé ✓ end"
mark = #C.got
slash(A, "HANGOUTSAY", long)
advance(2)
local pieces = {}
for i = mark + 1, #C.got do pieces[#pieces + 1] = C.got[i].text end
check(#pieces >= 2, ("a long line goes out as %d messages"):format(#pieces))
check(table.concat(pieces, " ") == (long:gsub("%s+", " ")), "which put together are what was typed")
local whole = 0
for _, piece in ipairs(pieces) do
	if piece:find(link, 1, true) then whole = whole + 1 end
	if piece:find(quest, 1, true) then whole = whole + 1 end
end
check(whole == 2, "the links aren't cut in half")
-- Put the cut right inside "[Linen Cloth]": the space in the name is where a plain split would fall.
local head = "|cff1eff00|Hitem:2589::::::::12:::::::|h[Linen"
local filler = string.rep("x", 250 - #head - 3)
mark = #C.got
slash(A, "HANGOUTSAY", filler .. " " .. link .. " after")
advance(2)
local intact = false
for i = mark + 1, #C.got do if C.got[i].text:find(link, 1, true) then intact = true end end
check(intact, "even a link that falls right where the line is cut")

print("Twitch Emotes-style filter on B")
B.env.ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_CHANNEL", function(_, _, msg, ...)
	return false, (msg:gsub("peepoHappy", "|TInterface\\AddOns\\TwitchEmotes\\peepoHappy.tga:28:28|t")), ...
end)
slash(C, "HANGOUTSAY", "gg peepoHappy")
advance(1)
check(lastGot(B).text == "gg peepoHappy", "B received C's line")
local drew = false
for _, l in ipairs(B.pane._lines) do if l:find("peepoHappy.tga:28:28|t", 1, true) then drew = true end end
check(drew, "B's window shows the emote picture")
local rawOnA = false
for _, l in ipairs(A.pane._lines) do if l:find("gg peepoHappy", 1, true) then rawOnA = true end end
check(rawOnA, "A (no emote addon) shows the plain word")
local namePlain = false
for _, l in ipairs(A.pane._lines) do
	if l:find("Lyra", 1, true) and not l:find("|Hplayer:Lyra", 1, true) then namePlain = true end
end
check(namePlain, "a Battle.net name isn't made a character link (it isn't one)")

print("window closed: echo to main chat + sound")
A.ns.UI.hide()
advance(10)
local echoed = #A.chat._lines
local sounds = A.sounds or 0
slash(B, "HANGOUTSAY", "you there?")
advance(1)
check(#A.chat._lines == echoed + 1, "one line copied to main chat")
check(A.chat._lines[1]:find("[" .. GEN_NAME .. "]", 1, true) and A.chat._lines[1]:find("Ironfist", 1, true),
	"copied as a channel line: [room] name: message")
check(A.chat._lines[1]:find("|Hhangout:", 1, true) ~= nil, "the room name is a link back to the room")
check((A.sounds or 0) == sounds + 1, "whisper sound played once")
A.ns.UI.show()

print("shift-click a link while typing in the Hangout box")
A.env.HangoutInputBox:SetFocus()
A.env.HangoutInputBox:SetText("look: ")
A.env.ChatFrameUtil.InsertLink(link)
check(A.env.HangoutInputBox:GetText() == "look: " .. link, "link inserted into the Hangout box")
A.env.HangoutInputBox:ClearFocus()
A.env.ChatFrameUtil.InsertLink(link)
check(A.env.HangoutInputBox:GetText() == "look: " .. link, "no insert when the box isn't focused")
A.env.HangoutInputBox._scripts.OnEnterPressed(A.env.HangoutInputBox)
advance(1)
check(lastGot(B).text == "look: " .. link, "Enter in the box sends to the room")

print(":kekw: typed by hand (no picker on the sender)")
-- behaves like Twitch Emotes: split on its delimiters, look each word up
B.env.ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_CHANNEL", function(_, _, msg, ...)
	local known = B.env.TwitchEmotes_emoticons
	local out = msg:gsub("[^%s,'<>?%-%.!]+", function(word)
		if known[word] == "KEKW" then return "|TKEKW.tga:28:28|t" end
	end)
	return false, out, ...
end)
local tricky = ":kekw: lol :kekw and :bruh: and Kekw, " .. link .. " at 12:30 :nope:"
slash(A, "HANGOUTSAY", tricky)
advance(1)
local shownLine = B.pane._lines[1]
local _, pics = shownLine:gsub("KEKW%.tga", "")
check(pics == 3, "three kekw variants become pictures (got " .. pics .. ")")
check(shownLine:find(":bruh:", 1, true) ~= nil, "real colon emote :bruh: left as is")
check(shownLine:find(link, 1, true) ~= nil, "item link untouched")
check(shownLine:find("12:30", 1, true) and shownLine:find(":nope:", 1, true), "times and unknown :words: untouched")
check(lastGot(B).text == tricky, "stored text is what was sent")
check(B.picker and B.picker.box == B.env.HangoutInputBox and B.picker.settings.activationChar == ":", "emote picker attached to B's Hangout box")
check(A.picker == nil, "no picker when Twitch Emotes isn't installed")

print("who's online comes from Battle.net")
local genA = A.ns.Room.byName(GEN_NAME).id
local owlA = A.ns.Room.byName(OWL_NAME).id
check(A.ns.Room.isOnline("lyra", genA) and A.ns.Room.isOnline("ironfist", genA), "A sees Lyra and Ironfist online in gbb")
check(A.ns.Room.onlineCount(genA) == 2, "two friends online (Quinn is offline)")
C.online = false
groups.presence(C)
advance(1)
check(not A.ns.Room.isOnline("lyra", genA), "Lyra logging off shows straight away")
check(not A.ns.Room.isOnline("lyra brightwater", owlA), "in every group she's in")
B.mobile = true
groups.presence(B)
advance(1)
local ironfist
for _, m in ipairs(A.ns.Room.members(genA)) do if m.key == "ironfist" then ironfist = m end end
check(ironfist and ironfist.online and ironfist.mobile, "someone on the Battle.net phone app counts as online, on mobile")
check(ironfist and ironfist.class == "WARRIOR", "with their class colour")
slash(A, "HANGOUT", "who")
check(said(A, "(mobile)") and said(A, "(offline)") and said(A, "(you)"), "/ho who says who's on mobile, offline, and which is you")
C.online, B.mobile = true, false
groups.presence(C)
groups.presence(B)
advance(1)
check(A.ns.Room.isOnline("lyra", genA), "and back again")

print("boss fight: the game hides group chat from addons")
A.chatChannels = { ["101:1"] = 3 }
A.notes = {}
A.lockdown = true
local heardMark = #A.got
slash(B, "HANGOUTSAY", "heal me")
advance(1)
check(lastGotIn(B, GEN_NAME).text == "heal me", "B's line goes out as usual")
check(countGot(A, "heal me", heardMark) == 0, "A's Hangout can't read it yet")
check(noted(A, "keeps going in your chat tab"), "and says the conversation carries on in the chat tab")
slash(A, "HANGOUTSAY", "pulling now")
advance(3)
check(lastGotIn(B, GEN_NAME).text ~= "pulling now", "A's own line waits")
check(A.ns.Room.queued() == 1, "one line waiting")
check(noted(A, "/3"), "and A is told it can go out right away with /3 in normal chat")
A.ns.UI.refresh()
A.ns.Room.members(genA)
A.ns.Room.available()
slash(A, "HANGOUT", "groups")
slash(A, "HANGOUT", "who")
slash(A, "HANGOUT", "status")
local reads = {}
for name, n in pairs(A.secretReads) do reads[#reads + 1] = name .. " x" .. n end
check(#reads == 0, "Hangout doesn't read what the game hides, even when asked who's here (" ..
	(#reads > 0 and table.concat(reads, ", ") or "none") .. ")")
check(said(A, "Moorwyn", 12), "/ho who still answers from what it knew before the fight")
A.lockdown = false
advance(2)
check(lastGotIn(B, GEN_NAME).text == "pulling now", "the waiting line goes out when the fight ends")
check(countGot(A, "heal me", heardMark) == 1, "and A catches up on what it missed, once")
check(noted(A, "Anything you typed has gone out"), "and is told the line went out")
check(A.ns.Room.queued() == 0, "nothing left waiting")

print("a fight shorter than a second still catches up")
heardMark = #A.got
A.lockdown = true
slash(B, "HANGOUTSAY", "quick one")
advance(0.3)
A.lockdown = false
advance(2)
check(countGot(A, "quick one", heardMark) == 1, "the hidden line shows up afterwards")

print("a battleground says so")
C.notes = {}
C.lockdown, C.instance, C.instanceType = true, true, "pvp"
slash(C, "HANGOUTSAY", "go left")
advance(3)
local lockNote = C.notes[#C.notes] or ""
check(lockNote:find("battleground", 1, true) ~= nil, "a battleground says so, not 'this fight'")
check(lockNote:find("goes out when it ends", 1, true) ~= nil, "and says when the line goes out")
local noteCount = #C.notes
slash(C, "HANGOUTSAY", "go right")
advance(3)
check(#C.notes == noteCount, "and it is not repeated for every line")
C.instanceType = "raid"
advance(70)
C.notes = {}
slash(C, "HANGOUTSAY", "pulling")
advance(3)
check((C.notes[#C.notes] or ""):find("during this fight", 1, true) ~= nil, "a raid encounter says the fight instead")
C.lockdown, C.instance, C.instanceType = false, false, nil
advance(3)
check(C.sent[#C.sent - 2] == "go left" and C.sent[#C.sent - 1] == "go right" and C.sent[#C.sent] == "pulling",
	"the waiting lines go out in the order they were typed")

print("a line Battle.net refuses doesn't hold up the rest")
B.refuseSend = true
B.notes = {}
slash(B, "HANGOUTSAY", "into the void")
advance(1)
check(noted(B, "didn't take that line"), "B is told the line didn't go")
check(B.ns.Room.queued() == 0, "and it isn't left waiting forever")
B.refuseSend = false
slash(B, "HANGOUTSAY", "back again")
advance(1)
check(lastGotIn(A, GEN_NAME).text == "back again", "the next line goes out")

print("the chat tab's copy of a line isn't shown twice")
mark = #A.got
slash(B, "HANGOUTSAY", "only once please")
advance(3)
check(countGot(A, "only once please", mark) == 1, "A has the channel in a chat tab too, and sees the line once")
slash(B, "HANGOUTSAY", "lol")
slash(B, "HANGOUTSAY", "lol")
advance(3)
check(countGot(A, "lol", mark) == 2 and countGot(C, "lol", mark) == 2, "but the same thing said twice shows twice")

print("when the game only tells the chat tab")
joinClub(GBB, "ash vale", "Ash", "WARRIOR")
local D = newClient("Ash", "Vale", "WARRIOR")
D.noClubEvents = true
D.chatChannels = { ["101:1"] = 5 }
spyChat(D)
advance(12)
local genD = D.ns.Room.byName(GEN_NAME).id
D.ns.UI.selectRoom(genD)
mark = #D.got
slash(A, "HANGOUTSAY", "hi ash")
advance(3)
check(countGot(D, "hi ash", mark) == 1 and lastGot(D).name == "Moorwyn", "D still gets the line, from the chat tab")
slash(D, "HANGOUTSAY", "hello from ash")
advance(3)
check(lastGot(D).text == "hello from ash" and lastGot(D).mine, "and its own lines, as its own")
D.ns.Room.loadHistory(genD)
local copies = 0
for _, e in ipairs(D.ns.Room.history(genD)) do if e.x == "hi ash" then copies = copies + 1 end end
check(copies == 1, "reading the history later doesn't add the line a second time")

D.noClubEvents, D.clubDelay = false, 3     -- now the group message turns up late
mark = #D.got
slash(A, "HANGOUTSAY", "late twin")
advance(5)
check(countGot(D, "late twin", mark) == 1, "a group message arriving after its chat tab copy isn't shown again")
local keyed = false
for _, e in ipairs(D.ns.Room.history(genD)) do if e.x == "late twin" and e.k then keyed = true end end
check(keyed, "it just gives the line shown already its proper id")
D.clubDelay = nil

print("a held line Battle.net refuses once the fight is over")
B.lockdown = true
B.notes = {}
slash(B, "HANGOUTSAY", "held then refused")
advance(2)
B.refuseSend = true
B.lockdown = false
advance(2)
check(noted(B, "didn't take that line") and B.ns.Room.queued() == 0, "it's dropped with a note, not kept forever")
B.refuseSend = false
slash(B, "HANGOUTSAY", "and on we go")
advance(1)
check(lastGotIn(A, GEN_NAME).text == "and on we go", "and the next line goes out")

print("a channel in your chat isn't copied there a second time")
A.ns.UI.hide()
local before = #A.chat._lines
slash(B, "HANGOUTSAY", "already in your chat tab")
advance(2)
check(#A.chat._lines == before, "gbb - General is in A's chat as /3, so the game shows it and Hangout doesn't")
slash(C, "HANGOUT", "switch night")
slash(C, "HANGOUTSAY", "owls only")
advance(2)
check(#A.chat._lines == before + 1 and A.chat._lines[1]:find("owls only", 1, true),
	"Night Owls isn't in A's chat, so that line is still copied")
A.ns.db.mode = "inline"
before = #A.chat._lines
slash(B, "HANGOUTSAY", "inline but native")
advance(2)
check(#A.chat._lines == before, "inline mode doesn't double it either")
A.ns.db.mode = "window"
A.ns.UI.show()
C.ns.UI.selectRoom(C.ns.Room.byName(GEN_NAME).id)

print("tabs: hide one, add it back with + or /ho add")
local lolA = A.ns.Room.byName(LOL_NAME).id
A.ns.Room.hide(lolA)
check(A.ns.Room.count() == 2 and not A.ns.Room.byName(LOL_NAME), "a tab can be taken away")
check(memberOf(GBB, A.key) ~= nil, "without leaving the group")
A.menu = nil
A.ns.UI.addMenu()
check(A.menu and #A.menu.items == 2 and A.menu.items[2].text == LOL_NAME, "+ offers just the channel that isn't a tab")
if A.menu and A.menu.items[2] then A.menu.items[2].fn() end
check(A.ns.Room.count() == 3 and A.ns.Room.get().name == LOL_NAME, "picking it adds the tab and brings it to the front")
slash(A, "HANGOUT", "hide")
check(not A.ns.Room.byName(LOL_NAME), "/ho hide takes the tab in front away")
slash(A, "HANGOUT", "add lol")
check(A.ns.Room.byName(LOL_NAME) ~= nil, "/ho add lol finds it by its channel name")
slash(A, "HANGOUT", "add nothing like it")
check(said(A, "No group channel called"), "an unknown name says so")
slash(A, "HANGOUT", "groups")
check(said(A, LOL_NAME, 8) and said(A, "(a tab)", 8), "/ho groups lists every channel and which are tabs")
A.menu = nil
A.ns.UI.addMenu()
check(A.menu == nil and said(A, "is a tab already"), "+ with nothing left to add says so")
slash(A, "HANGOUT", "create Raid Crew")
check(said(A, "Battle.net app"), "/ho create points at making a group in Battle.net")
slash(A, "HANGOUT", "invite Lyra")
check(said(A, "Battle.net app"), "and so does /ho invite")

print("a channel renamed in Battle.net follows along")
GBB.streams[2].name = "memes"
groups.changed(GBB, "CLUB_STREAM_UPDATED")
advance(1)
check(A.ns.Room.byName("gbb - memes") ~= nil and A.ns.Room.byName(LOL_NAME) == nil, "the tab is renamed")
GBB.streams[2].name = "lol"
groups.changed(GBB, "CLUB_STREAM_UPDATED")
advance(1)

print("leaving a group")
leaveClub(OWLS, C.key)
deliver(C, "CLUB_REMOVED", 202)
advance(1)
slash(C, "HANGOUT", "switch night")
mark = #A.got
slash(C, "HANGOUTSAY", "hello?")
advance(1)
check(said(C, "isn't one of your group channels any more"), "talking there says you've left")
check(countGot(A, "hello?", mark) == 0, "and nothing is sent")
joinClub(OWLS, C.key, "Lyra Brightwater", "MAGE")
deliver(C, "CLUB_ADDED", 202)
advance(1)
slash(C, "HANGOUTSAY", "back!")
advance(1)
check(lastGotIn(A, OWL_NAME) and lastGotIn(A, OWL_NAME).text == "back!", "rejoining puts the tab back to work")

print("the earlier marker sits above the lines it describes")
joinClub(OWLS, "elric thorne", "Elric Thorne", "WARRIOR")
local E = newClient("Elric", "Thorne", "WARRIOR")
spyChat(E)
advance(12)
local owlE = E.ns.Room.byName(OWL_NAME).id
check(#E.ns.Room.history(owlE) == #OWLS.messages[1], "a newcomer gets the channel's recent lines")
E.ns.UI.window()
E.pane._lines = {}
E.ns.UI.selectRoom(owlE)
local paneLines = E.pane._lines
check(#paneLines > 1, "history was drawn")
check((paneLines[#paneLines] or ""):find("earlier", 1, true) ~= nil, "the marker is the oldest line, not buried in the middle")

print("/hh talks in whichever tab is in front")
C.ns.UI.selectRoom(C.ns.Room.byName(LOL_NAME).id)
A.ns.UI.selectRoom(genA)
slash(A, "HANGOUT", "switch Night")
check(A.ns.Room.get().name == OWL_NAME, "/ho switch brings a tab to the front")
check(A.focused == "202:1", "and the game keeps that channel fresh")
slash(A, "HANGOUTSAY", "anyone up for dungeons")
advance(1)
check(lastGotIn(C, OWL_NAME).text == "anyone up for dungeons", "the line lands in Night Owls")
check(lastGotIn(C, LOL_NAME) == nil or lastGotIn(C, LOL_NAME).text ~= "anyone up for dungeons", "and not in gbb - lol")

print("unread badges")
local nightId = C.ns.Room.byName(OWL_NAME).id
local raidId = C.ns.Room.byName(LOL_NAME).id
check(C.ns.UI.unreadCount(nightId) > 0, "unread piles up for the room you're not looking at")
check(C.ns.UI.unreadCount(raidId) == 0, "nothing unread in the room that's in front")
C.ns.UI.selectRoom(nightId)
check(C.ns.UI.unreadCount(nightId) == 0, "looking at a room clears its badge")

print("taskbar flash while you're in another window")
C.ns.db.alerts.taskbar = true
C.ns.UI.selectRoom(raidId)
local flashes = C.flashes or 0
slash(A, "HANGOUTSAY", "ping")
advance(1)
check((C.flashes or 0) == flashes + 1, "WoW flashed in the taskbar once")
C.ns.db.alerts.taskbar = false
local quiet = C.flashes or 0
slash(A, "HANGOUTSAY", "ping again")
advance(1)
check((C.flashes or 0) == quiet, "and not at all when the alert is off")

print("animated emotes keep animating in the Hangout window")
B.env.TwitchEmotesAnimator_UpdateEmoteInFontString = function() B.animated = (B.animated or 0) + 1 end
B.pane.visibleLines = { newObject(B, "FontString"), newObject(B, "FontString") }
local tick = B.pane._scripts.OnUpdate
check(tick ~= nil, "the message pane has an animation tick")
tick(B.pane, 0.05)
check((B.animated or 0) == 2, "every visible line is handed to the Twitch Emotes animator")
B.animated = 0
tick(B.pane, 0.01)
check(B.animated == 0, "and it is throttled rather than running every frame")
B.ns.db.emotes = false
tick(B.pane, 0.05)
check(B.animated == 0, "nothing happens when emotes are turned off")
B.ns.db.emotes = true
B.env.TwitchEmotesAnimator_UpdateEmoteInFontString = nil
tick(B.pane, 0.05)
check(true, "and nothing breaks when Twitch Emotes isn't installed")

print("minimize: the window folds into a small box")
C.ns.UI.window()
slash(C, "HANGOUT", "min")
check(not window(C):IsShown(), "the window is out of the way")
local box = C.env.HangoutMiniFrame
check(box and box:IsShown(), "the small box is up")
check(not box.flashing, "sitting quietly to begin with")
local unreadBefore = C.ns.UI.unreadCount()
slash(A, "HANGOUTSAY", "psst")
advance(1)
check(C.ns.UI.unreadCount() == unreadBefore + 1, "a line while minimized counts as unread")
check(box.flashing, "the box flashes when a line arrives")
check(box.label:GetText():find(tostring(unreadBefore + 1), 1, true) ~= nil, "and shows how much you haven't read")
box._scripts.OnUpdate(box, 0.1)
check((box.glow._alpha or 0) > 0, "the flash is actually drawn")
box._scripts.OnClick(box, "LeftButton")
check(window(C):IsShown(), "clicking the box opens the window again")
check(not box:IsShown() and not box.flashing, "and the box goes away")
slash(C, "HANGOUT", "min")
check(box:IsShown(), "/ho min folds it away again")
slash(C, "HANGOUT", "")
check(window(C):IsShown() and not box:IsShown(), "/ho brings it back from minimized")
slash(C, "HANGOUT", "min")
box._scripts.OnClick(box, "RightButton")
check(not box:IsShown() and not window(C):IsShown(), "right-click puts it away entirely")
C.ns.UI.window()

print("emote names on hover")
B.env.Emoticons_OnHyperlinkEnter = function(_, link) B.hovered = link end
local hoverIn = B.pane._scripts.OnHyperlinkEnter
hoverIn(B.pane, "tel:KEKW", "[KEKW]")
check(B.hovered == "tel:KEKW", "an emote link goes to Twitch Emotes' own tooltip")
B.env.Emoticons_OnHyperlinkEnter = nil
hoverIn(B.pane, "tel:PepeLaugh", "[PepeLaugh]")
check(B.env.GameTooltip._text == "PepeLaugh", "and we name it ourselves when Twitch Emotes can't")

print("Enter goes back to wherever you last talked")
C.ns.UI.window()
slash(C, "HANGOUTSAY", "mine")
advance(1)
check(C.overrides["ENTER"] == "HANGOUT_FOCUS", "after talking here, Enter opens the Hangout box")
C.fire("CHAT_MSG_SAY", "hello world", C.name)
check(C.overrides["ENTER"] == nil, "after talking in say, Enter belongs to normal chat again")
slash(C, "HANGOUTSAY", "mine again")
check(C.overrides["ENTER"] == "HANGOUT_FOCUS", "and comes back when you talk here again")
C.ns.UI.hide()
check(C.overrides["ENTER"] == nil, "putting the window away hands the key back")
C.ns.UI.window()
slash(C, "HANGOUTSAY", "once more")
slash(C, "HANGOUT", "enter off")
check(C.overrides["ENTER"] == nil, "/ho enter off keeps it off")
slash(C, "HANGOUT", "enter on")
check(C.overrides["ENTER"] == "HANGOUT_FOCUS", "and on gives it back")

print("inline mode: room lines in your normal chat")
C.ns.UI.window()
slash(C, "HANGOUT", "mode inline")
advance(1)
check(not window(C):IsShown(), "no Hangout window in the way")
C.ns.UI.selectRoom(raidId)
local chatBefore = #C.chat._lines
local unreadBefore = C.ns.UI.unreadCount(nightId)
slash(A, "HANGOUTSAY", "inline please")
advance(1)
local inlineLine = C.chat._lines[1]
check(#C.chat._lines > chatBefore and inlineLine:find("inline please", 1, true), "the line lands in the normal chat")
check(inlineLine:find("[Night Owls]", 1, true) and not inlineLine:find("[Hangout]", 1, true), "styled like a channel line")
check(inlineLine:find("12:00", 1, true) == nil, "no timestamp of our own, so it matches your chat settings")
check(C.ns.UI.unreadCount(nightId) == unreadBefore, "an inline line adds no unread: it is already on screen")
C.env.SetItemRef("hangout:" .. nightId, "[Night Owls]", "LeftButton")
check(C.ns.Room.activeId() == nightId, "clicking the room name in chat brings that room to the front")
C.openedChat = nil
slash(C, "HANGOUT", "")
check(C.openedChat == "/hh ", "/ho opens the chat box ready to talk")
do
	-- 1.2.3 rewrote "/hh /" to "/" in Blizzard's chat box; that caused errors, so 1.2.4
	-- leaves the chat box alone again.
	local box = C.env.ChatFrame1.editBox
	box._text = "/hh /"
	local hook = box._scripts.OnTextChanged
	if hook then hook(box, true) end
	check(box._text == "/hh /", "Hangout doesn't change what you type in the normal chat box")
end
check(C.overrides["ENTER"] == "HANGOUT_FOCUS", "and Enter still belongs to the room while you are talking here")
slash(C, "HANGOUT", "mode window")
advance(1)
check(window(C):IsShown(), "and back to the window")

print("picking the colour Hangout draws itself in")
check(C.ns.HEX == "ffffb873", "it starts out the soft orange")
C.ns.UI.setColor(0, 1, 0)
check(C.ns.R == 0 and C.ns.G == 1 and C.ns.B == 0, "a colour can be set")
check(C.ns.HEX == "ff00ff00", "and the hex Hangout writes with follows it")
check(C.ns.db.color[2] == 1, "and it is remembered")
slash(C, "HANGOUT", "color ffb873")
check(C.ns.HEX == "ffffb873", "/ho color takes a hex colour")
C.ns.UI.setColor(0.2, 0.4, 0.6)
slash(C, "HANGOUT", "color reset")
check(C.ns.HEX == "ffffb873", "/ho color reset puts the original back")
C.picked = { 1, 0, 0 }
C.ns.UI.chooseColor()
check(C.colorInfo ~= nil, "/ho color opens Blizzard's picker")
C.colorInfo.swatchFunc()
check(C.ns.HEX == "ffff0000", "and what you pick in it is applied")
C.colorInfo.cancelFunc()
check(C.ns.HEX == "ffffb873", "cancelling puts back what you had")

print("every setting says what it does")
C.ns.UI.settings()
local panel = C.env.HangoutSettings
local explained, bare = 0, 0
for _, f in ipairs(C.frames) do
	if f._parent == panel and f._scripts.OnEnter then
		C.env.GameTooltip._text = nil
		f._scripts.OnEnter(f)
		local text = C.env.GameTooltip._text
		if text and text ~= "" then explained = explained + 1 else bare = bare + 1 end
	end
end
check(bare == 0, ("nothing in the panel is left unexplained (%d bare)"):format(bare))
check(explained >= 15, ("every row and its buttons explain themselves (%d of them)"):format(explained))
C.ns.UI.settings()

print("a stray slash command never reaches the room")
slash(C, "HANGOUTSAY", "/hh kekw")
advance(1)
local strayTo = C.ns.Room.get().name
check(lastGotIn(A, strayTo).text == "kekw", "/hh in front of the message is dropped")
slash(C, "HANGOUTSAY", "/hh /hh still here")
advance(1)
check(lastGotIn(A, strayTo).text == "still here", "even when it got doubled up")
slash(C, "HANGOUTSAY", "/hhx not a command")
advance(1)
check(lastGotIn(A, strayTo).text == "/hhx not a command", "but a word that merely starts with it is left alone")

print("the emote picker putting the line back together")
local pbox = B.env.HangoutInputBox
local function typed(text)
	pbox:SetText(text)
	pbox._scripts.OnTextChanged(pbox, true)
end
local function picked(wrongly, suggestion)
	pbox:SetText(wrongly)
	B.picker.settings.onSuggestionApplied(suggestion)
	return strtrim(pbox:GetText())
end

typed("hello guys :wav")
check(picked("/hh WAVE", "WAVE") == "hello guys WAVE", "words between the command and the emote survive")
typed("/hh hello guys :wav")
check(picked("/hh hello guys /hh WAVE", "WAVE") == "/hh hello guys WAVE", "a repeated command is dropped")
typed("")
check(picked("one two one two KEKW", "KEKW") == "one two KEKW", "a repeated prefix is undone even without the original")
typed("already right KEKW")
check(picked("already right KEKW", "KEKW") == "already right KEKW", "a line that is already right is left alone")
B.ns.db.emoteFix = false
typed("x :wav")
check(picked("/hh WAVE", "WAVE") == "/hh WAVE", "and nothing is touched when the repair is off")
B.ns.db.emoteFix = true
pbox:SetText("")

print("the same repair on Blizzard's own chat box")
local cbox = B.env.ChatFrame1.editBox
cbox.settings = { addSpace = true, onSuggestionApplied = function() end }
B.ns.UI.watchChatPickers()
cbox:SetText("hello guys :wav")
cbox._scripts.OnTextChanged(cbox, true)
cbox:SetText("/hh WAVE")
cbox.settings.onSuggestionApplied("WAVE")
check(strtrim(cbox:GetText()) == "hello guys WAVE", "/hh hello guys :wav keeps your words in normal chat")
cbox:SetText("lol :kek")
cbox._scripts.OnTextChanged(cbox, true)
cbox:SetText("lol lol KEKW")
cbox.settings.onSuggestionApplied("KEKW")
check(strtrim(cbox:GetText()) == "lol KEKW", "and an ordinary line stops repeating itself")

print("slash commands work in the Hangout box")
C.ns.UI.window()
local cmdbox = C.env.HangoutInputBox
local mark = #A.got
C.sentCommand = nil
cmdbox:SetText("/wave")
cmdbox._scripts.OnEnterPressed(cmdbox)
advance(1)
check(C.sentCommand == "/wave", "/wave is handed to the game instead of being said")
check(#A.got == mark, "and nothing is sent to the room")
check(cmdbox:GetText() == "", "the box is cleared either way")
C.sentCommand = nil
cmdbox:SetText("not a command")
cmdbox._scripts.OnEnterPressed(cmdbox)
advance(1)
check(C.sentCommand == nil, "an ordinary line is still talked, not run")
local saidTo = C.ns.Room.get().name
check(lastGotIn(A, saidTo).text == "not a command", "and it reaches the room")
cmdbox:SetText("/hh through the command")
cmdbox._scripts.OnEnterPressed(cmdbox)
advance(1)
check(lastGotIn(A, saidTo).text == "through the command", "/hh typed in the box talks to the room")

print("the box steps back out after you send")
C.ns.UI.window()
local typebox = C.env.HangoutInputBox
typebox:SetFocus()
typebox:SetText("bye")
typebox._scripts.OnEnterPressed(typebox)
advance(1)
check(not typebox:HasFocus(), "the cursor leaves the box once the line is sent")
check(typebox:GetText() == "", "and the box is empty again")
check(C.overrides["ENTER"] == "HANGOUT_FOCUS", "so Enter opens it again for the next line")
local sentTo = C.ns.Room.get().name
check(lastGotIn(A, sentTo) and lastGotIn(A, sentTo).text == "bye", "and the line still went out to " .. sentTo)
C.ns.db.keepTyping = true
typebox:SetFocus()
typebox:SetText("and another")
typebox._scripts.OnEnterPressed(typebox)
advance(1)
check(typebox:HasFocus(), "unless you turn on keep typing")
C.ns.db.keepTyping = false

print("settings: text size and background")
local wasFont = C.ns.UI.fontSize()
check(C.ns.UI.setFontSize(18) == 18, "text size can be set")
check(C.pane._font and C.pane._font[2] == 18, "and reaches the message pane")
check(C.ns.UI.setFontSize(99) == 24, "silly sizes are clamped")
C.ns.UI.setFontSize(wasFont)
check(C.ns.UI.setOpacity(0.5) == 0.5, "background opacity can be set")
check(C.env.HangoutFrame._backdropAlpha == 0.5, "and reaches the window")
slash(C, "HANGOUT", "opacity 70")
check(math.abs(C.ns.db.opacity - 0.7) < 0.001, "/ho opacity 70 means 70 per cent")
check(C.ns.UI.setOpacity(0.01) == 0.1, "and it can never go fully invisible")
C.ns.UI.setOpacity(0.85)
C.ns.UI.settings()
check(C.env.HangoutSettings and C.env.HangoutSettings:IsShown(), "the settings panel opens")
C.ns.UI.settings()
check(not C.env.HangoutSettings:IsShown(), "and closes again")

print("old lines fade when the room goes quiet")
do
	local pane, win, box = C.pane, C.env.HangoutFrame, C.env.HangoutInputBox
	local function wakes() return pane._wakes or 0 end
	local function tick() pane._scripts.OnUpdate(pane, 0.3) end
	box:ClearFocus()
	C.ns.UI.window()
	check(C.ns.db.fade == true and C.ns.UI.fadeAfter() == 60, "fading is on by default, after a minute of quiet")
	check(pane._fading == true and pane._timeVisible == 60 and pane._fadeDuration == 3,
		"the message pane fades its lines like Blizzard's chat")

	local here = C.ns.Room.activeId()
	local w = wakes()
	A.ns.Room.say("anyone around?", here)
	advance(2)
	check(lastGot(C).text == "anyone around?", "(a line arrives in the room C is looking at)")
	check(wakes() > w, "someone talking brings the whole conversation back")

	local other
	for _, r in ipairs(C.ns.Room.ordered()) do if r.id ~= here then other = r.id end end
	if other then
		w = wakes()
		C.ns.UI.chat(other, "Moorwyn Stormgaard", "MAGE", "over here", 0, false)
		check(wakes() == w, "a line in a room you aren't looking at leaves the pane alone")
		w = wakes()
		C.ns.UI.selectRoom(other)
		check(wakes() > w, "switching rooms shows its lines")
		C.ns.UI.selectRoom(here)
	end

	tick()
	w = wakes()
	win._mouseOver = true
	tick()
	check(wakes() == w + 1, "resting the mouse on the window brings the lines back")
	tick()
	tick()
	check(wakes() == w + 1, "without redrawing them over and over")
	advance(31)
	tick()
	check(wakes() == w + 2, "and keeps them up for as long as the mouse stays")
	win._mouseOver = false
	tick()
	w = wakes()
	advance(40)
	tick()
	check(wakes() == w, "once the mouse leaves, they're left to fade")
	box:SetFocus()
	tick()
	check(wakes() == w + 1, "typing in the box keeps them up too")
	box:ClearFocus()
	tick()

	C.ns.UI.hide()
	w = wakes()
	C.ns.UI.window()
	check(wakes() > w, "opening the window shows the lines again")

	slash(C, "HANGOUT", "fade off")
	check(C.ns.db.fade == false and pane._fading == false, "/ho fade off keeps every line up")
	w = wakes()
	A.ns.Room.say("still here", here)
	advance(2)
	win._mouseOver = true
	tick()
	win._mouseOver = false
	check(wakes() == w, "and nothing wakes lines that never fade")
	slash(C, "HANGOUT", "fade 30")
	check(C.ns.db.fade == true and C.ns.UI.fadeAfter() == 30 and pane._timeVisible == 30,
		"/ho fade 30 turns it back on after 30 seconds of quiet")
	slash(C, "HANGOUT", "fade 99999")
	check(C.ns.UI.fadeAfter() == 600, "silly times are clamped")
	slash(C, "HANGOUT", "status")
	local said = false
	for i = 1, 12 do
		if (C.chat._lines[i] or ""):find("old lines fade: after 10m", 1, true) then said = true end
	end
	check(said, "/ho status says how fading is set")

	C.ns.UI.setFadeAfter(60)
	check(C.ns.UI.stepFadeAfter(1) == 90 and C.ns.UI.stepFadeAfter(-1) == 60, "the settings stepper walks 60s, 90s and back")
	C.ns.UI.setFadeAfter(50)
	check(C.ns.UI.stepFadeAfter(-1) == 45, "an odd time steps to the nearest one")
	C.ns.UI.setFadeAfter(600)
	check(C.ns.UI.stepFadeAfter(1) == 600, "and stops at the ends")
	check(C.ns.UI.fadeLabel(45) == "45s" and C.ns.UI.fadeLabel(120) == "2m" and C.ns.UI.fadeLabel(150) == "2m30",
		"times read naturally")
	C.ns.UI.setFadeAfter(60)

	C.ns.UI.settings()
	local button
	for _, f in ipairs(C.frames) do
		if f._parent == C.env.HangoutSettings and (f._text or ""):find("^Fade old lines") then button = f end
	end
	check(button ~= nil and button._text:find("on", 1, true) ~= nil, "the settings panel has a Fade old lines switch")
	if button then
		button._scripts.OnClick(button)
		check(C.ns.db.fade == false and pane._fading == false, "clicking it turns fading off")
		check(button._text:find("off", 1, true) ~= nil, "and the button says so")
		button._scripts.OnClick(button)
		check(C.ns.db.fade == true, "and on again")
	end
	C.ns.UI.settings()
end

print("1.x rooms are left alone")
local old = {
	room = {
		id = "oldroom123", name = "Old Gang",
		roster = { ["keeper oldsave"] = { n = "Keeper Oldsave", t = 1, c = "MAGE" } },
	},
	history = { { t = 1, n = "Keeper Oldsave", c = "MAGE", x = "from the old days" } },
}
local K = newClient("Keeper", "Oldsave", "MAGE", false, old)
advance(12)
check(K.ns.Room.count() == 0 and K.ns.Room.byName("Old Gang") == nil, "an old whisper room isn't a tab")
check(K.env.HangoutCharDB.rooms.oldroom123 and #K.env.HangoutCharDB.histories.oldroom123 == 1,
	"but it is still saved, so going back to 1.2.4 finds it")

print("the welcome and /ho help")
local F = newClient("Fresh", "Start", "WARRIOR")
advance(12)
local greeted = false
for _, l in ipairs(F.chat._lines) do if l:find("/ho help", 1, true) then greeted = true end end
check(greeted, "a new player is pointed at /ho help")
check(F.ns.db.welcomedGroups, "the greeting is only said once")
local helpMark = #F.chat._lines
slash(F, "HANGOUT", "help")
check(#F.chat._lines > helpMark + 8, "/ho help lists the commands")
slash(F, "HANGOUT", "rooms")
check(said(F, "No group channels as tabs yet", 1), "/ho rooms with none points at /ho groups")
slash(F, "HANGOUT", "groups")
check(said(F, "not in any Battle.net groups", 1), "/ho groups with none says where to make one")
F.ns.UI.window()
slash(F, "HANGOUTSAY", "hello?")
check(said(F, "No group channel to talk in yet", 1), "talking with no tabs says what to do")
F.menu = nil
F.ns.UI.addMenu()
check(F.menu == nil, "+ has nothing to offer")
helpMark = #F.chat._lines
slash(F, "HANGOUT", "nonsense")
check(#F.chat._lines > helpMark + 8, "an unknown command shows the help too")

print("room limit")
local streams = {}
for i = 1, 10 do streams[i] = { i, "channel " .. i } end
local BIG = newClub(404, "Big Group", "big", 0, streams)
joinClub(BIG, "gale wren", "Gale", "MAGE")
local G = newClient("Gale", "Wren", "MAGE")
spyChat(G)
advance(12)
check(G.ns.Room.count() == G.ns.Room.MAX_ROOMS, ("no more than %d tabs"):format(G.ns.Room.MAX_ROOMS))
check(G.ns.Room.byName("big - channel 2") and not G.ns.Room.byName("big - channel 9"),
	"channels keep the group's own order (2 comes before 10)")
slash(G, "HANGOUT", "add channel 10")
check(G.ns.Room.count() == G.ns.Room.MAX_ROOMS and said(G, "Remove one first", 1), "and adding a ninth says so")

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
