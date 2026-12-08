local _, Addon = ...
-- Option definitions, SavedVariables defaults/migrations, change routing, ResetAll,
-- and Blizzard Options > AddOns registration. Hover-to-bind lives in OptionsBind.lua.
local Options = {}
Addon.Options = Options

local text = Addon.L

local controls = {
    { key = "enabled", default = true, section = "layout" },
    { key = "compact", default = true },
    { key = "compactBothCD", default = true, parent = "compact" },
    { key = "groupBoth", default = false },
    { key = "crossFirst", default = false },
    { key = "padKeyboard", default = false },
    { key = "attackStart", default = false },
    -- Radial wheels (Wheels*.lua)
    { key = "wheels", default = false, section = "wheels" },
    { key = "wheelScale", default = 1, min = 0.5, max = 1.5, step = 0.05, parent = "wheels" },
    { key = "wheelSlotScale", default = 1, min = 0.6, max = 1.6, step = 0.05, parent = "wheels" },
    { key = "wheelX", default = 0, min = -900, max = 900, step = 2, parent = "wheels", tip = "wheelPositionTip" },
    { key = "wheelY", default = 0, min = -600, max = 600, step = 2, parent = "wheels", tip = "wheelPositionTip" },
    { key = "wheelAlpha", default = 1, min = 0.3, max = 1, step = 0.05, parent = "wheels" },
    { key = "wheelBackdropAlpha", default = 0.70, min = 0.15, max = 1, step = 0.05, parent = "wheels" },
    { key = "wheelNames", default = true, parent = "wheels" },
    { key = "wheelHints", default = true, parent = "wheels" },
    { key = "wheelNumbers", default = true, parent = "wheels" },
    -- Dynamic wheels (Dynamic.lua): 0 off, 1..5 wheel index
    { key = "wheelDynamic", default = false, parent = "wheels" },
    { key = "wheelDynFood", default = 3, parent = "wheelDynamic", choice = true },
    { key = "wheelDynUse", default = 4, parent = "wheelDynamic", choice = true },
    { key = "wheelDynProf", default = 5, parent = "wheelDynamic", choice = true },
    { key = "wheelDynPet", default = 0, parent = "wheelDynamic", choice = true },
    { key = "quietDynamic", default = true, parent = "wheelDynamic" },
    { key = "wheelKeep", default = 800, min = 200, max = 3000, step = 100, parent = "wheels" },
    { key = "wheelsDock", default = true, parent = "wheels" },
    { key = "wheelsDockAlways", default = false, parent = "wheelsDock" },
    { key = "wheelsDockFocus", default = true, parent = "wheelsDock" },
    { key = "wheelCombos", default = false, parent = "wheels" },
    { key = "wheelToggle", default = false, parent = "wheels" },
    { key = "wheelWedges", default = true, parent = "wheels" },
    { key = "wheelCameraOnly", default = true, parent = "wheels" },
    { key = "wheelBlock", default = "hard", parent = "wheels", choice = true },
    -- Stock frames & classic bars
    { key = "moveUnitFrames", default = false },
    { key = "placeBags", default = true },
    { key = "placeStatusBars", default = true },
    { key = "placeTotemBar", default = true },
    { key = "contextGap", default = 12, min = 0, max = 100, step = 2 },
    { key = "showLeftCap", default = true },
    { key = "showRightCap", default = true },
    { key = "barScale", default = 1, min = 0.5, max = 1.5, step = 0.05 },
    { key = "barX", default = 0, min = -4000, max = 4000, step = 1 },
    { key = "barY", default = 0, min = -4000, max = 4000, step = 1 },
    -- Micro menu
    { key = "hideMenu", default = false, section = "menu", tip = "hideMenuTip" },
    { key = "placeMenu", default = true },
    { key = "menuRight", default = 0, min = 0, max = 128, step = 1, parent = "placeMenu", tip = "menuTip" },
    { key = "menuBottom", default = 0, min = 0, max = 240, step = 1, parent = "placeMenu", tip = "menuTip" },
    -- Hints & legend
    { key = "promptScale", default = 1.05, min = 0.6, max = 1.6, step = 0.05, section = "hints" },
    { key = "modifierScale", default = 1.75, min = 0.6, max = 2.5, step = 0.05 },
    { key = "showKeyboardHints", default = true },
    { key = "showMenuHints", default = true },
    { key = "highlightActive", default = true },
    { key = "moveLegend", default = false, section = "legend" },
    { key = "legendX", default = 90, min = 0, max = 600, step = 2, parent = "moveLegend", tip = "legendPositionTip" },
    { key = "legendGrowUp", default = false },
    { key = "legendFrame", default = true },
    { key = "legendShade", default = 1, min = 0, max = 1, step = 0.05 },
    { key = "legendGap", default = 74, min = 0, max = 240, step = 2, parent = "moveLegend", tip = "legendPositionTip" },
    -- Chat
    { key = "anchorChat", default = false, section = "chat" },
    { key = "chatLeft", default = 0, min = 0, max = 1200, step = 1, parent = "anchorChat", tip = "chatPositionTip" },
    { key = "chatBottom", default = 0, min = 0, max = 800, step = 1, parent = "anchorChat", tip = "chatPositionTip" },
    { key = "raiseChat", default = true },
    { key = "chatGap", default = 12, min = 0, max = 100, step = 2, parent = "raiseChat" },
    -- Keyboard & items
    { key = "keyboardEnabled", default = true },
    { key = "autoKeyboard", default = true, parent = "keyboardEnabled" },
    { key = "keyboardTransparency", default = 0, min = 0, max = 0.9, step = 0.05, parent = "keyboardEnabled" },
    { key = "wordHunter", default = true, parent = "keyboardEnabled" },
    { key = "easyDelete", default = true, section = "items" },
    { key = "muteItemSounds", default = false },
}

local byKey = {}
for _, info in ipairs(controls) do byKey[info.key] = info end

local releaseSettings = {
    hideMenu = true, placeMenu = true, placeBags = true, placeStatusBars = true, placeTotemBar = true,
}

local geometrySettings = {
    compact = true, groupBoth = true, crossFirst = true, contextGap = true,
    barX = true, barY = true, barScale = true,
    hideMenu = true, menuRight = true, menuBottom = true, promptScale = true, modifierScale = true,
}

local function LanguageChoices()
    local list = {}
    for _, code in ipairs(Addon.Locales.order) do list[#list + 1] = { code, Addon.Locales.names[code] } end
    list[#list + 1] = { "auto", nil, "languageAuto" }
    return list
end

local function KeyboardLanguageChoices()
    local list = {}
    for _, code in ipairs(Addon.Languages.order) do
        local language = Addon.Languages[code]
        list[#list + 1] = { code, language.name .. " (" .. language.layout .. ")" }
    end
    return list
end

local dynWheelChoices = {
    { 0, nil, "dynOff" }, { 1, nil, "dynWheel1" }, { 2, nil, "dynWheel2" },
    { 3, nil, "dynWheel3" }, { 4, nil, "dynWheel4" }, { 5, nil, "dynWheel5" },
}

Options.text = text
Options.controls = controls
Options.byKey = byKey
Options.choices = {
    language = LanguageChoices(),
    keyboardLanguage = KeyboardLanguageChoices(),
    keyboardMode = {
        { "abc", nil, "layoutFull" }, { "t9", nil, "layoutTap" },
        { "t9p", nil, "layoutSmart" }, { "t9h", nil, "layoutHybrid" },
    },
    wheelBlock = {
        { "off", nil, "blockOff" }, { "listener", nil, "blockListener" },
        { "hard", nil, "blockHard" }, { "both", nil, "blockBoth" },
    },
    wheelDynFood = dynWheelChoices,
    wheelDynUse = dynWheelChoices,
    wheelDynProf = dynWheelChoices,
    wheelDynPet = dynWheelChoices,
}

function Options:OutsideCombat()
    if not InCombatLockdown() then return true end
    Addon:Print(text.combat)
    return false
end

function Options:Changed(key)
    Addon:Trace("setting " .. key)
    Addon:CheckNativeTaint("setting changed: " .. key)
    if key == "language" then
        Addon.Locales.Use(Addon.db.language)
        Addon.Fonts:Update()
        Addon.SettingsWindow:Relocalize()
        Addon.Keyboard:Relocalize()
        if Addon.KeyMap and Addon.KeyMap.Relocalize then Addon.KeyMap:Relocalize() end
        if Addon.Wheels and Addon.Wheels.Relocalize then Addon.Wheels:Relocalize() end
        if Addon.Mover and Addon.Mover.Relocalize then Addon.Mover:Relocalize() end
    elseif key == "keyboardLanguage" then
        Addon.Keyboard:SetLanguage(Addon.db[key])
    elseif key == "keyboardMode" then
        Addon.Keyboard:SetMode(Addon.db[key])
    elseif key == "keyboardEnabled" then
        Addon.Keyboard:SetEnabled(Addon.db[key])
        Addon.WordSources:Changed()
    elseif key == "keyboardTransparency" then
        Addon.Keyboard:ApplyTransparency()
    elseif key == "wordHunter" then
        Addon.WordSources:Changed()
    elseif key == "wheels" or key:sub(1, 5) == "wheel" then
        Addon.Wheels:Changed(key)
        Addon:QueueRefresh(true)
    elseif key == "muteItemSounds" or key == "quietDynamic" then
        Addon.Quiet:Changed(key)
    elseif key == "legendGrowUp" then
        Addon.HUD:SetLegendGrowUp()
    elseif key == "legendFrame" or key == "legendShade" then
        Addon.HUD:ApplyLegendStyle()
    elseif key == "showLeftCap" or key == "showRightCap" then
        Addon.Display:ApplyCaps()
        Addon.Layout.dirty = true
        Addon:QueueRefresh(true)
    else
        if geometrySettings[key] then Addon.Layout.dirty = true end
        if releaseSettings[key] then Addon.Layout.releasePending, Addon.Layout.dirty = true, true end
        if key == "padKeyboard" then Addon.Input.dirty = true end
        Addon:QueueRefresh(true)
    end
end

local KEYBOARD_MODES = { abc = true, t9 = true, t9p = true, t9h = true }
local KEYBOARD_INPUTS = { t9 = true, t9p = true, t9h = true }

function Options:InitializeDefaults()
    local db = Addon.db
    local existing = db.hybridDefault ~= nil
    db.keyboardLanguage = Addon.Languages.Valid(db.keyboardLanguage)
    if db.language ~= "auto" and not Addon.Locales.tables[db.language] then db.language = "enUS" end
    if not db.hybridDefault then
        db.hybridDefault = true
        db.keyboardPhone = "t9h"
        if db.keyboardMode ~= "abc" then db.keyboardMode = "t9h" end
    end
    if not KEYBOARD_INPUTS[db.keyboardPhone] then db.keyboardPhone = "t9h" end
    if not KEYBOARD_MODES[db.keyboardMode] then db.keyboardMode = db.keyboardPhone end
    if existing and db.padKeyboard == nil then db.padKeyboard = false end
    if (db.defaultsRev or 0) < 1 then
        if existing then db.anchorChat, db.moveUnitFrames = false, false end
        db.defaultsRev = 1
    end
    for _, info in ipairs(controls) do
        local value = db[info.key]
        local valid = type(value) == type(info.default)
        if valid and info.min and (value ~= value or value < info.min or value > info.max) then
            valid = false
        end
        if valid and info.choice then
            local list = Options.choices[info.key]
            if list then
                valid = false
                for _, entry in ipairs(list) do
                    if entry[1] == value then valid = true; break end
                end
            end
        end
        if not valid then db[info.key] = info.default end
    end
    Addon.Locales.Use(db.language)
    Addon.Fonts:Update()
end

function Options:ResetAll()
    if not self:OutsideCombat() then return false end
    local db = Addon.db
    for _, info in ipairs(controls) do db[info.key] = info.default end
    db.legendSpot, db.keyboardPos = nil, nil
    db.keyboardLanguage, db.keyboardMode, db.keyboardPhone, db.hybridDefault = nil, nil, nil, nil
    self:InitializeDefaults()
    Addon:Trace("Options:ResetAll")
    Addon.Layout.releasePending, Addon.Layout.dirty = true, true
    if Addon.Input then
        Addon.Input.dirty = true
        Addon.Input.padPending = true
    end
    Addon.HUD:ResetFrames()
    Addon.HUD.legendTop, Addon.HUD.legendX = nil, nil
    Addon.HUD:SetLegendGrowUp()
    Addon.Display:ApplyCaps()
    Addon.HUD:ApplyLegendStyle()
    if Addon.Wheels then
        if Addon.Wheels.previewing then Addon.Wheels:Preview(false)
        elseif Addon.Wheels.hud then Addon.Wheels:SetOpen(nil) end
        if Addon.Wheels.dock then Addon.Wheels.dock:Hide() end
        Addon.Wheels:ApplyLayout()
        if Addon.Wheels.PaintDockTheme then Addon.Wheels:PaintDockTheme() end
        if Addon.Wheels.hud then Addon.Wheels:SetNumbers(Addon.Wheels.hud.slots, true) end
        Addon.Wheels.petDirty = true
        Addon.Wheels:SyncPet()
    end
    if Addon.Dynamic and Addon.Dynamic.Reset then Addon.Dynamic:Reset() end
    local keyboard = Addon.Keyboard
    keyboard:SetEnabled(db.keyboardEnabled)
    keyboard:SetLanguage(db.keyboardLanguage)
    keyboard:SetMode(db.keyboardMode)
    keyboard:ApplyTransparency()
    if keyboard.frame then
        keyboard.frame:ClearAllPoints()
        keyboard.frame:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 120)
    end
    if Addon.KeyMap and Addon.KeyMap.frame and Addon.KeyMap.frame:IsShown() then Addon.KeyMap:Refresh() end
    Addon.WordSources:Changed()
    Addon.Quiet:Apply()
    Addon.MenuHints:Refresh()
    Addon:QueueRefresh(true)
    Addon:Print(text.settingsReset)
    return true
end

-- In Gamepad Mode opening Blizzard panels from addon code taints focus/binding teardown.
local function CanDrivePanels()
    return not Addon:IsGamepadMode()
end

function Options:OpenBindings()
    if not self:OutsideCombat() then return end
    if not CanDrivePanels() then
        Addon:Print(SettingsPanel:IsShown() and text.keybindingsRoute:format(SETTINGS_KEYBINDINGS_LABEL) or text.panelRoute)
        return
    end
    Settings.OpenToCategory(Settings.KEYBINDINGS_CATEGORY_ID)
end

function Options:OpenGamepad()
    if not self:OutsideCombat() then return end
    if not CanDrivePanels() then
        Addon:Print(SettingsPanel:IsShown() and text.gamepadRoute:format(GAMEPAD_LABEL) or text.panelRoute)
        return
    end
    for _, category in ipairs(SettingsPanel:GetAllCategories()) do
        if category:GetName() == GAMEPAD_LABEL then
            Settings.OpenToCategory(category:GetID())
            return
        end
    end
end

function Options:EditActions()
    if not self:OutsideCombat() then return end
    if not Addon:IsGamepadMode() then Addon:Print(text.gamepad); return end
    if GamepadActionBarEditFrame:IsShown() then return end
    local command = "CLICK GamepadActionBarEditFrameEnterEditMode:LeftButton"
    local keys = {}
    for _, key in ipairs({ GetBindingKey(command) }) do
        keys[#keys + 1] = IsBindingForGamePad(key) and Addon.MenuHints:KeyText(key) or GetBindingText(key, 1)
    end
    if #keys > 0 then
        Addon:Print(text.editRouteKey:format(table.concat(keys, " / ")))
    else
        Addon:Print(text.editRouteCommand)
    end
end

function Options:Register()
    local category, layout = Settings.RegisterVerticalLayoutCategory("ClassicConsoleGamepadUI")
    self.category = category
    layout:AddInitializer(CreateSettingsButtonInitializer("ClassicConsoleGamepadUI", text.open, function()
        Addon.SettingsWindow:Open()
    end, text.openTip, true))
    Settings.RegisterAddOnCategory(category)
    self:ObserveSettingsPanel()
end

function Options:Open()
    Addon.SettingsWindow:Toggle()
end
