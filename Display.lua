local _, Addon = ...
-- Classic action-bar display: mirrors Blizzard's gamepad action bars (or keyboard bars when
-- padKeyboard is enabled) onto unprotected classic-styled slots, preserving cooldowns, glyphs,
-- unit portraits, flyout arrows, and third-party button text overlays.
-- Geometry, scaling, compact chrome, and action-editor syncing live in DisplayLayout.lua.
local Display = {}
Addon.Display = Display
local Util = Addon.Util

local Readable = Util.IsReadable
local AllReadable = Util.AllReadable

-- Keyboard bar buttons carry the page-adjusted action slot in .action; GetID is only their position.
local function ActionOf(slot, source)
    if not source or not source.GetID then return end
    if slot and slot.keyboardSlot and (source == slot.template or source == slot.keyboardSource) then
        local action = source.action
        if Readable(action) and type(action) == "number" and action > 0 then return action end
    end
    return source:GetID()
end

-- ---------------------------------------------------------------------------------------------
-- Cached texture, atlas, and glyph mirroring (diffed to avoid redundant C++ widget calls)
-- ---------------------------------------------------------------------------------------------

local function Texture(parent, layer, path)
    local texture = parent:CreateTexture(nil, layer)
    if path then texture:SetTexture(path) end
    return texture
end

local function HideTexture(target)
    if not target then return end
    local c = target._cgpTex
    if c then
        if c.shown == false then return end
        c.shown = false
    else
        target._cgpTex = { shown = false }
    end
    target:Hide()
end

local function SetCachedAtlas(target, atlas)
    local c = target._cgpTex
    if not c then c = {}; target._cgpTex = c end
    if atlas then
        if c.atlas ~= atlas or c.tex ~= nil then
            c.atlas, c.tex = atlas, nil
            target:SetAtlas(atlas)
        end
        if c.shown ~= true then
            c.shown = true
            target:Show()
        end
    elseif c.shown ~= false then
        c.shown = false
        target:Hide()
    end
end

local function SetCachedVertexColor(target, r, g, b)
    local c = target._cgpTex
    if c then
        if c.vr == r and c.vg == g and c.vb == b and c.va == 1 then return end
        c.vr, c.vg, c.vb, c.va = r, g, b, 1
    end
    target:SetVertexColor(r, g, b)
end

local function CopyVertexColor(target, source)
    if not (target.SetVertexColor and source.GetVertexColor) then return end
    local c = target._cgpTex
    if not c then c = {}; target._cgpTex = c end
    local r, g, b, a = source:GetVertexColor()
    if not (Readable(r) and Readable(g) and Readable(b) and Readable(a)) then
        c.vr = nil
        target:SetVertexColor(r, g, b, a)
    elseif c.vr ~= r or c.vg ~= g or c.vb ~= b or c.va ~= a then
        c.vr, c.vg, c.vb, c.va = r, g, b, a
        target:SetVertexColor(r, g, b, a)
    end
end

local function CopyTexture(target, source, skipVertexColor)
    local c = target._cgpTex
    if not c then c = {}; target._cgpTex = c end
    if not source then
        if c.shown ~= false then
            c.shown, c.src = false, nil
            target:Hide()
        end
        return
    end
    local sameSource = (c.src == source)
    local texChanged = false
    local atlas = source.GetAtlas and source:GetAtlas()
    if Readable(atlas) and atlas then
        if c.atlas ~= atlas or c.tex ~= nil then
            c.atlas, c.tex = atlas, nil
            target:SetAtlas(atlas)
            texChanged = true
        end
    else
        local tex = source:GetTexture()
        if not Readable(tex) then
            c.atlas, c.tex = nil, nil
            target:SetTexture(tex)
            texChanged = true
        elseif c.tex ~= tex or c.atlas ~= nil then
            c.atlas, c.tex = nil, tex
            target:SetTexture(tex)
            texChanged = true
        end
    end
    if not sameSource or texChanged or c.ulx == nil then
        local ulx, uly, llx, lly, urx, ury, lrx, lry = source:GetTexCoord()
        if not (Readable(ulx) and Readable(uly) and Readable(llx) and Readable(lly)
            and Readable(urx) and Readable(ury) and Readable(lrx) and Readable(lry)) then
            c.ulx = nil
            target:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
        elseif c.ulx ~= ulx or c.uly ~= uly or c.llx ~= llx or c.lly ~= lly
            or c.urx ~= urx or c.ury ~= ury or c.lrx ~= lrx or c.lry ~= lry then
            c.ulx, c.uly, c.llx, c.lly, c.urx, c.ury, c.lrx, c.lry = ulx, uly, llx, lly, urx, ury, lrx, lry
            target:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
        end
        if target.SetBlendMode and source.GetBlendMode then
            local blend = source:GetBlendMode()
            if not Readable(blend) then
                c.blend = nil
                target:SetBlendMode(blend)
            elseif c.blend ~= blend then
                c.blend = blend
                target:SetBlendMode(blend)
            end
        end
    end
    if not skipVertexColor then CopyVertexColor(target, source) end
    local alpha = source:GetAlpha()
    if not Readable(alpha) then
        c.alpha = nil
        target:SetAlpha(alpha)
    elseif c.alpha ~= alpha then
        c.alpha = alpha
        target:SetAlpha(alpha)
    end
    if target.SetDesaturation and source.GetDesaturation then
        local desat = source:GetDesaturation()
        if not Readable(desat) then
            c.desat = nil
            target:SetDesaturation(desat)
        elseif c.desat ~= desat then
            c.desat = desat
            target:SetDesaturation(desat)
        end
    end
    c.src = source
    if c.shown ~= true then
        c.shown = true
        target:Show()
    end
end

Display._copyTexture = CopyTexture
Display._setCachedVertexColor = SetCachedVertexColor

local GLYPH_STATES = { "PressedTexture", "ActiveTexture", "HoverTexture", "DisabledTexture" }

local function CopyGlyph(target, prompt)
    if not prompt then HideTexture(target); return end
    local source = prompt.NormalTexture
    for i = 1, #GLYPH_STATES do
        local candidate = prompt[GLYPH_STATES[i]]
        if candidate and candidate:IsShown() then source = candidate; break end
    end
    if not source then HideTexture(target); return end
    local c = target._cgpTex
    if c and c.src == source and c.shown == true and c.atlas ~= nil then
        local atlas = source.GetAtlas and source:GetAtlas()
        local alpha = source:GetAlpha()
        if Readable(atlas) and atlas == c.atlas and Readable(alpha) and alpha == c.alpha then return end
    end
    CopyTexture(target, source)
end

local bindingGlyphCache = {}
local customKeyAtlasCache = {}
function Display:InvalidateBindingGlyphs()
    wipe(bindingGlyphCache)
    wipe(customKeyAtlasCache)
end

local function ResolveBindingGlyphs(command)
    local cached = bindingGlyphCache[command]
    if cached then return cached end
    local context = C_KeyBindings.GetBindingContextForAction(command)
    local parts
    if select("#", GetBindingKey(command, 1, context)) > 0 then
        local keys = { GetBindingKey(command, 1, context) }
        for i = 1, #keys do
            if IsBindingForGamePad(keys[i]) then
                parts = InputIconTextureSetUtility.GetInputIconNameFromBindingKey(keys[i])
                break
            end
        end
    end
    cached = {}
    if parts and #parts > 0 then
        for i = 1, 3 do
            local key = i == 1 and parts[#parts] or (i <= #parts and parts[i - 1] or nil)
            local textures = key and InputIconTextureSetUtility.GetActiveInputIconButtonTextures(key)
            cached[i] = (textures and InputIconTextureSetUtility.GetNormalActiveInputIconButtonTexture(key)) or false
        end
    else
        cached[1], cached[2], cached[3] = false, false, false
    end
    bindingGlyphCache[command] = cached
    return cached
end

local function BindingGlyphs(slot, command)
    local atlases = ResolveBindingGlyphs(command)
    SetCachedAtlas(slot.Prompt, atlases[1] or nil)
    SetCachedAtlas(slot.Modifiers[1], atlases[2] or nil)
    SetCachedAtlas(slot.Modifiers[2], atlases[3] or nil)
end

local function BindingPrompt(slot, index)
    local key = index and Addon.ButtonBindings and Addon.ButtonBindings:CustomKey(index)
    if not key then return false end
    local atlas = customKeyAtlasCache[key]
    if atlas == nil then
        local util = InputIconTextureSetUtility
        atlas = (util and util.GetNormalActiveInputIconButtonTexture and util.GetNormalActiveInputIconButtonTexture(key)) or false
        customKeyAtlasCache[key] = atlas
    end
    if atlas then
        SetCachedAtlas(slot.Prompt, atlas)
        return true
    end
    return false
end

local function StockTexture(parent, source, owner, layer)
    local texture = Texture(parent, layer or "ARTWORK")
    CopyTexture(texture, source)
    Addon.Layout:Place(texture, source, owner, owner)
    return texture
end

-- ---------------------------------------------------------------------------------------------
-- Slot frame creation & drag/drop
-- ---------------------------------------------------------------------------------------------

local function CreateSlot(parent, template)
    -- Visual frames stay unprotected; Input.lua owns the secure click targets.
    local slot = CreateFrame("Button", nil, parent)
    slot.template = template
    slot.bindingAction = template.bindingAction or (template.buttonType or "ACTIONBUTTON") .. template:GetID()
    slot:RegisterForDrag("LeftButton")
    slot:RegisterForClicks("LeftButtonUp")
    slot:SetScript("OnDragStart", function() Display:PickupSlot(slot) end)
    slot:SetScript("OnReceiveDrag", function() Display:ReceiveSlot(slot) end)
    slot:SetScript("OnClick", function()
        if GetCursorInfo() then Display:ReceiveSlot(slot) end
    end)
    Addon.Layout:Place(slot, template)
    slot.Background = StockTexture(slot, template.SlotBackground, template, "BACKGROUND")
    slot.SlotArt = StockTexture(slot, template.SlotArt, template, "BACKGROUND")
    slot.Background:SetShown(template.SlotBackground and template.SlotBackground:IsShown() or false)
    slot.SlotArt:SetShown(template.SlotArt and template.SlotArt:IsShown() or false)
    slot.Icon = StockTexture(slot, template.icon, template, "ARTWORK")
    slot.Border = StockTexture(slot, template:GetNormalTexture(), template, "OVERLAY")
    if template.IconMask then
        slot.Mask = slot:CreateMaskTexture(nil, "ARTWORK")
        CopyTexture(slot.Mask, template.IconMask)
        Addon.Layout:Place(slot.Mask, template.IconMask, template, template)
        slot.Icon:AddMaskTexture(slot.Mask)
    end
    slot.Cooldown = CreateFrame("Cooldown", nil, slot, "CooldownFrameTemplate")
    Addon.Layout:Place(slot.Cooldown, template.cooldown, template, template)
    slot.Cooldown:SetDrawEdge(false)
    slot.Cooldown:SetHideCountdownNumbers(false)
    slot.Cooldown:SetFrameLevel(slot:GetFrameLevel() + 1)
    local labels = CreateFrame("Frame", nil, slot)
    labels:SetAllPoints()
    labels:SetFrameLevel(slot:GetFrameLevel() + 3)
    slot.Labels = labels
    slot.Prompt = Texture(labels, "OVERLAY")
    slot.Prompt:SetSize(28, 28)
    slot.Prompt:SetPoint("TOPRIGHT", 4, 4)
    slot.Modifiers = {}
    for i = 1, 2 do
        local glyph = Texture(labels, "OVERLAY")
        glyph:SetSize(20, 20)
        glyph:SetPoint("TOPLEFT", (i - 1) * 13 - 4, 3)
        slot.Modifiers[i] = glyph
    end
    slot.Count = labels:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    if template.Count then slot.Count:SetFont(template.Count:GetFont()) end
    slot.Count:SetPoint("BOTTOMRIGHT", -5, 5)
    slot.Name = labels:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
    if template.Name and template.Name.GetFont then
        local font, size, flags = template.Name:GetFont()
        if font then slot.Name:SetFont(font, size, flags) end
    end
    slot.Name:SetPoint("BOTTOMLEFT", 2, 2)
    slot.Name:SetPoint("BOTTOMRIGHT", -2, 2)
    slot.Name:SetJustifyH("CENTER")
    slot.Name:SetWordWrap(false)
    slot.Name:Hide()
    slot.RangeDot = Util.Circle(labels, 7, 1, 0.2, 0.2, 0.95, "OVERLAY", 4)
    slot.RangeDot:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 4, 4)
    slot.RangeDot:Hide()
    slot.FlyoutArrow = labels:CreateTexture(nil, "OVERLAY", nil, 2)
    slot.FlyoutArrow:SetSize(15, 6)
    slot.FlyoutArrow:SetPoint("TOP", slot, "TOP", 0, 5)
    if slot.FlyoutArrow.SetAtlas then slot.FlyoutArrow:SetAtlas("UI-HUD-ActionBar-Flyout", false) end
    slot.FlyoutArrow:Hide()
    slot.Checked = StockTexture(labels, template:GetCheckedTexture(), template)
    slot.Pushed = StockTexture(labels, template:GetPushedTexture(), template)
    slot.Glow = StockTexture(labels, template.SpellHighlightTexture or template:GetHighlightTexture(), template, "OVERLAY")
    slot.Glow:SetVertexColor(1, 0.8, 0.25)
    slot.Glow:Hide()
    return slot
end

function Display:Create()
    if self.root then return end
    local root = CreateFrame("Frame", "ClassicConsoleGamepadUIBar", UIParent)
    root:SetAllPoints(UIParent)
    root:SetFrameStrata("LOW")
    root:SetFrameLevel(MainActionBar:GetFrameLevel())
    self.baseLevel = root:GetFrameLevel()
    self.root, self.slots, self.hooked, self.pressed = root, {}, {}, {}
    for _, button in ipairs(Addon.Layout:GetButtons()) do
        self.slots[#self.slots + 1] = CreateSlot(root, button)
    end
    for i = 1, 2 do
        self.slots[36 + i] = CreateSlot(root, self.slots[12 + i].template)
        self.slots[36 + i]:EnableMouse(false)
    end
    local badge = CreateFrame("Frame", nil, self.slots[37])
    badge:SetSize(28, 18)
    badge:SetPoint("LEFT", self.slots[37], "RIGHT", 4, 0)
    badge:SetFrameLevel(self.slots[37]:GetFrameLevel() + 4)
    local bg = badge:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.06, 0.08, 0.85)
    local label = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER", 0, 0)
    label:SetTextColor(1, 0.82, 0.25)
    badge.Label = label
    badge:Hide()
    self.pageBadge = badge
    self.art = {}
    local caps = MainActionBar.EndCaps
    for _, source in ipairs({ MainActionBar.BorderArt, caps.LeftEndCap.Texture, caps.RightEndCap.Texture }) do
        local holder = CreateFrame("Frame", nil, root)
        holder:SetAllPoints(root)
        holder:SetFrameLevel(source:GetParent():GetFrameLevel())
        self.art[#self.art + 1] = { source = source, texture = StockTexture(holder, source, nil, "BACKGROUND") }
    end
    root:Hide()
end

function Display:GetDragAction(slot)
    if InCombatLockdown() or self.barEditing then return end
    Addon:Refresh()
    if not Addon.classicVisible then return end
    if slot.keyboardSlot then
        local action = ActionOf(slot, slot.keyboardSource or slot.template)
        if type(action) == "number" and action > 0 then return action, false end
        return
    end
    local source = slot.source
    if not source or not source.GetID then return end
    local action = source:GetID()
    if not Readable(action) or type(action) ~= "number" or action <= 0 then return end
    if source.isGamepadPossessBarButton then
        if not UnitIsCharmed("pet") and C_GamepadUI.IsValidGamepadPossessBarStorageSlotIndex(action) then
            return action, true
        end
    elseif source.GetGamepadPageUnitSlotID and C_GamepadUI.IsValidGamepadActionStorageSlotIndex(action) then
        return action, false
    end
end

function Display:PickupSlot(slot)
    if Settings.GetValue("lockActionBars") and not IsModifiedClick("PICKUPACTION") then return end
    local action, pet = self:GetDragAction(slot)
    if not action then return end
    if pet then
        PickupPetAction(action)
    else
        PickupAction(action, IsAnyIconSelectorPopupFrameShown())
    end
    Addon:QueueRefresh()
end

function Display:ReceiveSlot(slot)
    if not GetCursorInfo() then return end
    local action, pet = self:GetDragAction(slot)
    if not action then return end
    if pet then
        if GetCursorInfo() ~= "petaction" then return end
        PickupPetAction(action)
    else
        PlaceAction(action)
    end
    Addon:QueueRefresh()
end

-- ---------------------------------------------------------------------------------------------
-- Source hooks, cooldown mirroring, portraits & foreign button text mirroring
-- ---------------------------------------------------------------------------------------------

function Display:HookSource(source, bar)
    if self.hooked[source] then return end
    self.hooked[source] = true
    local cooldown = source.cooldown or source.Cooldown
    if cooldown then
        for _, method in ipairs({ "SetCooldown", "SetCooldownFromDurationObject", "SetCooldownFromExpirationTime", "Clear" }) do
            if cooldown[method] then
                hooksecurefunc(cooldown, method, function(_, ...)
                    local slot = self.slotBySource and self.slotBySource[source]
                    if not slot then
                        if self.bothCDHooked and self.bothCDHooked[source] then
                            Addon:QueueSlotUpdate(nil, false, true)
                        end
                        return
                    end
                    if not AllReadable(...) then
                        self:MirrorCooldown(slot, source, bar)
                        return
                    end
                    slot.Cooldown[method](slot.Cooldown, ...)
                end)
            end
        end
    end
    if source.ApplyPressedStyle then
        hooksecurefunc(source, "ApplyPressedStyle", function(_, down)
            self.pressed[source] = down
            Addon:QueueSlotUpdate(source)
        end)
    end
    for _, method in ipairs({ "SetButtonState", "ClearPushedStateAfterAOETargeting" }) do
        if source[method] then
            hooksecurefunc(source, method, function(_, state)
                if state ~= "PUSHED" then self.pressed[source] = nil end
                Addon:QueueSlotUpdate(source)
            end)
        end
    end
    if source.UpdateAction then
        hooksecurefunc(source, "UpdateAction", function() Addon:QueueSlotUpdate(source, true) end)
    end
    for _, method in ipairs({ "UpdateCount", "UpdateUsable", "UpdateState", "RefreshRange" }) do
        if source[method] then hooksecurefunc(source, method, function() Addon:QueueSlotUpdate(source) end) end
    end
end

function Display:MirrorCooldown(slot, source, bar)
    local action = ActionOf(slot, source)
    if not Readable(action) or type(action) ~= "number" or action <= 0 then
        slot.Cooldown:Clear()
    elseif bar and bar.isGamepadPossessBar then
        local start, duration = GetPetActionCooldown(action)
        if Readable(start) and Readable(duration) then
            slot.Cooldown:SetCooldown(start, duration)
        else
            slot.Cooldown:Clear()
        end
    elseif C_ActionBar and C_ActionBar.GetActionCooldownDuration then
        local durationObject = C_ActionBar.GetActionCooldownDuration(action)
        if durationObject then
            slot.Cooldown:SetCooldownFromDurationObject(durationObject)
        else
            slot.Cooldown:Clear()
        end
    else
        slot.Cooldown:Clear()
    end
end

local function RegionShown(region)
    if not region or not region.IsShown then return false end
    local shown = region:IsShown()
    if not Readable(shown) then return true end
    return shown == true
end

local function PresentActionIcon(slot, icon, copyTex, skipVertexColor)
    if copyTex ~= false then
        CopyTexture(slot.Icon, icon, skipVertexColor)
    else
        local alpha = icon:GetAlpha()
        slot.Icon:SetAlpha(alpha)
        if slot.Icon.SetDesaturation and icon.GetDesaturation then
            slot.Icon:SetDesaturation(icon:GetDesaturation())
        end
        if not slot.Icon:IsShown() then slot.Icon:Show() end
    end
    if slot.SlotArt:IsShown() then slot.SlotArt:Hide() end
    if slot.Background:IsShown() then slot.Background:Hide() end
    if not slot.iconAnchored then
        if slot.Mask then slot.Icon:RemoveMaskTexture(slot.Mask) end
        slot.Icon:ClearAllPoints()
        slot.Icon:SetPoint("TOPLEFT", slot, "TOPLEFT", 3, -3)
        slot.Icon:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -3, 3)
        slot.Cooldown:ClearAllPoints()
        slot.Cooldown:SetAllPoints(slot.Icon)
        slot.iconAnchored = true
    end
end

local function PortraitUnit(source, icon)
    if not source.SpecialActionIcon or icon ~= source.SpecialActionIcon or not source.GetAttribute then return end
    if source:GetAttribute("type") ~= "target" and source:GetAttribute("type1") ~= "target" then return end
    local unit = source:GetAttribute("unit")
    if type(unit) == "string" and Readable(unit) and unit ~= "" then return unit end
end

local function SetPortrait(slot, unit)
    if not slot.PortraitMask then
        slot.PortraitMask = slot:CreateMaskTexture(nil, "ARTWORK")
        if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("CircleMask") then
            slot.PortraitMask:SetAtlas("CircleMask")
        else
            slot.PortraitMask:SetTexture(Util.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        end
        slot.PortraitMask:SetAllPoints(slot.Icon)
    end
    if not slot.portrait then
        slot.Icon:AddMaskTexture(slot.PortraitMask)
        slot.portrait = true
    end
    slot.Icon._cgpTex = nil
    slot.Icon:SetTexCoord(0, 1, 0, 1)
    SetPortraitTexture(slot.Icon, unit)
end

local function ClearPortrait(slot)
    if not slot.portrait then return end
    slot.Icon:RemoveMaskTexture(slot.PortraitMask)
    slot.portrait = nil
end

local function PresentEmptySlot(slot)
    ClearPortrait(slot)
    HideTexture(slot.Icon)
    if slot.RangeDot and slot.RangeDot:IsShown() then slot.RangeDot:Hide() end
    if slot.Name then
        slot._cgpMacroRev = nil
        if slot._cgpMacroName ~= "" then
            slot._cgpMacroName = ""
            slot.Name:SetText("")
            slot.Name:Hide()
        end
    end
    if slot.SlotArt:IsShown() then slot.SlotArt:Hide() end
    if not slot.Background:IsShown() then slot.Background:Show() end
end

function Display:ShowPlaceholder(slot)
    self:UpdateSlot(slot, nil)
    if not slot.Background:IsShown() then slot.Background:Show() end
end

function Display:ShowKeyboardSlot(slot)
    local source = slot.template
    slot._cgpBar, slot._cgpActive, slot._cgpButtonIndex = nil, false, nil
    slot._cgpPromptMode, slot._cgpPromptIcon = "none", nil
    local action = ActionOf(slot, source)
    if source and type(action) == "number" and action > 0 and C_ActionBar.HasAction(action) then
        self:UpdateSlot(slot, source, nil, false)
        HideTexture(slot.Modifiers[1])
        HideTexture(slot.Modifiers[2])
    else
        self:ShowPlaceholder(slot)
    end
end

local BLIZZARD_TEXT_KEYS = { "HotKey", "Count", "Name", "RangeIndicator" }

local function IsForeignText(region, source)
    for i = 1, #BLIZZARD_TEXT_KEYS do
        if region == source[BLIZZARD_TEXT_KEYS[i]] then return false end
    end
    if type(region.GetObjectType) ~= "function" or region:GetObjectType() ~= "FontString" then return false end
    return region:GetName() == nil
end

local function SyncTextColor(mirror, region, c)
    local r, g, b, a = region:GetTextColor()
    if not (Readable(r) and Readable(g) and Readable(b) and Readable(a)) then
        c.r = nil
        mirror:SetTextColor(r, g, b, a)
    elseif c.r ~= r or c.g ~= g or c.b ~= b or c.a ~= a then
        c.r, c.g, c.b, c.a = r, g, b, a
        mirror:SetTextColor(r, g, b, a)
    end
end

local function CopyForeignText(mirror, region, slot, now)
    local c = mirror._cgpText
    if not c then c = {}; mirror._cgpText = c end
    local text = region:GetText()
    local shown = region:IsShown()
    if not Readable(text) or not Readable(shown) or type(text) ~= "string" or text == "" or not shown then
        if c.shown ~= false then
            c.shown = false
            mirror:Hide()
        end
        return
    end
    local rev = Display.layoutRevision
    if c.shown == true and c.text == text and c.region == region and c.slot == slot
        and c.rev == rev and c.styleAt and (now - c.styleAt) < 1.0 then
        SyncTextColor(mirror, region, c)
        return
    end
    local ratio = 1
    local regionScale, mirrorScale = region:GetEffectiveScale(), mirror:GetEffectiveScale()
    if Readable(regionScale) and Readable(mirrorScale) and regionScale and mirrorScale and mirrorScale > 0 then
        ratio = regionScale / mirrorScale * slot:GetScale()
    end
    if ratio <= 0 then ratio = 1 end
    local font, size, flags = region:GetFont()
    if font and Readable(font) and Readable(size) then
        local scaled = size * ratio
        if c.font ~= font or c.size ~= scaled or c.flags ~= flags then
            c.font, c.size, c.flags = font, scaled, flags
            mirror:SetFont(font, scaled, flags)
        end
    end
    SyncTextColor(mirror, region, c)
    local jh = region:GetJustifyH()
    if not Readable(jh) or c.jh ~= jh then
        c.jh = Readable(jh) and jh or nil
        mirror:SetJustifyH(jh)
    end
    local jv = region:GetJustifyV()
    if not Readable(jv) or c.jv ~= jv then
        c.jv = Readable(jv) and jv or nil
        mirror:SetJustifyV(jv)
    end
    local alpha = region:GetAlpha()
    if not Readable(alpha) or c.alpha ~= alpha then
        c.alpha = Readable(alpha) and alpha or nil
        mirror:SetAlpha(alpha)
    end
    local point, _, relativePoint, x, y = region:GetPoint(1)
    local pt, relPt, px, py
    if point then
        pt, relPt, px, py = point, relativePoint or point, (x or 0) * ratio, (y or 0) * ratio
    else
        pt, relPt, px, py = "CENTER", "CENTER", 0, 0
    end
    if c.pt ~= pt or c.relPt ~= relPt or c.px ~= px or c.py ~= py or c.slot ~= slot then
        c.pt, c.relPt, c.px, c.py, c.slot = pt, relPt, px, py, slot
        mirror:ClearAllPoints()
        mirror:SetPoint(pt, slot, relPt, px, py)
    end
    if c.text ~= text then
        c.text = text
        mirror:SetText(text)
    end
    c.region, c.rev, c.styleAt = region, rev, now
    if c.shown ~= true then
        c.shown = true
        mirror:Show()
    end
end

local regionList, regionCount = {}, 0
local foreignRegionsCache = setmetatable({}, { __mode = "k" })

local function RegionsOf(source) return source:GetRegions() end

local function PackRegions(ok, ...)
    local count = ok and select("#", ...) or 0
    for i = 1, count do regionList[i] = (select(i, ...)) end
    for i = count + 1, regionCount do regionList[i] = nil end
    regionCount = count
    return count
end

local function HideForeignMirrors(slot)
    if not slot._cgpForeignShown then return end
    local mirrors = slot.Foreign
    if mirrors then
        for i = 1, #mirrors do
            local m = mirrors[i]
            local c = m._cgpText
            if not c or c.shown ~= false then
                if c then c.shown = false end
                m:Hide()
            end
        end
    end
    slot._cgpForeignShown = false
end

function Display:MirrorForeignText(slot, source)
    local mirrors = slot.Foreign
    if not mirrors then mirrors = {}; slot.Foreign = mirrors end
    local used = 0
    if source then
        local now = GetTime()
        local entry = foreignRegionsCache[source]
        if not entry or (now - entry.at) >= 2.0 then
            local list = entry and entry.list or {}
            local n = 0
            for i = 1, PackRegions(pcall(RegionsOf, source)) do
                local region = regionList[i]
                if region and IsForeignText(region, source) then
                    n = n + 1
                    list[n] = region
                end
            end
            for i = n + 1, #list do list[i] = nil end
            if not entry then
                entry = { list = list, at = now }
                foreignRegionsCache[source] = entry
            else
                entry.at = now
            end
        end
        local list = entry.list
        for i = 1, #list do
            used = used + 1
            local mirror = mirrors[used]
            if not mirror then
                mirror = slot.Labels:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
                mirrors[used] = mirror
            end
            CopyForeignText(mirror, list[i], slot, now)
        end
    end
    for i = used + 1, #mirrors do
        local m = mirrors[i]
        local c = m._cgpText
        if not c or c.shown ~= false then
            if c then c.shown = false end
            m:Hide()
        end
    end
    slot._cgpForeignShown = used > 0
end

-- ---------------------------------------------------------------------------------------------
-- Per-slot & full-bar updates
-- ---------------------------------------------------------------------------------------------

local flyoutActionCache = {}
local macroRevision = 1

function Display:InvalidateMacroCache()
    macroRevision = macroRevision + 1
end

function Display:InvalidateFlyoutCache()
    wipe(flyoutActionCache)
    macroRevision = macroRevision + 1
    self.bothCDDirty = true
end

local function ActionIsFlyout(action)
    if not action or not Readable(action) or type(action) ~= "number" or action <= 0 or not GetActionInfo then
        return false
    end
    local cached = flyoutActionCache[action]
    if cached ~= nil then return cached end
    local ok, kind = pcall(GetActionInfo, action)
    local result = ok and kind == "flyout" and true or false
    flyoutActionCache[action] = result
    return result
end

local function SetSlotShown(region, shown)
    if region:IsShown() == shown then return end
    region:SetShown(shown)
end

function Display:UpdateSlot(slot, source, bar, active, buttonIndex, stateOnly)
    if not slot:IsShown() then slot:Show() end
    if slot.Key then
        local showKey = Addon.db.showKeyboardHints and true or false
        if slot._cgpKeyShown ~= showKey then
            slot._cgpKeyShown = showKey
            slot.Key:SetShown(showKey)
        end
    end
    if not source then
        if slot.Key and slot.Key.SetTextColor and slot._cgpKeyColor ~= 1 then
            slot._cgpKeyColor = 1
            slot.Key:SetTextColor(1, 1, 1)
        end
        if slot._cgpAlpha ~= 1 then slot._cgpAlpha = 1; slot:SetAlpha(1) end
        slot.source, slot.action = nil, nil
        ClearPortrait(slot)
        HideTexture(slot.Icon)
        slot.SlotArt:Hide()
        slot.Background:Hide()
        if slot._cgpCountText ~= "" then slot._cgpCountText = ""; slot.Count:SetText("") end
        if slot.RangeDot then SetSlotShown(slot.RangeDot, false) end
        if slot.Name then
            slot._cgpMacroRev = nil
            if slot._cgpMacroName ~= "" then slot._cgpMacroName = ""; slot.Name:SetText("") end
            SetSlotShown(slot.Name, false)
        end
        HideTexture(slot.Prompt)
        SetSlotShown(slot.Checked, false)
        SetSlotShown(slot.Pushed, false)
        SetSlotShown(slot.Glow, false)
        if slot.FlyoutArrow then SetSlotShown(slot.FlyoutArrow, false) end
        if slot._cgpHasCooldown ~= false then slot._cgpHasCooldown = false; slot.Cooldown:Clear() end
        if slot.Overlay then HideTexture(slot.Overlay) end
        HideTexture(slot.Modifiers[1])
        HideTexture(slot.Modifiers[2])
        HideForeignMirrors(slot)
        return
    end
    local srcAlpha = source:GetAlpha()
    if not Readable(srcAlpha) or slot._cgpAlpha ~= srcAlpha then
        slot._cgpAlpha = Readable(srcAlpha) and srcAlpha or nil
        slot:SetAlpha(srcAlpha)
    end
    local action = ActionOf(slot, source)
    local readableAction = Readable(action) and action or nil
    if slot.source ~= source or (readableAction ~= nil and slot.action ~= readableAction) then
        slot.source, slot.action = source, readableAction
        slot._cgpHasCooldown = true
        slot._cgpMacroRev = nil
        self:HookSource(source, bar)
        self:MirrorCooldown(slot, source, bar)
    end
    if not stateOnly then self.slotBySource[source] = slot end
    local actionFlyout = ActionIsFlyout(action)
    local icon = source.icon or source.Icon
    if source.SpecialActionIcon and RegionShown(source.SpecialActionIcon) then icon = source.SpecialActionIcon end
    local keyTextShown = slot.Key and slot.Key:IsShown() and (slot.Key:GetText() or "") ~= "" or false
    local desiredKeyColor = 1
    if RegionShown(icon) then
        local unit = PortraitUnit(source, icon)
        local canTint = not self.barEditing and not unit and not source.isFlyoutAction
            and not (source.SpecialActionIcon and icon == source.SpecialActionIcon)
            and (slot.keyboardSlot or (bar and not bar.isGamepadPossessBar and source.GetGamepadPageUnitSlotID))
            and readableAction ~= nil and type(readableAction) == "number" and readableAction > 0
            and not (slot.keyboardSlot and actionFlyout)
        if unit then
            PresentActionIcon(slot, icon, false)
            if not pcall(SetPortrait, slot, unit) then
                ClearPortrait(slot)
                CopyTexture(slot.Icon, icon)
            end
        else
            ClearPortrait(slot)
            PresentActionIcon(slot, icon, true, canTint)
        end
        local outOfRange = false
        if canTint then
            outOfRange = Util.ActionOutOfRange(readableAction, source)
            if outOfRange and keyTextShown then desiredKeyColor = 2 end
            local usable, lacking
            if C_ActionBar and C_ActionBar.IsUsableAction then
                usable, lacking = C_ActionBar.IsUsableAction(readableAction)
            end
            if Readable(usable) and Readable(lacking) and usable ~= nil then
                if usable == true then
                    if outOfRange then
                        SetCachedVertexColor(slot.Icon, 1, 0.28, 0.28)
                    elseif slot.keyboardSlot or not icon.GetVertexColor then
                        SetCachedVertexColor(slot.Icon, 1, 1, 1)
                    else
                        CopyVertexColor(slot.Icon, icon)
                    end
                elseif lacking == true then
                    SetCachedVertexColor(slot.Icon, 0.5, 0.5, 1)
                elseif slot.keyboardSlot then
                    SetCachedVertexColor(slot.Icon, 0.4, 0.4, 0.4)
                else
                    CopyVertexColor(slot.Icon, icon)
                end
            elseif outOfRange then
                SetCachedVertexColor(slot.Icon, 1, 0.28, 0.28)
            else
                CopyVertexColor(slot.Icon, icon)
            end
        end
        if slot.RangeDot then
            SetSlotShown(slot.RangeDot, outOfRange and not keyTextShown)
        end
        if slot.Name then
            local showOpt = Addon.db.showMacroNames ~= false
            local isPossess = (bar and bar.isGamepadPossessBar) and true or false
            local macroName
            if slot._cgpMacroRev == macroRevision and slot._cgpMacroSource == source
                and readableAction ~= nil and slot._cgpMacroAction == readableAction
                and slot._cgpMacroOpt == showOpt and slot._cgpMacroUnit == unit
                and slot._cgpMacroPossess == isPossess then
                macroName = slot._cgpMacroName or ""
            else
                macroName = ""
                if showOpt and not unit and not isPossess then
                    if readableAction ~= nil and type(readableAction) == "number" and readableAction > 0 and type(GetActionText) == "function" then
                        local okT, txt = pcall(GetActionText, readableAction)
                        if okT and Util.IsReadableString(txt) and txt ~= "" then macroName = txt end
                    end
                    if macroName == "" and source.Name and source.Name.GetText then
                        local okN, txt = pcall(source.Name.GetText, source.Name)
                        if okN and Util.IsReadableString(txt) and txt ~= "" then macroName = txt end
                    end
                end
                if readableAction ~= nil then
                    slot._cgpMacroRev = macroRevision
                    slot._cgpMacroSource = source
                    slot._cgpMacroAction = readableAction
                    slot._cgpMacroOpt = showOpt
                    slot._cgpMacroUnit = unit
                    slot._cgpMacroPossess = isPossess
                else
                    slot._cgpMacroRev = nil
                end
            end
            if slot._cgpMacroName ~= macroName then
                slot._cgpMacroName = macroName
                slot.Name:SetText(macroName)
            end
            local showName = macroName ~= ""
            if showName then
                local lift = keyTextShown and true or false
                if slot._cgpNameLift ~= lift then
                    slot._cgpNameLift = lift
                    local yOff = lift and 13 or 2
                    slot.Name:ClearAllPoints()
                    slot.Name:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 2, yOff)
                    slot.Name:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -2, yOff)
                end
            end
            SetSlotShown(slot.Name, showName)
        end
    else
        PresentEmptySlot(slot)
    end
    if slot.Key and slot.Key.SetTextColor and slot._cgpKeyColor ~= desiredKeyColor then
        slot._cgpKeyColor = desiredKeyColor
        if desiredKeyColor == 2 then
            slot.Key:SetTextColor(1, 0.2, 0.2)
        else
            slot.Key:SetTextColor(1, 1, 1)
        end
    end
    local promptMode = slot._cgpPromptMode
    if promptMode == "none" then
        HideTexture(slot.Prompt)
    elseif promptMode == "class" then
        CopyGlyph(slot.Prompt, slot._cgpPromptIcon)
    elseif not BindingPrompt(slot, buttonIndex) then
        local promptIcon = promptMode == "padkbd" and slot._cgpPromptIcon or source.ButtonIcon
        CopyGlyph(slot.Prompt, promptIcon)
    end
    if source.Count then
        local countText = source.Count:GetText()
        if not Readable(countText) then
            slot._cgpCountText = nil
            slot.Count:SetText(countText)
        elseif slot._cgpCountText ~= countText then
            slot._cgpCountText = countText
            slot.Count:SetText(countText)
        end
        local countShown = source.Count:IsShown()
        local showCount = (not Readable(countShown) or countShown == true) and true or false
        if slot._cgpCountShown ~= showCount then
            slot._cgpCountShown = showCount
            slot.Count:SetShown(showCount)
        end
    elseif slot._cgpCountText ~= "" then
        slot._cgpCountText = ""
        slot.Count:SetText("")
    end
    local checked = source.CheckedTexture or (source.GetCheckedTexture and source:GetCheckedTexture())
    local shown = checked and checked:IsShown()
    SetSlotShown(slot.Checked, Readable(shown) and shown == true)
    SetSlotShown(slot.Pushed, (slot.inputButton and slot.inputButton:GetAttribute("cgppressed") == true) or self.pressed[source] == true
        or (source.GetButtonState and source:GetButtonState() == "PUSHED") or false)
    SetSlotShown(slot.Glow, ((active and Addon.db.highlightActive) or slot.bindingHighlight == true) and true or false)
    if slot.FlyoutArrow then
        local isFlyout = (source.Arrow and RegionShown(source.Arrow)) or actionFlyout
        SetSlotShown(slot.FlyoutArrow, isFlyout)
        if isFlyout and SetClampedTextureRotation then
            local open = (source.IsPopupOpen and source:IsPopupOpen()) or false
            local rot = open and 180 or 0
            if slot._cgpFlyoutRot ~= rot then
                slot._cgpFlyoutRot = rot
                SetClampedTextureRotation(slot.FlyoutArrow, rot)
            end
        end
    end
    if source.IconOverlay and source.IconOverlay:IsShown() then
        if not slot.Overlay then slot.Overlay = Texture(slot.Labels, "ARTWORK"); slot.Overlay:SetAllPoints(slot.Icon) end
        CopyTexture(slot.Overlay, source.IconOverlay)
    elseif slot.Overlay then HideTexture(slot.Overlay) end
    if not stateOnly then
        local now = GetTime()
        local entry = foreignRegionsCache[source]
        if entry and (now - entry.at) < 2.0 and #entry.list == 0 then
            HideForeignMirrors(slot)
        else
            pcall(self.MirrorForeignText, self, slot, source)
        end
    end
end

function Display:PlacePrompt(slot)
    local low = slot.Prompt:IsShown() and slot.Modifiers[2]:IsShown() or false
    if slot.promptLow == low then return end
    slot.promptLow = low
    local promptScale, modifierScale = Addon.db.promptScale, Addon.db.modifierScale
    local drop = low and 17 * modifierScale or 0
    slot.Prompt:ClearAllPoints()
    slot.Prompt:SetPoint("TOPRIGHT", 4 * promptScale, 4 * promptScale - drop)
end

local PAGE_EXTRA_BAR_KEYS = { "FriendlyTargetingActionBar", "HostileTargetingActionBar", "ShortcutsActionBar" }
local CLASS_ACTION_KEYS = { "LeftClassAction", "RightClassAction" }
local SHOULDER_KEYS = { "LeftShoulderIcon", "RightShoulderIcon" }
local COMPACT_SPARE_FIRSTS = { 21, 33 }
local FLYOUT_ALPHA = 0.35

local pageUnitBars, updateSelected, updateStandard, updateAnchors = {}, {}, {}, {}
local suppressKeep, singleNative = {}, {}

function Display:IsBarEditing()
    return GamepadActionBarEditFrame ~= nil and GamepadActionBarEditFrame:IsShown()
end

function Display:IsEditing()
    return EditModeManagerFrame ~= nil and EditModeManagerFrame:IsEditModeActive()
end

local function PageUnitBars(unit)
    if not unit or not unit.actionBars then return end
    wipe(pageUnitBars)
    for _, bar in pairs(unit.actionBars) do pageUnitBars[#pageUnitBars + 1] = bar end
    for i = 1, #PAGE_EXTRA_BAR_KEYS do
        local bar = unit[PAGE_EXTRA_BAR_KEYS[i]]
        if bar then pageUnitBars[#pageUnitBars + 1] = bar end
    end
    return pageUnitBars
end

function Display:GetBars()
    if self:IsBarEditing() then
        local bars = PageUnitBars(GamepadActionBarEditFrame.PageUnit)
        if bars then return GamepadActionBarEditFrame, GamepadActionBarEditFrame.PageUnit, bars, true end
    end
    local native = GamepadMainActionBarFrame
    local unit = native and native.PageUnit
    local bars = PageUnitBars(unit)
    if bars then return native, unit, bars, false end
end

function Display:IsFlyoutOpen(bars, unit)
    for i = 1, #bars do
        local buttons = bars[i].actionButtons
        if buttons then
            for j = 1, #buttons do
                local source = buttons[j]
                if source.IsPopupOpen and source:IsPopupOpen() then return true end
            end
        end
    end
    for i = 1, #CLASS_ACTION_KEYS do
        local source = unit[CLASS_ACTION_KEYS[i]]
        if source and source.IsPopupOpen and source:IsPopupOpen() then return true end
    end
    return false
end

function Display:NeedsNativeView(bars, unit, editing)
    return editing and self:IsFlyoutOpen(bars, unit) or false
end

local function KeyboardButtonFor(self, bar, index, native)
    local source = bar and bar.actionButtons and bar.actionButtons[native]
    if not source then return end
    local pageSlot = source.GetGamepadPageUnitSlotID and source:GetGamepadPageUnitSlotID()
    if not pageSlot or GamepadActionBarBindingUtil.IsReservedPageUnitSlotID(pageSlot) then return end
    local place = Addon.Input.PadSlot(index, native)
    return place and self.slots[place] and self.slots[place].template
end

local function PaintGroup(self, unit, selected, standard, activeBar, index, firstSlot, firstButton, count)
    local bar = selected[index]
    local active = bar ~= nil and bar == activeBar
    if not bar or (bar.IsActionBarUsable and not bar:IsActionBarUsable()) then active = false end
    local isStd = bar ~= nil and standard[bar] == true
    for j = 0, count - 1 do
        local slot = self.slots[firstSlot + j]
        local nativeIdx = firstButton + j
        local keyboard = isStd and KeyboardButtonFor(self, bar, index, nativeIdx) or nil
        slot.keyboardSource, slot.keyboardSlot = keyboard, keyboard ~= nil
        slot._cgpActive, slot._cgpButtonIndex = active, nativeIdx
        if keyboard then
            slot._cgpBar = nil
            slot._cgpPromptMode = "padkbd"
            slot._cgpPromptIcon = bar.actionButtons[nativeIdx].ButtonIcon
            local action = ActionOf(slot, keyboard)
            if type(action) == "number" and action > 0 and C_ActionBar.HasAction(action) then
                self:UpdateSlot(slot, keyboard, nil, active, nativeIdx)
            else
                self:ShowPlaceholder(slot)
                SetSlotShown(slot.Glow, (active and Addon.db.highlightActive) and true or false)
                if not BindingPrompt(slot, nativeIdx) then
                    CopyGlyph(slot.Prompt, slot._cgpPromptIcon)
                end
            end
        else
            slot._cgpBar = bar
            slot._cgpPromptMode = "native"
            slot._cgpPromptIcon = nil
            self:UpdateSlot(slot, bar and bar.actionButtons[nativeIdx], bar, active, nativeIdx)
        end
        if bar and bar == unit.ShortcutsActionBar then
            CopyTexture(slot.Modifiers[1], self.slots[37].Prompt)
            CopyTexture(slot.Modifiers[2], self.slots[38].Prompt)
        elseif bar and (bar == unit.FriendlyTargetingActionBar or bar == unit.HostileTargetingActionBar) then
            local flag = bar == unit.FriendlyTargetingActionBar and GamepadTargetingState.FRIENDLY or GamepadTargetingState.HOSTILE
            local shoulder = GamepadMode.GetLeftTargetModifierFlag() == flag and 37 or 38
            CopyTexture(slot.Modifiers[1], self.slots[shoulder].Prompt)
            HideTexture(slot.Modifiers[2])
        else
            CopyGlyph(slot.Modifiers[1], (index == 2 or index == 4) and unit.LeftIcon or (index == 3 and unit.RightIcon or nil))
            CopyGlyph(slot.Modifiers[2], index == 4 and unit.RightIcon or nil)
        end
    end
end

local function PaintRow(self, unit, selected, standard, activeBar, index, firstSlot)
    PaintGroup(self, unit, selected, standard, activeBar, index, firstSlot, Addon.Layout.RowStart(false), 4)
    PaintGroup(self, unit, selected, standard, activeBar, index, firstSlot + 4, Addon.Layout.RowStart(true), 4)
end

local dirtySlotsA, dirtySlotsB = {}, {}
local dirtyFullSlotsA, dirtyFullSlotsB = {}, {}

function Display:MarkSlotDirty(source, fullSlot)
    dirtySlotsA[source] = true
    if fullSlot then dirtyFullSlotsA[source] = true end
end

function Display:MarkBothCDDirty()
    self.bothCDDirty = true
end

function Display:OnCooldownEvent()
    self.bothCDDirty = true
    if self.bothCDActive then Addon:QueueSlotUpdate(nil, false, true) end
end

function Display:ClearDirtySlots()
    if next(dirtySlotsA) ~= nil then wipe(dirtySlotsA) end
    if next(dirtyFullSlotsA) ~= nil then wipe(dirtyFullSlotsA) end
end

function Display:FlushDirtySlots()
    local hasSlots = next(dirtySlotsA) ~= nil
    local hasBothCD = self.bothCDDirty and self.bothCDActive
    if not hasSlots and not hasBothCD then return end
    if hasSlots then
        -- Swap buffers so any re-entrant mark writes to the fresh table cleanly.
        local batch, fullBatch = dirtySlotsA, dirtyFullSlotsA
        dirtySlotsA, dirtySlotsB = dirtySlotsB, batch
        dirtyFullSlotsA, dirtyFullSlotsB = dirtyFullSlotsB, fullBatch
        for source in pairs(batch) do
            batch[source] = nil
            local isFull = fullBatch[source]
            fullBatch[source] = nil
            local slot = self.slotBySource and self.slotBySource[source]
            if slot and slot:IsShown() then
                if isFull then slot._cgpMacroRev = nil end
                if slot.keyboardSlot and isFull then
                    local action = ActionOf(slot, source)
                    if type(action) == "number" and action > 0 and C_ActionBar.HasAction(action) then
                        self:UpdateSlot(slot, source, slot._cgpBar, slot._cgpActive, slot._cgpButtonIndex, false)
                    else
                        self:ShowPlaceholder(slot)
                        if slot._cgpPromptMode == "padkbd" then
                            SetSlotShown(slot.Glow, (slot._cgpActive and Addon.db.highlightActive) and true or false)
                            if not BindingPrompt(slot, slot._cgpButtonIndex) then
                                CopyGlyph(slot.Prompt, slot._cgpPromptIcon)
                            end
                        end
                    end
                else
                    self:UpdateSlot(slot, source, slot._cgpBar, slot._cgpActive, slot._cgpButtonIndex, not isFull)
                end
                self:PlacePrompt(slot)
            end
        end
    end
    if hasBothCD then self:RefreshCompactBothCD() end
end

function Display:Update(unit)
    self:ClearDirtySlots()
    if self.slotBySource then wipe(self.slotBySource) else self.slotBySource = {} end
    for i = 1, 2 do
        local slot = self.slots[36 + i]
        if not slot._cgpShoulderInit then
            self:UpdateSlot(slot, nil)
            slot._cgpShoulderInit = true
        elseif not slot:IsShown() then
            slot:Show()
        end
        CopyTexture(slot.Icon, unit[SHOULDER_KEYS[i]])
        BindingGlyphs(slot, i == 1 and "GAMEPADLEFTTARGETMODIFIER" or "GAMEPADRIGHTTARGETMODIFIER")
        local highlight = i == 1 and unit.LeftShoulderHighlight or unit.RightShoulderHighlight
        SetSlotShown(slot.Glow, (Addon.db.highlightActive and highlight and highlight:IsShown()) and true or false)
    end
    local base = unit.actionBars
    local page = unit:GetCurrentPage()
    local selected = wipe(updateSelected)
    if page <= Constants.GamepadActionBarConstants.NUM_STANDARD_PAGES_PER_GAMEPAD_ACTION_BAR_PAGE_UNIT then
        selected[1], selected[2], selected[3], selected[4] = base.topBar, base.leftBar, base.rightBar, base.bottomBar
    end
    updateAnchors[1] = unit.TopCenteredAnchor
    updateAnchors[2] = unit.LeftCenteredAnchor
    updateAnchors[3] = unit.RightCenteredAnchor
    updateAnchors[4] = unit.BottomCenteredAnchor
    for b = 1, 2 do
        local bar = b == 1 and base.possessBar or base.stanceBar
        if bar and bar:IsShown() then
            local parent = bar:GetParent()
            for i = 1, 4 do if parent == updateAnchors[i] then selected[i] = bar end end
        end
    end
    for i = 1, #PAGE_EXTRA_BAR_KEYS do
        local bar = unit[PAGE_EXTRA_BAR_KEYS[i]]
        if bar and bar:IsShown() then selected[1] = bar end
    end
    local activeBar = unit:GetActiveBar()
    local standard = wipe(updateStandard)
    if not self.barEditing and Addon.Input:ShowsKeyboardBar(page) then
        if base.topBar then standard[base.topBar] = true end
        if base.leftBar then standard[base.leftBar] = true end
        if base.rightBar then standard[base.rightBar] = true end
        if base.bottomBar then standard[base.bottomBar] = true end
    end
    local compact = Addon.Layout.compact
    local mainIndex = compact and selected[4] and activeBar == selected[4] and 4 or 1
    PaintRow(self, unit, selected, standard, activeBar, mainIndex, 1)
    PaintRow(self, unit, selected, standard, activeBar, 2, 13)
    PaintRow(self, unit, selected, standard, activeBar, 3, 25)
    if compact then
        for k = 1, #COMPACT_SPARE_FIRSTS do
            local first = COMPACT_SPARE_FIRSTS[k]
            for i = first, first + 3 do
                local spare = self.slots[i]
                if spare.source ~= nil or spare:IsShown() then
                    self:UpdateSlot(spare, nil)
                    spare:Hide()
                end
            end
        end
    else
        PaintGroup(self, unit, selected, standard, activeBar, 4, 21, Addon.Layout.RowStart(false), 4)
        PaintGroup(self, unit, selected, standard, activeBar, 4, 33, Addon.Layout.RowStart(true), 4)
    end
    for i = 11, 12 do
        local slot = self.slots[i]
        slot.keyboardSlot = not compact
        if compact then
            if slot:IsShown() then slot:Hide() end
        else
            self:ShowKeyboardSlot(slot)
        end
    end
    for i = 1, #CLASS_ACTION_KEYS do
        local source = unit[CLASS_ACTION_KEYS[i]]
        local slot = self.slots[8 + i]
        local usable = source and source:IsShown() and source or nil
        if usable then
            local prompt = i == 1 and unit.LeftInputPrompt or unit.RightInputPrompt
            local icons = prompt and prompt.InputIcons
            slot._cgpBar, slot._cgpActive, slot._cgpButtonIndex = nil, false, nil
            slot._cgpPromptMode, slot._cgpPromptIcon = "class", icons and icons[2]
            slot.keyboardSlot = false
            self:UpdateSlot(slot, usable, nil, false)
            CopyGlyph(slot.Modifiers[1], icons and icons[1])
            HideTexture(slot.Modifiers[2])
        else
            slot._cgpBar, slot._cgpActive, slot._cgpButtonIndex = nil, false, nil
            slot._cgpPromptMode, slot._cgpPromptIcon = "none", nil
            slot.keyboardSlot = not compact
            if compact then
                if slot.source ~= nil or slot:IsShown() then
                    self:UpdateSlot(slot, nil)
                    slot:Hide()
                end
            else
                self:ShowKeyboardSlot(slot)
            end
        end
    end
    for i = 1, 36 do
        if self.slots[i] then self:PlacePrompt(self.slots[i]) end
    end
    if self.pageBadge then
        local showPage = type(page) == "number" and page > 1
        if showPage then
            if self._cgpPageNum ~= page then
                self._cgpPageNum = page
                self.pageBadge.Label:SetText("P" .. page)
            end
            if not self.pageBadge:IsShown() then self.pageBadge:Show() end
        elseif self.pageBadge:IsShown() then
            self.pageBadge:Hide()
        end
    end
    self:UpdateCompactBothCD(selected, standard, compact, mainIndex, page)
end

local function OnBothCooldownDone()
    Addon:QueueSlotUpdate(nil, false, true)
end

local function BothCooldownInfo(bar, action, now)
    if not Readable(action) or type(action) ~= "number" or action <= 0 then return end
    if bar and bar.isGamepadPossessBar then
        local start, duration, enable = GetPetActionCooldown(action)
        if Readable(start) and Readable(duration) and Readable(enable)
            and enable and enable ~= 0 and duration > 1.5 and (start + duration) > now then
            local _, tex = GetPetActionInfo(action)
            return tex, start, duration
        end
        return
    end
    if not (C_ActionBar and C_ActionBar.HasAction and C_ActionBar.HasAction(action)) then return end
    local ok, info = pcall(C_ActionBar.GetActionCooldown, action)
    if not (ok and type(info) == "table") then return end
    local disabled = Readable(info.isEnabled) and info.isEnabled == false
    local onGCD = Readable(info.isOnGCD) and info.isOnGCD == true
    if Readable(info.startTime) and Readable(info.duration) and info.duration > 1.5
        and not disabled and not onGCD and (info.startTime + info.duration) > now then
        return GetActionTexture(action), info.startTime, info.duration
    end
end

function Display:RefreshCompactBothCD()
    self.bothCDDirty = false
    self.bothCDNextExpiry = nil
    local bar = self.bothCDBar
    if not (self.bothCDActive and bar) then
        if self.bothCD and self.bothCD:IsShown() then self.bothCD:Hide() end
        return
    end
    local anchor = self.slots and self.slots[20]
    if not anchor then return end
    if not self.bothCD then
        local strip = CreateFrame("Frame", nil, anchor)
        strip:SetPoint("BOTTOM", anchor, "TOPRIGHT", 0, 6)
        strip:SetHeight(24)
        strip:SetFrameLevel(anchor:GetFrameLevel() + 4)
        strip:EnableMouse(false)
        strip.items = {}
        for i = 1, 8 do
            local item = CreateFrame("Frame", nil, strip)
            item:SetSize(24, 24)
            item:EnableMouse(false)
            item.Icon = item:CreateTexture(nil, "ARTWORK")
            item.Icon:SetAllPoints()
            item.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            local border = item:CreateTexture(nil, "BACKGROUND")
            border:SetPoint("TOPLEFT", -1, 1)
            border:SetPoint("BOTTOMRIGHT", 1, -1)
            border:SetColorTexture(0.75, 0.52, 0.95, 0.85)
            item.Cooldown = CreateFrame("Cooldown", nil, item, "CooldownFrameTemplate")
            item.Cooldown:SetAllPoints()
            item.Cooldown:SetDrawEdge(false)
            item.Cooldown:SetHideCountdownNumbers(false)
            item.Cooldown:SetScript("OnCooldownDone", OnBothCooldownDone)
            item:Hide()
            strip.items[i] = item
        end
        self.bothCD = strip
    end
    if self.bothCDHooked then wipe(self.bothCDHooked) else self.bothCDHooked = {} end
    local strip, now, shown, nextExpiry = self.bothCD, GetTime(), 0, nil
    local isStd = self.bothCDStandard
    for native = 1, 8 do
        local keyboard = isStd and KeyboardButtonFor(self, bar, 4, native) or nil
        local source = keyboard or (bar.actionButtons and bar.actionButtons[native])
        if source then
            self.bothCDHooked[source] = true
            self:HookSource(source, keyboard and nil or bar)
        end
        local action
        if keyboard then
            action = keyboard.action or (keyboard.GetID and keyboard:GetID())
        elseif source and source.GetID then
            action = source:GetID()
        end
        local tex, start, duration = BothCooldownInfo(keyboard and nil or bar, action, now)
        if tex then
            shown = shown + 1
            local expiry = start + duration
            if not nextExpiry or expiry < nextExpiry then nextExpiry = expiry end
            local item = strip.items[shown]
            if item._cgpTex ~= tex then item._cgpTex = tex; item.Icon:SetTexture(tex) end
            if item._cgpStart ~= start or item._cgpDur ~= duration then
                item._cgpStart, item._cgpDur = start, duration
                item.Cooldown:SetCooldown(start, duration)
            end
            if item._cgpIdx ~= shown then
                item._cgpIdx = shown
                item:ClearAllPoints()
                item:SetPoint("LEFT", strip, "LEFT", (shown - 1) * 26, 0)
            end
            if not item:IsShown() then item:Show() end
        end
    end
    self.bothCDNextExpiry = nextExpiry
    for i = shown + 1, 8 do
        local item = strip.items[i]
        if item:IsShown() then item:Hide() end
        if item._cgpStart ~= nil or item._cgpDur ~= nil then
            item._cgpStart, item._cgpDur = nil, nil
            item.Cooldown:Clear()
        end
    end
    if shown == 0 then
        if strip:IsShown() then strip:Hide() end
    else
        strip:SetWidth(shown * 26 - 2)
        if not strip:IsShown() then strip:Show() end
    end
end

function Display:UpdateCompactBothCD(selected, standard, compact, mainIndex, page)
    local bar = selected and selected[4]
    local want = (compact and Addon.db.compactBothCD ~= false and mainIndex ~= 4 and bar and not self.barEditing) and true or false
    if not want then
        if self.bothCDActive and self.bothCDHooked then wipe(self.bothCDHooked) end
        self.bothCDActive, self.bothCDBar, self.bothCDStandard, self.bothCDPage = false, nil, nil, nil
        self.bothCDDirty, self.bothCDNextExpiry = false, nil
        if self.bothCD and self.bothCD:IsShown() then self.bothCD:Hide() end
        return
    end
    local isStd = standard and standard[bar] == true or false
    local contextChanged = (not self.bothCDActive) or self.bothCDBar ~= bar
        or self.bothCDStandard ~= isStd or self.bothCDPage ~= page
    local expired = self.bothCDNextExpiry ~= nil and GetTime() >= self.bothCDNextExpiry
    if not contextChanged and not self.bothCDDirty and not expired then return end
    self.bothCDActive, self.bothCDBar, self.bothCDStandard, self.bothCDPage = true, bar, isStd, page
    self:RefreshCompactBothCD()
end

-- ---------------------------------------------------------------------------------------------
-- Native bar suppression, strata layering, template reveal & Refresh entry point
-- ---------------------------------------------------------------------------------------------

function Display:SuppressNative(frames)
    if not self.suppressed then Addon:Trace("Display:SuppressNative") end
    self.suppressed = self.suppressed or {}
    local keep = wipe(suppressKeep)
    for i = 1, #frames do
        local frame = frames[i]
        keep[frame] = true
        if self.suppressed[frame] == nil then self.suppressed[frame] = frame:GetAlpha() end
        local alpha = frame:GetAlpha()
        if not Readable(alpha) or alpha ~= 0 then frame:SetAlpha(0) end
    end
    for frame, alpha in pairs(self.suppressed) do
        if not keep[frame] then frame:SetAlpha(alpha); self.suppressed[frame] = nil end
    end
    self.native = next(self.suppressed) ~= nil or nil
end

function Display:RestoreNative()
    if self.suppressed then Addon:Trace("Display:RestoreNative") end
    self:ClearDirtySlots()
    self.bothCDActive, self.bothCDDirty, self.bothCDNextExpiry = false, true, nil
    self:HideTemplates()
    pcall(Addon.Input.Refresh, Addon.Input, false)
    for frame, alpha in pairs(self.suppressed or {}) do frame:SetAlpha(alpha) end
    self.suppressed, self.native, self.barEditing = nil, nil, nil
    if self.root then
        self:SetLayer(false)
        self._cgpRootAlpha = 1
        self.root:SetAlpha(1)
        self.root:Hide()
    end
end

local function SetStrata(frame, strata)
    frame:SetFrameStrata(strata)
    for _, child in ipairs({ frame:GetChildren() }) do SetStrata(child, strata) end
end

function Display:SetLayer(editing)
    local root = self.root
    if not root then return end
    local strata = "LOW"
    if editing and GamepadActionBarEditFrame then
        strata = Util.StrataAbove(GamepadActionBarEditFrame:GetFrameStrata())
    end
    if self.layerStrata == strata then return end
    self.layerStrata = strata
    SetStrata(root, strata)
end

local function Reveal(store, region)
    if not region or (region.IsShownBase or region.IsShown)(region) then return end
    store[region] = region:GetAlpha()
    region:SetAlpha(0);
    (region.ShowBase or region.Show)(region)
end

function Display:RevealTemplates()
    if InCombatLockdown() or self.revealed then return end
    Addon:Trace("Display:RevealTemplates")
    local store = {}
    self.revealed = store
    Reveal(store, MainActionBar)
    Reveal(store, MultiBarBottomLeft)
    Reveal(store, MultiBarBottomRight)
    if MainActionBar then
        local caps = MainActionBar.EndCaps
        Reveal(store, MainActionBar.BorderArt)
        Reveal(store, caps)
        Reveal(store, caps and caps.LeftEndCap)
        Reveal(store, caps and caps.LeftEndCap and caps.LeftEndCap.Texture)
        Reveal(store, caps and caps.RightEndCap)
        Reveal(store, caps and caps.RightEndCap and caps.RightEndCap.Texture)
    end
end

function Display:HideTemplates()
    for region, alpha in pairs(self.revealed or {}) do
        region:SetAlpha(alpha);
        (region.HideBase or region.Hide)(region)
    end
    self.revealed = nil
end

function Display:Refresh(wanted)
    local native, unit, bars, editing = self:GetBars()
    if not wanted then self.reason = "disabled"; self:RestoreNative(); return false end
    if not native then self.reason = "native missing"; self:RestoreNative(); return false end
    if self:NeedsNativeView(bars, unit, editing) then
        self.reason = "editor flyout"
        self:RestoreNative()
        return false
    end
    if InCombatLockdown() and not self.native and not self.mouseState then
        self.reason = "combat"
        return false
    end
    local needsGeometry = not self.root or Addon.Layout.dirty or self.layoutRevision ~= Addon.Layout.revision
    if needsGeometry then
        self:RevealTemplates()
        self:ResetStockScales()
    end
    local prepared = Addon.Layout:Prepare()
    if not prepared then self:HideTemplates(); self.reason = "layout"; return false end
    self:Create()
    local geometryOK = self:RefreshGeometry()
    self:HideTemplates()
    if not geometryOK then self.reason = "geometry"; self:RestoreNative(); return false end
    self.reason = editing and "shown (action editor)" or "shown"
    self.barEditing = editing
    if editing and Addon.db.padKeyboard == true then
        if not self.editorNoted then
            self.editorNoted = true
            Addon:Print(Addon.L.editorPadNote)
        end
        if not self.editorSnapshot then
            pcall(self.SnapshotEditor, self)
        end
    else
        self.editorNoted = nil
        if self.editorSnapshot and not editing then
            local ok, err = pcall(self.SyncEditor, self)
            if not ok then self.editorSnapshot = nil; Addon:Note("Display:SyncEditor", err) end
        end
    end
    self:Update(unit)
    self:AvoidDefaultStatusOverlap()
    local rootAlpha = self:IsFlyoutOpen(bars, unit) and FLYOUT_ALPHA or 1
    if self._cgpRootAlpha ~= rootAlpha then
        self._cgpRootAlpha = rootAlpha
        self.root:SetAlpha(rootAlpha)
    end
    if editing then
        local faded = { GamepadMainActionBarFrame }
        for _, key in ipairs({ "TopCenteredAnchor", "LeftCenteredAnchor", "RightCenteredAnchor",
            "BottomCenteredAnchor", "LeftIcon", "RightIcon", "CenteredIcons" }) do
            if unit[key] then faded[#faded + 1] = unit[key] end
        end
        self:SuppressNative(faded)
    else
        singleNative[1] = native
        self:SuppressNative(singleNative)
    end
    self:SetLayer(editing)
    if not self.root:IsShown() then self.root:Show() end
    if Addon.Input.disabled then Addon.Input:RestoreAfterError(); return true end
    if editing or self:IsEditing() then
        pcall(Addon.Input.Refresh, Addon.Input, false)
        return true
    end
    local ok, enabled = pcall(Addon.Input.Refresh, Addon.Input, true, native, unit, bars)
    if not ok then
        Addon.Input:Disable(enabled)
        Addon:Note("Input:Refresh", enabled)
    end
    return true
end
