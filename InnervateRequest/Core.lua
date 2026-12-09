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
    message = "Innervate please! - {name}",
    soundAsk = true,                              -- sound when I click a druid
    soundReceive = true,                          -- sound when someone asks me (druids)
    soundReceived = true,                         -- sound when I receive the Innervate I asked for
    receivedSoundType = "kit",                    -- "kit" (PlaySound) or "file" (PlaySoundFile)
    receivedSoundId = 8960,                       -- placeholder until the Electrical Spark ID is set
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
    myAsks = {},         -- [druidKey] = time I asked them
    lastReceived = 0,
    innTarget = nil,     -- target of my in-flight Innervate cast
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
function ns.Key(name) return name and Ambiguate(name, "none") end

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

-- Same sound InnervateCaller uses for its alert.
function ns.PlayAlertSound()
    PlaySound((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master")
end

function ns.PlayReceivedSound()
    local db = ns.db
    if db.receivedSoundType == "file" then
        pcall(PlaySoundFile, db.receivedSoundId, "Master")
    else
        pcall(PlaySound, db.receivedSoundId, "Master")
    end
end

local function MyKey() return ns.Key(UnitName("player")) end

------------------------------------------------------------------------
-- Addon communication
------------------------------------------------------------------------
local function Channel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end

local function Send(msg)
    local ch = Channel()
    if ch then pcall(C_ChatInfo.SendAddonMessage, ns.PREFIX, msg, ch) end
end

------------------------------------------------------------------------
-- Cooldown tracking
------------------------------------------------------------------------
local function OwnCooldownInfo()
    local start, dur
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(ns.SPELL_ID)
        if info then start, dur = info.startTime, info.duration end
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
        ns.Print(("%s is %s."):format(Ambiguate(entry.name, "short"), avail == "dead" and "dead" or "offline"))
        return
    end
    local now = GetTime()
    if now - state.lastGlobal < WHISPER_GLOBAL then return end
    if state.lastWhisper[entry.key] and now - state.lastWhisper[entry.key] < WHISPER_PER_DRUID then
        ns.Print(("You already asked %s a moment ago."):format(Ambiguate(entry.name, "short")))
        return
    end

    local me = UnitName("player")
    local msg = (ns.db.message or ns.defaults.message)
    msg = msg:gsub("{name}", me):gsub("{druid}", (Ambiguate(entry.name, "short")))
    msg = msg:sub(1, 200)

    state.lastGlobal = now
    state.lastWhisper[entry.key] = now
    state.requests[entry.key] = { by = me, t = now }
    state.myAsks[entry.key] = now
    SendChatMessage(msg, "WHISPER", nil, entry.name)
    Send("REQ:" .. entry.key .. ":" .. me)
    ns.Print("Request sent to " .. Ambiguate(entry.name, "short") .. ".")
    if ns.db.soundAsk then ns.PlayAlertSound() end
    if ns.Refresh then ns.Refresh() end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local events = CreateFrame("Frame")
ns.events = events

-- fromKey: the druid, when known (addon message); nil when detected from the buff.
local function OnInnervateReceived(fromKey)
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
    if ns.db.soundReceived then ns.PlayReceivedSound() end
    ns.Print("You received Innervate" .. (fromKey and (" from " .. Ambiguate(fromKey, "short")) or "") .. "!")
end

local function OnSpellCast(unit, spellID)
    if ns.IsSecret(spellID) or spellID ~= ns.SPELL_ID then return end
    local name = unit and Clean(GetUnitName(unit, true))
    if not name then return end
    local key = ns.Key(name)

    if IsSame(unit, "player") then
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
    if prefix ~= ns.PREFIX or not sender then return end
    local senderKey = ns.Key(sender)
    if senderKey == MyKey() then return end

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
            state.requests[a] = { by = Ambiguate(b, "short"), t = GetTime() }
            if a:lower() == MyKey():lower() and ns.AddIncoming then
                ns.AddIncoming(senderKey, Ambiguate(sender, "short"))
            end
        end
    elseif kind == "GIVE" then
        if a:lower() == MyKey():lower() then OnInnervateReceived(senderKey) end
    elseif kind == "VER" then
        if not state.versionWarned and VersionNumber(a) > VersionNumber(ns.VERSION) then
            state.versionWarned = true
            ns.Print(("A newer version (%s) is in use in your group."):format(a))
        end
    end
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
    else
        OnRosterChange()
    end
end)
