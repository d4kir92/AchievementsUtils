local _, AchievementsUtils = ...
local ICON = AchievementsUtils:GetAddonIcon()
local DEFAULT_WIDTH = 700
local DEFAULT_HEIGHT = 560
local MIN_WIDTH = 580
local MIN_HEIGHT = 300
local STATUS_INTERVAL = 0.5
local settings = nil
local whatsNew = nil
local whatsNewPending = false
local widgets = {}
local footerStatus = nil
local resetButton = nil
local rebuildButton = nil

local CATEGORY_META = {
    ["CATFRAME"] = {
        ["icon"] = "Interface\\Icons\\INV_Misc_Book_07",
        ["section"] = "LID_NAV_INTERFACE"
    },
    ["CATTABS"] = {
        ["icon"] = "Interface\\Icons\\INV_Misc_Book_09",
        ["section"] = "LID_NAV_INTERFACE"
    },
    ["CATTOOLTIP"] = {
        ["icon"] = "Interface\\Icons\\INV_Misc_Note_02",
        ["section"] = "LID_NAV_TOOLTIPS"
    },
    ["CATLINKS"] = {
        ["icon"] = "Interface\\Icons\\INV_Scroll_03",
        ["section"] = "LID_NAV_TOOLTIPS"
    },
    ["CATREMINDERS"] = {
        ["icon"] = "Interface\\Icons\\Ability_Warrior_BattleShout",
        ["section"] = "LID_NAV_ALERTS"
    },
    ["CATENCOUNTER"] = {
        ["icon"] = "Interface\\Icons\\Ability_DualWield",
        ["section"] = "LID_NAV_ALERTS"
    },
    ["CATAUTOTRACK"] = {
        ["icon"] = "Interface\\Icons\\Ability_Tracking",
        ["section"] = "LID_NAV_TRACKING"
    },
}

local function ApplyDefaults()
    local db = AchievementsUtils:GetDB()
    for _, info in ipairs(AchievementsUtils:GetOptionList()) do
        if info.kind ~= "category" and info.default ~= nil then AchievementsUtils:SV(db, info.key, AchievementsUtils:GV(db, info.key, info.default)) end
    end
end

local function GetCollapsed(key)
    if key == nil then return nil end
    local db = AchievementsUtils:GetDB()
    if type(db["COLLAPSED"]) ~= "table" then return nil end
    return db["COLLAPSED"][key]
end

local function SetCollapsed(key, collapsed)
    if key == nil then return end
    local db = AchievementsUtils:GetDB()
    if type(db["COLLAPSED"]) ~= "table" then db["COLLAPSED"] = {} end
    if collapsed then
        db["COLLAPSED"][key] = true
    else
        db["COLLAPSED"][key] = nil
    end
end

local function LabelFor(info)
    local text = AchievementsUtils:TryTrans(info.label)
    if info.parent and not AchievementsUtils:IsEnabled(info.parent) then text = text .. " |cff888888(" .. AchievementsUtils:Trans("LID_REQUIRES", nil, AchievementsUtils:GetOptionLabel(info.parent)) .. ")|r" end
    return text
end

local function SetControlEnabled(holder, enabled)
    if holder == nil then return end
    local control = holder.slider or holder.control
    if control == nil then return end
    if enabled then
        if control.Enable then control:Enable() end
    elseif control.Disable then
        control:Disable()
    end
end

local function RefreshDependencies()
    for _, info in ipairs(AchievementsUtils:GetOptionList()) do
        local widget = widgets[info.key]
        if widget and info.parent then
            local enabled = AchievementsUtils:IsEnabled(info.parent)
            if info.kind == "toggle" then
                if widget.SetEnabled then widget:SetEnabled(enabled) end
                if widget.UpdateLabel then widget:UpdateLabel() end
            else
                SetControlEnabled(widget, enabled)
            end
        end
    end

    if resetButton then
        if AchievementsUtils:IsEnabled("MOVABLE") then
            resetButton:Enable()
        else
            resetButton:Disable()
        end
    end
end

local function AddToggle(info)
    widgets[info.key] = settings:AddCheckbox({
        ["label"] = info.label,
        ["search"] = info.key,
        ["value"] = AchievementsUtils:GetOption(info.key),
        ["textFunc"] = function() return LabelFor(info) end,
        ["func"] = function(value)
            AchievementsUtils:SetOption(info.key, value)
            if settings then settings:UpdateDependencies() end
            RefreshDependencies()
        end
    })
end

local function AddSlider(info)
    widgets[info.key] = settings:AddSlider({
        ["label"] = info.label,
        ["search"] = info.key,
        ["value"] = AchievementsUtils:GetOption(info.key),
        ["min"] = info.min,
        ["max"] = info.max,
        ["step"] = info.step,
        ["decimals"] = info.decimals,
        ["func"] = function(value) AchievementsUtils:SetOption(info.key, value) end
    })
end

local function AddDropdown(info)
    local choices = nil
    if info.key == "REMINDERSOUNDID" then choices = AchievementsUtils:GetSoundChoices() end
    if info.key == "ACHSTYLE" then choices = AchievementsUtils:GetAchStyleChoices() end
    if choices == nil then return end
    widgets[info.key] = settings:AddDropdown({
        ["label"] = info.label,
        ["search"] = info.key,
        ["value"] = AchievementsUtils:GetOption(info.key),
        ["choices"] = choices,
        ["func"] = function(value) AchievementsUtils:SetOption(info.key, value) end
    })
end

local function AddOption(info)
    if info.key == "CATGENERAL" or info.key == "SHOWMINIMAPBUTTON" then return end
    if info.needsTrack == true and not AchievementsUtils:CanTrack() then return end
    if info.kind == "category" then
        local meta = CATEGORY_META[info.key]
        settings:AddCategory({
            ["label"] = info.label,
            ["key"] = info.key,
            ["search"] = info.key,
            ["level"] = 1,
            ["navIcon"] = meta and meta.icon or "Interface\\Icons\\INV_Misc_Gear_01",
            ["navSection"] = meta and meta.section or "LID_NAV_FEATURES"
        })

        return
    end

    if info.kind == "toggle" then
        AddToggle(info)
    elseif info.kind == "slider" then
        AddSlider(info)
    elseif info.kind == "dropdown" then
        AddDropdown(info)
    end

    local widget = widgets[info.key]
    if widget and info.parent then
        local depth = 1
        local cur = AchievementsUtils:GetOptionInfo(info.parent)
        while cur and cur.parent do
            depth = depth + 1
            cur = AchievementsUtils:GetOptionInfo(cur.parent)
        end

        local parentKey = info.parent
        settings:AddDependency(widget, function() return AchievementsUtils:IsEnabled(parentKey) end, depth)
        if widgets[parentKey] then settings:AddRequirement(widget, widgets[parentKey]) end
    end
end

local function BuildFooter()
    local footer = settings:AddFooter({
        ["height"] = 24,
        ["showVersion"] = true
    })

    if footer == nil then return end
    rebuildButton = AchievementsUtils:CreateButton("AchievementsUtilsRebuildIndex", footer)
    rebuildButton:SetSize(120, 22)
    rebuildButton:SetPoint("LEFT", footer, "LEFT", 0, 0)
    rebuildButton:SetText(AchievementsUtils:Trans("LID_INDEXREBUILD"))
    rebuildButton:SetScript("OnClick", function() AchievementsUtils:BuildIndex(true) end)
    if settings.SkinButton then settings:SkinButton(rebuildButton) end
    resetButton = AchievementsUtils:CreateButton("AchievementsUtilsResetPosition", footer)
    resetButton:SetSize(120, 22)
    resetButton:SetPoint("LEFT", rebuildButton, "RIGHT", 4, 0)
    resetButton:SetText(AchievementsUtils:Trans("LID_RESETPOSITION"))
    resetButton:SetScript("OnClick", function() AchievementsUtils:ResetFramePosition() end)
    if settings.SkinButton then settings:SkinButton(resetButton) end
    footerStatus = footer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerStatus:SetPoint("LEFT", resetButton, "RIGHT", 8, 0)
    footerStatus:SetPoint("RIGHT", footer, "RIGHT", -60, 0)
    footerStatus:SetJustifyH("LEFT")
    local elapsed = 0
    footer:SetScript("OnUpdate", function(sel, delta)
        elapsed = elapsed + delta
        if elapsed < STATUS_INTERVAL then return end
        elapsed = 0
        footerStatus:SetText(AchievementsUtils:GetIndexStatus())
    end)
end

local function TryShowWhatsNew()
    if whatsNew == nil then return end
    if InCombatLockdown and AchievementsUtils:CanAccessValue(InCombatLockdown()) and InCombatLockdown() == true then
        whatsNewPending = true
        return
    end

    whatsNewPending = false
    whatsNew:ShowIfNew()
end

function AchievementsUtils:ToggleSettings()
    if settings then settings:Toggle() end
end

function AchievementsUtils:InitSettings()
    local db = AchievementsUtils:GetDB()
    AchievementsUtils:InitLanguage({
        ["getDB"] = function() return AchievementsUtils:GetDB() end,
        ["onChange"] = function()
            if rebuildButton then rebuildButton:SetText(AchievementsUtils:Trans("LID_INDEXREBUILD")) end
            if resetButton then resetButton:SetText(AchievementsUtils:Trans("LID_RESETPOSITION")) end
        end
    })
    local design = AchievementsUtils:InitAddonDesign({
        ["getDB"] = function() return AchievementsUtils:GetDB() end
    })
    local title = format("|T%d:16:16:0:0|t AchievementsUtils v%s", ICON, AchievementsUtils:GetAddonVersion())
    settings = AchievementsUtils:CreateUIWindow({
        ["name"] = "AchievementsUtilsSettings",
        ["pTab"] = {"CENTER"},
        ["width"] = math.max(MIN_WIDTH, AchievementsUtils:GV(db, "WINDOWWIDTH", DEFAULT_WIDTH)),
        ["height"] = math.max(MIN_HEIGHT, AchievementsUtils:GV(db, "WINDOWHEIGHT", DEFAULT_HEIGHT)),
        ["minWidth"] = MIN_WIDTH,
        ["minHeight"] = MIN_HEIGHT,
        ["navigation"] = "pages",
        ["navWidth"] = 192,
        ["design"] = design,
        ["onResize"] = function(width, height)
            AchievementsUtils:SV(AchievementsUtils:GetDB(), "WINDOWWIDTH", width)
            AchievementsUtils:SV(AchievementsUtils:GetDB(), "WINDOWHEIGHT", height)
        end,
        ["getCollapsed"] = function(key) return GetCollapsed(key) end,
        ["setCollapsed"] = function(key, collapsed) SetCollapsed(key, collapsed) end,
        ["title"] = title
    })

    db["WHATSNEW"] = db["WHATSNEW"] or {}
    if AchievementsUtils.CreateUIWhatsNew then
        whatsNew = AchievementsUtils:CreateUIWhatsNew({
            ["name"] = "AchievementsUtilsWhatsNew",
            ["title"] = title,
            ["db"] = db["WHATSNEW"],
            ["since"] = "2026-12-28",
            ["getSettings"] = function() return settings end
        })
        AchievementsUtils.WhatsNew = whatsNew
    end

    settings:SuspendLayout()
    settings:AddSearch()
    for _, info in ipairs(AchievementsUtils:GetOptionList()) do
        AddOption(info)
    end

    settings:AddCategory({
        ["label"] = "LID_GENERAL",
        ["key"] = "GENERAL",
        ["search"] = "GENERAL",
        ["level"] = 1,
        ["navIcon"] = "Interface\\Icons\\Trade_Engineering",
        ["navSection"] = "LID_NAV_ADDON"
    })

    settings:AddAddonGeneralSettings({
        ["getDB"] = function() return AchievementsUtils:GetDB() end,
        ["designAdded"] = "2026-12-28",
        ["mmBtnName"] = "AchievementsUtils",
        ["mmBtnKey"] = "SHOWMINIMAPBUTTON",
        ["mmBtnDefault"] = AchievementsUtils:GetWoWBuild() ~= "RETAIL",
        ["getMMBtn"] = function() return AchievementsUtils:GetOption("SHOWMINIMAPBUTTON") end,
        ["setMMBtn"] = function(value)
            AchievementsUtils:SetOption("SHOWMINIMAPBUTTON", value)
            if value then
                AchievementsUtils:ShowMMBtn("AchievementsUtils")
            else
                AchievementsUtils:HideMMBtn("AchievementsUtils")
            end
        end,
        ["compAdded"] = "2026-12-28",
        ["whatsNew"] = whatsNew,
        ["whatsNewAdded"] = "2026-12-28"
    })

    BuildFooter()
    if AchievementsUtils.SetUIDesign then AchievementsUtils:SetUIDesign(design) end
    if settings.ApplyDesign then settings:ApplyDesign() end
    settings:ResumeLayout()
    settings:UpdateDependencies()
    RefreshDependencies()
end

local function HandleSlash(msg)
    msg = strtrim(msg or "")
    if msg == "" then
        AchievementsUtils:ToggleSettings()
        return
    end

    local cmd = string.lower(msg)
    if cmd == "reindex" then
        AchievementsUtils:BuildIndex(true)
        AchievementsUtils:MSG(AchievementsUtils:Trans("LID_INDEXREBUILD"))
        return
    end

    if cmd == "reset" then
        AchievementsUtils:ResetFramePosition()
        return
    end

    if cmd == "bossreset" then
        AchievementsUtils:ResetEncounterPosition()
        return
    end

    if cmd == "boss" or string.sub(cmd, 1, 5) == "boss " then
        AchievementsUtils:TestEncounter(strtrim(string.sub(msg, 6)))
        return
    end

    AchievementsUtils:OpenSearchTab(msg)
end

local function HandleSearchSlash(msg)
    AchievementsUtils:OpenSearchTab(strtrim(msg or ""))
end

local loader = CreateFrame("Frame", "AchievementsUtilsSettingsLoader")
AchievementsUtils:RegisterEvent(loader, "PLAYER_LOGIN")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")
loader:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if whatsNewPending then TryShowWhatsNew() end
        return
    end

    AchievementsUtilsDB = AchievementsUtilsDB or {}
    AchievementsUtilsPCDB = AchievementsUtilsPCDB or {}
    ApplyDefaults()
    AchievementsUtils:SetVersion()
    AchievementsUtils:SetAddonOutput()
    AchievementsUtils:CreateMinimapButton({
        ["name"] = "AchievementsUtils",
        ["icon"] = ICON,
        ["dbtab"] = AchievementsUtilsDB,
        ["dbkey"] = "SHOWMINIMAPBUTTON",
        ["addoncompEnabled"] = AchievementsUtilsDB["ADDONCOMPARTMENT"] ~= false,
        ["vTT"] = {{format("|T%d:16:16:0:0|t AchievementsUtils", ICON), "v" .. AchievementsUtils:GetAddonVersion()}, {AchievementsUtils:Trans("LID_LEFTCLICK"), AchievementsUtils:Trans("LID_OPENSETTINGS")}, {AchievementsUtils:Trans("LID_RIGHTCLICK"), AchievementsUtils:Trans("LID_OPENSETTINGS")}, {AchievementsUtils:Trans("LID_SHIFTRIGHTCLICK"), AchievementsUtils:Trans("LID_HIDEMINIMAPBUTTON")}},
        ["funcL"] = function() AchievementsUtils:ToggleSettings() end,
        ["funcR"] = function() AchievementsUtils:ToggleSettings() end,
        ["funcSR"] = function()
            AchievementsUtils:SV(AchievementsUtilsDB, "SHOWMINIMAPBUTTON", false)
            AchievementsUtils:HideMMBtn("AchievementsUtils")
        end
    })

    AchievementsUtils:InitSettings()
    AchievementsUtils:AddSlash("au", HandleSlash)
    AchievementsUtils:AddSlash("achievementsutils", HandleSlash)
    AchievementsUtils:AddSlash("ach", HandleSearchSlash)
    if not AchievementsUtils:HasAchievementAPI() then AchievementsUtils:MSG(AchievementsUtils:Trans("LID_INDEXUNAVAILABLE")) end
    C_Timer.After(2, TryShowWhatsNew)
end)
