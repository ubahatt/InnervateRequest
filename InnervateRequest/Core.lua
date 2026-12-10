local ADDON, ns = ...

------------------------------------------------------------------------
-- Constants & defaults
------------------------------------------------------------------------
ns.SPELL_ID   = 29166        -- Innervate
ns.DEFAULT_CD = 360          -- fallback cooldown (seconds) until a real one is learned
ns.PREFIX     = "INNVREQ"

ns.defaults = {
    point = "CENTER", relPoint = "CENTER", x = 0, y = 200,
    scale = 1,
    locked = false,
    hidden = false,
    hideSolo = true,
    showUnavailable = true,
    sortBy = "name",                              -- "name" | "cooldown"
    skin = "modern",                              -- "modern" | "classic"
    combatGrid = true,                            -- druids: show the whole group in the request popup during combat
    grow = "down",                                -- "down" (top edge stays put) | "up" (bottom edge stays put)
    message = "Innervate please! - {name}",
    soundAsk = true,                              -- sound when I click a druid
    soundReceive = true,                          -- sound when someone asks me (druids)
    soundReceived = true,                         -- sound when I receive the Innervate I asked for
    receivedSoundType = "kit",                    -- legacy (pre-1.4.0) received sound; migrated into sounds.received
    receivedSoundId = 8960,
    inPoint = "CENTER", inRelPoint = "CENTER", inX = 0, inY = 80,
}

local state = {
    cdEnd = {},          -- [key] = { endTime, source = "self" | "addon" | "observed" }
    requests = {},       -- [druidKey] = { by, t }
    lastWhisper = {},    -- [druidKey] = time
    lastGlobal = 0,
    learnedCD = nil,
    lastVersionPing = 0,
    versionWarned = false,
    msgLog = {},         -- last few addon messages received (for /innreq debug)
    myAsks = {},         -- [druidKey] = time I asked them
    lastReceived = 0,
    innTarget = nil,     -- target of my in-flight Innervate cast
    lastOwnCast = 0,     -- when I last saw my own Innervate cast
    combatStart = nil,   -- when the current fight started (nil out of combat)
    users = {},          -- [key] = time: group members known to run this addon
}
ns.state = state

local WHISPER_PER_DRUID = 10
local WHISPER_GLOBAL    = 3
local REQUEST_SHOWN_FOR = 20
local ASK_VALID         = 300   -- seconds an ask stays "open" for the received-alert

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
function ns.IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) end
-- Names on this client can be two words ("First Last"), and addon messages may
-- report the same player as "First-Last". Everything is compared through one
-- canonical form so the two always match.
function ns.Key(name)
    if not name or ns.IsSecret(name) then return nil end
    name = strtrim(name)
    name = name:gsub("%-", " ")
    name = name:gsub("%s+", " ")
    return name:lower()
end

function ns.Display(name)
    if not name or ns.IsSecret(name) then return "?" end
    name = strtrim(name)
    name = name:gsub("%-", " ")
    return name
end

-- Returns v, or nil when the game has marked the value as secret.
local function Clean(v)
    if ns.IsSecret(v) then return nil end
    return v
end

-- UnitIsUnit that never errors on secret results.
local function IsSame(unit, other)
    return Clean(UnitIsUnit(unit, other)) == true
end
function ns.Print(msg) print("|cffff7d0aInnervate Request:|r " .. msg) end

local function GetVersion()
    local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return fn and fn(ADDON, "Version") or "0.0.0"
end
ns.VERSION = GetVersion()

local function VersionNumber(v)
    local a, b, c = tostring(v):match("^(%d+)%.(%d+)%.?(%d*)")
    return (tonumber(a) or 0) * 10000 + (tonumber(b) or 0) * 100 + (tonumber(c) or 0)
end

function ns.FormatTime(seconds)
    seconds = math.floor(seconds + 0.5)
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

ns.Clean, ns.IsSame = Clean, IsSame

-- Custom sounds: .ogg files the player drops into this addon's Sounds folder.
-- Addons can't list a folder's contents, so each file has a fixed name the addon looks for.
-- The game only notices new files after a full restart, not a /reload.
local SOUND_DIR = "Interface\\AddOns\\" .. ADDON .. "\\Sounds\\"
ns.SOUND_DIR = SOUND_DIR
ns.CUSTOM_SLOTS = 5
ns.ADDON_SOUNDS = {
    { name = "Electrical Spark", path = SOUND_DIR .. "ElectricalSpark.ogg" },
}
for i = 1, ns.CUSTOM_SLOTS do
    ns.ADDON_SOUNDS[#ns.ADDON_SOUNDS + 1] = { slot = i, path = SOUND_DIR .. "Custom" .. i .. ".ogg" }
end

local READY_CHECK = 8960

-- Same sound InnervateCaller uses for its alert.
-- Each alert has its own chosen sound: ns.db.sounds[slot] = { kind = "kit"|"file", id = n or path }
-- slots: "ask" (I click a druid), "receive" (someone asks me), "received" (I got my Innervate)
-- A sound file that's missing (or not loaded yet) falls back to Ready Check, so an alert is never silent.
function ns.PlaySoundSpec(s)
    if not s or not s.id then return end
    if s.kind == "file" then
        local ok, willPlay = pcall(PlaySoundFile, s.id, "Master")
        if ok and willPlay then return true end
        pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or READY_CHECK, "Master")
        return false
    end
    pcall(PlaySound, s.id, "Master")
    return true
end

function ns.PlaySlot(slot)
    return ns.PlaySoundSpec(ns.db.sounds and ns.db.sounds[slot])
end

local soundList
function ns.ResetSoundList() soundList = nil end

function ns.CustomSoundName(i)
    local n = ns.db and ns.db.customNames and ns.db.customNames[i]
    if n and n ~= "" then return n end
    return "Custom " .. i
end

function ns.GetSoundList()
    if soundList then return soundList end
    local defs = {
        { "Raid Warning",          "RAID_WARNING",                 8959 },
        { "Ready Check",           "READY_CHECK",                  READY_CHECK },
        { "Level Up",              "LEVELUP",                      888  },
        { "Map Ping",              "MAP_PING",                     3175 },
        { "Whisper",               "TELL_MESSAGE",                 3081 },
        { "Quest Complete",        "IG_QUEST_LIST_COMPLETE" },
        { "Alarm Clock",           "ALARM_CLOCK_WARNING_3" },
        { "Toast Notification",    "UI_BNET_TOAST" },
        { "Queue Pop",             "PVP_THROUGH_QUEUE" },
        { "Boss Whisper Warning",  "UI_RAID_BOSS_WHISPER_WARNING" },
        { "Group Invite",          "IG_PLAYER_INVITE" },
        { "Auction Window",        "AUCTION_WINDOW_OPEN" },
    }
    soundList = {}
    local seen = {}
    for _, d in ipairs(defs) do
        local id = (SOUNDKIT and SOUNDKIT[d[2]]) or d[3]
        if id and not seen[id] then
            seen[id] = true
            soundList[#soundList + 1] = { name = d[1], kind = "kit", id = id }
        end
    end
    -- Files from the Sounds folder, listed after the game sounds.
    for _, d in ipairs(ns.ADDON_SOUNDS) do
        local name = d.slot and ns.CustomSoundName(d.slot) or d.name
        soundList[#soundList + 1] = { name = name, kind = "file", id = d.path, custom = d.slot ~= nil }
    end
    return soundList
end

local function SamePath(a, b)
    return type(a) == "string" and type(b) == "string" and a:lower():gsub("/", "\\") == b:lower():gsub("/", "\\")
end

function ns.SoundName(s)
    if not s then return "None" end
    for _, e in ipairs(ns.GetSoundList()) do
        if e.kind == s.kind and (e.id == s.id or SamePath(e.id, s.id)) then return e.name end
    end
    if type(s.id) == "string" then
        return "File: " .. (s.id:match("([^\\/]+)$") or s.id)
    end
    return ("Custom (%s %s)"):format(s.kind == "file" and "file" or "kit", tostring(s.id))
end

function ns.InitSounds()
    local db = ns.db
    db.sounds = db.sounds or {}
    local raid = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959
    db.sounds.ask = db.sounds.ask or { kind = "kit", id = raid }
    db.sounds.receive = db.sounds.receive or { kind = "kit", id = raid }
    if not db.sounds.received then
        -- Keep a custom ID set with the old (pre-1.4.0) commands; otherwise Ready Check.
        db.sounds.received = { kind = db.receivedSoundType or "kit", id = db.receivedSoundId or READY_CHECK }
    end
    db.customNames = db.customNames or {}
end

local function MyKey() return ns.Key(GetUnitName("player", true)) end

------------------------------------------------------------------------
-- Addon communication
------------------------------------------------------------------------
local function Channel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

-- During boss fights (and similar) the game blocks addons from sending or reading
-- chat and addon messages. These return true while that lockdown is on.
function ns.ChatLocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and Clean(locked) == true then return true end
    end
    return false
end

local function AddonMessagesLocked()
    if C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted then
        local ok, locked = pcall(C_ChatInfo.AreOutgoingAddonChatMessagesRestricted)
        if ok and Clean(locked) == true then return true end
    end
    return ns.ChatLocked()
end

local function Send(msg)
    local ch = Channel()
    if not ch or AddonMessagesLocked() then return false end
    local ok = pcall(C_ChatInfo.SendAddonMessage, ns.PREFIX, msg, ch)
    return ok
end

------------------------------------------------------------------------
-- Cooldown tracking
------------------------------------------------------------------------
local function OwnCooldownInfo()
    local start, dur
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(ns.SPELL_ID)
        if info and not ns.IsSecret(info) then start, dur = info.startTime, info.duration end
    elseif GetSpellCooldown then
        start, dur = GetSpellCooldown(ns.SPELL_ID)
    end
    if start == nil or dur == nil or ns.IsSecret(start) or ns.IsSecret(dur) then return nil end
    return start, dur
end

local function OwnRemaining()
    local start, dur = OwnCooldownInfo()
    if not start then return nil end
    if dur <= 2 or start == 0 then return 0 end   -- ignore the global cooldown
    return math.max(0, start + dur - GetTime())
end

-- Returns remaining seconds and the source of the number, or nil when unknown.
function ns.GetCooldown(entry)
    if entry.isPlayer then
        local r = OwnRemaining()
        if r then return r, "self" end
    end
    local e = state.cdEnd[entry.key]
    if e then return math.max(0, e.endTime - GetTime()), e.source end
    return nil
end

function ns.TotalCooldown() return state.learnedCD or ns.DEFAULT_CD end

------------------------------------------------------------------------
-- Roster
------------------------------------------------------------------------
function ns.GetDruids()
    local list = {}
    local function consider(unit)
        if Clean(UnitExists(unit)) ~= true then return end
        local _, class = UnitClass(unit)
        class = Clean(class)
        if class ~= "DRUID" then return end
        local name = Clean(GetUnitName(unit, true))
        if not name then return end
        list[#list + 1] = {
            unit = unit, name = name, key = ns.Key(name),
            isPlayer = IsSame(unit, "player"),
        }
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do consider("raid" .. i) end
    else
        consider("player")
        if IsInGroup() then
            for i = 1, GetNumGroupMembers() - 1 do consider("party" .. i) end
        end
    end
    return list
end

function ns.Availability(entry)
    if Clean(UnitIsConnected(entry.unit)) == false then return "offline" end
    if Clean(UnitIsDeadOrGhost(entry.unit)) == true then return "dead" end
end

function ns.InRange(entry)
    if entry.isPlayer then return true end
    local ok, inRange, checked = pcall(UnitInRange, entry.unit)
    if ok then
        inRange, checked = Clean(inRange), Clean(checked)
        if checked == true and inRange ~= nil then return inRange and true or false end
    end
    return true
end

function ns.ActiveRequest(entry)
    local r = state.requests[entry.key]
    if r and GetTime() - r.t < REQUEST_SHOWN_FOR then return r.by end
end

------------------------------------------------------------------------
-- Requesting an Innervate
------------------------------------------------------------------------
function ns.Request(entry)
    if entry.isPlayer then
        ns.Print("That's your own Innervate.")
        return
    end
    local avail = ns.Availability(entry)
    if avail then
        ns.Print(("%s is %s."):format(ns.Display(entry.name), avail == "dead" and "dead" or "offline"))
        return
    end
    if ns.ChatLocked() then
        ns.Print("The game is blocking addon chat right now (boss fight). Ask again when the fight ends, or ask in voice.")
        return
    end
    local now = GetTime()
    if now - state.lastGlobal < WHISPER_GLOBAL then return end
    if state.lastWhisper[entry.key] and now - state.lastWhisper[entry.key] < WHISPER_PER_DRUID then
        ns.Print(("You already asked %s a moment ago."):format(ns.Display(entry.name)))
        return
    end

    local me = ns.Display(GetUnitName("player", true))
    local msg = (ns.db.message or ns.defaults.message)
    msg = msg:gsub("{name}", me):gsub("{druid}", (ns.Display(entry.name)))
    msg = msg:sub(1, 200)

    state.lastGlobal = now
    state.lastWhisper[entry.key] = now
    state.requests[entry.key] = { by = me, t = now }
    state.myAsks[entry.key] = now
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    local ok = pcall(send, msg, "WHISPER", nil, entry.name)
    if not ok then
        state.lastWhisper[entry.key], state.requests[entry.key], state.myAsks[entry.key] = nil, nil, nil
        ns.Print("Couldn't send the whisper to " .. ns.Display(entry.name) .. ". The game may be blocking addon chat right now.")
        return
    end
    Send("REQ:" .. entry.key .. ":" .. me)
    ns.Print("Request sent to " .. ns.Display(entry.name) .. ".")
    if ns.db.soundAsk then ns.PlaySlot("ask") end
    if ns.Refresh then ns.Refresh() end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local events = CreateFrame("Frame")
ns.events = events

-- fromKey: the druid, when known (addon message); nil when detected from the buff.
local function OnInnervateReceived(fromKey, fromName)
    local now = GetTime()
    if now - state.lastReceived < 3 then return end
    local valid = false
    if fromKey then
        local t = state.myAsks[fromKey]
        valid = t ~= nil and now - t < ASK_VALID
    else
        for _, t in pairs(state.myAsks) do
            if now - t < ASK_VALID then valid = true break end
        end
    end
    if not valid then return end

    wipe(state.myAsks)
    state.lastReceived = now
    if ns.db.soundReceived then ns.PlaySlot("received") end
    ns.Print("You received Innervate" .. (fromName and (" from " .. fromName) or "") .. "!")
end

local function OnSpellCast(unit, spellID)
    if ns.IsSecret(spellID) or spellID ~= ns.SPELL_ID then return end
    local name = unit and Clean(GetUnitName(unit, true))
    if not name then return end
    local key = ns.Key(name)

    if IsSame(unit, "player") then
        state.lastOwnCast = GetTime()
        if ns.ClearIncoming then ns.ClearIncoming() end
        local target = state.innTarget
        state.innTarget = nil
        if target and target ~= "" and ns.Key(target) ~= MyKey() then Send("GIVE:" .. ns.Key(target)) end
        C_Timer.After(0.3, function()
            local _, dur = OwnCooldownInfo()
            local cd = (dur and dur > 10) and dur or state.learnedCD or ns.DEFAULT_CD
            state.learnedCD = cd
            state.cdEnd[key] = { endTime = GetTime() + cd, source = "self" }
            Send("CAST:" .. math.floor(cd))
            if ns.Refresh then ns.Refresh() end
        end)
    else
        local current = state.cdEnd[key]
        -- don't overwrite a fresh, exact number from the druid's own addon
        if not (current and current.source == "addon" and current.endTime - GetTime() > ns.TotalCooldown() - 3) then
            state.cdEnd[key] = { endTime = GetTime() + ns.TotalCooldown(), source = "observed" }
        end
    end
end

local function OnAddonMessage(prefix, msg, _, sender)
    -- During chat lockdown the game hands addons hidden ("secret") values here, and
    -- comparing one throws an error. CHAT_MSG_ADDON fires for every addon's messages.
    if ns.IsSecret(prefix) or ns.IsSecret(msg) or ns.IsSecret(sender) then return end
    if prefix ~= ns.PREFIX or not sender or type(msg) ~= "string" then return end
    local log = state.msgLog
    log[#log + 1] = { t = GetTime(), sender = tostring(sender), text = tostring(msg) }
    if #log > 8 then table.remove(log, 1) end
    local senderKey, myKey = ns.Key(sender), MyKey()
    if not senderKey or not myKey or senderKey == myKey then return end
    -- Anyone who sends us one of these messages runs the addon.
    local newUser = state.users[senderKey] == nil
    state.users[senderKey] = GetTime()
    if newUser and ns.RefreshIncoming then ns.RefreshIncoming() end

    local kind, a, b = msg:match("^(%u+):([^:]*):?(.*)$")
    if kind == "CAST" then
        local dur = tonumber(a)
        if dur and dur > 10 and dur < 3600 then
            state.learnedCD = dur
            state.cdEnd[senderKey] = { endTime = GetTime() + dur, source = "addon" }
        end
    elseif kind == "CD" then
        local rem = tonumber(a)
        if rem and rem >= 0 and rem < 3600 then
            state.cdEnd[senderKey] = { endTime = GetTime() + rem, source = "addon" }
        end
    elseif kind == "REQ" then
        if a ~= "" and b ~= "" then
            state.requests[a] = { by = ns.Display(b), t = GetTime() }
            if a:lower() == myKey and ns.AddIncoming then
                ns.AddIncoming(senderKey, ns.Display(sender))
            end
        end
    elseif kind == "GIVE" then
        if a:lower() == myKey then OnInnervateReceived(senderKey, ns.Display(sender)) end
    elseif kind == "VER" then
        -- Answer a newcomer's hello so they learn we run the addon too
        -- ("r" marks a reply, which is never answered, so this can't loop).
        if b ~= "r" then Send("VER:" .. ns.VERSION .. ":r") end
        if not state.versionWarned and VersionNumber(a) > VersionNumber(ns.VERSION) then
            state.versionWarned = true
            ns.Print(("A newer version (%s) is in use in your group."):format(a))
        end
    end
    if ns.Refresh then ns.Refresh() end
end

function ns.IsAddonUser(key)
    return key ~= nil and state.users[key] ~= nil
end

-- The game can hide my own spell casts during combat, so a cast may go unseen.
-- When the fight ends, check whether Innervate was used and catch everyone up.
local function OnCombatEnd()
    local started = state.combatStart
    state.combatStart = nil
    local _, class = UnitClass("player")
    if class ~= "DRUID" or not started then return end
    local start, dur = OwnCooldownInfo()
    if not start or not dur or dur <= 10 or start == 0 then return end
    if start >= started - 1 and state.lastOwnCast < started then
        -- Innervate was cast during the fight without us seeing it.
        state.lastOwnCast = start
        state.learnedCD = dur
        local key = MyKey()
        if key then state.cdEnd[key] = { endTime = start + dur, source = "self" } end
        if ns.ClearIncoming then ns.ClearIncoming() end
    end
    local r = OwnRemaining()
    if r and r > 0 then Send("CD:" .. math.floor(r)) end
    if ns.Refresh then ns.Refresh() end
end

local function OnRosterChange()
    local now = GetTime()
    if Channel() and now - state.lastVersionPing > 30 then
        state.lastVersionPing = now
        Send("VER:" .. ns.VERSION)
    end
    local _, class = UnitClass("player")
    if class == "DRUID" then
        local r = OwnRemaining()
        if r and r > 0 then Send("CD:" .. math.floor(r)) end
    end
    if ns.AssignIncomingSlots then ns.AssignIncomingSlots() end
    if ns.Refresh then ns.Refresh() end
end

events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if (...) ~= ADDON then return end
        InnervateRequestDB = InnervateRequestDB or {}
        for k, v in pairs(ns.defaults) do
            if InnervateRequestDB[k] == nil then InnervateRequestDB[k] = v end
        end
        ns.db = InnervateRequestDB
        ns.InitSounds()
        C_ChatInfo.RegisterAddonMessagePrefix(ns.PREFIX)

        if ns.InitUI then ns.InitUI() end
        if ns.InitIncoming then ns.InitIncoming() end
        if ns.InitOptions then ns.InitOptions() end

        events:UnregisterEvent("ADDON_LOADED")
        events:RegisterEvent("GROUP_ROSTER_UPDATE")
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
        events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        events:RegisterEvent("CHAT_MSG_ADDON")
        events:RegisterEvent("UNIT_FLAGS")
        events:RegisterEvent("PLAYER_REGEN_DISABLED")
        events:RegisterEvent("PLAYER_REGEN_ENABLED")
        events:RegisterUnitEvent("UNIT_AURA", "player")
        events:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, _, spellID = ...
        OnSpellCast(unit, spellID)
    elseif event == "CHAT_MSG_ADDON" then
        OnAddonMessage(...)
    elseif event == "UNIT_SPELLCAST_SENT" then
        local _, target, _, spellID = ...
        if not ns.IsSecret(spellID) and spellID == ns.SPELL_ID then state.innTarget = Clean(target) end
    elseif event == "UNIT_AURA" then
        -- Fallback for druids without the addon: spot the Innervate buff landing on me.
        local _, info = ...
        pcall(function()
            if type(info) ~= "table" or ns.IsSecret(info) or not info.addedAuras then return end
            for _, aura in ipairs(info.addedAuras) do
                if aura and Clean(aura.spellId) == ns.SPELL_ID then OnInnervateReceived(nil) return end
            end
        end)
    elseif event == "UNIT_FLAGS" then
        if ns.Refresh then ns.Refresh() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        state.combatStart = GetTime()
    elseif event == "PLAYER_REGEN_ENABLED" then
        OnCombatEnd()
    else
        OnRosterChange()
    end
end)


------------------------------------------------------------------------
-- /innreq debug
------------------------------------------------------------------------
function ns.Debug()
    local function P(m) print("|cff999999[debug]|r " .. m) end
    local _, class = UnitClass("player")
    local n1, n2 = UnitName("player")
    P(("v%s  class=%s"):format(tostring(ns.VERSION), tostring(class)))
    P(("GetUnitName=[%s]  UnitName=[%s][%s]  myKey=[%s]"):format(
        tostring(Clean(GetUnitName("player", true))), tostring(n1), tostring(n2), tostring(MyKey())))
    if ns.IncomingStatus then
        local built, assigned, pendingCount = ns.IncomingStatus()
        P(("request panel built=%s  slots assigned=%d  pending=%d"):format(tostring(built), assigned, pendingCount))
    end
    P(("sounds: ask=%s [%s]  receive=%s [%s]  innervate=%s [%s]"):format(
        tostring(ns.db.soundAsk), ns.SoundName(ns.db.sounds.ask),
        tostring(ns.db.soundReceive), ns.SoundName(ns.db.sounds.receive),
        tostring(ns.db.soundReceived), ns.SoundName(ns.db.sounds.received)))

    local function show(unit)
        if Clean(UnitExists(unit)) ~= true then return end
        local _, c = UnitClass(unit)
        local name = Clean(GetUnitName(unit, true))
        local key = ns.Key(name)
        P(("%s: [%s] key=[%s] class=%s addon=%s"):format(unit, tostring(name), tostring(key), tostring(Clean(c)),
            ns.IsAddonUser(key) and "yes" or "not seen"))
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do show("raid" .. i) end
    elseif IsInGroup() then
        for i = 1, GetNumGroupMembers() - 1 do show("party" .. i) end
    else
        P("not in a group")
    end

    if #state.msgLog == 0 then P("no addon messages received yet") end
    for _, m in ipairs(state.msgLog) do
        P(("%ds ago from [%s]: %s"):format(math.floor(GetTime() - m.t), m.sender, m.text))
    end
end
