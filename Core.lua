local name, Addon = ...
-- Addon lifecycle: bootstrap, throttled refresh loop, game event routing, and /cgp slash commands.
-- Diagnostics (taint scanning, trace ring buffer, blocked-action capture) live in Diagnostics.lua.
Addon.version = "0.1.0-alpha.93"
Addon.tocVersion = C_AddOns.GetAddOnMetadata(name, "Version")

local driver = CreateFrame("Frame")
local ready, queued, slotQueued, pollActive, notedInitial, lastMode
local elapsedSinceRefresh, lastRefreshAt, lastSlotFlushAt = 0, 0, 0
local REFRESH_GAP = 0.08

local function Poll(_, elapsed)
    elapsedSinceRefresh = elapsedSinceRefresh + elapsed
    if elapsedSinceRefresh >= 0.25 then elapsedSinceRefresh = 0; Addon:Refresh() end
end

local function RunQueuedRefresh()
    queued = false
    Addon:Refresh()
end

local function RunSlotFlush()
    slotQueued = false
    if not ready or not Addon.classicVisible or queued then return end
    lastSlotFlushAt = GetTime()
    local ok, err = pcall(Addon.Display.FlushDirtySlots, Addon.Display)
    if not ok then Addon:Note("Display:FlushDirtySlots", err) end
end

function Addon:IsGamepadMode()
    return C_InputInterfaceStyle and Enum.InputDeviceInterfaceType
        and C_InputInterfaceStyle.GetCurrentStyle() == Enum.InputDeviceInterfaceType.Gamepad or false
end

function Addon:Print(message)
    print("|cffffcf70ClassicConsoleGamepadUI:|r " .. message)
end

-- ---------------------------------------------------------------------------------------------
-- Refresh loop
-- ---------------------------------------------------------------------------------------------

function Addon:Refresh()
    if not ready then return end
    local now = GetTime()
    lastRefreshAt = now
    lastSlotFlushAt = now
    elapsedSinceRefresh = 0
    local prevClassic = self.classicVisible
    local checkTaint = self.db.debug and not self:HasFirstTaint()
    if checkTaint then
        self:CheckNativeTaint("before Refresh")
    end
    local gamepad = self:IsGamepadMode()
    local changed = lastMode ~= nil and lastMode ~= gamepad
    lastMode = gamepad
    local wanted = gamepad and self.db.enabled and not self.nativeView and not self.conflict
    self.wanted = wanted
    if gamepad and not changed and InCombatLockdown() and self.Input:IsEnabled() then wanted = true end
    if changed then
        self.Layout:Restore(true)
        if not gamepad then self:QueueRefresh(true) end
    end
    self.HUD:Refresh(wanted, changed, self.Display:IsEditing())
    local revision = self.Layout.revision
    if checkTaint then self:CheckNativeTaint("HUD:Refresh") end
    local ok, visible = pcall(self.Display.Refresh, self.Display, wanted)
    if checkTaint then self:CheckNativeTaint("Display:Refresh") end
    if not ok then
        self.classicVisible = false
        self:Note("Display:Refresh", visible)
        pcall(self.Display.RestoreNative, self.Display)
    else
        self.classicVisible = visible
    end
    if not self.classicVisible then self.Layout:Restore(false) end
    if self.classicVisible and not changed and self.Layout.revision ~= revision then
        self:QueueRefresh(true)
    else
        self.HUD:RefreshChat(self.classicVisible, changed)
        if self.HUD.legendWanted and not InCombatLockdown() then self.HUD:RefreshLegend(true) end
    end
    if checkTaint then self:CheckNativeTaint("HUD:RefreshChat") end
    local moverOk, moverError = pcall(self.Mover.Refresh, self.Mover)
    if not moverOk then self:Note("Mover:Refresh", moverError) end
    self.ItemDelete:Refresh()
    if checkTaint then self:CheckNativeTaint("ItemDelete:Refresh") end
    local wheelsOk, wheelsError = pcall(self.Wheels.Refresh, self.Wheels, gamepad)
    if not wheelsOk then self:Note("Wheels:Refresh", wheelsError) end
    if not gamepad and not changed then self.HUD:CaptureKeyboardLayout() end
    if ok and (self.db.debug or (self.debugText and self.debugText:IsShown())
        or changed or self.classicVisible ~= prevClassic or not notedInitial) then
        notedInitial = true
        self:Note("refresh")
    end
    local watchDelete = gamepad and self.db.easyDelete and self.ItemDelete.dialogs and #self.ItemDelete.dialogs > 0
    local watchWheels = (gamepad or (self.Wheels and self.Wheels.previewing)) and self.db.wheels == true
    local wantPoll = (wanted or watchDelete or watchWheels) and true or false
    if wantPoll ~= pollActive then
        pollActive = wantPoll
        driver:SetScript("OnUpdate", wantPoll and Poll or nil)
    end
end

function Addon:QueueRefresh(force)
    if not ready or queued or (not force and not self:IsGamepadMode()) then return end
    queued = true
    local wait = force and 0 or math.max(0, lastRefreshAt + REFRESH_GAP - GetTime())
    C_Timer.After(wait, RunQueuedRefresh)
end

function Addon:QueueSlotUpdate(source, fullSlot, bothCD)
    if not ready or not self.classicVisible or not self:IsGamepadMode() then return end
    local display = self.Display
    local dirty = false
    if bothCD then
        display:MarkBothCDDirty()
        dirty = true
    end
    if source then
        if display.bothCDHooked and display.bothCDHooked[source] and fullSlot then
            display:MarkBothCDDirty()
            dirty = true
        end
        if display.slotBySource and display.slotBySource[source] then
            display:MarkSlotDirty(source, fullSlot)
            dirty = true
        elseif fullSlot and not dirty then
            self:QueueRefresh()
            return
        end
    end
    if not dirty or queued or slotQueued then return end
    slotQueued = true
    local wait = math.max(0, lastSlotFlushAt + REFRESH_GAP - GetTime())
    C_Timer.After(wait, RunSlotFlush)
end

-- ---------------------------------------------------------------------------------------------
-- Startup & event wiring
-- ---------------------------------------------------------------------------------------------

local function Initialize()
    if ready then return end
    ClassicConsoleGamepadUIDB = type(ClassicConsoleGamepadUIDB) == "table" and ClassicConsoleGamepadUIDB or {}
    Addon.db = ClassicConsoleGamepadUIDB
    Addon.Options:InitializeDefaults()
    if Addon.db.legendOptIn ~= 1 then
        Addon.db.moveLegend = false
        Addon.db.legendOptIn = 1
    end
    if type(Addon.db.keyboardHUD) ~= "table" then Addon.db.keyboardHUD = {} end
    Addon.db.keyboardBars = nil
    if type(Addon.db.gamepadHUD) ~= "table" then Addon.db.gamepadHUD = {} end
    if Addon.db.keyboardLayoutVersion ~= 1 then
        Addon.db.keyboardHUD = {}
        Addon.db.keyboardLayoutVersion = 1
    end
    if type(Addon.db.diagnostics) ~= "table" then Addon.db.diagnostics = {} end
    Addon.diagnostics = Addon.db.diagnostics
    if Addon.diagnostics.version ~= Addon.version then
        Addon.diagnostics.firstTaint, Addon.diagnostics.blockedAction = nil, nil
        Addon.diagnostics.blocked, Addon.diagnostics.lastScan = nil, nil
        Addon.diagnostics.lastError = nil
    end
    for _, other in ipairs({ "ControllerForever", "ConsolePort", "ClassicGamepad" }) do
        if C_AddOns.IsAddOnLoaded(other) then
            Addon.conflict = other
            Addon:Print(Addon.L.controlledBy:format(other))
        end
    end
    ready = true
    Addon:CheckNativeTaint("before Initialize")

    local function Try(label, setup)
        local ok, err = pcall(setup)
        if not ok then Addon:Note("Initialize " .. label, err) end
    end
    Try("SmartNavigation", function()
        if SmartNavigation and type(SmartNavigation.SelectButton) == "function" then
            hooksecurefunc(SmartNavigation, "SelectButton", function()
                if Addon.db and Addon.db.debug then Addon:CheckNativeTaint("SmartNavigation:SelectButton") end
            end)
        end
    end)
    Try("HUD", function() Addon.HUD:Observe() end)
    Try("Layout", function() Addon.Layout:Observe() end)
    Try("Mover", function() Addon.Mover:Observe() end)
    Try("MenuHints", function() Addon.MenuHints:Observe() end)
    Try("Options", function()
        Addon.Options:Register()
        Addon:CheckNativeTaint("Options:Register")
    end)
    Try("ItemDelete", function() Addon.ItemDelete:Observe() end)
    Try("Quiet", function() Addon.Quiet:Observe() end)
    Try("Dynamic wheels", function() Addon.Dynamic:Observe() end)
    Try("Focus log", function()
        if Addon.db.debug then Addon.Wheels:WatchFocus() else Addon.db.wheelFocusLog = nil end
    end)
    Try("Words", function() Addon.Words:Observe() end)
    Try("WordSources", function() Addon.WordSources:Observe() end)
    Try("Keyboard", function() Addon.Keyboard:Observe() end)
    Try("native hooks", function()
        local native = GamepadMainActionBarFrame
        if native then
            hooksecurefunc(native, "OnShow", function() Addon:QueueRefresh() end)
            hooksecurefunc(native, "OnHide", function() Addon:QueueRefresh() end)
            local unit = native.PageUnit
            for _, method in ipairs({ "SetActiveActionBar", "SetCurrentPage", "RefreshCompactLayout" }) do
                if unit and unit[method] then hooksecurefunc(unit, method, function() Addon:QueueRefresh() end) end
            end
        end
        for _, frame in pairs({ GamepadActionBarEditFrame, EditModeManagerFrame }) do
            if frame then
                frame:HookScript("OnShow", function() Addon:QueueRefresh() end)
                frame:HookScript("OnHide", function() Addon:QueueRefresh() end)
            end
        end
        if InputDeviceIconSetManager and InputDeviceIconSetManager.UpdateActiveInputDeviceIconSet then
            hooksecurefunc(InputDeviceIconSetManager, "UpdateActiveInputDeviceIconSet", function()
                if Addon.Display and Addon.Display.InvalidateBindingGlyphs then Addon.Display:InvalidateBindingGlyphs() end
                Addon:QueueRefresh()
                Addon.MenuHints:Refresh()
            end)
        end
    end)
    Addon:CheckNativeTaint("Initialize")
    Addon:QueueRefresh(true)
end

for _, event in ipairs({
    "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "INPUT_DEVICE_INTERFACE_TRANSITION",
    "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "UPDATE_BINDINGS", "GAME_PAD_ACTIVE_CHANGED",
    "CURSOR_CHANGED", "DISPLAY_SIZE_CHANGED", "EDIT_MODE_LAYOUTS_UPDATED",
    "NEUTRAL_FACTION_SELECT_RESULT", "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED",
    "ACTIONBAR_UPDATE_COOLDOWN", "PET_BAR_UPDATE_COOLDOWN", "UPDATE_MACROS",
}) do
    driver:RegisterEvent(event)
end

driver:SetScript("OnEvent", function(_, event, addon, action)
    if event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
        Addon:CaptureBlockedAction(event, addon, action)
        return
    end
    if event == "ACTIONBAR_UPDATE_COOLDOWN" or event == "PET_BAR_UPDATE_COOLDOWN" then
        if ready and Addon.Display and Addon.Display.OnCooldownEvent then
            Addon.Display:OnCooldownEvent()
        end
        return
    end
    if event == "UPDATE_MACROS" then
        if ready and Addon.Display and Addon.Display.InvalidateMacroCache then
            Addon.Display:InvalidateMacroCache()
            Addon:QueueRefresh()
        end
        return
    end
    if event == "UPDATE_BINDINGS" then
        if Addon.Input and Addon.Input.applyingBindings then return end
        Addon.Input.dirty = true
        if Addon.ButtonBindings then Addon.ButtonBindings:Invalidate() end
        if Addon.Display and Addon.Display.InvalidateBindingGlyphs then Addon.Display:InvalidateBindingGlyphs() end
    end
    if event == "PLAYER_REGEN_ENABLED" and Addon.Input then
        Addon.Input.padPending = true
    end
    if event == "DISPLAY_SIZE_CHANGED" or event == "EDIT_MODE_LAYOUTS_UPDATED"
        or event == "NEUTRAL_FACTION_SELECT_RESULT" then
        Addon.Layout.dirty = true
    end
    if event == "PLAYER_LOGIN" then Initialize() else Addon:QueueRefresh(true) end
    if ready and (event == "UPDATE_BINDINGS" or event == "GAME_PAD_ACTIVE_CHANGED"
        or event == "INPUT_DEVICE_INTERFACE_TRANSITION") then Addon.MenuHints:Refresh() end
end)

-- ---------------------------------------------------------------------------------------------
-- Slash commands (/cgp, /classicconsolegamepadui)
-- ---------------------------------------------------------------------------------------------

local KEYBOARD_MODES = { t9 = "t9", abc = "abc", tap = "t9", smart = "t9p", hybrid = "t9h" }

local WHEEL_SUBCOMMANDS = {
    diag = function() Addon.Wheels:Diagnose() end,
    sticks = function() Addon.Wheels:ProbeSticks() end,
    reset = function() Addon.Wheels:Reset() end,
    pet = function() Addon.Wheels:PetDiagnose() end,
    cd = function() Addon.Wheels:CooldownDiagnose() end,
    cooldown = function() Addon.Wheels:CooldownDiagnose() end,
    cooldowns = function() Addon.Wheels:CooldownDiagnose() end,
    unfocus = function() Addon.Wheels:Unfocus() end,
    focus = function() Addon.Wheels:PrintFocus() end,
    safe = function() Addon.Wheels:Safe() end,
    trace = function()
        Addon.traceWheels = not Addon.traceWheels
        Addon:Print("wheels trace " .. (Addon.traceWheels and "on: open Fill the wheels, drag something onto a slot, read the lines" or "off"))
    end,
}

local function HandleKeyboard(arg)
    if arg == "debug" then
        Addon.Keyboard:Debug()
    elseif arg == "forget" then
        Addon.Words:Forget()
        Addon:Print(Addon.L.wordsForgotten)
    elseif arg == "words" then
        Addon:Print(Addon.WordSources:Status())
        Addon:Print(Addon.Words:Summary())
    elseif KEYBOARD_MODES[arg] then
        Addon.Keyboard:SetMode(KEYBOARD_MODES[arg])
        Addon.Keyboard:Show(false)
    elseif arg and #arg == 2 and Addon.Languages[arg:upper()] then
        Addon.Keyboard:SetLanguage(arg:upper())
    else
        Addon.Keyboard:Toggle()
    end
end

local function HandleWheels(mode, option)
    if mode == "dyn" or mode == "dynamic" then
        if option == "retry" then
            Addon.Dynamic:Reset()
            Addon.Dynamic:Request(0.2)
            Addon:Print("dynamic wheels: cleared the write guards and requested a retry")
        else
            Addon.Dynamic:Report()
        end
        return
    end
    local handler = WHEEL_SUBCOMMANDS[mode]
    if handler then handler() else Addon.Wheels:Toggle() end
end

local function HandleLanguage(wanted)
    wanted = wanted or ""
    local chosen = wanted == "auto" and "auto" or nil
    for _, code in ipairs(Addon.Locales.order) do
        if code:lower() == wanted or code:sub(1, 2):lower() == wanted then chosen = code end
    end
    if chosen then
        Addon.db.language = chosen
        Addon.Options:Changed("language")
    else
        Addon:Print("/cgp language en | de | pl | fr | es | it | pt | ko | auto")
    end
end

local function RefreshAfter()
    Addon:QueueRefresh(true)
    Addon.MenuHints:Refresh()
end

local COMMANDS = {
    [""] = function() Addon.Options:Open() end,
    settings = function() Addon.Options:Open() end,
    options = function() Addon.Options:Open() end,
    bindings = function() Addon.Options:OpenBindings() end,
    clicks = function()
        Addon.traceClicks = not Addon.traceClicks
        Addon:Print("clicks " .. (Addon.traceClicks and "traced: click a slot, then read the lines" or "not traced"))
    end,
    padtest = function() Addon.ButtonBindings:PadTest() end,
    pad = function() Addon.Input:DiagnosePad() end,
    bindtest = function() Addon.ButtonBindings:Diagnose() end,
    keys = function() Addon.KeyMap:Open() end,
    keymap = function() Addon.KeyMap:Open() end,
    keyboard = function(_, arg) HandleKeyboard(arg) end,
    kb = function(_, arg) HandleKeyboard(arg) end,
    wheels = function(_, arg, opt) HandleWheels(arg, opt) end,
    wheel = function(_, arg, opt) HandleWheels(arg, opt) end,
    sound = function(rest) Addon.Quiet:Command(rest) end,
    quiet = function(rest) Addon.Quiet:Command(rest) end,
    edit = function() Addon.Options:EditActions() end,
    perf = function(_, arg) Addon.Perf.Command(arg) end,
    fonts = function() Addon.Fonts:Debug() end,
    language = function(_, arg) HandleLanguage(arg) end,
    lang = function(_, arg) HandleLanguage(arg) end,
    on = function() Addon.db.enabled = true; RefreshAfter() end,
    off = function() Addon.db.enabled = false; RefreshAfter() end,
    native = function() Addon.nativeView = true; RefreshAfter() end,
    classic = function() Addon.nativeView = false; RefreshAfter() end,
    scale = function() Addon:Print(Addon.L.scaleHelp) end,
    resetframes = function()
        if InCombatLockdown() then Addon:Print(Addon.L.notInCombat); return end
        Addon.HUD:ResetFrames()
        Addon:Print(Addon.L.framesBack)
        RefreshAfter()
    end,
    resetbars = function()
        if not Addon.Mover.bars:Reset() then return end
        Addon:Print(Addon.L.barsBack)
        RefreshAfter()
    end,
    resetlegend = function()
        if not Addon.Mover.legend:Reset() then return end
        Addon:Print(Addon.L.legendBack)
        RefreshAfter()
    end,
    legend = function()
        local lines = Addon.HUD:DescribeLegend()
        Addon.diagnostics.legend = lines
        Addon:Print(#lines .. " legend textures (saved with the diagnostics):")
        for i = 1, math.min(#lines, 40) do print("  " .. lines[i]) end
        if #lines > 40 then print("  ... " .. (#lines - 40) .. " more in the saved variables") end
    end,
    taint = function() Addon:PrintTaintScan() end,
    debug = function()
        Addon.db.debug = not Addon.db.debug or nil
        if Addon.db.debug and Addon.Wheels and Addon.Wheels.WatchFocus then Addon.Wheels:WatchFocus() end
        Addon:Print("Debug overlay " .. (Addon.db.debug and "on" or "off"))
        Addon:Note("debug")
    end,
    status = function() Addon:PrintStatus() end,
}

SLASH_CLASSICCONSOLEGAMEPADUI1 = "/classicconsolegamepadui"
SLASH_CLASSICCONSOLEGAMEPADUI2 = "/cgp"
SlashCmdList.CLASSICCONSOLEGAMEPADUI = function(input)
    if not ready then return end
    local lower = input:lower()
    local command = lower:match("^%s*(%S*)")
    local handler = COMMANDS[command]
    if handler then
        local rest = lower:match("^%s*%S+%s+(.-)%s*$")
        local arg = lower:match("^%s*%S+%s+(%S+)")
        local opt = lower:match("^%s*%S+%s+%S+%s+(%S+)")
        handler(rest, arg, opt)
        return
    end
    local state = Addon.classicVisible and "classic HUD" or "native HUD"
    Addon:Print(Addon.version .. " | " .. state .. " | gamepad mode " .. (Addon:IsGamepadMode() and "on" or "off"))
    Addon:Print("/cgp settings | keyboard | keys | language | bindings | wheels | edit | resetframes | resetbars | resetlegend | legend | clicks | on | off | native | classic | status | taint | perf | sound | debug")
end
