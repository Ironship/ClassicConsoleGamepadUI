local _, Addon = ...
-- Secure click & override-binding layer for the classic action bars:
--   * header     (SecureHandlerShowHideTemplate): owns mouse hitboxes and keyboard slot bindings.
--   * padHeader  (SecureHandlerStateTemplate): owns non-priority gamepad overrides when padKeyboard is on,
--                automatically yielding to targeting/shortcut override bars and third-party overlays.
-- Flyout popups, native flyout repositioning, and /cgp pad diagnostics live in InputFlyouts.lua.
local Input = { dirty = true, flyoutsDirty = true, activeBarFrameLevel = 5, state = "idle" }
Addon.Input = Input
local Util = Addon.Util

local FOREIGN_EXTRA_KEYS = { "PADLSHOULDER", "PADRSHOULDER", "ESCAPE" }
Input.FOREIGN_EXTRA_KEYS = FOREIGN_EXTRA_KEYS

local flyoutWatcher = CreateFrame("Frame")
for _, event in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "SPELLS_CHANGED",
    "SPELL_FLYOUT_UPDATE", "UPDATE_BONUS_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM", "PLAYER_ENTERING_WORLD" }) do
    pcall(flyoutWatcher.RegisterEvent, flyoutWatcher, event)
end
flyoutWatcher:SetScript("OnEvent", function()
    Input.flyoutsDirty = true
    if Addon.Display and Addon.Display.InvalidateFlyoutCache then
        Addon.Display:InvalidateFlyoutCache()
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Restricted secure snippets
-- ---------------------------------------------------------------------------------------------

local SETUP = [[
    bars, anchors, sources, delegates, owners = newtable(), newtable(), newtable(), newtable(), newtable()
    mouseFrames = newtable()
    for i = 1, 9 do
        bars[i] = self:GetFrameRef("bar" .. i)
        sources[i], delegates[i] = newtable(), newtable()
        for j = 1, 8 do
            sources[i][j] = self:GetFrameRef("source" .. i .. "-" .. j)
            delegates[i][j] = self:GetAttribute("delegate" .. i .. "-" .. j)
        end
    end
    for i = 1, 4 do anchors[i] = self:GetFrameRef("anchor" .. i) end
]]

local PICK_BAR = [[
    local index = ...
    local key
    for i = 1, 4 do
        if bars[i]:IsShown() then key = index; break end
    end
    for i = 5, 6 do
        if bars[i] and bars[i]:IsShown() and bars[i]:GetParent() == anchors[index] then key = i end
    end
    if index == 1 then
        for i = 7, 9 do
            if bars[i] and bars[i]:IsShown() then key = i end
        end
    end
    return key
]]

local PRE_CLICK = [[
    self:SetAttribute("type", nil)
    if not down then self:SetAttribute("cgppressed", nil) end
    if self:GetAttribute("cgpplaced") then
        self:SetAttribute("cgpplaced", nil)
        owners[self] = nil
        self:SetAttribute("cgppressed", nil)
        return false
    end
    local keyboard = button == "Keybind"
    if (button ~= "LeftButton" and not keyboard) or not control:GetAttribute("enabled") then return false end
    local source, kind, place, act
    if down then
        self:SetAttribute("cgppressed", true)
        local group, index = self:GetAttribute("group"), self:GetAttribute("index")
        if group == 0 then
            source, kind = control:GetFrameRef("class" .. index), "delegate"
            if not source or not source:IsShown() then
                place = index + 8
                source, kind = control:GetFrameRef("kbd" .. place), "kbd"
                if not source then return false end
            end
        elseif group == 5 then
            place = index
            source, kind = control:GetFrameRef("kbd" .. place), "kbd"
            if not source then return false end
        else
            if group == 6 then
                group = 1
                for i = 2, 4 do
                    local shown = control:RunAttribute("pickbar", i)
                    if shown and bars[shown]:GetFrameLevel() == control:GetAttribute("activelevel") then group = i end
                end
            elseif group == 1 and control:GetAttribute("compact") then
                local combined = control:RunAttribute("pickbar", 4)
                if combined and bars[combined]:GetFrameLevel() == control:GetAttribute("activelevel") then group = 4 end
            end
            local key = control:RunAttribute("pickbar", group)
            if not key then return false end
            source = sources[key][index]
            kind = key == 5 and "pet" or (delegates[key][index] and "delegate" or "action")
            local page1Id = control:GetAttribute("padpage1id")
            local onPage1 = not page1Id or (sources[1] and sources[1][1] and sources[1][1]:GetID() == page1Id)
            if control:GetAttribute("padkeyboard") and onPage1 and key <= 4 and not delegates[key][index] then
                place = control:GetAttribute("padslot" .. group .. "-" .. index)
                local keyboardButton = place and control:GetFrameRef("kbd" .. place)
                if keyboardButton then source, kind = keyboardButton, "kbd" end
            end
            if kind == "action" then
                local action = source:GetID()
                if not action or action <= 0 then return false end
                local actionType = GetActionInfo(action)
                if actionType == "flyout" then kind = "flyout" end
            end
        end
        if kind == "kbd" then
            local page = control:GetAttribute("kbdpage" .. place)
            if not page then
                if place > 12 then return false end
                if HasVehicleActionBar() then page = GetVehicleBarIndex()
                elseif HasOverrideActionBar() then page = GetOverrideBarIndex()
                elseif HasTempShapeshiftActionBar() then page = GetTempShapeshiftBarIndex()
                elseif HasBonusActionBar() and GetActionBarPage() == 1 then page = GetBonusBarIndex()
                else page = GetActionBarPage() end
            end
            act = source:GetID() + (page - 1) * 12
            local kbdType, kbdId = GetActionInfo(act)
            if kbdType == "flyout" then
                local single = control:GetAttribute("kbdflyspell" .. place)
                if single then
                    kind, act = "spell", single
                elseif not PlayerInCombat() then
                    kind, act = "kbdflyout", place .. ":" .. tostring(kbdId or 0)
                else
                    kind = "delegate"
                end
            else
                kind = "action"
            end
        end
        local owner = newtable()
        owner[1], owner[2], owner[3] = source, kind, act
        owners[self] = owner
    else
        local owner = owners[self]
        owners[self] = nil
        if not owner then return false end
        source, kind, act = owner[1], owner[2], owner[3]
    end
    if kind == "kbdflyout" then
        if down and not keyboard then return false end
        if down or not keyboard then control:SetAttribute("kbdflyout", act) end
        return false
    elseif kind == "flyout" then
        if down and not keyboard then return false end
        if not down and keyboard then return false end
        local sname = source:GetName()
        if not sname then return false end
        self:SetAttribute("type", "macro")
        self:SetAttribute("useOnKeyDown", down)
        self:SetAttribute("macrotext", "/click " .. sname .. " LeftButton 1")
    elseif kind == "delegate" then
        local sname = source:GetName()
        if not sname then return false end
        self:SetAttribute("type", "macro")
        self:SetAttribute("useOnKeyDown", down)
        self:SetAttribute("macrotext", "/click " .. sname .. " LeftButton " .. (down and "1" or "0"))
    elseif down and not keyboard then
        return false
    elseif kind == "spell" then
        if keyboard then self:SetAttribute("useOnKeyDown", nil)
        else self:SetAttribute("useOnKeyDown", false) end
        self:SetAttribute("type", "spell")
        self:SetAttribute("spell", act)
    else
        local action = act or source:GetID()
        if not action or action <= 0 then return false end
        if keyboard then self:SetAttribute("useOnKeyDown", nil)
        else self:SetAttribute("useOnKeyDown", false) end
        local attack
        if kind == "action" and control:GetAttribute("attackstart") then
            local actionType, actionId = GetActionInfo(action)
            attack = actionType == "spell" and actionId == 6603
        end
        if attack then
            self:SetAttribute("type", "macro")
            self:SetAttribute("macrotext", "/startattack")
        else
            self:SetAttribute("type", kind)
            self:SetAttribute("action", action)
        end
    end
    return "LeftButton"
]]

local APPLY_BINDINGS = [[
    self:ClearBindings()
    if self:GetAttribute("enabled") then
        for i = 1, self:GetAttribute("bindingcount") or 0 do
            self:SetBindingClick(true, self:GetAttribute("key" .. i), self:GetAttribute("button" .. i), "Keybind")
        end
    end
]]

local HEADER_SHOW = [[
    self:ClearBindings()
    if self:GetAttribute("enabled") then
        for i = 1, self:GetAttribute("bindingcount") or 0 do
            self:SetBindingClick(true, self:GetAttribute("key" .. i), self:GetAttribute("button" .. i), "Keybind")
        end
        local pad = self:GetFrameRef("padheader")
        if pad and pad:GetAttribute("padenabled") and PlayerInCombat() then
            pad:RunAttribute("applypad")
        end
    end
]]

local HEADER_HIDE = [[
    self:ClearBindings()
    local pad = self:GetFrameRef("padheader")
    if pad then pad:ClearBindings() end
]]

local APPLY_PAD = [[
    local skip = ...
    self:ClearBindings()
    local main = self:GetFrameRef("mainheader")
    if not self:GetAttribute("padenabled") or not main or not main:IsShown() or not main:GetAttribute("enabled") then return end
    local wheel = self:GetFrameRef("wheellayer")
    if wheel and wheel:GetAttribute("openwheel") then return end
    local page1Id = self:GetAttribute("padpage1id")
    local p1src = self:GetFrameRef("page1source")
    if page1Id and p1src and p1src:GetID() ~= page1Id then return end
    for i = 1, self:GetAttribute("overridecount") or 0 do
        local bar = self:GetFrameRef("overridebar" .. i)
        if bar and bar ~= skip and bar:IsShown() then return end
    end
    local prio = self:GetAttribute("padpriority") == true
    for i = 1, self:GetAttribute("padcount") or 0 do
        self:SetBindingClick(prio, self:GetAttribute("padkey" .. i), self:GetAttribute("padbutton" .. i), "Keybind")
    end
]]

local PAD_STATE_COMBAT = [[
    if newstate ~= "combat" then return end
    local main = self:GetFrameRef("mainheader")
    if main and main:GetAttribute("blockedbynonsecure") then
        local blocked = false
        for i = 1, main:GetAttribute("blockercount") or 0 do
            local frame = main:GetFrameRef("blocker" .. i)
            if frame and frame:IsShown() then blocked = true; break end
        end
        if not blocked then
            local native = main:GetFrameRef("native")
            if native and native:IsShown() then
                main:SetAttribute("blockedbynonsecure", false)
                main:SetAttribute("enabled", true)
                if self:GetAttribute("padresume") then
                    self:SetAttribute("padresume", false)
                    self:SetAttribute("padenabled", true)
                end
                main:Show()
            end
        end
    end
    if self:GetAttribute("padenabled") then
        self:RunAttribute("applypad")
    end
]]

local OVERRIDE_WRAP_SHOW = [[
    if control:GetAttribute("padenabled") then control:ClearBindings() end
]]

local OVERRIDE_WRAP_HIDE_TARGET = [[
    if not control:GetAttribute("padenabled") then return end
    if PlayerInCombat() then
        control:RunAttribute("applypad", self)
    else
        control:ClearBindings()
        control:CallMethod("OnOverrideBarHidden", false)
    end
]]

local OVERRIDE_WRAP_HIDE_SHORTCUTS = [[
    if not control:GetAttribute("padenabled") then return end
    if PlayerInCombat() then
        control:RunAttribute("applypad", self)
    else
        control:ClearBindings()
        control:CallMethod("OnOverrideBarHidden", true)
    end
]]

local OVERRIDE_CHILD_SHOW = [[
    local pad = self:GetFrameRef("padheader")
    if pad and pad:GetAttribute("padenabled") then pad:ClearBindings() end
]]

local OVERRIDE_CHILD_HIDE = [[
    local pad = self:GetFrameRef("padheader")
    if not pad or not pad:GetAttribute("padenabled") then return end
    if PlayerInCombat() then
        pad:RunAttribute("applypad", self:GetFrameRef("ownerbar"))
    else
        pad:ClearBindings()
        pad:CallMethod("OnOverrideBarHidden", self:GetAttribute("isshortcuts") == true)
    end
]]

local SUPPRESS_MOUSE = [[
    local restore = self:GetAttribute("mouserestore")
    for i = 1, self:GetAttribute("mousecount") do
        if not self:GetAttribute("mouseblocked" .. i) then
            local frame = self:GetFrameRef("mouse" .. i)
            if restore then
                if mouseFrames[frame] then
                    frame:EnableMouse(true)
                    mouseFrames[frame] = nil
                end
            elseif frame:IsMouseEnabled() then
                mouseFrames[frame] = true
                frame:EnableMouse(false)
            end
        end
    end
    self:SetAttribute("mousecomplete", true)
]]

local RESUME = [[
    if control:GetAttribute("enabled") and control:GetFrameRef("native"):IsShown() then
        for i = 1, control:GetAttribute("blockercount") or 0 do
            if control:GetFrameRef("blocker" .. i):IsShown() then return end
        end
        control:Show()
    end
]]

-- ---------------------------------------------------------------------------------------------
-- Slot-to-button mapping & pad availability
-- ---------------------------------------------------------------------------------------------

local function TraceClick(self, _, down)
    if not Addon.traceClicks then return end
    local kind, action = self:GetAttribute("type"), self:GetAttribute("action")
    local info, id
    if type(action) == "number" then
        local ok, first, second = pcall(GetActionInfo, action)
        if ok then info, id = first, second end
    end
    Addon:Print(string.format("click %s %s: type=%s action=%s is=%s %s macrotext=%s", tostring(self:GetName()),
        down and "down" or "up", tostring(kind), tostring(action), tostring(info), tostring(id),
        tostring(self:GetAttribute("macrotext") or "-")))
end

local function RowIndex(offset)
    if offset <= 4 then return Addon.Layout.RowStart(false) + offset - 1 end
    return Addon.Layout.RowStart(true) + offset - 5
end

local function SlotAction(i)
    if i <= 8 then return 1, RowIndex(i) end
    if i <= 10 then return 0, i - 8 end
    if i <= 12 then return 5, i end
    if i >= 13 and i <= 20 then return 2, RowIndex(i - 12) end
    if i >= 21 and i <= 24 then return 4, Addon.Layout.RowStart(false) + i - 21 end
    if i >= 25 and i <= 32 then return 3, RowIndex(i - 24) end
    if i >= 33 and i <= 36 then return 4, Addon.Layout.RowStart(true) + i - 33 end
end
Input.SlotAction = SlotAction

function Input.PadSlot(group, native)
    for i = 1, 36 do
        local slotGroup, slotNative = SlotAction(i)
        if slotGroup == group and slotNative == native then return i end
    end
end

local function PadFree()
    local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    if not manager or not manager.IsOnlyCoreBindingSetActive then return true end
    local ok, core = pcall(manager.IsOnlyCoreBindingSetActive, manager)
    return not ok or core == true
end
Input.PadFree = PadFree

local function Page1Slot1ID()
    local util = GamepadActionBarBindingUtil
    if util and util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID then
        local ok, id = pcall(util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID, 1, 1)
        if ok and type(id) == "number" and id > 0 then return id end
    end
    local native = GamepadMainActionBarFrame
    local unit = native and native.PageUnit
    local top = unit and unit.actionBars and unit.actionBars.topBar
    local btn = top and top.actionButtons and top.actionButtons[1]
    if unit and type(unit.GetCurrentPage) == "function" and btn and btn.GetID then
        local okPage, page = pcall(unit.GetCurrentPage, unit)
        if okPage and page == 1 then
            local okId, id = pcall(btn.GetID, btn)
            if okId and type(id) == "number" and id > 0 then return id end
        end
    end
end

local SHORTCUTS_GRACE = 0.2

function Input:CurrentPage()
    local native = GamepadMainActionBarFrame
    local unit = native and native.PageUnit
    if unit and type(unit.GetCurrentPage) == "function" then
        local ok, page = pcall(unit.GetCurrentPage, unit)
        if ok and type(page) == "number" then return page end
    end
    return 1
end

function Input:OverrideBarShown()
    for _, bar in ipairs(self.overrideBars or {}) do
        local ok, shown = pcall(bar.IsShown, bar)
        if ok and shown == true then return true end
    end
    if GamepadMode then
        if type(GamepadMode.IsHUDBindingModifierDown) == "function" then
            local ok, down = pcall(GamepadMode.IsHUDBindingModifierDown)
            if ok and down == true then return true end
        end
        if type(GamepadMode.IsTargetingModifierDown) == "function" then
            local ok, down = pcall(GamepadMode.IsTargetingModifierDown)
            if ok and down == true then return true end
        end
    end
    return false
end

function Input:InShortcutsGrace()
    return self.shortcutsGraceUntil ~= nil and GetTime() < self.shortcutsGraceUntil
end

function Input:ExecBindings(frame, code)
    if not frame then return end
    self.applyingBindings = true
    local ok, err = pcall(frame.Execute, frame, code)
    self.applyingBindings = nil
    if not ok then error(err, 0) end
end

function Input:SetHeaderShown(shown)
    if not self.header then return end
    self.applyingBindings = true
    local ok, err = pcall(shown and self.header.Show or self.header.Hide, self.header)
    self.applyingBindings = nil
    if not ok then error(err, 0) end
end

-- Single point of teardown for padHeader (used across off, blocked, binding-mode, and error paths).
function Input:DisablePadHeader(forceClear)
    if not self.padHeader then return end
    self.padHeader:SetAttribute("padenabled", false)
    if forceClear or self.padApplied then
        self:ExecBindings(self.padHeader, "self:ClearBindings()")
    end
    self.padApplied = false
    self.padBound = false
end

function Input:OnOverrideBarHidden(isShortcuts)
    self.padApplied = false
    self.padPending = true
    if isShortcuts then
        local untilAt = GetTime() + SHORTCUTS_GRACE
        if not self.shortcutsGraceUntil or untilAt > self.shortcutsGraceUntil then
            self.shortcutsGraceUntil = untilAt
        end
        if not self.shortcutsGraceTimer and C_Timer and C_Timer.After then
            local function checkGrace()
                self.shortcutsGraceTimer = nil
                if self.shortcutsGraceUntil then
                    local rem = self.shortcutsGraceUntil - GetTime()
                    if rem > 0.005 then
                        self.shortcutsGraceTimer = true
                        C_Timer.After(rem + 0.02, checkGrace)
                        return
                    end
                end
                Addon:QueueRefresh(true)
            end
            self.shortcutsGraceTimer = true
            C_Timer.After(SHORTCUTS_GRACE + 0.02, checkGrace)
        end
    end
    Addon:QueueRefresh(true)
end

function Input:PadWanted()
    return Addon.db.padKeyboard == true and self.padButtons ~= nil and PadFree()
end

-- ---------------------------------------------------------------------------------------------
-- Native mouse suppression, tooltips, blockers & error recovery
-- ---------------------------------------------------------------------------------------------

function Input:SyncNativeMouse(restore)
    local header = self.header
    if not header or (self.disabled and not restore) or InCombatLockdown() then return end
    local want = restore and true or false
    if self.mouseRestored == want then return end
    Addon:Trace("Input:SyncNativeMouse " .. tostring(want))
    local ok, err = pcall(function()
        if not want then
            if self.nativeMouseRoot:IsForbidden() then error("Native mouse root is forbidden") end
            local frames = { self.nativeMouseRoot }
            local i = 1
            while i <= #frames do
                local frame = frames[i]
                if not frame:IsForbidden() then
                    for _, child in ipairs({ frame:GetChildren() }) do
                        if not child:IsForbidden() then frames[#frames + 1] = child end
                    end
                end
                i = i + 1
            end
            self.mouseFrames = frames
            for index, frame in ipairs(frames) do
                if not frame:IsForbidden() then header:SetFrameRef("mouse" .. index, frame) end
            end
            header:SetAttribute("mousecount", #frames)
        end
        local blocked = 0
        for index, frame in ipairs(self.mouseFrames or {}) do
            local forbidden = frame:IsForbidden()
            header:SetAttribute("mouseblocked" .. index, forbidden)
            if forbidden then blocked = blocked + 1 end
        end
        header:SetAttribute("mousecomplete", nil)
        header:SetAttribute("mouserestore", want)
        header:Execute(SUPPRESS_MOUSE)
        if header:GetAttribute("mousecomplete") ~= true then
            error("Native mouse snippet did not complete; see the client's Lua error report")
        end
        if want and blocked > 0 then
            error("Native mouse restoration skipped " .. blocked .. " forbidden frames")
        end
    end)
    if ok then
        self.mouseRestored = want
        self.mouseRestoreError = nil
    else
        self.mouseRestored = nil
        if restore then
            err = tostring(err)
            if self.mouseRestoreError ~= err then
                Addon:Print("Native mouse restoration failed: " .. err .. ". Reload the UI if controls remain blocked.")
            end
            self.mouseRestoreError = err
        else
            self:Disable(err)
        end
    end
end

function Input:IsEnabled()
    return not self.disabled and self.header and self.header:GetAttribute("enabled")
end

function Input:RefreshTooltip()
    local button, slot = self.tooltipButton, self.tooltipSlot
    if not button or GameTooltip:GetOwner() ~= button then return end
    local source = slot.source
    if not source then GameTooltip:Hide(); return end
    local action = source:GetID()
    if slot.keyboardSlot and Util.IsReadableNumber(source.action) then
        action = source.action
    end
    local spellID = source.GetSingleSpellID and source:GetSingleSpellID()
    local bar = source.parentActionBar
    if bar and bar.faceLeftButton == source then spellID = bar.rangedSpellID or spellID end
    if Util.IsReadableNumber(spellID) and spellID > 0 then
        GameTooltip:SetSpellByID(spellID)
    elseif source.isGamepadPossessBarButton and Util.IsReadableNumber(action) and action > 0 then
        GameTooltip:SetPetAction(action)
    elseif Util.IsReadableNumber(action) and action > 0 then
        if not GameTooltip:SetAction(action) then GameTooltip:Hide() end
    elseif source.GetAttribute and (source:GetAttribute("type") == "target" or source:GetAttribute("type1") == "target") then
        local unit = source:GetAttribute("unit")
        if Util.IsReadableString(unit) and unit ~= "" and type(UnitExists) == "function" and UnitExists(unit) then
            GameTooltip:SetUnit(unit)
        else
            GameTooltip:Hide()
        end
    else
        GameTooltip:Hide()
    end
end

function Input:IsBlocked()
    if self.disabled then return false end
    for frame in pairs(self.blockers or {}) do
        if frame:IsShown() then
            self.blockedBy = frame:GetName() or "unnamed"
            return true
        end
    end
    if not InCombatLockdown() and SettingsPanel and SettingsPanel:IsShown() then
        self.blockedBy = "SettingsPanel"
        return true
    end
    self.blockedBy = nil
    return false
end

function Input:Disable(err)
    if self.disabled then return end
    self.disabled = true
    self.lastError = tostring(err or "unknown error")
    self.state = "error"
    Addon:Print("Mouse/keyboard layer disabled: " .. self.lastError)
    self:RestoreAfterError()
end

function Input:RestoreAfterError()
    if not self.header or InCombatLockdown() then return end
    local ok, err = pcall(function()
        self:DisablePadHeader(true)
        if self.header:GetAttribute("enabled") then self.header:SetAttribute("enabled", false) end
        if self.header:IsShown() then self:SetHeaderShown(false) end
    end)
    if not ok then
        err = tostring(err)
        if self.cleanupError ~= err then Addon:Print("Input cleanup failed: " .. err) end
        self.cleanupError = err
    else
        self.cleanupError = nil
    end
    self:SyncNativeMouse(true)
end

local function SetRef(header, label, frame)
    if frame then pcall(header.SetFrameRef, header, label, frame) end
end

function Input:SetKeyboardPages()
    local header = self.header
    if not header or InCombatLockdown() then return false end
    local complete = true
    for i = 13, 36 do
        local slot = Addon.Display.slots[i]
        local template = slot and slot.template
        local action, id = template and template.action, template and template:GetID()
        local page
        if Util.IsReadableNumber(action) and type(id) == "number" and id > 0
            and (action - id) % 12 == 0 and action - id >= 12 then
            page = (action - id) / 12 + 1
        end
        if page then
            if header:GetAttribute("kbdpage" .. i) ~= page then header:SetAttribute("kbdpage" .. i, page) end
        else
            complete = false
        end
    end
    self.pagesSet = complete
    self.flyoutsDirty = true
    self:SyncKeyboardFlyouts()
    return complete
end

-- ---------------------------------------------------------------------------------------------
-- Header & button creation
-- ---------------------------------------------------------------------------------------------

function Input:Create(native, unit, bars)
    local header = CreateFrame("Frame", "ClassicConsoleGamepadUIInput", UIParent, "SecureHandlerShowHideTemplate")
    header:SetFrameStrata(Addon.Display.root:GetFrameStrata())
    header:SetFrameLevel(Addon.Display.root:GetFrameLevel() + 5)
    header:Hide()
    self.header, self.buttons, self.blockers = header, {}, {}
    self.nativeMouseRoot = native
    self.mouseRestored = true
    header:SetAttribute("mousecount", 0)
    header:SetFrameRef("native", native)
    header:SetAttribute("_onshow", HEADER_SHOW)
    header:SetAttribute("_onhide", HEADER_HIDE)
    header:SetAttribute("activelevel", self.activeBarFrameLevel)
    header:SetAttribute("pickbar", PICK_BAR)
    header:HookScript("OnHide", function()
        self.padApplied = false
        self.padPending = true
    end)

    local padHeader = CreateFrame("Frame", "ClassicConsoleGamepadUIPadInput", UIParent, "SecureHandlerStateTemplate")
    padHeader:SetSize(1, 1)
    padHeader:SetPoint("CENTER")
    padHeader:EnableMouse(false)
    padHeader:SetAttribute("padenabled", false)
    padHeader:SetAttribute("padpriority", self.padPriority == true)
    padHeader:SetAttribute("padcount", 0)
    padHeader:SetAttribute("applypad", APPLY_PAD)
    padHeader:SetAttribute("_onstate-combat", PAD_STATE_COMBAT)
    padHeader.OnOverrideBarHidden = function(_, isShortcuts) self:OnOverrideBarHidden(isShortcuts) end
    SetRef(padHeader, "mainheader", header)
    SetRef(header, "padheader", padHeader)
    local topButtons = unit and unit.actionBars and unit.actionBars.topBar and unit.actionBars.topBar.actionButtons
    if topButtons and topButtons[1] then SetRef(padHeader, "page1source", topButtons[1]) end
    if Addon.Wheels and Addon.Wheels.layer then SetRef(padHeader, "wheellayer", Addon.Wheels.layer) end
    if type(RegisterStateDriver) == "function" then
        pcall(RegisterStateDriver, padHeader, "combat", "[combat] combat; peace")
    end
    self.padHeader = padHeader

    self.overrideBars, self.overrideWatchers, self.overrideModes = {}, {}, {}
    local overrideCount = 0
    for _, key in ipairs({ "FriendlyTargetingActionBar", "HostileTargetingActionBar", "ShortcutsActionBar" }) do
        local bar = unit[key]
        if bar then
            overrideCount = overrideCount + 1
            local isShortcuts = key == "ShortcutsActionBar"
            self.overrideBars[overrideCount] = bar
            SetRef(padHeader, "overridebar" .. overrideCount, bar)
            local hideSnippet = isShortcuts and OVERRIDE_WRAP_HIDE_SHORTCUTS or OVERRIDE_WRAP_HIDE_TARGET
            local okShow = pcall(SecureHandlerWrapScript, bar, "OnShow", padHeader, OVERRIDE_WRAP_SHOW)
            local okHide = okShow and pcall(SecureHandlerWrapScript, bar, "OnHide", padHeader, hideSnippet)
            if okShow and okHide then
                self.overrideModes[key] = "wrap"
            else
                if okShow then pcall(SecureHandlerUnwrapScript, bar, "OnShow") end
                local watcher = CreateFrame("Frame", nil, bar, "SecureHandlerShowHideTemplate")
                watcher:SetSize(1, 1)
                watcher:SetPoint("CENTER")
                watcher:EnableMouse(false)
                SetRef(watcher, "padheader", padHeader)
                SetRef(watcher, "ownerbar", bar)
                watcher:SetAttribute("isshortcuts", isShortcuts)
                watcher:SetAttribute("_onshow", OVERRIDE_CHILD_SHOW)
                watcher:SetAttribute("_onhide", OVERRIDE_CHILD_HIDE)
                self.overrideWatchers[overrideCount] = watcher
                self.overrideModes[key] = "child"
            end
        end
    end
    padHeader:SetAttribute("overridecount", overrideCount)
    local page1Id = Page1Slot1ID()
    if page1Id then
        header:SetAttribute("padpage1id", page1Id)
        padHeader:SetAttribute("padpage1id", page1Id)
    end
    header:HookScript("OnAttributeChanged", function(_, attr, value)
        if attr == "kbdflyout" and value then self:ToggleKbdFlyout(value) end
    end)
    pcall(SecureHandlerWrapScript, native, "OnHide", header, [[control:SetAttribute("enabled", false); control:Hide()]])

    for i, key in ipairs({ "topBar", "leftBar", "rightBar", "bottomBar", "possessBar", "stanceBar",
        "FriendlyTargetingActionBar", "HostileTargetingActionBar", "ShortcutsActionBar" }) do
        local bar = i <= 6 and unit.actionBars[key] or unit[key]
        if bar then
            SetRef(header, "bar" .. i, bar)
            for j, source in ipairs(bar.actionButtons) do
                SetRef(header, "source" .. i .. "-" .. j, source)
                local pageSlot = source.GetGamepadPageUnitSlotID and source:GetGamepadPageUnitSlotID()
                local reserved = pageSlot and GamepadActionBarBindingUtil.IsReservedPageUnitSlotID(pageSlot)
                header:SetAttribute("delegate" .. i .. "-" .. j, i >= 7 or reserved or false)
            end
        end
    end
    for i, anchor in ipairs({ unit.TopCenteredAnchor, unit.LeftCenteredAnchor, unit.RightCenteredAnchor, unit.BottomCenteredAnchor }) do
        SetRef(header, "anchor" .. i, anchor)
    end
    SetRef(header, "class1", unit.LeftClassAction)
    SetRef(header, "class2", unit.RightClassAction)
    for position = 9, 12 do
        SetRef(header, "kbd" .. position, MainActionBar and MainActionBar.actionButtons[position])
    end
    for i = 1, 36 do
        local slot = Addon.Display.slots[i]
        if slot and slot.template and (i < 9 or i > 12) then SetRef(header, "kbd" .. i, slot.template) end
    end

    self.padButtons = {}
    for nativeIdx = 1, 8 do
        local button = CreateFrame("Button", "ClassicConsoleGamepadUIPadButton" .. nativeIdx, header, "SecureActionButtonTemplate")
        button:SetID(0)
        button:SetAttribute("group", 6)
        button:SetAttribute("index", nativeIdx)
        button:SetAttribute("checkselfcast", true)
        button:SetAttribute("checkfocuscast", true)
        button:RegisterForClicks("AnyDown", "AnyUp")
        SecureHandlerWrapScript(button, "OnClick", header, PRE_CLICK)
        button:HookScript("PostClick", TraceClick)
        SecureHandlerWrapScript(button, "OnHide", header, [[owners[self] = nil; self:SetAttribute("cgppressed", nil)]])
        button:SetScript("OnAttributeChanged", function(_, attr)
            if attr == "cgppressed" then Addon:QueueRefresh() end
        end)
        self.padButtons[nativeIdx] = button
    end
    header:Execute(SETUP)
    self:SetKeyboardPages()

    for i, slot in ipairs(Addon.Display.slots) do
        local group, index = SlotAction(i)
        if group then
            local button = CreateFrame("Button", "ClassicConsoleGamepadUIInputButton" .. i, header, "SecureActionButtonTemplate")
            button:SetID(0)
            button:SetAttribute("group", group)
            button:SetAttribute("index", index)
            button:SetAttribute("checkselfcast", true)
            button:SetAttribute("checkfocuscast", true)
            button:SetAttribute("checkmouseovercast", true)
            button:RegisterForClicks("AnyDown", "AnyUp")
            button:RegisterForDrag("LeftButton")
            button:SetScript("PreClick", function(btnSelf, btn, down)
                if InCombatLockdown() or btn ~= "LeftButton" or not GetCursorInfo() then return end
                if not down then Addon.Display:ReceiveSlot(slot) end
                btnSelf:SetAttribute("cgpplaced", true)
            end)
            SecureHandlerWrapScript(button, "OnClick", header, PRE_CLICK)
            button:HookScript("PostClick", TraceClick)
            button:SetScript("OnDragStart", function() Addon.Display:PickupSlot(slot) end)
            SecureHandlerWrapScript(button, "OnDragStart", header, [[owners[self] = nil; self:SetAttribute("type", nil); self:SetAttribute("cgppressed", nil)]])
            SecureHandlerWrapScript(button, "OnHide", header, [[owners[self] = nil; self:SetAttribute("cgppressed", nil)]])
            button:SetScript("OnReceiveDrag", function() Addon.Display:ReceiveSlot(slot) end)
            button:SetScript("OnAttributeChanged", function(_, attr, value)
                if attr == "cgppressed" then
                    slot.Pushed:SetShown(value == true)
                    if slot.source and Addon.QueueSlotUpdate then
                        Addon:QueueSlotUpdate(slot.source)
                    else
                        Addon:QueueRefresh()
                    end
                end
            end)
            slot.inputButton = button
            button:SetScript("OnEnter", function()
                self.tooltipButton, self.tooltipSlot = button, slot
                GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
                self:RefreshTooltip()
            end)
            button:SetScript("OnLeave", function()
                if GameTooltip:GetOwner() == button then GameTooltip:Hide() end
                self.tooltipButton, self.tooltipSlot = nil, nil
            end)
            slot.Key = slot.Labels:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
            slot.Key:SetPoint("BOTTOMLEFT", 5, 5)
            slot.Key:SetPoint("BOTTOMRIGHT", -5, 5)
            slot.Key:SetJustifyH("LEFT")
            slot.Key:SetWordWrap(false)
            slot:EnableMouse(false)
            self.buttons[i] = button
        end
    end
    self:ObserveBlockers(bars, unit)
end

function Input:ObserveBlockers(bars, unit)
    local function Add(frame)
        if not frame or frame == SpellFlyout then return end
        self:HookFlyoutPosition(frame)
        if self.blockers[frame] then return end
        local ok, protected = pcall(function() return frame:IsProtected() end)
        if not ok or not protected then return end
        if not pcall(SecureHandlerWrapScript, frame, "OnShow", self.header, "control:Hide()") then return end
        pcall(SecureHandlerWrapScript, frame, "OnHide", self.header, RESUME)
        self.blockers[frame] = true
        local header = self.header
        local count = (header:GetAttribute("blockercount") or 0) + 1
        header:SetAttribute("blockercount", count)
        SetRef(header, "blocker" .. count, frame)
    end
    Add(GamepadActionBarEditFrame)
    Add(EditModeManagerFrame)
    for _, frame in pairs({ GamepadSpellFlyout, GamepadPetActionFlyout, GamepadPetSpellFlyout }) do Add(frame) end
    for _, bar in ipairs(bars) do
        for _, source in ipairs(bar.actionButtons) do Add(source.popup) end
    end
    Add(unit.LeftClassAction and unit.LeftClassAction.popup)
    Add(unit.RightClassAction and unit.RightClassAction.popup)
end

function Input:SetBindingMode(active)
    self.bindingMode = active and true or nil
    self.dirty = true
    if not active or InCombatLockdown() or not self.header then return end
    for _, button in pairs(self.buttons) do button:SetAttribute("cgppressed", nil) end
    pcall(function()
        self:DisablePadHeader(true)
        self.header:SetAttribute("enabled", false)
        self:ExecBindings(self.header, APPLY_BINDINGS)
    end)
end

-- ---------------------------------------------------------------------------------------------
-- Binding sync, reclaim detection & Refresh
-- ---------------------------------------------------------------------------------------------

local function IsCompactBothSlot(i)
    return (i >= 21 and i <= 24) or (i >= 33 and i <= 36)
end

function Input:UpdateBindings()
    local header, padHeader = self.header, self.padHeader
    local kbdCount, padCount = 0, 0
    local kbdParts, padParts = {}, {}
    self.labelShown = {}
    local padPriority = self.padPriority == true
    padParts[1] = padPriority and "1" or "0"
    if padHeader and self.padButtons then
        padHeader:SetAttribute("padpriority", padPriority)
        for native, button in ipairs(self.padButtons) do
            local key = Addon.ButtonBindings:Key(native) or Addon.ButtonBindings.DEFAULT[native]
            if key and IsBindingForGamePad(key) then
                padCount = padCount + 1
                local name = button:GetName()
                padHeader:SetAttribute("padkey" .. padCount, key)
                padHeader:SetAttribute("padbutton" .. padCount, name)
                padParts[#padParts + 1] = key .. "=" .. name
            end
        end
        padHeader:SetAttribute("padcount", padCount)
    end
    self.padBindingCount = padCount
    for i, button in pairs(self.buttons) do
        local slot = Addon.Display.slots[i]
        slot.Key:SetText("")
        local shown = slot:IsShown()
        self.labelShown[i] = shown
        if shown or (Addon.Layout.compact and IsCompactBothSlot(i)) then
            local label
            pcall(function()
                local action = slot.bindingAction
                if not action then return end
                local context = C_KeyBindings.GetBindingContextForAction(action)
                for _, key in ipairs({ GetBindingKey(action, nil, context) }) do
                    if not IsBindingForGamePad(key) then
                        kbdCount = kbdCount + 1
                        local name = button:GetName()
                        header:SetAttribute("key" .. kbdCount, key)
                        header:SetAttribute("button" .. kbdCount, name)
                        kbdParts[#kbdParts + 1] = key .. "=" .. name
                        label = label or Util.ShortKeyLabel(key, true)
                    end
                end
            end)
            if shown then slot.Key:SetText(label or "") end
        end
    end
    header:SetAttribute("bindingcount", kbdCount)
    local kbdSig = table.concat(kbdParts, ";")
    local padSig = table.concat(padParts, ";")
    if kbdSig ~= self.lastKbdSig then self.lastKbdSig, self.kbdPending = kbdSig, true end
    if padSig ~= self.lastPadSig then self.lastPadSig, self.padPending = padSig, true end
    self.dirty = false
    self.labelRevision = Addon.Layout.revision
end

local function BindingState(key, expected, isPad)
    local okLive, live = pcall(GetBindingAction, key, true)
    if not okLive then return "ok", nil end
    if live == expected then return "ok", live end
    if isPad and type(live) == "string" and live:sub(1, 19) == "GAMEPADACTIONBUTTON" then
        return "dropped", live
    end
    local okBase, base = pcall(GetBindingAction, key, false)
    if live == "" or live == nil then
        if (okBase and type(base) == "string" and base ~= "")
            or (isPad and Addon.ButtonBindings and Addon.ButtonBindings:Holder(key) ~= nil) then
            return "overridden", ""
        end
        return "dropped", live
    end
    if okBase and live == base then return "dropped", live end
    return "overridden", live
end

local function IsOwnClick(action)
    return type(action) == "string" and action:find("^CLICK ClassicConsoleGamepadUI") ~= nil
end

function Input:ForeignPadOverridden()
    local padHeader, padCount = self.padHeader, self.padBindingCount or 0
    if padHeader and padCount > 0 then
        for i = 1, padCount do
            local key, button = padHeader:GetAttribute("padkey" .. i), padHeader:GetAttribute("padbutton" .. i)
            if key and button then
                local state, live = BindingState(key, "CLICK " .. button .. ":Keybind", true)
                if state == "overridden" and not IsOwnClick(live) then return true, key, live end
            end
        end
    end
    for _, key in ipairs(FOREIGN_EXTRA_KEYS) do
        local okLive, live = pcall(GetBindingAction, key, true)
        if okLive and type(live) == "string" and live:sub(1, 6) == "CLICK " and not IsOwnClick(live) then
            return true, key, live
        end
    end
    return false
end

function Input:VerifyPadPriority()
    if self.padPriority or not self.padApplied or InCombatLockdown() then return end
    local padHeader, padCount = self.padHeader, self.padBindingCount or 0
    if not padHeader or padCount == 0 then return end
    local anyDropped = false
    for i = 1, padCount do
        local key, button = padHeader:GetAttribute("padkey" .. i), padHeader:GetAttribute("padbutton" .. i)
        if key and button then
            local state = BindingState(key, "CLICK " .. button .. ":Keybind", true)
            if state == "ok" or state == "overridden" then return end
            if state == "dropped" then anyDropped = true end
        end
    end
    if not anyDropped then return end
    self.padPriority = true
    Addon:Trace("Input:padPriority fallback")
    padHeader:SetAttribute("padpriority", true)
    self:ExecBindings(padHeader, APPLY_PAD)
end

function Input:KbdBindingsLost()
    local now = GetTime()
    if self.kbdBindingCheck and now - self.kbdBindingCheck < 1 then return false end
    self.kbdBindingCheck = now
    local header = self.header
    if (header:GetAttribute("bindingcount") or 0) == 0 then return false end
    local key, button = header:GetAttribute("key1"), header:GetAttribute("button1")
    return key ~= nil and button ~= nil and BindingState(key, "CLICK " .. button .. ":Keybind", false) == "dropped"
end

local function OwnPadOverlayActive()
    if Addon.Wheels and Addon.Wheels.open then return true end
    if Input.kbdFlyout and Input.kbdFlyout:IsShown() then return true end
    if Addon.Keyboard and Addon.Keyboard.pad and Addon.Keyboard.pad:IsShown() then return true end
    if Addon.ItemDelete and Addon.ItemDelete.header and Addon.ItemDelete.header:IsShown() then return true end
    return false
end

function Input:PadBindingsLost()
    local now = GetTime()
    if self.padBindingCheck and now - self.padBindingCheck < 1 then return false end
    self.padBindingCheck = now
    if not self.padApplied or OwnPadOverlayActive() then return false end
    local padHeader, padCount = self.padHeader, self.padBindingCount or 0
    if not padHeader or padCount == 0 then return false end
    local padDropped, padOverridden = false, false
    for i = 1, padCount do
        local key, button = padHeader:GetAttribute("padkey" .. i), padHeader:GetAttribute("padbutton" .. i)
        if key and button then
            local state = BindingState(key, "CLICK " .. button .. ":Keybind", true)
            if state == "overridden" then padOverridden = true
            elseif state == "dropped" then padDropped = true end
        end
    end
    if padOverridden and (self.padPriority or not padDropped) then return false end
    return padDropped
end

function Input:RegisterWheelLayer(layer)
    if self.padHeader and layer and not InCombatLockdown() then
        SetRef(self.padHeader, "wheellayer", layer)
    end
end

-- Single source of truth for whether Display should paint keyboard bars 1-3 on page 1.
function Input:ShowsKeyboardBar(page)
    if Addon.db.padKeyboard ~= true or page ~= 1 then return false end
    if self.disabled or not self.padButtons then return false end
    if not InCombatLockdown() and PadFree() and not self:OverrideBarShown()
        and not self:InShortcutsGrace() and not OwnPadOverlayActive()
        and not self.padApplied and self:ForeignPadOverridden() then
        return false
    end
    return true
end

function Input:SyncPadBindings()
    local padHeader = self.padHeader
    if not padHeader or InCombatLockdown() then return end
    local padWanted = Addon.db.padKeyboard == true and self.padButtons ~= nil
    if padHeader:GetAttribute("padenabled") ~= padWanted then
        padHeader:SetAttribute("padenabled", padWanted)
    end
    local padActive = padWanted and self:CurrentPage() == 1 and PadFree()
        and not self:OverrideBarShown() and not self:InShortcutsGrace()
        and not self:ForeignPadOverridden()
    self.padBound = padActive
    if not padActive then
        if self.padApplied or self.padPending then
            self:ExecBindings(padHeader, "self:ClearBindings()")
            self.padApplied = false
        end
        self.padPending = nil
        return
    end
    if OwnPadOverlayActive() then
        if self.padApplied then
            self:ExecBindings(padHeader, "self:ClearBindings()")
            self.padApplied = false
        end
        return
    end
    if not self.padApplied or self.padPending then
        self:ExecBindings(padHeader, APPLY_PAD)
        self.padApplied = true
        self.padPending = nil
        self:VerifyPadPriority()
    elseif self:PadBindingsLost() then
        Addon:Trace("Input:PadBindingsLost")
        self.rebound = (self.rebound or 0) + 1
        self:ExecBindings(padHeader, APPLY_PAD)
        self:VerifyPadPriority()
    end
end

function Input:SlotsChanged()
    if not self.labelShown then return true end
    for i in pairs(self.buttons) do
        if self.labelShown[i] ~= Addon.Display.slots[i]:IsShown() then return true end
    end
    return false
end

local function SetNonSecureBlock(header, padHeader, blocked, padResume)
    if header:GetAttribute("blockedbynonsecure") ~= blocked then
        header:SetAttribute("blockedbynonsecure", blocked)
    end
    if padHeader and padHeader:GetAttribute("padresume") ~= padResume then
        padHeader:SetAttribute("padresume", padResume)
    end
end

function Input:Refresh(wanted, native, unit, bars)
    if self.disabled then self:RestoreAfterError(); return false end
    if InCombatLockdown() then self.combatTouched = true; return self:IsEnabled() end
    if self.combatTouched then self.combatTouched = nil; self.padPending = true end
    self:RestorePendingFlyoutButtons()
    if not self.header then
        if not wanted then return false end
        self:Create(native, unit, bars)
    end
    local header = self.header
    if not self.pagesSet then self:SetKeyboardPages()
    elseif self.flyoutsDirty then self:SyncKeyboardFlyouts() end
    if not wanted then
        self:HideKbdFlyout()
        if header:IsShown() then Addon:Trace("Input off") end
        SetNonSecureBlock(header, self.padHeader, false, false)
        self:SyncNativeMouse(true)
        self:DisablePadHeader(false)
        header:SetAttribute("enabled", false)
        self:SetHeaderShown(false)
        self.state = "off"
        return false
    end
    local padKeyboard = Addon.db.padKeyboard == true
    if header:GetAttribute("padkeyboard") ~= padKeyboard then header:SetAttribute("padkeyboard", padKeyboard) end
    if not header:GetAttribute("padpage1id") then
        local page1Id = Page1Slot1ID()
        if page1Id then
            header:SetAttribute("padpage1id", page1Id)
            if self.padHeader then self.padHeader:SetAttribute("padpage1id", page1Id) end
        end
    end
    local attackStart = Addon.db.attackStart == true
    if header:GetAttribute("attackstart") ~= attackStart then header:SetAttribute("attackstart", attackStart) end
    if self.padRevision ~= Addon.Layout.revision then
        for group = 1, 4 do
            for nativeIdx = 1, 8 do
                header:SetAttribute("padslot" .. group .. "-" .. nativeIdx, Input.PadSlot(group, nativeIdx))
            end
        end
        self.padRevision = Addon.Layout.revision
    end
    local bindingsDirty = self.dirty
    if bindingsDirty or self.labelRevision ~= Addon.Layout.revision or self:SlotsChanged() then
        self:UpdateBindings()
    end
    if self.bindingMode then
        SetNonSecureBlock(header, self.padHeader, false, false)
        self:DisablePadHeader(true)
        header:SetAttribute("enabled", false)
        self:ExecBindings(header, APPLY_BINDINGS)
        self.state = "binding"
        return false
    end
    local geometryChanged = self.layoutRevision ~= Addon.Layout.revision
    if bindingsDirty or geometryChanged then self:ObserveBlockers(bars, unit) end
    if self:IsBlocked() then
        local nonSecure = self.blockedBy == "SettingsPanel" and self.layoutRevision == Addon.Layout.revision
        SetNonSecureBlock(header, self.padHeader, nonSecure, nonSecure and Addon.db.padKeyboard == true and self.padButtons ~= nil)
        self:DisablePadHeader(false)
        header:SetAttribute("enabled", false)
        self:SetHeaderShown(false)
        self.state = "blocked"
        return false
    end
    SetNonSecureBlock(header, self.padHeader, false, false)
    if geometryChanged then
        header:SetAttribute("compact", Addon.Layout.compact)
        for i, button in pairs(self.buttons) do
            local slot = Addon.Display.slots[i]
            if not Addon.Layout:Place(button, slot) then
                self:DisablePadHeader(false)
                header:SetAttribute("enabled", false)
                self:SetHeaderShown(false)
                self.state = "blocked"
                return false
            end
            local _, index = SlotAction(i)
            if index then button:SetAttribute("index", index) end
            local shown = slot:IsShown()
            local hiddenBind = not shown and Addon.Layout.compact and IsCompactBothSlot(i)
            button:EnableMouse(shown)
            button:SetShown(shown or hiddenBind)
        end
        self.layoutRevision = Addon.Layout.revision
    end
    if self.layoutRevision == Addon.Layout.revision then
        for i, button in pairs(self.buttons) do
            local slot = Addon.Display.slots[i]
            if slot then
                local shown = slot:IsShown()
                local hiddenBind = not shown and Addon.Layout.compact and IsCompactBothSlot(i)
                local wantShown = shown or hiddenBind
                if button:IsShown() ~= wantShown then button:SetShown(wantShown) end
                if button:IsMouseEnabled() ~= shown then button:EnableMouse(shown) end
                if not shown then slot.Key:SetText("") end
            end
        end
    end
    if not header:GetAttribute("enabled") then header:SetAttribute("enabled", true) end
    if not header:IsShown() then
        Addon:Trace("Input on")
        self.padApplied = false
        self:SetHeaderShown(true)
    elseif self.kbdPending then
        self:ExecBindings(header, APPLY_BINDINGS)
    elseif self:KbdBindingsLost() then
        Addon:Trace("Input:BindingsLost")
        self.rebound = (self.rebound or 0) + 1
        self:ExecBindings(header, APPLY_BINDINGS)
    end
    self.kbdPending = nil
    self:SyncPadBindings()
    self:SyncNativeMouse(false)
    if self.disabled then return false end
    self:RefreshTooltip()
    self.state = "on"
    return true
end
