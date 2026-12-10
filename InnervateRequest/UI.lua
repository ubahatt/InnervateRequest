local ADDON, ns = ...

local ACCENT = { 1, 0.49, 0.04 }       -- druid orange
local COLORS = {
    ready   = { 0.30, 0.90, 0.35 },
    unknown = { 0.90, 0.85, 0.40 },
    cd      = { 0.95, 0.30, 0.30 },
    muted   = { 0.50, 0.50, 0.50 },
}
local WHITE = "Interface\\Buttons\\WHITE8X8"

------------------------------------------------------------------------
-- Skins
--   modern:  flat dark panel with the druid-orange header (the original look)
--   classic: tooltip-style window, Blizzard status bars and an "Ask" button
--            on each row (the InnervateCaller look)
------------------------------------------------------------------------
local SKINS = {
    modern  = { width = 220, header = 22, rowH = 26, gap = 2, top = 28, pad = 10 },
    classic = { width = 250, header = 22, rowH = 22, gap = 0, top = 22, pad = 6 },
}
ns.SKIN_NAMES = { modern = "Modern", classic = "Classic" }

local function Skin()
    local s = ns.db and ns.db.skin
    return SKINS[s] and s or "modern"
end

local frame
local rows = {}
local currentSkin

------------------------------------------------------------------------
-- Row description
------------------------------------------------------------------------
local function Describe(entry)
    local info = { entry = entry }
    local avail = ns.Availability(entry)
    if avail then
        info.order, info.text, info.color, info.fill = 3, (avail == "dead" and "Dead" or "Offline"), COLORS.muted, 0
        info.unavailable = true
        info.detail = avail == "dead" and "Currently dead" or "Currently offline"
        return info
    end

    local rem, source = ns.GetCooldown(entry)
    info.source = source
    if rem == nil then
        info.order, info.text, info.color, info.fill = 1, "Ready?", COLORS.unknown, 0
        info.unknown = true
        info.detail = "Cooldown not yet seen. Assumed ready."
    elseif rem > 0 then
        info.order, info.rem = 2, rem
        info.text, info.color = ns.FormatTime(rem), COLORS.cd
        info.fill = math.min(1, rem / ns.TotalCooldown())
        info.detail = (source == "observed") and "Estimated from an observed cast" or "Exact (reported by the druid's addon)"
    else
        info.order, info.text, info.color, info.fill = 1, "Ready", COLORS.ready, 0
        info.detail = "Off cooldown"
    end
    return info
end

local function SortInfos(infos)
    local byCooldown = ns.db.sortBy == "cooldown"
    table.sort(infos, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        if byCooldown and a.order == 2 and a.rem ~= b.rem then return a.rem < b.rem end
        return a.entry.name < b.entry.name
    end)
end

------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------
local function ShowTooltip(row)
    local info = row.info
    if not info then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.Display(info.entry.name), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:AddLine("Innervate", 1, 1, 1)
    GameTooltip:AddLine(info.detail or "", 0.8, 0.8, 0.8, true)
    local requested = ns.ActiveRequest(info.entry)
    if requested then GameTooltip:AddLine("Recently requested by " .. requested, 1, 0.65, 0.2) end
    if not info.unavailable and not info.entry.isPlayer then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to whisper a request", 0.5, 0.8, 1)
    end
    GameTooltip:Show()
end

-- Lays out one row for the given skin. Only touches our own (non-secure) frames.
local function StyleRow(row, skin)
    local s = SKINS[skin]
    local i = row.index
    row:ClearAllPoints()
    row:SetHeight(s.rowH)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -s.top - (i - 1) * (s.rowH + s.gap))
    row:SetPoint("RIGHT", frame, "RIGHT", -6, 0)

    row.bar:ClearAllPoints()
    row.bg:ClearAllPoints()
    row.name:ClearAllPoints()
    row.status:ClearAllPoints()

    if skin == "classic" then
        row.bar:SetPoint("TOPLEFT", 0, -2)
        row.bar:SetPoint("BOTTOMRIGHT", -52, 2)
        row.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        row.bg:SetAllPoints(row.bar)
        row.bg:SetColorTexture(0.15, 0.15, 0.15, 0.8)
        row.accent:Hide()
        row.name:SetFontObject("GameFontHighlightSmall")
        row.status:SetFontObject("GameFontHighlightSmall")
        row.name:SetPoint("LEFT", row.bar, "LEFT", 4, 0)
        row.status:SetPoint("RIGHT", row.bar, "RIGHT", -4, 0)
        row.ask:Show()
    else
        row.bar:SetAllPoints(row)
        row.bar:SetStatusBarTexture(WHITE)
        row.bg:SetAllPoints(row)
        row.bg:SetColorTexture(1, 1, 1, 0.06)
        row.accent:Show()
        row.name:SetFontObject("GameFontHighlight")
        row.status:SetFontObject("GameFontHighlight")
        row.name:SetPoint("LEFT", row.bar, "LEFT", 10, 0)
        row.status:SetPoint("RIGHT", row.bar, "RIGHT", -8, 0)
        row.ask:Hide()
    end
    row.name:SetPoint("RIGHT", row.status, "LEFT", -6, 0)
end

local function CreateRow(i)
    local row = CreateFrame("Button", nil, frame)
    row.index = i

    row.bg = row:CreateTexture(nil, "BACKGROUND")

    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetMinMaxValues(0, 1)

    row.accent = row.bar:CreateTexture(nil, "OVERLAY")
    row.accent:SetPoint("TOPLEFT"); row.accent:SetPoint("BOTTOMLEFT")
    row.accent:SetWidth(3)
    row.accent:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)

    row.name = row.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetJustifyH("LEFT")
    row.status = row.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.status:SetJustifyH("RIGHT")

    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.10)

    -- "Ask" button (classic skin only)
    row.ask = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.ask:SetSize(48, 20)
    row.ask:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.ask:SetText("Ask")
    row.ask:SetScript("OnClick", function()
        if row.info then ns.Request(row.info.entry) end
    end)
    row.ask:SetScript("OnEnter", function() ShowTooltip(row) end)
    row.ask:SetScript("OnLeave", function() GameTooltip:Hide() end)

    row:SetScript("OnClick", function(self)
        if self.info then ns.Request(self.info.entry) end
    end)
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

    StyleRow(row, currentSkin)
    rows[i] = row
    return row
end

------------------------------------------------------------------------
-- Filling a row
------------------------------------------------------------------------
local function NameText(info, skin)
    local short = ns.Display(info.entry.name)
    if skin == "classic" and RAID_CLASS_COLORS and RAID_CLASS_COLORS.DRUID then
        short = RAID_CLASS_COLORS.DRUID:WrapTextInColorCode(short)
    end
    if info.entry.isPlayer then short = short .. " |cff999999(you)|r" end
    local requested = ns.ActiveRequest(info.entry)
    if requested then short = short .. " |cffffa533(" .. requested .. " asked)|r" end
    return short
end

local function FillModern(row, info)
    row.status:SetText(info.text)
    row.status:SetTextColor(unpack(info.color))
    row.bar:SetStatusBarColor(0.8, 0.15, 0.15, 0.30)
    row.bar:SetValue(info.fill)
end

local function FillClassic(row, info)
    row.status:SetTextColor(1, 1, 1)
    if info.unavailable then
        row.bar:SetValue(1)
        row.bar:SetStatusBarColor(0.35, 0.35, 0.35)
        row.status:SetText("|cffaaaaaa" .. info.text:upper() .. "|r")
    elseif info.order == 2 then
        row.bar:SetValue(1 - info.fill)                -- fills up as the cooldown runs out
        row.bar:SetStatusBarColor(0.8, 0.2, 0.2)
        row.status:SetText((info.source == "observed" and "~" or "") .. ns.FormatTime(info.rem))
    elseif info.unknown then
        row.bar:SetValue(1)
        row.bar:SetStatusBarColor(0.35, 0.35, 0.35)
        row.status:SetText("|cffaaaaaaREADY?|r")
    else
        row.bar:SetValue(1)
        row.bar:SetStatusBarColor(0.2, 0.75, 0.2)
        row.status:SetText("|cff00ff00READY|r")
    end
    row.ask:SetEnabled(not info.entry.isPlayer and not info.unavailable)
end

------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------
function ns.Refresh()
    if not frame then return end
    local db = ns.db
    local skin = currentSkin
    local s = SKINS[skin]

    local infos = {}
    for _, entry in ipairs(ns.GetDruids()) do
        local info = Describe(entry)
        if not (info.unavailable and not db.showUnavailable) then infos[#infos + 1] = info end
    end
    SortInfos(infos)

    local show = #infos > 0 and not db.hidden and not (db.hideSolo and not IsInGroup())
    if not show then frame:Hide() return end

    for i, info in ipairs(infos) do
        local row = rows[i] or CreateRow(i)
        row.info = info
        row.name:SetText(NameText(info, skin))
        if skin == "classic" then FillClassic(row, info) else FillModern(row, info) end
        row:SetAlpha((info.unavailable or not ns.InRange(info.entry)) and 0.5 or 1)
        row:Show()
    end
    for i = #infos + 1, #rows do rows[i].info = nil; rows[i]:Hide() end

    frame:SetHeight(s.top + s.pad + #infos * (s.rowH + s.gap))
    frame:Show()
end

------------------------------------------------------------------------
-- Frame
------------------------------------------------------------------------
function ns.ApplySkin()
    if not frame then return end
    local skin = Skin()
    currentSkin = skin
    local parts = frame.parts

    frame:SetWidth(SKINS[skin].width)
    if skin == "classic" then
        frame:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0, 0, 0, 0.75)
        frame:SetBackdropBorderColor(1, 1, 1, 1)
        for _, p in ipairs(parts.modern) do p:Hide() end
        parts.classicTitle:Show()
        frame.lock:ClearAllPoints()
        frame.lock:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -8)
    else
        frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        frame:SetBackdropColor(0.04, 0.04, 0.06, 0.92)
        frame:SetBackdropBorderColor(0, 0, 0, 1)
        for _, p in ipairs(parts.modern) do p:Show() end
        parts.classicTitle:Hide()
        frame.lock:ClearAllPoints()
        frame.lock:SetPoint("RIGHT", parts.header, "RIGHT", -8, 0)
    end

    for _, row in ipairs(rows) do StyleRow(row, skin) end
    ns.Refresh()
end

-- Pin the frame by its top edge (grows down) or bottom edge (grows up), keeping it
-- where it is on screen, and save that anchor. Called after moving the frame, on load,
-- and when the grow direction or scale changes.
local function AnchorForGrowth()
    if not frame then return end
    local left, top, bottom = frame:GetLeft(), frame:GetTop(), frame:GetBottom()
    if not (left and top and bottom) then return end
    local up = ns.db.grow == "up"
    local point = up and "BOTTOMLEFT" or "TOPLEFT"
    local y = up and bottom or top
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, "BOTTOMLEFT", left, y)
    ns.db.point, ns.db.relPoint, ns.db.x, ns.db.y = point, "BOTTOMLEFT", left, y
end
ns.AnchorForGrowth = AnchorForGrowth

function ns.ApplyFramePrefs()
    if not frame then return end
    local db = ns.db
    -- Keep the pinned edge in the same screen spot when the scale changes.
    -- (Only once the frame has been placed: on login the saved spot already uses the saved scale.)
    local oldScale = frame.appliedScale
    if oldScale and oldScale ~= db.scale and db.relPoint == "BOTTOMLEFT" then
        local r = oldScale / db.scale
        db.x, db.y = db.x * r, db.y * r
    end
    frame:SetScale(db.scale)
    frame.appliedScale = db.scale
    frame:ClearAllPoints()
    frame:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
    AnchorForGrowth()
    if frame.lock then frame.lock:SetShown(db.locked) end
    if Skin() ~= currentSkin then ns.ApplySkin() end
end

function ns.InitUI()
    frame = CreateFrame("Frame", "InnervateRequestFrame", UIParent, "BackdropTemplate")
    frame:SetSize(SKINS.modern.width, SKINS.modern.top + SKINS.modern.pad)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")

    -- Modern skin parts
    local header = frame:CreateTexture(nil, "ARTWORK")
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(SKINS.modern.header)
    header:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.18)

    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", header, "BOTTOMLEFT"); line:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT")
    line:SetHeight(1)
    line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", header, "LEFT", 8, 0)
    title:SetText("Innervate")
    title:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])

    local sub = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("LEFT", title, "RIGHT", 6, 0)
    sub:SetText("click a druid to request")

    -- Classic skin parts
    local classicTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    classicTitle:SetPoint("TOPLEFT", 8, -7)
    classicTitle:SetText((C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(ns.SPELL_ID)) or "Innervate")

    frame.parts = { modern = { header, line, title, sub }, header = header, classicTitle = classicTitle }

    frame.lock = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.lock:SetText("locked")

    frame:SetScript("OnDragStart", function(self)
        if not ns.db.locked then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        AnchorForGrowth()
    end)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.25 then elapsed = 0; ns.Refresh() end
    end)

    ns.ApplySkin()
    ns.ApplyFramePrefs()
    frame:Hide()
end
