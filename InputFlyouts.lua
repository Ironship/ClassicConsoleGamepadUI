local _, Addon = ...
-- Keyboard-bar secure flyout popup, native gamepad flyout repositioning above classic slots,
-- and /cgp pad diagnostics. Attaches to Addon.Input.
local Input = Addon.Input
if not Input then return end
local Util = Addon.Util

-- ---------------------------------------------------------------------------------------------
-- Keyboard-backed flyout spells & secure popup bar
-- ---------------------------------------------------------------------------------------------

function Input:SyncKeyboardFlyouts()
    local header = self.header
    if not header or InCombatLockdown() then return end
    for i = 1, 36 do
        local slot = Addon.Display.slots[i]
        local template = slot and slot.template
        local action = template and template.action
        local single
        if Util.IsReadableNumber(action) and action > 0 then
            local ok, kind, id = pcall(GetActionInfo, action)
            if ok and kind == "flyout" and id then
                local _, s = Util.FlyoutSpells(id)
                single = s
            end
        end
        if header:GetAttribute("kbdflyspell" .. i) ~= single then
            header:SetAttribute("kbdflyspell" .. i, single)
        end
    end
    self.flyoutsDirty = false
end

function Input:SelectKbdFlyout(index)
    local popup = self.kbdFlyout
    if not popup or not popup:IsShown() or InCombatLockdown() then return end
    local count = popup.count or 0
    if count <= 0 then return end
    index = ((index - 1) % count) + 1
    popup.selected = index
    local btn = popup.buttons[index]
    if popup.selectBorder and btn then
        popup.selectBorder:ClearAllPoints()
        popup.selectBorder:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
        popup.selectBorder:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
        popup.selectBorder:Show()
    end
    ClearOverrideBindings(popup)
    if btn then
        SetOverrideBindingClick(popup, true, "PAD1", btn:GetName(), "LeftButton")
        if btn.spellID then
            GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(btn.spellID)
        end
    end
end

function Input:HideKbdFlyout()
    if self.kbdFlyout and not InCombatLockdown() then
        ClearOverrideBindings(self.kbdFlyout)
        if self.kbdFlyout:IsShown() then self.kbdFlyout:Hide() end
    end
    self.kbdFlyoutKey = nil
end

local MAX_FLYOUT_BUTTONS = 24

local function ApplyFlyoutCooldown(cooldown, spellID)
    if not cooldown then return end
    if type(spellID) ~= "number" or not (C_Spell and C_Spell.GetSpellCooldown) then
        cooldown:Clear()
        return
    end
    local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
    if not ok or type(info) ~= "table" or (Util.IsReadable(info.isActive) and not info.isActive) then
        cooldown:Clear()
        return
    end
    local start, duration, rate = info.startTime, info.duration, info.modRate
    if Util.IsReadableNumber(start) and Util.IsReadableNumber(duration) and Util.IsReadable(rate) then
        if start > 0 and duration > 0 then
            cooldown:SetCooldown(start, duration, type(rate) == "number" and rate > 0 and rate or 1)
        else
            cooldown:Clear()
        end
        return
    end
    if C_Spell.GetSpellCooldownDuration then
        local dok, object = pcall(C_Spell.GetSpellCooldownDuration, spellID)
        if dok and object then
            cooldown:SetCooldownFromDurationObject(object)
            return
        end
    end
    cooldown:Clear()
end

local function EnsureFlyoutButton(popup, i)
    local btn = popup.buttons[i]
    if btn then return btn end
    btn = CreateFrame("Button", "ClassicConsoleGamepadUIFlyoutButton" .. i, popup, "SecureActionButtonTemplate")
    btn:SetSize(36, 36)
    btn:RegisterForClicks("AnyUp")
    btn:SetAttribute("useOnKeyDown", false)
    btn:SetAttribute("type", "spell")
    btn.Icon = btn:CreateTexture(nil, "ARTWORK")
    btn.Icon:SetAllPoints()
    btn.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local cooldown = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cooldown:SetAllPoints()
    cooldown:SetDrawEdge(false)
    pcall(cooldown.EnableMouse, cooldown, false)
    btn.Cooldown = cooldown
    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.25)
    btn:SetScript("PostClick", function() Input:HideKbdFlyout() end)
    btn:SetScript("OnEnter", function(s)
        if not InCombatLockdown() then Input:SelectKbdFlyout(i) end
    end)
    btn:SetScript("OnLeave", function(s)
        if GameTooltip:GetOwner() == s then GameTooltip:Hide() end
    end)
    popup.buttons[i] = btn
    return btn
end

function Input:OnFlyoutPadButton(key)
    local popup = self.kbdFlyout
    if not popup or not popup:IsShown() or InCombatLockdown() then return false end
    local cur = popup.selected or 1
    local count = popup.count or 0
    local cols = popup.cols or 1
    local rows = popup.rows or count
    if key == "PADDUP" then
        self:SelectKbdFlyout(cur + 1)
        return true
    elseif key == "PADDDOWN" then
        self:SelectKbdFlyout(cur - 1)
        return true
    elseif key == "PADDRIGHT" then
        if cols > 1 and cur + rows <= count then
            self:SelectKbdFlyout(cur + rows)
        else
            self:SelectKbdFlyout(cur + 1)
        end
        return true
    elseif key == "PADDLEFT" then
        if cols > 1 and cur - rows >= 1 then
            self:SelectKbdFlyout(cur - rows)
        else
            self:SelectKbdFlyout(cur - 1)
        end
        return true
    elseif key == "PAD2" then
        self:HideKbdFlyout()
        return true
    end
    return false
end

function Input:ToggleKbdFlyout(spec)
    if InCombatLockdown() or type(spec) ~= "string" then return end
    if self.header then self.header:SetAttribute("kbdflyout", nil) end
    local placeStr, idStr = spec:match("^(%d+):(%d+)$")
    local place, flyoutID = tonumber(placeStr), tonumber(idStr)
    if not place or not flyoutID or flyoutID <= 0 then self:HideKbdFlyout(); return end
    if self.kbdFlyout and self.kbdFlyout:IsShown() and self.kbdFlyoutKey == spec then
        self:HideKbdFlyout()
        return
    end
    local spells = Util.FlyoutSpells(flyoutID)
    if #spells == 0 then self:HideKbdFlyout(); return end
    local anchor = self.buttons[place] or Addon.Display.slots[place]
    if not anchor then return end
    if not self.kbdFlyout then
        local popup = CreateFrame("Frame", "ClassicConsoleGamepadUIFlyout", UIParent, "SecureHandlerStateTemplate,BackdropTemplate")
        popup:SetFrameStrata("DIALOG")
        popup:SetFrameLevel(20)
        popup:EnableMouse(true)
        popup:SetClampedToScreen(true)
        popup:SetAttribute("_onstate-combat", [[if newstate == "combat" then self:ClearBindings(); self:Hide() end]])
        RegisterStateDriver(popup, "combat", "[combat] combat; nocombat")
        popup:SetBackdrop({
            bgFile = Util.WHITE,
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        popup:SetBackdropColor(0.06, 0.06, 0.08, 0.92)
        popup:SetBackdropBorderColor(0.55, 0.45, 0.25, 0.95)
        local border = CreateFrame("Frame", nil, popup, "BackdropTemplate")
        border:EnableMouse(false)
        border:SetFrameLevel(popup:GetFrameLevel() + 5)
        if border.SetBackdrop then
            border:SetBackdrop({ edgeFile = Util.WHITE, edgeSize = 2 })
            border:SetBackdropBorderColor(1, 0.82, 0.2, 1)
        end
        border:Hide()
        popup.selectBorder = border
        popup.buttons = {}
        popup.padOwner = {}
        for i = 1, 12 do EnsureFlyoutButton(popup, i) end
        popup:EnableKeyboard(true)
        popup:SetScript("OnKeyDown", function(f, key)
            local handled = key == "ESCAPE"
            if handled then Input:HideKbdFlyout() end
            if not InCombatLockdown() and f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(not handled) end
        end)
        popup:SetScript("OnHide", function(f)
            if not InCombatLockdown() then
                ClearOverrideBindings(f)
                if f.EnableGamePadButton then f:EnableGamePadButton(false) end
            end
            if f.selectBorder then f.selectBorder:Hide() end
            for _, b in ipairs(f.buttons) do
                if b.Cooldown then b.Cooldown:Clear() end
            end
            local owner = GameTooltip:GetOwner()
            if owner and owner:GetParent() == f then GameTooltip:Hide() end
            Input.kbdFlyoutKey = nil
            if not InCombatLockdown() then Input:SyncPadBindings() end
        end)
        popup:RegisterEvent("PLAYER_REGEN_DISABLED")
        popup:SetScript("OnEvent", function() Input:HideKbdFlyout() end)
        self.kbdFlyout = popup
    end
    local popup = self.kbdFlyout
    local count = math.min(#spells, MAX_FLYOUT_BUTTONS)
    for i = #popup.buttons + 1, count do EnsureFlyoutButton(popup, i) end
    local size, gap, pad = 36, 4, 6
    local cols = count > 10 and 2 or 1
    local rows = math.ceil(count / cols)
    popup.count, popup.cols, popup.rows = count, cols, rows
    popup:SetSize(cols * size + (cols - 1) * gap + pad * 2, rows * size + (rows - 1) * gap + pad * 2)
    popup:ClearAllPoints()
    popup:SetPoint("BOTTOM", anchor, "TOP", 0, 6)
    local getTex = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
    for i, btn in ipairs(popup.buttons) do
        local entry = i <= count and spells[i] or nil
        if entry then
            btn.spellID = entry.id
            btn:SetAttribute("spell", entry.id)
            local okTex, tex
            if getTex then okTex, tex = pcall(getTex, entry.id) end
            btn.Icon:SetTexture(okTex and tex or nil)
            ApplyFlyoutCooldown(btn.Cooldown, entry.id)
            local col = math.floor((i - 1) / rows)
            local row = (i - 1) % rows
            btn:ClearAllPoints()
            btn:SetPoint("BOTTOMLEFT", popup, "BOTTOMLEFT", pad + col * (size + gap), pad + row * (size + gap))
            btn:Show()
        else
            btn.spellID = nil
            btn:SetAttribute("spell", nil)
            if btn.Cooldown then btn.Cooldown:Clear() end
            btn:Hide()
        end
    end
    self.kbdFlyoutKey = spec
    popup:Show()
    Util.EnablePadInput(popup, popup.padOwner, function(_, key) return Input:OnFlyoutPadButton(key) end)
    self:SelectKbdFlyout(1)
    self:SyncPadBindings()
end

-- ---------------------------------------------------------------------------------------------
-- Native gamepad flyout radial repositioning (secure snippet avoids tainting protected frames)
-- ---------------------------------------------------------------------------------------------

local PLACE_FLYOUT = [[
    local fly = self:GetFrameRef("flyout")
    local btn = self:GetFrameRef("flybutton")
    local x, y = self:GetAttribute("flyx"), self:GetAttribute("flyy")
    if fly and x and y then
        fly:ClearAllPoints()
        fly:SetPoint("CENTER", "$parent", "BOTTOMLEFT", x, y)
    end
    if btn and fly then
        btn:ClearAllPoints()
        btn:SetPoint("CENTER", fly, "CENTER", 0, 0)
    end
]]

local RESTORE_FLYOUT_BUTTON = [[
    local btn = self:GetFrameRef("flybutton")
    if not btn then return end
    btn:ClearAllPoints()
    for i = 1, self:GetAttribute("flyptcount") or 0 do
        local rel = self:GetAttribute("flypt" .. i .. "parent") and "$parent" or self:GetFrameRef("flypt" .. i .. "r")
        if rel then
            btn:SetPoint(
                self:GetAttribute("flypt" .. i .. "a"),
                rel,
                self:GetAttribute("flypt" .. i .. "b"),
                self:GetAttribute("flypt" .. i .. "x") or 0,
                self:GetAttribute("flypt" .. i .. "y") or 0
            )
        end
    end
]]

function Input:HookFlyoutPosition(frame)
    self.hookedFlyouts = self.hookedFlyouts or {}
    if self.hookedFlyouts[frame] or type(frame.AttachToButton) ~= "function" then return end
    local detachName = type(frame.DetatchFromButton) == "function" and "DetatchFromButton"
        or (type(frame.DetachFromButton) == "function" and "DetachFromButton")
    if not detachName then return end
    self.hookedFlyouts[frame] = true
    self.attachedFlyoutButton = self.attachedFlyoutButton or {}
    self.savedFlyoutPoints = self.savedFlyoutPoints or {}
    self.pendingFlyoutRestore = self.pendingFlyoutRestore or {}
    hooksecurefunc(frame, "AttachToButton", function(flyout, button)
        self:PlaceFlyout(flyout, button)
    end)
    hooksecurefunc(frame, detachName, function(flyout)
        local button = self.attachedFlyoutButton[flyout]
        self.attachedFlyoutButton[flyout] = nil
        if button then self:RestoreFlyoutButton(button) end
    end)
end

function Input:PlaceFlyout(flyout, button)
    if not flyout or not button or self.disabled or not self.header or InCombatLockdown() then return end
    if Addon.nativeView then return end
    if (GamepadActionBarEditFrame and GamepadActionBarEditFrame:IsShown())
        or (EditModeManagerFrame and EditModeManagerFrame:IsShown()) then return end
    local root = Addon.Display and Addon.Display.root
    if not root or not root:IsShown() then return end
    local slot = Addon.Display.slotBySource and Addon.Display.slotBySource[button]
    if not slot or not slot:IsShown() then return end

    local sx, sy = slot:GetCenter()
    if not sx or not sy then return end
    local st = slot:GetTop() or sy
    local sScale = (slot.GetEffectiveScale and slot:GetEffectiveScale()) or 1
    local fScale = (flyout.GetEffectiveScale and flyout:GetEffectiveScale()) or 1
    local uScale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
    if fScale <= 0 then fScale = 1 end
    local fw = (flyout.GetWidth and flyout:GetWidth()) or 200
    local fh = (flyout.GetHeight and flyout:GetHeight()) or 200
    if fw <= 0 then fw = 200 end
    if fh <= 0 then fh = 200 end

    local cx = sx * sScale / fScale
    local cy = (st * sScale / fScale) + fh * 0.5 + 10
    local sw = ((UIParent and UIParent.GetWidth and UIParent:GetWidth()) or 1280) * uScale / fScale
    local sh = ((UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 720) * uScale / fScale
    local pad = 12
    local minX, maxX = fw * 0.5 + pad, sw - fw * 0.5 - pad
    local minY, maxY = fh * 0.5 + pad, sh - fh * 0.5 - pad
    if maxX >= minX then cx = Util.Clamp(cx, minX, maxX) end
    if maxY >= minY then cy = Util.Clamp(cy, minY, maxY) end

    local prev = self.attachedFlyoutButton[flyout]
    if prev and prev ~= button then self:RestoreFlyoutButton(prev) end

    if not self.savedFlyoutPoints[button] then
        local pts = {}
        local n = (button.GetNumPoints and button:GetNumPoints()) or 0
        local origParent = flyout.prevButtonParent
        local fallback = false
        for i = 1, n do
            local a, rel, b, x, y = button:GetPoint(i)
            if not a then return end
            local useParent = (rel == nil) or (origParent ~= nil and rel == origParent)
            if not useParent then
                local okProt, _, explicit = pcall(function()
                    if rel.IsProtected then return rel:IsProtected() end
                end)
                if not okProt or not explicit then fallback = true; break end
            end
            pts[#pts + 1] = { a, useParent and nil or rel, b or a, x or 0, y or 0, useParent }
        end
        if fallback then
            local bx, by = button.GetCenter and button:GetCenter()
            local px, py = origParent and origParent.GetCenter and origParent:GetCenter()
            if not (bx and by and px and py) then return end
            local bScale = (button.GetEffectiveScale and button:GetEffectiveScale()) or 1
            local pScale = (origParent.GetEffectiveScale and origParent:GetEffectiveScale()) or 1
            if bScale <= 0 then bScale = 1 end
            pts = { { "CENTER", nil, "CENTER", bx - (px * pScale / bScale), by - (py * pScale / bScale), true } }
        end
        if #pts == 0 then return end
        self.savedFlyoutPoints[button] = pts
    end

    local header = self.header
    local ok = pcall(function()
        header:SetFrameRef("flyout", flyout)
        header:SetFrameRef("flybutton", button)
        header:SetAttribute("flyx", cx)
        header:SetAttribute("flyy", cy)
        header:Execute(PLACE_FLYOUT)
    end)
    if ok then
        self.attachedFlyoutButton[flyout] = button
        self.pendingFlyoutRestore[button] = nil
    else
        self.savedFlyoutPoints[button] = nil
    end
end

function Input:RestoreFlyoutButton(button)
    local pts = self.savedFlyoutPoints and self.savedFlyoutPoints[button]
    if not pts then return end
    if InCombatLockdown() or not self.header then
        self.pendingFlyoutRestore[button] = true
        return
    end
    local header = self.header
    pcall(function()
        header:SetFrameRef("flybutton", button)
        header:SetAttribute("flyptcount", #pts)
        for i, p in ipairs(pts) do
            header:SetAttribute("flypt" .. i .. "a", p[1])
            header:SetAttribute("flypt" .. i .. "parent", p[6] or false)
            if not p[6] then header:SetFrameRef("flypt" .. i .. "r", p[2]) end
            header:SetAttribute("flypt" .. i .. "b", p[3])
            header:SetAttribute("flypt" .. i .. "x", p[4])
            header:SetAttribute("flypt" .. i .. "y", p[5])
        end
        header:Execute(RESTORE_FLYOUT_BUTTON)
    end)
    self.savedFlyoutPoints[button] = nil
    self.pendingFlyoutRestore[button] = nil
end

function Input:RestorePendingFlyoutButtons()
    if InCombatLockdown() or not self.pendingFlyoutRestore then return end
    local pending = {}
    for button in pairs(self.pendingFlyoutRestore) do pending[#pending + 1] = button end
    for _, button in ipairs(pending) do self:RestoreFlyoutButton(button) end
end

-- ---------------------------------------------------------------------------------------------
-- /cgp pad diagnostics
-- ---------------------------------------------------------------------------------------------

function Input:DiagnosePad()
    local foreign, fKey, fLive = self:ForeignPadOverridden()
    local padHeader = self.padHeader
    Addon:Print(string.format(
        "pad: padKeyboard=%s page=%s padEnabled=%s padBound=%s padApplied=%s padPriority=%s padFree=%s overrideBar=%s grace=%s foreign=%s%s",
        tostring(Addon.db and Addon.db.padKeyboard == true), tostring(self:CurrentPage()),
        tostring(padHeader and padHeader:GetAttribute("padenabled")), tostring(self.padBound),
        tostring(self.padApplied), tostring(self.padPriority == true), tostring(Input.PadFree()),
        tostring(self:OverrideBarShown()), tostring(self:InShortcutsGrace()), tostring(foreign),
        foreign and (" (" .. tostring(fKey) .. "=" .. tostring(fLive) .. ")") or ""))
    if self.overrideModes then
        local parts = {}
        for _, key in ipairs({ "FriendlyTargetingActionBar", "HostileTargetingActionBar", "ShortcutsActionBar" }) do
            local native = GamepadMainActionBarFrame
            local bar = native and native.PageUnit and native.PageUnit[key]
            local shown = bar and bar:IsShown() or false
            parts[#parts + 1] = key .. "=" .. tostring(self.overrideModes[key] or "none") .. (shown and "(shown)" or "")
        end
        Addon:Print("pad overrides: " .. table.concat(parts, ", "))
    end
    local keys = {}
    for native = 1, 8 do
        keys[#keys + 1] = (Addon.ButtonBindings and Addon.ButtonBindings:Key(native))
            or (Addon.ButtonBindings and Addon.ButtonBindings.DEFAULT[native])
    end
    for _, key in ipairs(Input.FOREIGN_EXTRA_KEYS) do keys[#keys + 1] = key end
    local bound = {}
    for _, key in ipairs(keys) do
        if key then
            local ok, action = pcall(GetBindingAction, key, true)
            bound[#bound + 1] = key .. "=" .. tostring(ok and action or "err")
        end
    end
    Addon:Print("pad live: " .. table.concat(bound, " | "))
end
