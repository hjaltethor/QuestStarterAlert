local ADDON_NAME = ...

local DEFAULTS = {
    enabled = true,
    sound = true,
    chat = true,
    flash = true,
    popup = true,
    persistent = true,
    popupDuration = 10,
}

local PREFIX = "|cffffd100Quest Starter Alert:|r "
local FIRST_BAG = BACKPACK_CONTAINER or 0
local LAST_BAG = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
local QUESTION_MARK_ICON = 134400
local TEST_ID = "test"

local db, charDB
local snapshot          -- itemID -> count of quest-starting items currently in bags
local tooltipCache = {} -- itemID -> true/false, from the tooltip fallback
local queue = {}        -- quest starters waiting in the popup, oldest first
local popup
local needsRefresh = false
local hideTimer

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

-- Some items don't report a questID via the container API, so fall back to
-- looking for the "This Item Begins a Quest" tooltip line.
local function TooltipSaysStartsQuest(bag, slot, itemID)
    if tooltipCache[itemID] ~= nil then return tooltipCache[itemID] end
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem and ITEM_STARTS_QUEST) then return false end
    local data = C_TooltipInfo.GetBagItem(bag, slot)
    if not (data and data.lines and #data.lines > 0) then return false end
    local starts = false
    for _, line in ipairs(data.lines) do
        if line.leftText == ITEM_STARTS_QUEST then
            starts = true
            break
        end
    end
    tooltipCache[itemID] = starts
    return starts
end

-- Returns itemID -> entry for every quest-starting item in the bags.
local function ScanBags()
    local found = {}
    for bag = FIRST_BAG, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local questInfo = C_Container.GetContainerItemQuestInfo(bag, slot)
                local questID = questInfo and questInfo.questID
                if questID or TooltipSaysStartsQuest(bag, slot, info.itemID) then
                    local entry = found[info.itemID]
                    if not entry then
                        entry = {
                            itemID = info.itemID,
                            count = 0,
                            link = info.hyperlink,
                            icon = info.iconFileID,
                            questID = questID,
                            isActive = questInfo and questInfo.isActive,
                        }
                        found[info.itemID] = entry
                    end
                    entry.count = entry.count + (info.stackCount or 1)
                end
            end
        end
    end
    return found
end

-- Skip items whose quest is already in the log or already completed.
local function IsWorthAlerting(entry)
    if entry.isActive then return false end
    if entry.questID and C_QuestLog.IsQuestFlaggedCompleted
        and C_QuestLog.IsQuestFlaggedCompleted(entry.questID) then
        return false
    end
    return true
end

local function QuestTitle(questID)
    if not (questID and C_QuestLog.GetTitleForQuestID) then return nil end
    local title = C_QuestLog.GetTitleForQuestID(questID)
    if not title and C_QuestLog.RequestLoadQuestByID then
        C_QuestLog.RequestLoadQuestByID(questID)
    end
    return title
end

---------------------------------------------------------------------------
-- Popup
---------------------------------------------------------------------------

local function ApplyPosition()
    popup:ClearAllPoints()
    local p = db.position
    if p then
        popup:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        popup:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    end
end

local function UpdateText()
    local e = popup and popup.entry
    if not e then return end
    popup.icon:SetTexture(e.icon or QUESTION_MARK_ICON)
    popup.name:SetText(e.link or "Quest item")
    local title = QuestTitle(e.questID)
    popup.quest:SetText(title and ("Starts: |cffffffff" .. title .. "|r") or "Starts a quest")
    local hint = e.itemID == TEST_ID and "Test alert" or "Click the icon to start the quest"
    if #queue > 1 then
        hint = hint .. ("  |cffffd100(+%d more)|r"):format(#queue - 1)
    end
    popup.hint:SetText(hint)
end

local RemoveFromQueue

-- Shows/hides the popup for queue[1]. Touches the secure button, so it only
-- runs out of combat; in combat it is deferred until PLAYER_REGEN_ENABLED.
local function Refresh()
    if not popup then return end
    if InCombatLockdown() then
        needsRefresh = true
        return
    end
    needsRefresh = false
    if hideTimer then
        hideTimer:Cancel()
        hideTimer = nil
    end

    local e = queue[1]
    popup.entry = e
    if not (e and db.popup) then
        popup:Hide()
        return
    end

    popup.button:SetAttribute("item", e.itemID ~= TEST_ID and ("item:" .. e.itemID) or nil)
    UpdateText()
    popup:Show()

    if not db.persistent then
        hideTimer = C_Timer.NewTimer(db.popupDuration, function()
            hideTimer = nil
            RemoveFromQueue(e.itemID)
        end)
    end
end

local function SaveQueue()
    if not charDB then return end
    wipe(charDB)
    if not db.persistent then return end
    for _, e in ipairs(queue) do
        if e.itemID ~= TEST_ID then charDB[e.itemID] = true end
    end
end

local function QueueIndex(itemID)
    for i, e in ipairs(queue) do
        if e.itemID == itemID then return i end
    end
end

function RemoveFromQueue(itemID)
    local i = QueueIndex(itemID)
    if i then
        table.remove(queue, i)
        SaveQueue()
    end
    Refresh()
end

local function Enqueue(entry)
    if not db.popup or QueueIndex(entry.itemID) then return end
    queue[#queue + 1] = entry
    SaveQueue()
    Refresh()
end

-- Drop popup entries whose item has left the bags or whose quest was started.
local function Prune(current)
    local changed = false
    for i = #queue, 1, -1 do
        local id = queue[i].itemID
        if id ~= TEST_ID then
            local entry = current[id]
            if not entry or not IsWorthAlerting(entry) then
                table.remove(queue, i)
                changed = true
            end
        end
    end
    if changed then
        SaveQueue()
        Refresh()
    end
end

local function CreatePopup()
    local f = CreateFrame("Frame", "QuestStarterAlertPopup", UIParent, "BackdropTemplate")
    f:SetSize(330, 78)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        db.position = { point, relPoint, x, y }
    end)
    f:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    f:SetBackdropColor(0, 0, 0, 0.9)
    f:SetBackdropBorderColor(1, 0.82, 0)
    f:Hide()

    local btn = CreateFrame("Button", "QuestStarterAlertPopupButton", f, "SecureActionButtonTemplate")
    btn:SetSize(46, 46)
    btn:SetPoint("LEFT", 16, 0)
    btn:RegisterForClicks("AnyUp", "AnyDown")
    btn:SetAttribute("type", "item")
    btn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    f.button = btn

    f.icon = btn:CreateTexture(nil, "ARTWORK")
    f.icon:SetAllPoints()

    local bang = btn:CreateTexture(nil, "OVERLAY")
    bang:SetTexture(TEXTURE_ITEM_QUEST_BANG or "Interface\\ContainerFrame\\UI-Icon-QuestBang")
    bang:SetAllPoints()

    local glow = btn:CreateTexture(nil, "OVERLAY", nil, 1)
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1, 0.82, 0)
    glow:SetPoint("CENTER")
    glow:SetSize(84, 84)
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local fade = pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0.2)
    fade:SetDuration(0.7)
    f:SetScript("OnShow", function() pulse:Play() end)
    f:SetScript("OnHide", function() pulse:Stop() end)

    btn:SetScript("OnEnter", function(self)
        local e = f.entry
        if e and e.itemID ~= TEST_ID and e.link then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(e.link)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", GameTooltip_Hide)

    local header = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header:SetPoint("TOPLEFT", btn, "TOPRIGHT", 12, 4)
    header:SetText("Quest item picked up!")

    local function Line(template, anchor)
        local fs = f:CreateFontString(nil, "OVERLAY", template)
        fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -3)
        fs:SetPoint("RIGHT", f, "RIGHT", -30, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    f.name = Line("GameFontHighlight", header)
    f.quest = Line("GameFontNormalSmall", f.name)
    f.hint = Line("GameFontDisableSmall", f.quest)

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        if f.entry then RemoveFromQueue(f.entry.itemID) end
    end)

    popup = f
    ApplyPosition()
end

---------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------

local function Alert(entry)
    local link = entry.link or "an item"
    local isTest = entry.itemID == TEST_ID

    -- The popup is the main alert; only fall back to raid-warning text when it
    -- is turned off or can't appear until combat ends.
    if (not db.popup or InCombatLockdown()) and RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, "Quest starter: " .. link, ChatTypeInfo["RAID_WARNING"])
    end
    if db.sound then
        PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
    end
    if db.chat then
        local title = QuestTitle(entry.questID)
        local msg = link .. " starts a quest"
        if title then msg = msg .. ": |cffffff00" .. title .. "|r" end
        if isTest then msg = msg .. " (test)" end
        Print(msg .. ".")
    end
    if db.flash and FlashClientIcon then
        FlashClientIcon()
    end
    Enqueue(entry)
end

local function CheckForNewItems()
    local current = ScanBags()
    if snapshot then
        if db.enabled then
            for itemID, entry in pairs(current) do
                local before = snapshot[itemID] or 0
                if entry.count > before and IsWorthAlerting(entry) then
                    Alert(entry)
                end
            end
        end
        Prune(current)
    end
    snapshot = {}
    for itemID, entry in pairs(current) do
        snapshot[itemID] = entry.count
    end
    return current
end

-- First scan after login: silent baseline, then bring back popups that were
-- still pending when the player logged out or reloaded.
local function Initialize()
    db.pending = db.pending or {}
    local guid = UnitGUID("player")
    db.pending[guid] = db.pending[guid] or {}
    charDB = db.pending[guid]
    local current = CheckForNewItems()
    local pending = CopyTable(charDB)
    if db.persistent and db.popup then
        for itemID in pairs(pending) do
            local entry = current[itemID]
            if entry and IsWorthAlerting(entry) then Enqueue(entry) end
        end
    end
    SaveQueue()
end

---------------------------------------------------------------------------
-- Actions shared by the settings panel and slash commands
---------------------------------------------------------------------------

local function OnOff(v) return v and "|cff00ff00on|r" or "|cffff0000off|r" end

local function SetPopupEnabled(value)
    db.popup = value
    if not value then wipe(queue) end
    SaveQueue()
    Refresh()
end

local function SetPersistent(value)
    db.persistent = value
    SaveQueue()
    Refresh()
end

local function SetPopupDuration(value)
    db.popupDuration = value
    if not db.persistent then Refresh() end
end

local function ShowPending()
    local n = 0
    for _, entry in pairs(ScanBags()) do
        if IsWorthAlerting(entry) then
            Enqueue(entry)
            n = n + 1
        end
    end
    if n == 0 then Print("no unstarted quest items in your bags.") end
end

local function ResetPosition()
    if InCombatLockdown() then
        Print("can't move the popup in combat.")
        return
    end
    db.position = nil
    ApplyPosition()
    Print("popup position reset.")
end

local function TestAlert()
    Alert({ itemID = TEST_ID, link = "|cffffffff[Test Quest Item]|r", icon = QUESTION_MARK_ICON })
end

---------------------------------------------------------------------------
-- Settings panel (Options > AddOns > Quest Starter Alert)
---------------------------------------------------------------------------

local settingsCategory

local function RegisterSettings()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting
        and Settings.CreateCheckbox and Settings.RegisterAddOnCategory) then
        return
    end

    local category, layout = Settings.RegisterVerticalLayoutCategory("Quest Starter Alert")

    local function Header(text)
        if CreateSettingsListSectionHeaderInitializer then
            layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
        end
    end

    local function Checkbox(key, name, tooltip, onChange)
        local setting = Settings.RegisterProxySetting(category, "QUESTSTARTERALERT_" .. strupper(key),
            Settings.VarType.Boolean, name, DEFAULTS[key],
            function() return db[key] end,
            function(value)
                if onChange then onChange(value) else db[key] = value end
            end)
        return Settings.CreateCheckbox(category, setting, tooltip)
    end

    -- Grey out a control while its parent checkbox is unchecked.
    local function DependsOn(init, parentInit, predicate)
        if init and parentInit and init.SetParentInitializer then
            init:SetParentInitializer(parentInit, predicate)
        end
    end

    local function Button(name, buttonText, onClick, tooltip)
        if CreateSettingsButtonInitializer then
            layout:AddInitializer(CreateSettingsButtonInitializer(name, buttonText, onClick, tooltip, true))
        end
    end

    Header("Alerts")
    local enabledInit = Checkbox("enabled", "Enable alerts",
        "Alert when you pick up an item that starts a quest.")
    local soundInit = Checkbox("sound", "Play sound",
        "Play the raid warning sound, even if game sound effects are muted.")
    local chatInit = Checkbox("chat", "Chat message",
        "Print the item and the quest it starts in your chat window.")
    local flashInit = Checkbox("flash", "Flash taskbar icon",
        "Flash the WoW icon on your taskbar when the game is in the background.")
    local function IsEnabled() return db.enabled end
    DependsOn(soundInit, enabledInit, IsEnabled)
    DependsOn(chatInit, enabledInit, IsEnabled)
    DependsOn(flashInit, enabledInit, IsEnabled)

    Header("Popup")
    local popupInit = Checkbox("popup", "Show popup",
        "Show a popup with the item. Click its icon to start the quest. While the popup is off, or until combat ends, a raid warning message is shown instead.",
        SetPopupEnabled)
    local persistentInit = Checkbox("persistent", "Keep popup until handled",
        "The popup stays until you start the quest, the item leaves your bags, or you close it. It also comes back after a reload or relog.",
        SetPersistent)
    DependsOn(persistentInit, popupInit, function() return db.popup end)

    if Settings.CreateSlider and Settings.CreateSliderOptions then
        local durationSetting = Settings.RegisterProxySetting(category, "QUESTSTARTERALERT_POPUPDURATION",
            Settings.VarType.Number, "Hide popup after", DEFAULTS.popupDuration,
            function() return db.popupDuration end,
            SetPopupDuration)
        local options = Settings.CreateSliderOptions(3, 60, 1)
        if MinimalSliderWithSteppersMixin and options.SetLabelFormatter then
            options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right,
                function(value) return ("%ds"):format(value) end)
        end
        local durationInit = Settings.CreateSlider(category, durationSetting, options,
            "How long the popup stays up when it isn't kept until handled.")
        DependsOn(durationInit, persistentInit, function() return db.popup and not db.persistent end)
    end

    Header("Actions")
    Button("Test alert", "Test", TestAlert, "Trigger a sample alert. Close the settings to see the popup.")
    Button("Show pending quest items", "Show", ShowPending,
        "Show the popup for quest-starting items still in your bags whose quests you haven't started.")
    Button("Popup position", "Reset", ResetPosition,
        "Move the popup back to its default position. Drag the popup's frame to move it.")

    Settings.RegisterAddOnCategory(category)
    settingsCategory = category
end

local function OpenSettings()
    if not settingsCategory then
        Print("the settings panel isn't available in this client. Type /qsa help for commands.")
    elseif InCombatLockdown() then
        Print("the settings can't be opened in combat.")
    else
        Settings.OpenToCategory(settingsCategory:GetID())
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("QUEST_ACCEPTED")
frame:RegisterEvent("QUEST_TURNED_IN")
frame:RegisterEvent("QUEST_DATA_LOAD_RESULT")
frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        QuestStarterAlertDB = QuestStarterAlertDB or {}
        db = QuestStarterAlertDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end
        db.screen = nil -- removed option
        CreatePopup()
        RegisterSettings()
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not snapshot then Initialize() end
    elseif event == "BAG_UPDATE_DELAYED" then
        if snapshot then CheckForNewItems() end
    elseif event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" then
        -- Give the container API a moment to report the quest as active.
        if snapshot then C_Timer.After(0.5, CheckForNewItems) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if needsRefresh then Refresh() end
    elseif event == "QUEST_DATA_LOAD_RESULT" then
        if popup and popup.entry and popup.entry.questID == arg1 then UpdateText() end
    end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function ShowStatus()
    Print(("enabled %s, popup %s, persistent %s, sound %s, chat %s, flash %s"):format(
        OnOff(db.enabled), OnOff(db.popup), OnOff(db.persistent), OnOff(db.sound),
        OnOff(db.chat), OnOff(db.flash)))
    Print("/qsa opens settings. Commands: toggle | popup | persistent | sound | chat | flash | show | reset | test | scan")
end

SLASH_QUESTSTARTERALERT1 = "/qsa"
SLASH_QUESTSTARTERALERT2 = "/queststarteralert"
SlashCmdList.QUESTSTARTERALERT = function(input)
    local cmd = strlower(strtrim(input or ""))
    if cmd == "" then
        OpenSettings()
    elseif cmd == "toggle" then
        db.enabled = not db.enabled
        Print("alerts " .. OnOff(db.enabled))
    elseif cmd == "sound" or cmd == "chat" or cmd == "flash" then
        db[cmd] = not db[cmd]
        Print(cmd .. " " .. OnOff(db[cmd]))
    elseif cmd == "popup" then
        SetPopupEnabled(not db.popup)
        Print("popup " .. OnOff(db.popup))
    elseif cmd == "persistent" then
        SetPersistent(not db.persistent)
        Print(("persistent popup %s%s"):format(OnOff(db.persistent),
            db.persistent and "" or (" (hides after %ds)"):format(db.popupDuration)))
    elseif cmd == "show" then
        ShowPending()
    elseif cmd == "reset" then
        ResetPosition()
    elseif cmd == "test" then
        TestAlert()
    elseif cmd == "scan" then
        local n = 0
        for _, entry in pairs(ScanBags()) do
            n = n + 1
            local state = entry.isActive and "quest already in log" or "not started"
            Print(("%s x%d (%s)"):format(entry.link or "?", entry.count, state))
        end
        if n == 0 then Print("no quest-starting items in your bags.") end
    else
        ShowStatus()
    end
end
