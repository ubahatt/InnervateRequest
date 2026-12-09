local ADDON, ns = ...

local function Bool(v) return v == "on" or v == "true" or v == "1" or v == "yes" end

------------------------------------------------------------------------
-- Settings panel
------------------------------------------------------------------------
local function BuildPanel()
    local panel = CreateFrame("Frame")
    panel.name = "Innervate Request"
    local widgets = {}

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Innervate Request  |cff999999v" .. ns.VERSION .. "|r")

    local y = -52
    local function Checkbox(label, key, onChange)
        local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 16, y)
        local text = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        text:SetText(label)
        cb:SetScript("OnClick", function(self)
            ns.db[key] = self:GetChecked() and true or false
            if onChange then onChange() end
            ns.Refresh()
        end)
        widgets[#widgets + 1] = function() cb:SetChecked(ns.db[key]) end
        y = y - 30
    end

    Checkbox("Lock frame position", "locked", ns.ApplyFramePrefs)
    Checkbox("Hide when not in a group", "hideSolo")
    Checkbox("Show dead and offline druids", "showUnavailable")
    Checkbox("Play a sound when I ask a druid", "soundAsk")
    Checkbox("Play a sound when someone asks me (druids)", "soundReceive")
    Checkbox("Play a sound when I receive the Innervate I asked for", "soundReceived")

    -- Show the druid request popup so it can be moved (not saved between sessions)
    local moveCb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    moveCb:SetPoint("TOPLEFT", 16, y)
    local moveText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    moveText:SetPoint("LEFT", moveCb, "RIGHT", 4, 0)
    moveText:SetText("Show the request popup so I can move it (druids)")
    moveCb:SetScript("OnClick", function(self)
        ns.SetMovingIncoming(self:GetChecked())
        self:SetChecked(ns.IsMovingIncoming())
    end)
    widgets[#widgets + 1] = function() moveCb:SetChecked(ns.IsMovingIncoming and ns.IsMovingIncoming()) end
    y = y - 30

    -- Sort order
    local sortLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    sortLabel:SetPoint("TOPLEFT", 20, y - 6)
    sortLabel:SetText("Sort druids by")
    local sortBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    sortBtn:SetSize(120, 24)
    sortBtn:SetPoint("LEFT", sortLabel, "RIGHT", 12, 0)
    local function RefreshSort() sortBtn:SetText(ns.db.sortBy == "name" and "Name" or "Cooldown") end
    sortBtn:SetScript("OnClick", function()
        ns.db.sortBy = (ns.db.sortBy == "name") and "cooldown" or "name"
        RefreshSort()
        ns.Refresh()
    end)
    widgets[#widgets + 1] = RefreshSort
    y = y - 40

    -- Skin
    local skinLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    skinLabel:SetPoint("TOPLEFT", 20, y - 6)
    skinLabel:SetText("Skin")
    local skinBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    skinBtn:SetSize(120, 24)
    skinBtn:SetPoint("TOPLEFT", sortBtn, "BOTTOMLEFT", 0, -16)
    local function RefreshSkin() skinBtn:SetText(ns.SKIN_NAMES[ns.db.skin] or "Modern") end
    skinBtn:SetScript("OnClick", function()
        ns.db.skin = (ns.db.skin == "classic") and "modern" or "classic"
        RefreshSkin()
        ns.ApplySkin()
    end)
    widgets[#widgets + 1] = RefreshSkin
    y = y - 40

    -- Scale
    local scaleLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    scaleLabel:SetPoint("TOPLEFT", 20, y - 6)
    local function SetScale(v)
        ns.db.scale = math.min(2, math.max(0.5, math.floor(v * 10 + 0.5) / 10))
        ns.ApplyFramePrefs()
        scaleLabel:SetText(("Frame scale: %.1f"):format(ns.db.scale))
    end
    local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    minus:SetSize(26, 24); minus:SetText("-")
    minus:SetPoint("LEFT", scaleLabel, "RIGHT", 140, 0)
    minus:SetScript("OnClick", function() SetScale(ns.db.scale - 0.1) end)
    local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    plus:SetSize(26, 24); plus:SetText("+")
    plus:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    plus:SetScript("OnClick", function() SetScale(ns.db.scale + 0.1) end)
    widgets[#widgets + 1] = function() SetScale(ns.db.scale) end
    y = y - 44

    -- Whisper message
    local msgLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    msgLabel:SetPoint("TOPLEFT", 20, y)
    msgLabel:SetText("Whisper message  (|cff999999{name}|r = you, |cff999999{druid}|r = the druid)")
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetSize(340, 22)
    box:SetPoint("TOPLEFT", msgLabel, "BOTTOMLEFT", 6, -6)
    box:SetAutoFocus(false)
    box:SetMaxLetters(200)
    local function SaveMessage(self)
        local text = strtrim(self:GetText())
        ns.db.message = text ~= "" and text or ns.defaults.message
        self:SetText(ns.db.message)
        self:ClearFocus()
    end
    box:SetScript("OnEnterPressed", SaveMessage)
    box:SetScript("OnEditFocusLost", SaveMessage)
    box:SetScript("OnEscapePressed", function(self) self:SetText(ns.db.message); self:ClearFocus() end)
    widgets[#widgets + 1] = function() box:SetText(ns.db.message) end

    panel:SetScript("OnShow", function() for _, refresh in ipairs(widgets) do refresh() end end)
    return panel
end

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
local HELP = {
    "|cffff7d0a/innreq|r commands:",
    "  |cffffffffshow|r / |cffffffffhide|r / |cffffffffconfig|r",
    "  |cfffffffflock|r / |cffffffffunlock|r",
    "  |cffffffffscale <0.5-2>|r",
    "  |cffffffffsort name|cooldown|r",
    "  |cffffffffskin modern|classic|r",
    "  |cffffffffunavailable on|off|r  (show dead / offline druids)",
    "  |cffffffffmessage <text>|r  ({name} = you, {druid} = the druid)",
    "  |cffffffffsound ask|receive|innervate on|off|r",
    "  |cffffffffsound id <n>|r / |cffffffffsound file <n>|r / |cffffffffsound test|r  (alert for receiving Innervate)",
    "  |cffffffffpopup|r  (druids: show/hide the request popup to move it)",
    "  |cfffffffftestreq|r  (druids: preview an incoming request)",
    "  |cffffffffdebug|r  (prints names, roster and recent addon messages)",
    "  |cffffffffreset|r  (restore defaults)",
}

local function OpenPanel()
    if ns.category and Settings and Settings.OpenToCategory then
        pcall(Settings.OpenToCategory, ns.category:GetID())
    else
        ns.Print("Settings panel unavailable. Use /innreq help.")
    end
end

local function Handler(input)
    local cmd, rest = (input or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    local db = ns.db

    if cmd == "" then
        db.hidden = not db.hidden
    elseif cmd == "show" then db.hidden = false
    elseif cmd == "hide" then db.hidden = true
    elseif cmd == "config" or cmd == "options" then OpenPanel(); return
    elseif cmd == "lock" then db.locked = true; ns.ApplyFramePrefs(); ns.Print("Frame locked.")
    elseif cmd == "unlock" then db.locked = false; ns.ApplyFramePrefs(); ns.Print("Frame unlocked. Drag it to move.")
    elseif cmd == "scale" then
        local v = tonumber(rest)
        if not v then ns.Print("Usage: /innreq scale 0.5-2") return end
        db.scale = math.min(2, math.max(0.5, v)); ns.ApplyFramePrefs()
        ns.Print(("Scale set to %.1f."):format(db.scale))
    elseif cmd == "sort" then
        rest = rest:lower()
        if rest ~= "name" and rest ~= "cooldown" then ns.Print("Usage: /innreq sort name|cooldown") return end
        db.sortBy = rest; ns.Print("Sorting by " .. rest .. ".")
    elseif cmd == "skin" then
        rest = rest:lower()
        if rest ~= "modern" and rest ~= "classic" then
            ns.Print("Usage: /innreq skin modern|classic  (current: " .. (db.skin or "modern") .. ")")
            return
        end
        db.skin = rest; ns.ApplySkin(); ns.Print("Skin set to " .. ns.SKIN_NAMES[rest] .. ".")
    elseif cmd == "unavailable" then
        db.showUnavailable = Bool(rest:lower())
        ns.Print("Dead and offline druids " .. (db.showUnavailable and "shown." or "hidden."))
    elseif cmd == "message" then
        if rest == "" then ns.Print("Current message: " .. db.message) return end
        db.message = rest:sub(1, 200); ns.Print("Message set.")
    elseif cmd == "sound" then
        local which, val = rest:lower():match("^(%S+)%s*(%S*)")
        if which == "id" or which == "file" then
            local n = tonumber(val)
            if not n then ns.Print("Usage: /innreq sound " .. which .. " <number>") return end
            db.receivedSoundType = (which == "file") and "file" or "kit"
            db.receivedSoundId = n
            ns.PlayReceivedSound()
            ns.Print(("Received-Innervate sound set to %s %d."):format(which, n))
        elseif which == "test" then
            ns.PlayReceivedSound()
        else
            local key = (which == "ask" and "soundAsk") or (which == "receive" and "soundReceive")
                or (which == "innervate" and "soundReceived")
            if not key or val == "" then ns.Print("Usage: /innreq sound ask|receive|innervate on|off") return end
            db[key] = Bool(val)
            ns.Print(("Sound (%s): %s."):format(which, db[key] and "on" or "off"))
        end
    elseif cmd == "debug" then
        ns.Debug(); return
    elseif cmd == "popup" or cmd == "move" then
        ns.SetMovingIncoming(not ns.IsMovingIncoming())
    elseif cmd == "testreq" then
        ns.TestIncoming()
    elseif cmd == "reset" then
        for k, v in pairs(ns.defaults) do db[k] = v end
        ns.ApplyFramePrefs()
        if ns.ApplyIncomingPosition then ns.ApplyIncomingPosition() end
        ns.Print("Settings reset.")
    else
        for _, line in ipairs(HELP) do print(line) end
        return
    end
    ns.Refresh()
end

function ns.InitOptions()
    SLASH_INNERVATEREQUEST1 = "/innreq"
    SLASH_INNERVATEREQUEST2 = "/innervaterequest"
    SlashCmdList["INNERVATEREQUEST"] = Handler

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local ok, category = pcall(function()
            local panel = BuildPanel()
            local cat = Settings.RegisterCanvasLayoutCategory(panel, "Innervate Request")
            Settings.RegisterAddOnCategory(cat)
            return cat
        end)
        if ok then ns.category = category end
    end
end
