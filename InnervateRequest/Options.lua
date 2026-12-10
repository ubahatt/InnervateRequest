local ADDON, ns = ...

local function Bool(v) return v == "on" or v == "true" or v == "1" or v == "yes" end
local WHITE = "Interface\\Buttons\\WHITE8X8"

------------------------------------------------------------------------
-- Sound picker (a small dropdown menu that works on any client version)
------------------------------------------------------------------------
local menu, catcher
local menuRows = {}

local function CloseMenu()
    if menu then menu:Hide() end
    if catcher then catcher:Hide() end
end

local function EnsureMenu()
    if menu then return end
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    catcher:RegisterForClicks("AnyUp")
    catcher:SetScript("OnClick", CloseMenu)
    catcher:Hide()

    menu = CreateFrame("Frame", "InnervateRequestSoundMenu", UIParent, "BackdropTemplate")
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(10)
    menu:SetClampedToScreen(true)
    menu:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    menu:SetBackdropColor(0.05, 0.05, 0.07, 0.98)
    menu:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
    menu:Hide()
end

local function ApplyCustom(editBox, data)
    if not editBox or not data then return end
    local raw = strtrim(editBox:GetText() or "")
    local text = raw:lower()
    if text:match("^interface[\\/]") then
        -- A sound file path, e.g. one from another addon's folder.
        ns.db.sounds[data.slot] = { kind = "file", id = raw }
    else
        local kind, num = "kit", nil
        num = text:match("^f(%d+)$") or text:match("^file%s*(%d+)$")
        if num then kind = "file" else num = text:match("^(%d+)$") end
        if not num then
            ns.Print("Enter a number (SoundKit ID), f followed by a number (file ID), or a path starting with Interface\\.")
            return
        end
        ns.db.sounds[data.slot] = { kind = kind, id = tonumber(num) }
    end
    if ns.PlaySlot(data.slot) == false then
        ns.Print("That sound file couldn't be played, so you heard Ready Check instead. Check the path, and restart the game if the file is new.")
    end
    if data.onChange then data.onChange() end
end

StaticPopupDialogs["INNERVATEREQUEST_CUSTOM_SOUND"] = {
    text = "Enter a sound ID or file path.\nA plain number is a SoundKit ID. Put an f in front (e.g. f567478) for a file ID.\nOr paste a path such as Interface\\AddOns\\SomeAddon\\Sounds\\file.ogg",
    button1 = ACCEPT,
    button2 = CANCEL,
    hasEditBox = true,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
    OnAccept = function(self, data) ApplyCustom(self.EditBox or self.editBox, data) end,
    EditBoxOnEnterPressed = function(editBox)
        local parent = editBox:GetParent()
        ApplyCustom(editBox, parent.data)
        parent:Hide()
    end,
}

function ns.OpenSoundMenu(anchor, slot, onChange)
    EnsureMenu()
    if menu:IsShown() and menu.slot == slot then CloseMenu() return end
    menu.slot = slot

    local list = ns.GetSoundList()
    local n = #list + 1                       -- plus "Custom ID..."
    local current = ns.db.sounds[slot]
    for i = 1, n do
        local row = menuRows[i]
        if not row then
            row = CreateFrame("Button", nil, menu)
            row:SetHeight(20)
            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            row.text:SetPoint("LEFT", 8, 0)
            row.hl = row:CreateTexture(nil, "HIGHLIGHT")
            row.hl:SetAllPoints()
            row.hl:SetColorTexture(1, 1, 1, 0.12)
            menuRows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - (i - 1) * 20)
        row:SetPoint("RIGHT", menu, "RIGHT", -4, 0)

        local entry = list[i]
        row.text:SetText(entry and entry.name or "Custom ID...")
        local isCurrent = entry and current and current.kind == entry.kind and current.id == entry.id
        if isCurrent then row.text:SetTextColor(1, 0.49, 0.04) else row.text:SetTextColor(1, 1, 1) end
        row:SetScript("OnClick", function()
            CloseMenu()
            if entry then
                ns.db.sounds[slot] = { kind = entry.kind, id = entry.id }
                if ns.PlaySlot(slot) == false then
                    ns.Print(entry.name .. ": no sound file found, so you heard Ready Check. Type /innreq sound folder to see where files go.")
                end
                if onChange then onChange() end
            else
                StaticPopup_Show("INNERVATEREQUEST_CUSTOM_SOUND", nil, nil, { slot = slot, onChange = onChange })
            end
        end)
        row:Show()
    end
    for i = n + 1, #menuRows do menuRows[i]:Hide() end

    menu:SetSize(anchor:GetWidth(), 8 + n * 20)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    catcher:Show()
    menu:Show()
end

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
    Checkbox("During combat, list group members who use this addon in the request popup (druids)", "combatGrid",
        function() if ns.RefreshIncoming then ns.RefreshIncoming() end end)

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

    -- Grow direction (same row as Skin)
    local growLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    growLabel:SetPoint("LEFT", skinBtn, "RIGHT", 24, 0)
    growLabel:SetText("Window grows")
    local growBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    growBtn:SetSize(90, 24)
    growBtn:SetPoint("LEFT", growLabel, "RIGHT", 12, 0)
    local function RefreshGrow() growBtn:SetText(ns.db.grow == "up" and "Up" or "Down") end
    growBtn:SetScript("OnClick", function()
        ns.db.grow = (ns.db.grow == "up") and "down" or "up"
        RefreshGrow()
        ns.AnchorForGrowth()
    end)
    growBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Window grows")
        GameTooltip:AddLine("Down: the top edge stays put and new druids are added below.", 1, 1, 1, true)
        GameTooltip:AddLine("Up: the bottom edge stays put and the window grows upward.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    growBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    widgets[#widgets + 1] = RefreshGrow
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
    y = y - 66

    -- Sounds
    local soundHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    soundHeader:SetPoint("TOPLEFT", 20, y)
    soundHeader:SetText("Sounds")
    local soundHint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    soundHint:SetPoint("LEFT", soundHeader, "RIGHT", 10, 0)
    soundHint:SetText("Add your own .ogg files: type /innreq sound folder")
    y = y - 22

    local function SoundBlock(label, enabledKey, slot)
        local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 16, y)
        local text = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        text:SetText(label)

        local drop = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        drop:SetSize(230, 22)
        drop:SetPoint("TOPLEFT", 44, y - 28)

        local test = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        test:SetSize(60, 22)
        test:SetPoint("LEFT", drop, "RIGHT", 6, 0)
        test:SetText("Test")

        local function refresh()
            cb:SetChecked(ns.db[enabledKey])
            drop:SetText(ns.SoundName(ns.db.sounds[slot]))
        end
        cb:SetScript("OnClick", function(self) ns.db[enabledKey] = self:GetChecked() and true or false end)
        drop:SetScript("OnClick", function(self) ns.OpenSoundMenu(self, slot, refresh) end)
        test:SetScript("OnClick", function() ns.PlaySlot(slot) end)
        widgets[#widgets + 1] = refresh
        y = y - 58
    end

    SoundBlock("When I ask a druid", "soundAsk", "ask")
    SoundBlock("When someone asks me (druids)", "soundReceive", "receive")
    SoundBlock("When I receive the Innervate I asked for", "soundReceived", "received")

    panel:SetScript("OnHide", CloseMenu)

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
    "  |cffffffffgrow up|down|r  (which way the druid list grows)",
    "  |cffffffffunavailable on|off|r  (show dead / offline druids)",
    "  |cffffffffcombatlist on|off|r  (druids: list addon users in the request popup during combat)",
    "  |cffffffffmessage <text>|r  ({name} = you, {druid} = the druid)",
    "  |cffffffffsound ask|receive|innervate on|off|test|r",
    "  |cffffffffsound ask|receive|innervate id <n>|r / |cfffffffffile <n>|r  (custom sound ID)",
    "  |cffffffffsound folder|r  (where to put your own .ogg files)",
    "  |cffffffffsound name <1-5> <text>|r  (rename a Custom sound in the dropdowns)",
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
    elseif cmd == "grow" then
        rest = rest:lower()
        if rest ~= "up" and rest ~= "down" then
            ns.Print("Usage: /innreq grow up|down  (current: " .. (db.grow or "down") .. ")")
            return
        end
        db.grow = rest; ns.AnchorForGrowth(); ns.Print("Window now grows " .. rest .. ".")
    elseif cmd == "combatlist" then
        db.combatGrid = Bool(rest:lower())
        if ns.RefreshIncoming then ns.RefreshIncoming() end
        ns.Print("Combat list " .. (db.combatGrid and "on: during combat the request popup lists group members who use this addon, and requests light up." or "off: requests that arrive during combat show when the fight ends."))
    elseif cmd == "unavailable" then
        db.showUnavailable = Bool(rest:lower())
        ns.Print("Dead and offline druids " .. (db.showUnavailable and "shown." or "hidden."))
    elseif cmd == "message" then
        if rest == "" then ns.Print("Current message: " .. db.message) return end
        db.message = rest:sub(1, 200); ns.Print("Message set.")
    elseif cmd == "sound" and rest:lower():match("^folder") then
        ns.Print("Put your own .ogg sounds (Ogg Vorbis) in:")
        print("  " .. ns.SOUND_DIR)
        print("  Electrical Spark: ElectricalSpark.ogg")
        for i = 1, ns.CUSTOM_SLOTS do
            print(("  %s: Custom%d.ogg"):format(ns.CustomSoundName(i), i))
        end
        print("  Fully restart the game after adding files (/reload isn't enough). Then pick them in /innreq config.")
        return
    elseif cmd == "sound" and rest:lower():match("^name") then
        local n, label = rest:match("^%S+%s+(%d+)%s*(.-)%s*$")
        n = tonumber(n)
        if not n or n < 1 or n > ns.CUSTOM_SLOTS then
            ns.Print(("Usage: /innreq sound name <1-%d> <text>  (no text = back to \"Custom N\")"):format(ns.CUSTOM_SLOTS))
            return
        end
        db.customNames[n] = (label ~= "" and label:sub(1, 40)) or nil
        ns.ResetSoundList()
        ns.Print(("Custom%d.ogg is now called \"%s\"."):format(n, ns.CustomSoundName(n)))
    elseif cmd == "sound" then
        local which, sub, val = rest:lower():match("^(%S+)%s*(%S*)%s*(%S*)")
        local map = {
            ask = { "soundAsk", "ask" },
            receive = { "soundReceive", "receive" },
            innervate = { "soundReceived", "received" },
        }
        local m = map[which or ""]
        if not m then
            ns.Print("Usage: /innreq sound ask|receive|innervate on|off|test|id <n>|file <n>, /innreq sound folder, or /innreq sound name <1-5> <text>")
            return
        end
        if sub == "on" or sub == "off" then
            db[m[1]] = (sub == "on")
            ns.Print(("Sound (%s): %s."):format(which, sub))
        elseif sub == "test" then
            ns.PlaySlot(m[2])
        elseif sub == "id" or sub == "file" then
            local n = tonumber(val)
            if not n then ns.Print("Usage: /innreq sound " .. which .. " " .. sub .. " <number>") return end
            db.sounds[m[2]] = { kind = (sub == "file") and "file" or "kit", id = n }
            ns.PlaySlot(m[2])
            ns.Print(("Sound (%s) set to %s %d."):format(which, sub, n))
        else
            ns.Print("Usage: /innreq sound " .. which .. " on|off|test|id <n>|file <n>")
        end
    elseif cmd == "debug" then
        ns.Debug(); return
    elseif cmd == "popup" or cmd == "move" then
        ns.SetMovingIncoming(not ns.IsMovingIncoming())
    elseif cmd == "testreq" then
        ns.TestIncoming()
    elseif cmd == "reset" then
        for k, v in pairs(ns.defaults) do db[k] = v end
        db.sounds = nil
        ns.InitSounds()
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
