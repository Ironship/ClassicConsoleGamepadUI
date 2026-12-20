local _, Addon = ...
-- Shared primitives used across the addon: secret-value guards, geometry helpers,
-- binding utilities, flyout spell resolution, and plain-frame UI builders.
local Util = {}
Addon.Util = Util

local issecret = issecretvalue

Util.WHITE = "Interface\\Buttons\\WHITE8X8"
Util.CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

local STRATA = {
    "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP",
}

-- ---------------------------------------------------------------------------------------------
-- Secret-value & safe-call guards
-- ---------------------------------------------------------------------------------------------

function Util.IsReadable(value)
    return not issecret or not issecret(value)
end

function Util.AllReadable(...)
    for i = 1, select("#", ...) do
        if not Util.IsReadable(select(i, ...)) then return false end
    end
    return true
end

function Util.IsReadableString(value)
    return type(value) == "string" and Util.IsReadable(value)
end

function Util.IsReadableNumber(value)
    return type(value) == "number" and Util.IsReadable(value)
end

-- Unpacks IsUsableAction / IsSpellUsable results safely across secret values.
function Util.UsableOf(ok, isUsable, lacking)
    if ok and isUsable ~= nil and Util.IsReadable(isUsable) and Util.IsReadable(lacking) then
        return isUsable == true, lacking == true
    end
    return true, false
end

-- Returns display count text ("12", "0", "*", or "") and depleted flag (true when count == 0).
function Util.ActionCount(action)
    if type(action) ~= "number" or action <= 0 then return "", false end
    local isConsFn = C_ActionBar and C_ActionBar.IsConsumableAction or IsConsumableAction
    local isStackFn = C_ActionBar and C_ActionBar.IsStackableAction or IsStackableAction
    local countFn = C_ActionBar and C_ActionBar.GetActionUseCount or GetActionCount
    local okC, isCons = isConsFn and pcall(isConsFn, action)
    local okS, isStack = isStackFn and pcall(isStackFn, action)
    if not ((okC and Util.IsReadable(isCons) and isCons) or (okS and Util.IsReadable(isStack) and isStack)) then
        return "", false
    end
    local okN, count = countFn and pcall(countFn, action)
    if not okN or not Util.IsReadableNumber(count) then return "", false end
    if count > 999 then return "*", false end
    return tostring(count), count == 0
end

local function CheckRangeResult(inRange)
    if Util.IsReadable(inRange) and inRange ~= nil then
        return inRange == false or inRange == 0
    end
end

local function SpellOutOfRange(spellID)
    if not Util.IsReadableNumber(spellID) or spellID <= 0 then return nil end
    if C_Spell and type(C_Spell.IsSpellInRange) == "function" then
        local ok, inRange = pcall(C_Spell.IsSpellInRange, spellID, "target")
        if ok then
            local result = CheckRangeResult(inRange)
            if result ~= nil then return result end
        end
    end
    if type(IsSpellInRange) == "function" then
        local ok, inRange = pcall(IsSpellInRange, spellID, "target")
        if ok then return CheckRangeResult(inRange) end
    end
end

local function ItemOutOfRange(item)
    if not Util.IsReadable(item) or item == nil or item == "" then return nil end
    if C_Item and type(C_Item.IsItemInRange) == "function" then
        local ok, inRange = pcall(C_Item.IsItemInRange, item, "target")
        if ok then
            local result = CheckRangeResult(inRange)
            if result ~= nil then return result end
        end
    end
    if type(IsItemInRange) == "function" then
        local ok, inRange = pcall(IsItemInRange, item, "target")
        if ok then return CheckRangeResult(inRange) end
    end
end

function Util.ActionOutOfRange(action, source)
    if Util.IsReadableNumber(action) and action > 0 then
        local primary = C_ActionBar and C_ActionBar.IsActionInRange
        if type(primary) == "function" then
            local ok, inRange = pcall(primary, action)
            if ok then
                local result = CheckRangeResult(inRange)
                if result ~= nil then return result end
            end
        end
        if type(IsActionInRange) == "function" and IsActionInRange ~= primary then
            local ok, inRange = pcall(IsActionInRange, action)
            if ok then
                local result = CheckRangeResult(inRange)
                if result ~= nil then return result end
            end
        end
        if type(GetActionInfo) == "function" then
            local ok, kind, id = pcall(GetActionInfo, action)
            if ok and Util.IsReadable(kind) and Util.IsReadable(id) then
                if kind == "spell" and type(id) == "number" then
                    local result = SpellOutOfRange(id)
                    if result ~= nil then return result end
                elseif kind == "macro" and id then
                    if type(GetMacroSpell) == "function" then
                        local mok, spellID = pcall(GetMacroSpell, id)
                        if mok then
                            local result = SpellOutOfRange(spellID)
                            if result ~= nil then return result end
                        end
                    end
                    if type(GetMacroItem) == "function" then
                        local iok, itemName, itemLink = pcall(GetMacroItem, id)
                        if iok then
                            local targetItem = (Util.IsReadableString(itemLink) and itemLink ~= "" and itemLink)
                                or (Util.IsReadableString(itemName) and itemName ~= "" and itemName)
                                or nil
                            if targetItem then
                                local result = ItemOutOfRange(targetItem)
                                if result ~= nil then return result end
                            end
                        end
                    end
                elseif kind == "item" and type(id) == "number" then
                    local result = ItemOutOfRange(id)
                    if result ~= nil then return result end
                end
            end
        end
    end
    local indicator = source and source.RangeIndicator
    if indicator and indicator.IsShown then
        local okShown, shown = pcall(indicator.IsShown, indicator)
        if okShown and Util.IsReadable(shown) and shown == true then
            local colorFn = indicator.GetTextColor or indicator.GetVertexColor
            if type(colorFn) == "function" then
                local okColor, r, g, b = pcall(colorFn, indicator)
                if okColor and Util.IsReadableNumber(r) and Util.IsReadableNumber(g) and Util.IsReadableNumber(b)
                    and r > 0.8 and g < 0.35 and b < 0.35 then
                    return true
                end
            end
        end
    end
    return false
end

function Util.SpellDescription(spellID)
    if type(spellID) ~= "number" or not (C_Spell and C_Spell.GetSpellDescription) then return nil end
    local ok, value = pcall(C_Spell.GetSpellDescription, spellID)
    return ok and Util.IsReadableString(value) and value or nil
end

function Util.IsPadKey(key)
    return type(key) == "string" and key:sub(1, 3) == "PAD"
end

-- Calls fn through Blizzard's taint barrier when present, falling back to pcall.
function Util.Barrier(...)
    local call = securecallfunction
    if type(call) ~= "function" then return pcall(...) end
    return pcall(call, ...)
end

-- ---------------------------------------------------------------------------------------------
-- Math & UIParent-space geometry
-- ---------------------------------------------------------------------------------------------

function Util.Clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

function Util.Round(value)
    return math.floor(value + 0.5)
end

function Util.StrataAbove(strata)
    for i = 1, #STRATA do
        if STRATA[i] == strata then return STRATA[math.min(i + 1, #STRATA)] end
    end
    return "FULLSCREEN_DIALOG"
end

-- Region rectangle in UIParent points: left, right, bottom, height, effectiveScaleRatio.
function Util.UIBox(region)
    if not region or type(region.GetRect) ~= "function" or type(region.GetEffectiveScale) ~= "function" then return end
    local x, y, w, h = region:GetRect()
    if not x or not y or not w or not h or w <= 0 or h <= 0 then return end
    local scale = region:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return x * scale, (x + w) * scale, y * scale, h * scale, scale
end

-- Region bounding box in UIParent points: left, bottom, right, top.
function Util.Bounds(region)
    local left, right, bottom, height = Util.UIBox(region)
    if left then return left, bottom, right, bottom + height end
end

-- ---------------------------------------------------------------------------------------------
-- Flyout spell resolution
-- ---------------------------------------------------------------------------------------------

-- Resolves known spells inside a Blizzard SpellFlyout (highest known rank per spell name),
-- plus single-spell ID (when exactly one spell is known), active spell ID, and flyout name.
function Util.FlyoutSpells(flyoutID)
    if not Util.IsReadable(flyoutID) or not flyoutID or not GetFlyoutInfo or not GetFlyoutSlotInfo then
        return {}, nil, nil, nil
    end
    local ok, name, _, numSlots, isKnown = pcall(GetFlyoutInfo, flyoutID)
    local flyName = ok and Util.IsReadable(name) and name or nil
    if not ok or not Util.IsReadable(isKnown) or not isKnown
        or not Util.IsReadable(numSlots) or type(numSlots) ~= "number" or numSlots <= 0 then
        return {}, nil, nil, flyName
    end
    local spells, byName = {}, {}
    local active
    for i = 1, numSlots do
        local sok, spellID, overrideSpellID, slotKnown, spellName = pcall(GetFlyoutSlotInfo, flyoutID, i)
        if sok and Util.IsReadable(slotKnown) and slotKnown and Util.IsReadable(spellID) and spellID then
            local petSkip = false
            if GetCallPetSpellInfo then
                local pok, petIndex, petName = pcall(GetCallPetSpellInfo, spellID)
                if pok and Util.IsReadable(petIndex) and petIndex and Util.IsReadable(petName)
                    and (not petName or petName == "") then
                    petSkip = true
                end
            end
            if not petSkip then
                local castID = (Util.IsReadable(overrideSpellID) and overrideSpellID) or spellID
                local readableName = Util.IsReadable(spellName) and spellName or nil
                local key = readableName or castID
                local idx = byName[key]
                local entry = { id = castID, base = spellID, name = readableName }
                if idx then
                    spells[idx] = entry
                else
                    idx = #spells + 1
                    byName[key] = idx
                    spells[idx] = entry
                end
                if not active and C_Spell and C_Spell.IsActiveSpell then
                    local aok, isAct = pcall(C_Spell.IsActiveSpell, castID)
                    if aok and Util.IsReadable(isAct) and isAct then active = castID end
                end
            end
        end
    end
    local single = #spells == 1 and spells[1].id or nil
    return spells, single, active, flyName
end

Addon.FlyoutSpells = Util.FlyoutSpells

-- ---------------------------------------------------------------------------------------------
-- Bindings & key labels
-- ---------------------------------------------------------------------------------------------

function Util.BindingContext(action)
    if C_KeyBindings and C_KeyBindings.GetBindingContextForAction then
        local ok, context = pcall(C_KeyBindings.GetBindingContextForAction, action)
        if ok then return context end
    end
end

function Util.SaveBindings()
    if SaveBindings and GetCurrentBindingSet then
        SaveBindings(GetCurrentBindingSet())
    end
end

-- Converts a raw key press into a WoW binding chord, or returns nil when the key is modifier-only.
function Util.CaptureChord(key)
    if type(IsKeyPressIgnoredForBinding) == "function" and IsKeyPressIgnoredForBinding(key) then
        return nil
    end
    local chord = key
    if type(GetConvertedKeyOrButton) == "function" then
        chord = GetConvertedKeyOrButton(key) or key
    end
    if type(CreateKeyChordStringUsingMetaKeyState) == "function" then
        chord = CreateKeyChordStringUsingMetaKeyState(chord) or chord
    end
    return chord
end

local MODIFIER_LABELS = { SHIFT = "S", CTRL = "C", ALT = "A", META = "M" }
local SHORT_KEYS = {
    SPACE = "Space", TAB = "Tab",
    MOUSEWHEELUP = "Wheel+", MOUSEWHEELDOWN = "Wheel-",
}

-- Compact binding label (e.g. "S-Mouse4", "C-Wheel+"). When localized is true, falls back to GetBindingText.
function Util.ShortKeyLabel(key, localized)
    local prefix, base = "", key
    while true do
        local modifier, rest = base:match("^(%u+)%-(.+)$")
        if not modifier or not MODIFIER_LABELS[modifier] then break end
        prefix, base = prefix .. MODIFIER_LABELS[modifier] .. "-", rest
    end
    local button = base:match("^BUTTON(%d+)$")
    if button then return prefix .. "Mouse" .. button end
    if base == "MOUSEWHEELUP" or base == "MOUSEWHEELDOWN" then return prefix .. SHORT_KEYS[base] end
    if localized and GetBindingText then return GetBindingText(key, 1) end
    return prefix .. (SHORT_KEYS[base] or base)
end

-- Safe lookup of the controller icon markup for a binding key, with fallback text.
function Util.KeyGlyph(key, fallback)
    if Addon.MenuHints and Addon.MenuHints.KeyText then
        local ok, text = pcall(Addon.MenuHints.KeyText, Addon.MenuHints, key)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    if fallback ~= nil then return fallback end
    return GetBindingText and GetBindingText(key, 1) or key
end

-- ---------------------------------------------------------------------------------------------
-- Plain-frame UI helpers (no secure templates, safe in combat & Gamepad Mode)
-- ---------------------------------------------------------------------------------------------

function Util.Circle(parent, size, r, g, b, a, layer, sublevel)
    local texture = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sublevel or 0)
    texture:SetTexture(Util.WHITE)
    texture:SetVertexColor(r, g, b, a or 1)
    texture:SetSize(size, size)
    if parent.CreateMaskTexture and texture.AddMaskTexture then
        local mask = parent:CreateMaskTexture()
        mask:SetTexture(Util.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(texture)
        texture:AddMaskTexture(mask)
    end
    return texture
end

function Util.SetHorizontalGradient(texture, r, g, b, aLeft, aRight)
    texture:SetTexture(Util.WHITE)
    if CreateColor and texture.SetGradient then
        local ok = pcall(texture.SetGradient, texture, "HORIZONTAL",
            CreateColor(r, g, b, aLeft), CreateColor(r, g, b, aRight))
        if ok then return end
    end
    texture:SetVertexColor(r, g, b, (aLeft + aRight) * 0.5)
end

function Util.CreateCheckBox(parent, size)
    local box = CreateFrame("CheckButton", nil, parent)
    box:SetSize(size or 24, size or 24)
    box:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    box:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
    box:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
    box:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
    return box
end

-- Horizontal slider with dark track, thumb, and step-quantized callback (skipped while bar.syncing is true).
function Util.CreateSlider(parent, width, info, onChange)
    local bar = CreateFrame("Slider", nil, parent)
    bar:SetOrientation("HORIZONTAL")
    bar:SetSize(width, 16)
    bar:SetMinMaxValues(info.min, info.max)
    bar:SetValueStep(info.step)
    if bar.SetObeyStepOnDrag then bar:SetObeyStepOnDrag(true) end
    bar:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetTexture(Util.WHITE)
    track:SetVertexColor(0.1, 0.1, 0.1, 1)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(6)
    bar:SetScript("OnValueChanged", function(self, raw)
        local snapped = Util.Clamp(tonumber(string.format("%.4f", math.floor(raw / info.step + 0.5) * info.step)), info.min, info.max)
        onChange(self, snapped, self.syncing)
    end)
    return bar
end

-- Standard movable, clamped DIALOG window using ButtonFrameTemplate (fallback BackdropTemplate).
function Util.CreateDialogFrame(name, width, height, title, onClose)
    local ok, frame = pcall(CreateFrame, "Frame", name, UIParent, "ButtonFrameTemplate")
    if not ok then frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate") end
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, frame) end
    if type(frame.Inset) == "table" and frame.Inset.Hide then frame.Inset:Hide() end
    frame:Hide()
    frame:SetSize(width, height)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    if frame.SetTitle then frame:SetTitle(title)
    elseif frame.TitleText then frame.TitleText:SetText(title) end
    if frame.CloseButton and onClose then
        frame.CloseButton:SetScript("OnClick", onClose)
    end
    tinsert(UISpecialFrames, name)
    return frame
end

-- Enables out-of-combat gamepad button capture on a plain window without tainting combat state.
function Util.EnablePadInput(frame, owner, onButton)
    if not frame or not frame:IsShown() or InCombatLockdown() or not frame.EnableGamePadButton then return end
    frame:EnableGamePadButton(true)
    if frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(true) end
    if owner.padOn then return end
    owner.padOn = true
    frame:SetScript("OnGamePadButtonDown", function(f, key)
        if InCombatLockdown() then return end
        local handled = onButton(owner, key)
        if f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(not handled) end
    end)
end
