local _, Addon = ...
-- Hover-to-bind overlay for action, stance, and pet bar slots. Attaches to Addon.Options.
local Options = Addon.Options
if not Options then return end
local Util = Addon.Util

local text = Addon.L

local function CurrentKeys(action, context)
    if not GetBindingKey then return end
    return GetBindingKey(action, nil, context)
end

function Options:EnsureBindCatcher()
    if self.catcher then return end
    local catcher = CreateFrame("Frame", "ClassicConsoleGamepadUIBindCatcher", UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("DIALOG")
    catcher:EnableKeyboard(true)
    catcher:EnableMouse(false)
    catcher:SetScript("OnKeyDown", function(frame, key)
        local handled = self:HandleBindInput(key)
        if not InCombatLockdown() and frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(not handled) end
    end)
    catcher:SetScript("OnGamePadButtonDown", function(frame, key)
        local handled = self:HandleBindInput(key)
        if not InCombatLockdown() and frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(not handled) end
    end)
    catcher:SetScript("OnEvent", function() self:StopBarBind() end)
    catcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    if not InCombatLockdown() and catcher.EnableGamePadButton then pcall(catcher.EnableGamePadButton, catcher, true) end
    local notice = CreateFrame("Frame", nil, catcher)
    notice:SetSize(720, 64)
    notice:EnableMouse(false)
    notice:SetPoint("TOP", UIParent, "TOP", 0, -80)
    notice.text = Addon.Fonts:String(notice, "OVERLAY", "HighlightLarge")
    notice.text:SetPoint("TOP")
    notice.text:SetWidth(700)
    notice.text:SetJustifyH("CENTER")
    self.catcher, self.notice = catcher, notice
    self.watchedButtons = {}
    catcher:Hide()
end

function Options:WatchBindButton(button, resolve)
    if not button or self.watchedButtons[button] then return end
    local ok = pcall(function()
        button:HookScript("OnEnter", function()
            if not self.binding then return end
            local action, slot = resolve(button)
            if action then self:SetBindTarget(button, action, slot) end
        end)
        button:HookScript("OnLeave", function()
            if self.binding and self.binding.button == button then self:SetBindTarget(nil, nil, nil) end
        end)
    end)
    if ok then self.watchedButtons[button] = true end
end

function Options:WatchBindTargets()
    self:EnsureBindCatcher()
    if Addon.Input and Addon.Input.buttons then
        for index, button in pairs(Addon.Input.buttons) do
            self:WatchBindButton(button, function()
                local slot = Addon.Display.slots[index]
                return slot and slot.bindingAction, slot
            end)
        end
    end
    for _, bar in pairs({ StanceBar, PetActionBar }) do
        if bar and bar.actionButtons then
            for _, button in ipairs(bar.actionButtons) do
                self:WatchBindButton(button, function(target) return target.commandName, nil end)
            end
        end
    end
end

function Options:SetBindTarget(button, action, slot)
    local binding = self.binding
    if not binding then return end
    if binding.slot then binding.slot.bindingHighlight = nil end
    if binding.native and binding.native.DisableDrawLayer then
        pcall(binding.native.DisableDrawLayer, binding.native, "HIGHLIGHT")
    end
    binding.button, binding.action, binding.slot = button, action, slot
    binding.native = slot and nil or button
    if slot then slot.bindingHighlight = true end
    if binding.native and binding.native.EnableDrawLayer then
        pcall(binding.native.EnableDrawLayer, binding.native, "HIGHLIGHT")
    end
    self:UpdateBindNotice()
end

function Options:UpdateBindNotice(result)
    if not self.notice then return end
    local binding = self.binding
    local line
    if result then
        line = result
    elseif binding and binding.action then
        local name = GetBindingName and GetBindingName(binding.action) or binding.action
        local key = CurrentKeys(binding.action, Util.BindingContext(binding.action))
        local keyText = key and GetBindingText and GetBindingText(key, 1) or ""
        line = text.bindActive .. "\n" .. name .. (keyText ~= "" and ("  " .. keyText) or "")
    else
        line = text.bindActive .. "\n" .. text.bindNeed
    end
    self.notice.text:SetText(line)
end

function Options:WriteBinding(action, key, clear)
    local context = Util.BindingContext(action)
    if not SetBinding then return false end
    local key1, key2 = CurrentKeys(action, context)
    if clear then
        if key1 then SetBinding(key1, nil, context) end
        if key2 then SetBinding(key2, action, context) end
    else
        if key1 then SetBinding(key1, nil, context) end
        if key2 and key2 ~= key then SetBinding(key2, nil, context) end
        SetBinding(key, nil, context)
        if not SetBinding(key, action, context) then
            if key1 then SetBinding(key1, action, context) end
            if key2 then SetBinding(key2, action, context) end
            return false
        end
        if key2 and key2 ~= key then SetBinding(key2, action, context) end
    end
    Util.SaveBindings()
    Addon.Input.dirty = true
    local slot = self.binding and self.binding.slot
    if slot and slot.Key then
        local shown = clear and key2 or key
        slot.Key:SetText(shown and Util.ShortKeyLabel(shown, true) or "")
    end
    local native = self.binding and self.binding.native
    if native and native.UpdateHotkeys and native.commandName then
        local prefix = native.commandName:match("^(.-)%d+$")
        if prefix then pcall(native.UpdateHotkeys, native, prefix) end
    end
    return true
end

function Options:HandleBindInput(key)
    if not self.binding then return false end
    if InCombatLockdown() or key == "ESCAPE" then self:StopBarBind(); return true end
    local action = self.binding.action
    if not action then
        self:UpdateBindNotice(text.bindNeed)
        return true
    end
    if key == "BACKSPACE" or key == "DELETE" then
        local ok, assigned = pcall(self.WriteBinding, self, action, nil, true)
        self:UpdateBindNotice((ok and assigned) and text.bindCleared or text.bindFail)
        return true
    end
    if Util.IsPadKey(key) then
        self:UpdateBindNotice(text.bindPadBlocked or text.bindFail)
        return true
    end
    local chord = Util.CaptureChord(key)
    if not chord then return true end
    local ok, assigned = pcall(self.WriteBinding, self, action, chord, false)
    self:UpdateBindNotice((ok and assigned) and text.bindOk or text.bindFail)
    return true
end

function Options:StartBarBind()
    if self.binding then return end
    Addon:Trace("Options:StartBarBind")
    self:WatchBindTargets()
    if self.catcher and not InCombatLockdown() and self.catcher.EnableGamePadButton then
        pcall(self.catcher.EnableGamePadButton, self.catcher, true)
    end
    self.binding = {}
    Addon.Input:SetBindingMode(true)
    Addon:QueueRefresh(true)
    self.catcher:Show()
    self:UpdateBindNotice()
end

function Options:StopBarBind()
    if not self.binding then return end
    Addon:Trace("Options:StopBarBind")
    self:SetBindTarget(nil, nil, nil)
    self.binding = nil
    if self.catcher then self.catcher:Hide() end
    Addon.Input:SetBindingMode(false)
    Addon:QueueRefresh(true)
end

function Options:BindFromBars()
    if not self:OutsideCombat() then return end
    Addon.SettingsWindow:Hide()
    if SettingsPanel:IsShown() then
        self.pendingBind = true
        Addon:Print(text.bindPending)
        return
    end
    self:StartBarBind()
end

function Options:ObserveSettingsPanel()
    SettingsPanel:HookScript("OnHide", function()
        if not self.pendingBind then return end
        self.pendingBind = nil
        C_Timer.After(0, function()
            if self:OutsideCombat() then self:StartBarBind() end
        end)
    end)
end
