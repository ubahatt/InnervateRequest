local ADDON, ns = ...

local ACCENT = { 1, 0.49, 0.04 }       -- druid orange
local COLORS = {
    ready   = { 0.30, 0.90, 0.35 },
    unknown = { 0.90, 0.85, 0.40 },
    cd      = { 0.95, 0.30, 0.30 },
    muted   = { 0.50, 0.50, 0.50 },
}
local WHITE = "Interface\\Buttons\\WHITE8X8"
local WIDTH, HEADER, ROW_H, GAP = 220, 22, 26, 2

local frame
local rows = {}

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
    GameTooltip:AddLine(Ambiguate(info.entry.name, "short"), ACCENT[1], ACCENT[2], ACCENT[3])
    GameTooltip:AddLine("Innervate", 1, 1, 1)
    GameTooltip:AddLine(info.detail or "", 0.8, 0.8, 0.8, true)
    local requested = ns.ActiveRequest(info.entry)
    if requested then GameTooltip:AddLine("Recently requested by " .. requested, 1, 0.65, 0.2) end
    if not info.unavailable then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to whisper a request", 0.5, 0.8, 1)
    end
    GameTooltip:Show()
end

local function CreateRow(i)
    local row = CreateFrame("Button", nil, frame)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -(HEADER + 6) - (i - 1) * (ROW_H + GAP))
    row:SetPoint("RIGHT", frame, "RIGHT", -6, 0)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, 0.06)

    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetAllPoints()
    row.bar:SetStatusBarTexture(WHITE)
    row.bar:SetMinMaxValues(0, 1)
    row.bar:SetStatusBarColor(0.8, 0.15, 0.15, 0.30)

    row.accent = row.bar:CreateTexture(nil, "OVERLAY")
    row.accent:SetPoint("TOPLEFT"); row.accent:SetPoint("BOTTOMLEFT")
    row.accent:SetWidth(3)
    row.accent:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)

    row.name = row.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", 10, 0)
    row.name:SetJustifyH("LEFT")

    row.status = row.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.status:SetPoint("RIGHT", -8, 0)
    row.status:SetJustifyH("RIGHT")
    row.name:SetPoint("RIGHT", row.status, "LEFT", -6, 0)

    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 1, 1, 0.10)

    row:SetScript("OnClick", function(self)
        if self.info then ns.Request(self.info.entry) end
    end)
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

    rows[i] = row
    return row
end

------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------
function ns.Refresh()
    if not frame then return end
    local db = ns.db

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
        local short = Ambiguate(info.entry.name, "short")
        local requested = ns.ActiveRequest(info.entry)
        if info.entry.isPlayer then short = short .. " |cff999999(you)|r" end
        row.name:SetText(requested and (short .. " |cffffa533(" .. requested .. " asked)|r") or short)
        row.status:SetText(info.text)
        row.status:SetTextColor(unpack(info.color))
        row.bar:SetValue(info.fill)
        row:SetAlpha((info.unavailable or not ns.InRange(info.entry)) and 0.5 or 1)
        row:Show()
    end
    for i = #infos + 1, #rows do rows[i].info = nil; rows[i]:Hide() end

    frame:SetHeight(HEADER + 10 + #infos * (ROW_H + GAP))
    frame:Show()
end

------------------------------------------------------------------------
-- Frame
------------------------------------------------------------------------
function ns.ApplyFramePrefs()
    if not frame then return end
    local db = ns.db
    frame:SetScale(db.scale)
    frame:ClearAllPoints()
    frame:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
    if frame.lock then frame.lock:SetShown(db.locked) end
end

function ns.InitUI()
    frame = CreateFrame("Frame", "InnervateRequestFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, HEADER + 10)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    frame:SetBackdropColor(0.04, 0.04, 0.06, 0.92)
    frame:SetBackdropBorderColor(0, 0, 0, 1)

    local header = frame:CreateTexture(nil, "ARTWORK")
    header:SetPoint("TOPLEFT", 1, -1); header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER)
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

    frame.lock = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.lock:SetPoint("RIGHT", header, "RIGHT", -8, 0)
    frame.lock:SetText("locked")

    frame:SetScript("OnDragStart", function(self)
        if not ns.db.locked then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.point, ns.db.relPoint, ns.db.x, ns.db.y = point, relPoint, x, y
    end)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.25 then elapsed = 0; ns.Refresh() end
    end)

    ns.ApplyFramePrefs()
    frame:Hide()
end
