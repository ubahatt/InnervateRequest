local ADDON, ns = ...

------------------------------------------------------------------------
-- Druid-side request list
--
-- When someone with this addon asks you for an Innervate, their name lights
-- up here with a button that casts Innervate on exactly that person.
--
-- Casting on a specific player needs "secure" buttons, and during combat the
-- game won't let addons change them at all: not their target, and not whether
-- they (or the popup holding them) are shown. So:
--   * out of combat, each group member's slot is pointed at their unit, and only
--     slots with a request are shown;
--   * when combat starts (the last moment changes are allowed), the popup opens
--     with a dimmed slot for each group member known to run this addon
--     ("combat list", on by default);
--   * during combat, a request only changes how a slot looks (lit up), which is
--     allowed;
--   * when combat ends, the popup goes back to showing requests only.
------------------------------------------------------------------------
local COLS, SLOT_W, SLOT_H, MAX_SLOTS, HEADER = 3, 98, 24, 40, 22
local EXPIRE = 90
local ACCENT = { 1, 0.49, 0.04 }
local WHITE = "Interface\\Buttons\\WHITE8X8"

local container, cdText, titleText, preview
local slots = {}
local pending = {}                    -- [key] = { name, t }
local built, needAssign = false, false
local moving = false                  -- popup shown on demand so it can be dragged
local inCombat = false                -- between PLAYER_REGEN_DISABLED and _ENABLED
local PlaceSlot                       -- defined below

local function IsDruid()
    local _, class = UnitClass("player")
    return class == "DRUID"
end

------------------------------------------------------------------------
-- Alert (same sound and screen message as InnervateCaller)
------------------------------------------------------------------------
function ns.AlertIncoming(name)
    if ns.db.soundReceive then ns.PlaySlot("receive") end
    local msg = name .. " asks for Innervate!"
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
        pcall(RaidNotice_AddMessage, RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
    end
    ns.Print(msg)
end

------------------------------------------------------------------------
-- Show / hide (safe in combat)
------------------------------------------------------------------------
-- Put a slot at grid position p (1 = top left). Only allowed out of combat.
PlaceSlot = function(holder, p)
    if holder.place == p then return end
    holder.place = p
    holder:ClearAllPoints()
    holder:SetPoint("TOPLEFT", container, "TOPLEFT",
        4 + ((p - 1) % COLS) * SLOT_W,
        -(HEADER + 4) - math.floor((p - 1) / COLS) * (SLOT_H + 2))
end

-- Lit = someone asked; dim = shown only because of the combat list.
local function SetSlotLook(s, lit)
    if s.lit == lit then return end
    s.lit = lit
    s.glow:SetShown(lit); s.edge:SetShown(lit)
    if lit then s.pulse:Play() else s.pulse:Stop() end
    s.label:SetTextColor(lit and 1 or 0.6, lit and 1 or 0.6, lit and 1 or 0.6)
end

local function CombatList()
    return inCombat and ns.db.combatGrid and IsInGroup()
end

local function RefreshIncoming()
    if not built then return end
    local now = GetTime()
    for key, r in pairs(pending) do
        if now - r.t > EXPIRE then pending[key] = nil end
    end

    -- During combat the game blocks showing or hiding these frames, so only looks change.
    local locked = InCombatLockdown()
    local combatList = CombatList()
    local count, assigned, shown = 0, 0, 0
    for _, s in ipairs(slots) do
        local lit = s.key ~= nil and pending[s.key] ~= nil
        if lit then count = count + 1 end
        local listed = combatList and ns.IsAddonUser(s.key)
        if listed then assigned = assigned + 1 end
        if not locked then
            -- Pack the visible slots together so there are no gaps.
            local show = lit or listed
            if show then shown = shown + 1; PlaceSlot(s.holder, shown) end
            s.holder:SetShown(show)
        end
        SetSlotLook(s, lit)
    end

    if moving and count == 0 then
        titleText:SetText("Innervate requests - drag to move")
    elseif count == 0 and combatList then
        titleText:SetText("Innervate - click to cast")
    else
        titleText:SetText(("Innervate requests (%d)"):format(count))
    end
    preview:SetShown(moving and count == 0 and not inCombat)
    local rem = ns.GetCooldown({ isPlayer = true, key = ns.Key(GetUnitName("player", true)) })
    if rem == nil then
        cdText:SetText("")
    elseif rem > 0 then
        cdText:SetText(ns.FormatTime(rem)); cdText:SetTextColor(0.95, 0.30, 0.30)
    else
        cdText:SetText("Ready"); cdText:SetTextColor(0.30, 0.90, 0.35)
    end
    if not locked then
        container:SetShown(count > 0 or moving or (combatList and assigned > 0))
    end
end
ns.RefreshIncoming = function() RefreshIncoming() end

function ns.AddIncoming(key, name)
    if not built or not IsDruid() then return end
    local old = pending[key]
    local isNew = not old or (GetTime() - old.t > 5)
    pending[key] = { name = name, t = GetTime() }
    if isNew then ns.AlertIncoming(name) end
    RefreshIncoming()
    if isNew and InCombatLockdown() then
        local visible = false
        for _, sl in ipairs(slots) do
            if sl.key == key then visible = container:IsShown() and sl.holder:IsShown() end
        end
        if not visible then
            ns.Print(name .. "'s request can't be added to the list during combat. It will appear when the fight ends.")
        end
    end
end

function ns.ClearIncoming()
    wipe(pending)
    RefreshIncoming()
end

------------------------------------------------------------------------
-- Pointing buttons at group members (out of combat only)
------------------------------------------------------------------------
function ns.AssignIncomingSlots()
    if not built then return end
    if InCombatLockdown() then needAssign = true return end
    needAssign = false

    local list = {}
    local function add(unit)
        if ns.Clean(UnitExists(unit)) ~= true or ns.IsSame(unit, "player") then return end
        local name = ns.Clean(GetUnitName(unit, true))
        if name then list[#list + 1] = { unit = unit, name = name } end
    end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do add("raid" .. i) end
    elseif IsInGroup() then
        for i = 1, GetNumGroupMembers() - 1 do add("party" .. i) end
    end
    table.sort(list, function(a, b) return a.name < b.name end)

    for i, s in ipairs(slots) do
        local e = list[i]
        if e then
            s.key = ns.Key(e.name)
            s.display = ns.Display(e.name)
            s.label:SetText(s.display)
            s.btn:SetAttribute("unit", e.unit)
        else
            s.key, s.display = nil, nil
            s.btn:SetAttribute("unit", nil)
        end
    end
    RefreshIncoming()
end

------------------------------------------------------------------------
-- Building the panel (out of combat only)
------------------------------------------------------------------------
local function CreateSlot(i)
    local holder = CreateFrame("Frame", nil, container)
    holder:SetSize(SLOT_W - 2, SLOT_H)
    holder.place = nil
    PlaceSlot(holder, i)
    holder:Hide()

    local btn = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
    btn:SetAllPoints(holder)
    btn:RegisterForClicks("AnyUp", "AnyDown")
    btn:SetAttribute("type", "spell")
    btn:SetAttribute("spell", (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(ns.SPELL_ID)) or "Innervate")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.92)

    local glow = btn:CreateTexture(nil, "BORDER")
    glow:SetAllPoints()
    glow:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local alpha = pulse:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0.15); alpha:SetToAlpha(1); alpha:SetDuration(0.6)
    glow:Hide()

    local edge = btn:CreateTexture(nil, "ARTWORK")
    edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT"); edge:SetWidth(3)
    edge:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    edge:Hide()

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", 8, 0); label:SetPoint("RIGHT", -4, 0)
    label:SetJustifyH("LEFT")

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.15)

    local slot = { holder = holder, btn = btn, label = label, glow = glow, edge = edge, pulse = pulse, lit = nil }
    btn:SetScript("OnEnter", function(self)
        if not slot.display then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Cast Innervate on " .. slot.display, ACCENT[1], ACCENT[2], ACCENT[3])
        GameTooltip:AddLine("Click to cast", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    slots[i] = slot
end

local function Build()
    if built or InCombatLockdown() or not IsDruid() then return end
    built = true
    local db = ns.db

    local rows = math.ceil(MAX_SLOTS / COLS)
    container = CreateFrame("Frame", "InnervateRequestIncoming", UIParent)
    container:SetSize(COLS * SLOT_W + 8, HEADER + 8 + rows * (SLOT_H + 2))
    container:SetMovable(true)
    container:SetPoint(db.inPoint, UIParent, db.inRelPoint, db.inX, db.inY)
    container:Hide()

    local header = CreateFrame("Frame", nil, container, "BackdropTemplate")
    header:SetPoint("TOPLEFT"); header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER)
    header:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    header:SetBackdropColor(ACCENT[1] * 0.35, ACCENT[2] * 0.35, ACCENT[3] * 0.35, 0.95)
    header:SetBackdropBorderColor(0, 0, 0, 1)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        if InCombatLockdown() then return end
        if db.locked and not moving then return end
        container:StartMoving()
    end)
    header:SetScript("OnDragStop", function()
        container:StopMovingOrSizing()
        local point, _, relPoint, x, y = container:GetPoint()
        db.inPoint, db.inRelPoint, db.inX, db.inY = point, relPoint, x, y
    end)

    titleText = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleText:SetPoint("LEFT", 8, 0)
    titleText:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
    cdText = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cdText:SetPoint("RIGHT", -8, 0)

    for i = 1, MAX_SLOTS do CreateSlot(i) end

    -- Example entries shown while moving the popup (plain frames, not clickable)
    preview = CreateFrame("Frame", nil, container)
    preview:SetPoint("TOPLEFT", container, "TOPLEFT", 4, -(HEADER + 4))
    preview:SetSize(COLS * SLOT_W, SLOT_H)
    preview:Hide()
    for i = 1, COLS do
        local ex = CreateFrame("Frame", nil, preview)
        ex:SetSize(SLOT_W - 2, SLOT_H)
        ex:SetPoint("TOPLEFT", (i - 1) * SLOT_W, 0)
        local bg = ex:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.07, 0.92)
        local tint = ex:CreateTexture(nil, "BORDER")
        tint:SetAllPoints(); tint:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
        local edge = ex:CreateTexture(nil, "ARTWORK")
        edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMLEFT"); edge:SetWidth(3)
        edge:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        local label = ex:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 8, 0)
        label:SetText("Example " .. i)
    end

    local elapsed = 0
    container:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.25 then elapsed = 0; RefreshIncoming() end
    end)

    ns.AssignIncomingSlots()
end

function ns.IncomingStatus()
    local assigned, n = 0, 0
    for _, s in ipairs(slots) do if s.key then assigned = assigned + 1 end end
    for _ in pairs(pending) do n = n + 1 end
    return built, assigned, n
end

function ns.TestIncoming()
    if not IsDruid() then ns.Print("Only druids see the request list.") return end
    for _, s in ipairs(slots) do
        if s.key then ns.AddIncoming(s.key, s.display) return end
    end
    ns.Print("Join a group with at least one other member to test this.")
end

------------------------------------------------------------------------
-- Showing the popup on demand so it can be moved
------------------------------------------------------------------------
function ns.IsMovingIncoming() return moving end

-- Returns true if the change was made.
function ns.SetMovingIncoming(on)
    if not IsDruid() then
        ns.Print("Only druids get the request popup.")
        return false
    end
    if InCombatLockdown() then
        ns.Print("Can't show or move the request popup during combat.")
        return false
    end
    Build()
    if not built then return false end
    moving = on and true or false
    RefreshIncoming()
    if moving then
        ns.Print("Request popup shown. Drag its orange header to move it, then hide it again with /innreq popup.")
    else
        ns.Print("Request popup hidden. It will appear here when someone asks you.")
    end
    return true
end

-- Puts the popup back at the saved position (used after a settings reset).
function ns.ApplyIncomingPosition()
    if not built or InCombatLockdown() then return end
    local db = ns.db
    container:ClearAllPoints()
    container:SetPoint(db.inPoint, UIParent, db.inRelPoint, db.inX, db.inY)
end

function ns.InitIncoming()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_REGEN_DISABLED")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            -- Combat is starting; this is the last moment the popup can be opened.
            inCombat = true
            if built and IsDruid() then RefreshIncoming() end
            return
        end
        inCombat = false
        Build()
        if needAssign then ns.AssignIncomingSlots() end
        RefreshIncoming()
    end)
    Build()
end
