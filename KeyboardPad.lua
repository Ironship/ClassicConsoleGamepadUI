local _, Addon = ...
-- Secure gamepad override-binding bridge for the on-screen keyboard:
-- binds D-pad/face/shoulder/trigger inputs while the keyboard is shown in Gamepad Mode (out of combat),
-- delegates X directly to Blizzard's native chat send button when safe, and navigates keys on screen.
local Keyboard = Addon.Keyboard
if not Keyboard then return end

local Trace = Keyboard._trace
local FindEditBox = Keyboard._findEditBox
local EditBox = Keyboard._editBox

local SEND_KEY = GAMEPAD_FACE_LEFT or "PAD3"
local NATIVE_SEND = "InputFunctionBindingButton_" .. (GAMEPAD_FACE_BOTTOM or "PAD1")
local REBIND_GAP = 0.1

local PAD_TOKENS = {
    [GAMEPAD_DPAD_TOP or "PADDUP"] = "up", [GAMEPAD_DPAD_BOTTOM or "PADDDOWN"] = "down",
    [GAMEPAD_DPAD_LEFT or "PADDLEFT"] = "left", [GAMEPAD_DPAD_RIGHT or "PADDRIGHT"] = "right",
    [GAMEPAD_FACE_BOTTOM or "PAD1"] = "a", [GAMEPAD_FACE_RIGHT or "PAD2"] = "b",
    [GAMEPAD_FACE_LEFT or "PAD3"] = "x", [GAMEPAD_FACE_TOP or "PAD4"] = "y",
    [GAMEPAD_MENU_RIGHT or "PADFORWARD"] = "start", [GAMEPAD_MENU_LEFT or "PADBACK"] = "select",
    [GAMEPAD_SHOULDER_LEFT or "PADLSHOULDER"] = "previous", [GAMEPAD_SHOULDER_RIGHT or "PADRSHOULDER"] = "next",
    [GAMEPAD_TRIGGER_LEFT or "PADLTRIGGER"] = "shift", [GAMEPAD_TRIGGER_RIGHT or "PADRTRIGGER"] = "delete",
}

local PAD_BIND = [[
    self:ClearBindings()
    for i = 1, self:GetAttribute("keycount") do
        self:SetBindingClick(true, self:GetAttribute("key" .. i), self:GetAttribute("button"), self:GetAttribute("token" .. i))
    end
    local send = self:GetAttribute("sendbutton")
    if send then
        self:SetBindingClick(true, self:GetAttribute("sendkey"), send, "LeftButton")
    end
]]

local PAD_CLICK = [[
    self:SetAttribute("type", nil)
    if not down or control:GetAttribute("state-combat") == "1" then return false end
    control:SetAttribute("padtoken", button)
    control:SetAttribute("padcount", (control:GetAttribute("padcount") or 0) + 1)
    return false
]]

function Keyboard:CreatePad()
    local pad = CreateFrame("Frame", "ClassicConsoleGamepadUIKeyboardPad", UIParent,
        "SecureHandlerShowHideTemplate,SecureHandlerStateTemplate")
    pad:Hide()
    pad:SetAttribute("_onshow", PAD_BIND)
    pad:SetAttribute("_onhide", "self:ClearBindings()")
    pad:SetAttribute("_onstate-combat", [[if newstate == "1" then self:Hide() end]])
    RegisterStateDriver(pad, "combat", "[combat]1;0")
    local button = CreateFrame("Button", "ClassicConsoleGamepadUIKeyboardPadButton", pad, "SecureActionButtonTemplate")
    button:SetSize(1, 1)
    button:SetPoint("CENTER")
    button:EnableMouse(false)
    button:RegisterForClicks("AnyDown", "AnyUp")
    button:SetAttribute("useOnKeyDown", true)
    SecureHandlerWrapScript(button, "OnClick", pad, PAD_CLICK)
    local count = 0
    for key, token in pairs(PAD_TOKENS) do
        for _, prefix in ipairs({ "", "SHIFT-", "CTRL-", "CTRL-SHIFT-" }) do
            count = count + 1
            pad:SetAttribute("key" .. count, prefix .. key)
            pad:SetAttribute("token" .. count, prefix == "" and token or "none")
        end
    end
    pad:SetAttribute("keycount", count)
    pad:SetAttribute("sendkey", SEND_KEY)
    pad:SetAttribute("button", button:GetName())
    pad:HookScript("OnAttributeChanged", function(_, attr)
        if attr == "padcount" then self:PadPress(pad:GetAttribute("padtoken")) end
    end)
    self.pad = pad
end

function Keyboard:SyncPad()
    local wanted = self.frame and self.frame:IsShown() and Addon:IsGamepadMode() or false
    if wanted ~= (self.showSel or false) then
        self.showSel = wanted
        if self.sel then self:Paint(self.sel) end
    end
    if InCombatLockdown() then return end
    if wanted and not self.pad then self:CreatePad() end
    if not self.pad then return end
    if wanted and not self.pad:IsShown() then
        Trace("Keyboard pad on")
        self.pad:Show()
        if Addon.Input and Addon.Input.SyncPadBindings then Addon.Input:SyncPadBindings() end
        self:QueueSendSync()
    elseif not wanted and self.pad:IsShown() then
        Trace("Keyboard pad off")
        self.pad:Hide()
        if Addon.Input and Addon.Input.SyncPadBindings then Addon.Input:SyncPadBindings() end
    elseif wanted then
        self:SyncSend()
        if self:BindingsLost() then self:Reclaim() end
    end
end

local function Expected(self, key)
    local send = key == SEND_KEY and self.pad:GetAttribute("sendbutton")
    if send then return "CLICK " .. send .. ":LeftButton" end
    return "CLICK " .. self.pad:GetAttribute("button") .. ":" .. PAD_TOKENS[key]
end

function Keyboard:BindingsLost()
    if not (GetBindingAction and self.pad) then return false end
    for key in pairs(PAD_TOKENS) do
        if not (self.unreadable and self.unreadable[key]) then
            local actual = GetBindingAction(key, true)
            if actual ~= Expected(self, key) then
                Trace("Keyboard: " .. key .. " was " .. tostring(actual))
                return true
            end
        end
    end
    return false
end

function Keyboard:Rebind()
    if not (self.pad and self.pad:IsShown()) or InCombatLockdown() or not SecureHandlerExecute then return end
    local now = GetTime()
    if self.rebound and now - self.rebound < REBIND_GAP then return false end
    if not self:BindingsLost() then return true end
    self.rebound = now
    self.reclaims = (self.reclaims or 0) + 1
    Trace("Keyboard: binding again")
    SecureHandlerExecute(self.pad, PAD_BIND)
    for key in pairs(PAD_TOKENS) do
        if GetBindingAction(key, true) ~= Expected(self, key) then
            self.unreadable = self.unreadable or {}
            self.unreadable[key] = true
            Trace("Keyboard: " .. key .. " does not read back")
        end
    end
    return true
end

function Keyboard:Reclaim()
    if self.rebindQueued or not (self.pad and self.pad:IsShown()) then return end
    if self.rebound and GetTime() - self.rebound < REBIND_GAP then
        self.rebindQueued = true
        C_Timer.After(REBIND_GAP, function() self.rebindQueued = nil; self:Rebind() end)
        return
    end
    self.rebindQueued = true
    C_Timer.After(0, function() self.rebindQueued = nil; self:Rebind() end)
end

function Keyboard:WantsNativeSend()
    if InCombatLockdown() then return false, "in combat" end
    if not (self.frame and self.frame:IsShown()) then return false, "the keyboard is not shown" end
    if not Addon:IsGamepadMode() then return false, "not in Gamepad Mode" end
    if self:Pending() ~= "" then return false, "a word waits in the keyboard's buffer" end
    if not _G[NATIVE_SEND] then return false, NATIVE_SEND .. " does not exist" end
    local box = FindEditBox()
    if not box then return false, "no chat line is open" end
    if not (box.HasFocus and box:HasFocus()) then return false, "the chat line has no focus" end
    local chatFrame = type(box) == "table" and rawget(box, "chatFrame") or nil
    local footer = type(chatFrame) == "table" and rawget(chatFrame, "footer") or nil
    if type(footer) ~= "table" then return false, "the chat frame has no footer" end
    if rawget(footer, "isShown") ~= true then return false, "the chat footer is not shown" end
    return true
end

function Keyboard:SendReason()
    local ok, want, why = pcall(self.WantsNativeSend, self)
    if not ok then return "error: " .. tostring(want) end
    return want and "yes" or why
end

function Keyboard:SyncSend()
    local pad = self.pad
    if not pad or InCombatLockdown() or not SecureHandlerExecute then return end
    local reason = self:SendReason()
    local desired = reason == "yes" and NATIVE_SEND or nil
    if Addon.diagnostics then Addon.diagnostics.keyboardSend = reason end
    if pad:GetAttribute("sendbutton") == desired then return end
    pad:SetAttribute("sendbutton", desired)
    Trace("Keyboard: X is " .. (desired and "the game's send button" or ("the keyboard's: " .. reason)))
    if pad:IsShown() then SecureHandlerExecute(pad, PAD_BIND) end
end

function Keyboard:ReportSend()
    local diag = Addon.diagnostics
    if type(diag) ~= "table" then return end
    local bound = {}
    if GetBindingAction then
        for key in pairs(PAD_TOKENS) do bound[#bound + 1] = key .. "=" .. tostring(GetBindingAction(key, true)) end
        table.sort(bound)
    end
    diag.xPress = {
        time = date("%Y-%m-%d %H:%M:%S"),
        why = self:SendReason(),
        attribute = self.pad and self.pad:GetAttribute("sendbutton"),
        reclaims = self.reclaims or 0,
        bindings = table.concat(bound, "; "),
    }
    if C_AddOns and C_AddOns.SaveAddOns then pcall(C_AddOns.SaveAddOns) end
end

function Keyboard:QueueSendSync()
    if self.sendQueued or not self.pad then return end
    self.sendQueued = true
    C_Timer.After(0, function()
        self.sendQueued = nil
        self:SyncSend()
    end)
end

function Keyboard:WatchBindings()
    local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    if not manager or self.watching then return end
    self.watching = true
    for _, method in ipairs({ "AddBindingSet", "RemoveSet", "ClearBindings" }) do
        if type(manager[method]) == "function" then
            hooksecurefunc(manager, method, function() self:Reclaim() end)
        end
    end
end

function Keyboard:Debug()
    Addon:Print(string.format("keyboard: shown=%s pad=%s gamepad=%s chat=%s reclaims=%s send=%s (X is the game's send button: %s)",
        tostring(self.frame and self.frame:IsShown()), tostring(self.pad and self.pad:IsShown()),
        tostring(Addon:IsGamepadMode()), tostring(FindEditBox() and FindEditBox():GetName()),
        tostring(self.reclaims or 0), tostring(self.pad and self.pad:GetAttribute("sendbutton")), self:SendReason()))
    if not (GetBindingAction and self.pad) then return end
    for key, token in pairs(PAD_TOKENS) do
        Addon:Print(string.format("  %s (%s): %s", key, token, tostring(GetBindingAction(key, true))))
    end
end

function Keyboard:Select(key)
    if not key then return end
    local old = self.sel
    self.sel = key
    if old then self:Paint(old) end
    self:Paint(key)
end

function Keyboard:Move(direction)
    local sel = self.sel
    if not sel then return end
    self.tap = nil
    if direction == "left" or direction == "right" then
        local rowKeys, index = {}, 1
        for _, key in ipairs(self.keys) do
            if key.row == sel.row then
                rowKeys[#rowKeys + 1] = key
                if key == sel then index = #rowKeys end
            end
        end
        index = index + (direction == "left" and -1 or 1)
        if index < 1 then index = #rowKeys elseif index > #rowKeys then index = 1 end
        self:Select(rowKeys[index])
        return
    end
    local rows = 0
    for _, key in ipairs(self.keys) do rows = math.max(rows, key.row) end
    local row = sel.row + (direction == "up" and -1 or 1)
    if row < 1 then row = rows elseif row > rows then row = 1 end
    local best, distance
    for _, key in ipairs(self.keys) do
        if key.row == row then
            local d = math.abs(key.cx - sel.cx)
            if not distance or d < distance then best, distance = key, d end
        end
    end
    self:Select(best)
end

function Keyboard:ZeroKey()
    for _, key in ipairs(self.keys) do
        if key.digit == "0" then return key end
    end
end

function Keyboard:PadPress(token)
    if not (self.frame and self.frame:IsShown()) then return end
    if token == "up" or token == "down" or token == "left" or token == "right" then
        self:Move(token)
    elseif token == "a" then
        if self.sel then self:Press(self.sel) end
    elseif token == "b" or token == "select" then
        self:Hide()
    elseif token == "x" then
        if self:Pending() ~= "" then
            self:Flush(false)
        else
            local box = EditBox()
            if box then
                local isChat = type(box) == "table" and rawget(box, "chatFrame") ~= nil
                if isChat then
                    self:ReportSend()
                    self:SyncSend()
                else
                    local okML, multi = pcall(function() return box.IsMultiLine and box:IsMultiLine() end)
                    if okML and multi then
                        box:Insert("\n")
                        self:UpdateHints()
                    else
                        self:Hide()
                    end
                end
            end
        end
    elseif token == "delete" then
        if self.special and self.special.back then self:Press(self.special.back) end
    elseif token == "y" then
        if self.mode ~= "abc" then
            self:Flush(true)
        elseif self.special and self.special.space then
            self:Press(self.special.space)
        end
    elseif token == "shift" then
        if self.special and self.special.shift then self:Press(self.special.shift) end
    elseif token == "start" then
        if self.special and self.special.enter then self:Press(self.special.enter) end
    elseif token == "previous" then
        self:Cycle(-1)
    elseif token == "next" then
        if self.mode == "t9" then self.tap = nil else self:Cycle(1) end
    end
end
