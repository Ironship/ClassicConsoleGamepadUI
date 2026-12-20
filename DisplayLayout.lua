local _, Addon = ...
-- Classic action-bar geometry, compact chrome alignment, scaling, Edit Mode offset translation,
-- status-bar overlap avoidance, and padKeyboard action-editor synchronization.
local Display = Addon.Display
if not Display then return end
local Util = Addon.Util

local UIBox = Util.UIBox
local Readable = Util.IsReadable
local CopyTexture = Display._copyTexture
local SetCachedVertexColor = Display._setCachedVertexColor

local function MoveX(region, left, bottom)
    if not region or not left or not bottom then return end
    local ratio = region.GetEffectiveScale and region:GetEffectiveScale() / UIParent:GetEffectiveScale() or 1
    if not ratio or ratio <= 0 then ratio = 1 end
    local clear = region.ClearAllPointsBase or region.ClearAllPoints
    local set = region.SetPointBase or region.SetPoint
    clear(region)
    set(region, "BOTTOMLEFT", UIParent, "BOTTOMLEFT", left / ratio, bottom / ratio)
end

-- Maps slot index to the stock template slot it occupies on screen (mirrors main row, groups L2+R2 when set).
function Display.PlacementTemplate(slots, i, compact, group)
    if i <= 12 and not compact then return slots[13 - i].template end
    if i <= 8 then return slots[9 - i].template end
    if group and not compact then
        if i >= 33 and i <= 36 then return slots[i - 8].template end
        if i >= 25 and i <= 32 then return slots[i + 4].template end
    end
    return slots[i].template
end

function Display:RefreshGeometry()
    if self.layoutRevision == Addon.Layout.revision then return true end
    for i, slot in ipairs(self.slots) do
        local template = slot.template
        slot:SetScale(1)
        local promptScale = Addon.db.promptScale
        slot.Prompt:SetSize(28 * promptScale, 28 * promptScale)
        slot.Prompt:SetPoint("TOPRIGHT", 4 * promptScale, 4 * promptScale)
        slot.promptLow = nil
        local modifierScale = Addon.db.modifierScale
        for index, glyph in ipairs(slot.Modifiers) do
            glyph:SetSize(20 * modifierScale, 20 * modifierScale)
            glyph:SetPoint("TOPLEFT", ((index - 1) * 13 - 4) * modifierScale, 3 * modifierScale)
        end
        local placeOn = Display.PlacementTemplate(self.slots, i, Addon.Layout.compact, Addon.db.groupBoth)
        if not Addon.Layout:Place(slot, placeOn) then return false end
        for _, entry in ipairs({
            { slot.Background, template.SlotBackground }, { slot.SlotArt, template.SlotArt },
            { slot.Border, template:GetNormalTexture() }, { slot.Checked, template:GetCheckedTexture() },
            { slot.Pushed, template:GetPushedTexture() },
            { slot.Glow, template.SpellHighlightTexture or template:GetHighlightTexture() },
        }) do
            CopyTexture(entry[1], entry[2])
            Addon.Layout:Place(entry[1], entry[2], template, template)
        end
        slot.Background:SetShown(template.SlotBackground and template.SlotBackground:IsShown() or false)
        slot.SlotArt:SetShown(template.SlotArt and template.SlotArt:IsShown() or false)
        slot.Background._cgpTex, slot.SlotArt._cgpTex = nil, nil
        slot._cgpShoulderInit = nil
        Addon.Layout:Place(slot.Icon, template.icon, template, template)
        Addon.Layout:Place(slot.Cooldown, template.cooldown, template, template)
        slot.iconAnchored = nil
        if slot.Mask then
            CopyTexture(slot.Mask, template.IconMask)
            Addon.Layout:Place(slot.Mask, template.IconMask, template, template)
        end
        if template.Count then slot.Count:SetFont(template.Count:GetFont()) end
        if template.Name and template.Name.GetFont and slot.Name then
            local font, size, flags = template.Name:GetFont()
            if font then slot.Name:SetFont(font, size, flags) end
        end
        slot._cgpNameLift = nil
        SetCachedVertexColor(slot.Glow, 1, 0.8, 0.25)
    end
    for i = 1, 2 do
        local shoulder = self.slots[36 + i]
        shoulder:ClearAllPoints()
        local anchorIndex = 13
        if i == 2 then anchorIndex = (Addon.Layout.compact or Addon.db.groupBoth) and 32 or 36 end
        shoulder:SetPoint("BOTTOMLEFT", self.slots[anchorIndex], "TOPLEFT", 0, Addon.db.contextGap)
        if Addon.Layout.compact then
            local class = self.slots[8 + i]
            class:ClearAllPoints()
            class:SetPoint("BOTTOMLEFT", self.slots[14 + i], "TOPLEFT", 0, Addon.db.contextGap)
        end
    end
    for _, entry in ipairs(self.art) do
        CopyTexture(entry.texture, entry.source)
        if not Addon.Layout:Place(entry.texture, entry.source) then return false end
    end
    self:AlignCompactChrome()
    self:ApplyCaps()
    self:ApplyScale(Addon.db.barScale or 1)
    self.offsetX, self.offsetY = 0, 0
    self:Translate(self:GetOffset())
    pcall(self.PlaceTotemBar, self)
    self.layoutRevision = Addon.Layout.revision
    return true
end

-- Moves a default-positioned gamepad status bar only far enough to clear visible classic controls.
function Display:AvoidDefaultStatusOverlap()
    if Addon.db.placeStatusBars ~= false or InCombatLockdown() then return end
    local obstacles = {}
    local function Add(region)
        local left, right, bottom, height = UIBox(region)
        if left then obstacles[#obstacles + 1] = { left, right, bottom, bottom + height } end
    end
    local barLeft, barRight, barBottom, barTop
    local function IncludeBar(region)
        local left, right, bottom, height = UIBox(region)
        if left then
            barLeft = barLeft and math.min(barLeft, left) or left
            barRight = barRight and math.max(barRight, right) or right
            barBottom = barBottom and math.min(barBottom, bottom) or bottom
            barTop = barTop and math.max(barTop, bottom + height) or (bottom + height)
        end
    end
    for i, slot in ipairs(self.slots or {}) do
        if i <= 8 or slot:IsShown() then IncludeBar(slot) end
    end
    for _, entry in ipairs(self.art or {}) do
        local tex = entry.texture
        if tex and tex:IsShown() and (tex.GetAlpha == nil or tex:GetAlpha() > 0) then IncludeBar(tex) end
    end
    if barLeft then obstacles[#obstacles + 1] = { barLeft, barRight, barBottom, barTop } end
    for _, frame in pairs({ BagsBar, MicroMenuContainer }) do
        if frame:IsShown() and frame:GetAlpha() > 0 then Add(frame) end
    end
    local bars = { [1] = MainStatusTrackingBarContainer, [2] = SecondaryStatusTrackingBarContainer }
    local function Default(frame)
        return frame and frame.IsInDefaultPosition and frame:IsInDefaultPosition()
    end
    for i = 1, 2 do
        local frame = bars[i]
        if frame and frame:IsShown() and not Default(frame) then Add(frame) end
    end
    local moved = self.defaultStatusMoved or {}
    self.defaultStatusMoved = moved
    local screenHeight = UIParent and UIParent.GetHeight and UIParent:GetHeight()
    for i = 1, 2 do
        local frame = bars[i]
        if frame and frame:IsShown() and Default(frame) then
            local left, right, bottom, height, scale = UIBox(frame)
            if left and scale > 0 then
                local base = moved[frame]
                local baseLeft, baseBottom = base and base[1] or left, base and base[2] or bottom
                local baseRight = baseLeft + (right - left)
                local target, changed = baseBottom, true
                while changed do
                    changed = false
                    for _, box in ipairs(obstacles) do
                        if baseLeft < box[2] and baseRight > box[1] and target < box[4] + 4 and target + height > box[3] - 4 then
                            target, changed = box[4] + 4, true
                        end
                    end
                end
                if screenHeight and screenHeight > height and target + height > screenHeight then
                    target = screenHeight - height
                end
                if target > baseBottom + 0.5 then
                    if not base then moved[frame] = { baseLeft, baseBottom } end
                    if math.abs(target - bottom) > 0.5 then
                        Addon.Layout:SetBottomLeft(frame, baseLeft / scale, target / scale)
                    end
                elseif base then
                    moved[frame] = nil
                    local snapshot = Addon.Layout.originals and Addon.Layout.originals[frame]
                    if not (snapshot and Addon.Layout.Apply and Addon.Layout.Apply(frame, snapshot)) then
                        Addon.Layout:SetBottomLeft(frame, baseLeft / scale, baseBottom / scale)
                    end
                    target = baseBottom
                end
                obstacles[#obstacles + 1] = { baseLeft, baseRight, target, target + height }
            end
        end
    end
end

function Display:AlignCompactChrome()
    if not Addon.Layout.compact then
        local border = self.art and self.art[1] and self.art[1].texture
        if border then border:SetWidth(border:GetWidth() - (Addon.Layout.cutWidth or 0)) end
        if Addon.db.hideMenu == true then self:PlaceMicroMenuRight() end
        return
    end
    local boxes = {}
    for i, slot in ipairs(self.slots) do
        local regionLeft, regionRight, bottom = UIBox(slot)
        if regionLeft then boxes[i] = { regionLeft, regionRight, bottom } end
    end
    local function Span(indices)
        local spanLeft, spanRight
        for _, i in ipairs(indices) do
            local box = boxes[i]
            if box then
                spanLeft = spanLeft and math.min(spanLeft, box[1]) or box[1]
                spanRight = spanRight and math.max(spanRight, box[2]) or box[2]
            end
        end
        return spanLeft, spanRight
    end
    local bottomLeft, bottomRight = Span({ 1, 2, 3, 4, 5, 6, 7, 8 })
    local upperLeft, upperRight = Span({ 13, 14, 15, 16, 17, 18, 19, 20, 25, 26, 27, 28, 29, 30, 31, 32 })
    if not bottomLeft or not upperLeft then
        self:PlaceMicroMenuRight()
        return
    end
    local dx = bottomLeft - upperLeft
    for _, range in ipairs({ { 9, 10 }, { 13, 38 } }) do
        for i = range[1], range[2] do
            local box = boxes[i]
            if box then box[1], box[2] = box[1] + dx, box[2] + dx end
        end
    end
    upperLeft, upperRight = upperLeft + dx, upperRight + dx

    local bagsLeft, bagsBottom, bagsScale, bagsRight
    if BagsBar and BagsBar:IsShown() and not Addon.Layout:Keeps(BagsBar) then
        local regionLeft, regionRight, bottom, _, scale = UIBox(BagsBar)
        if regionLeft then
            local gap = boxes[20] and boxes[25] and math.max(0, boxes[25][1] - boxes[20][2]) or 0
            bagsLeft = math.max(bottomRight + gap, upperRight - (regionRight - regionLeft))
            bagsRight, bagsBottom, bagsScale = bagsLeft + regionRight - regionLeft, bottom, scale
        end
    end

    local left, right = math.min(bottomLeft, upperLeft), math.max(bottomRight, upperRight, bagsRight or bottomRight)
    local shouldersLeft, shouldersRight = Span({ 37, 38 })
    if shouldersLeft then left, right = math.min(left, shouldersLeft), math.max(right, shouldersRight) end

    local buttonScale = (MainActionBar and MainActionBar:GetEffectiveScale() or UIParent:GetEffectiveScale()) / UIParent:GetEffectiveScale()
    local overlap, pad = 30 * buttonScale, 6 * buttonScale
    local border, leftTex, rightTex = self.art[1] and self.art[1].texture, self.art[2] and self.art[2].texture, self.art[3] and self.art[3].texture
    local leftLeft, leftRight = UIBox(leftTex)
    local rightLeft, rightRight = UIBox(rightTex)
    local borderLeft, borderRight, borderBottom, _, borderScale = UIBox(border)
    local statusPoints = {}
    for _, frame in pairs({ MainStatusTrackingBarContainer, SecondaryStatusTrackingBarContainer }) do
        local frameLeft, _, bottom, _, scale = UIBox(frame)
        if frameLeft and not Addon.Layout:Keeps(frame) then statusPoints[frame] = { frameLeft, bottom, scale } end
    end

    local leftShift = leftRight and ((left + overlap) - leftRight) or 0
    local rightShift = rightLeft and ((right - overlap) - rightLeft) or 0
    local outerLeft = (leftLeft or left) + leftShift
    local outerRight = (rightRight or right) + rightShift
    local centerShift = UIParent:GetWidth() / 2 - (outerLeft + outerRight) / 2

    for i, slot in ipairs(self.slots) do
        local box = boxes[i]
        if box then MoveX(slot, box[1] + centerShift, box[3]) end
    end
    local snapshot = {}
    for _, entry in ipairs(self.art) do
        local region = entry.texture
        if region and not snapshot[region] then
            local regionLeft, _, bottom = UIBox(region)
            if regionLeft then snapshot[region] = { regionLeft, bottom } end
        end
    end
    for region, point in pairs(snapshot) do
        local shift = centerShift
        if region == leftTex then shift = centerShift + leftShift
        elseif region == rightTex then shift = centerShift + rightShift end
        MoveX(region, point[1] + shift, point[2])
    end
    if border and borderLeft and borderRight and borderScale and borderScale > 0 then
        local fittedLeft = math.max(borderLeft, left - pad) + centerShift
        local fittedRight = math.min(borderRight, right + pad) + centerShift
        if fittedRight > fittedLeft then
            MoveX(border, fittedLeft, borderBottom)
            border:SetWidth((fittedRight - fittedLeft) / borderScale)
        end
    end

    local span = right - left
    for _, frame in pairs({ MainStatusTrackingBarContainer, SecondaryStatusTrackingBarContainer }) do
        local point = statusPoints[frame]
        if point and point[3] > 0 then
            Addon.Layout:SetStatusWidth(frame, span / point[3])
            Addon.Layout:SetBottomLeft(frame, (left + centerShift) / point[3], point[2] / point[3])
        end
    end
    if bagsLeft and bagsScale and bagsScale > 0 then
        Addon.Layout:SetBottomLeft(BagsBar, (bagsLeft + centerShift) / bagsScale, bagsBottom / bagsScale)
    end
    self:PlaceMicroMenuRight()
end

local TOTEM_CLEARANCE = { 9, 10 }
for i = 13, 38 do TOTEM_CLEARANCE[#TOTEM_CLEARANCE + 1] = i end

function Display:PlaceTotemBar()
    local left = UIBox(self.slots[1])
    local top
    for _, i in ipairs(TOTEM_CLEARANCE) do
        local _, _, bottom, height = UIBox(self.slots[i])
        if bottom and (not top or bottom + height > top) then top = bottom + height end
    end
    if left and top then Addon.Layout:PlaceTotemBar(left, top) end
end

function Display:AnchorFramerate(hidden)
    local frame = FramerateFrame
    if not frame then return end
    if hidden then
        pcall(function()
            frame:ClearAllPoints()
            frame:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -5, Addon.db.menuBottom)
        end)
        self.fpsMoved = true
    elseif self.fpsMoved then
        self.fpsMoved = nil
        pcall(function()
            if MicroMenu and MicroMenu.UpdateFramerateFrameAnchor then
                MicroMenu:UpdateFramerateFrameAnchor(FrameUtil.GetScreenQuadrant(MicroMenuContainer))
            end
        end)
    end
end

function Display:PlaceMicroMenuRight()
    local menu = MicroMenuContainer
    if not menu then return end
    local scale = menu:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if not scale or scale <= 0 then return end
    local width, height = menu:GetWidth() * scale, menu:GetHeight() * scale
    if not width or width < 8 or not height or height < 8 then return end
    if Addon.db.hideMenu == true then
        Addon.Layout:UnhookFrom(menu)
        menu:SetAlpha(0)
        self:AnchorFramerate(true)
        if menu.IsClampedToScreen and menu:IsClampedToScreen() then
            menu:SetClampedToScreen(false)
            self.menuUnclamped = true
        end
        Addon.Layout:SetBottomLeft(menu, (UIParent:GetWidth() + 64) / scale, Addon.db.menuBottom / scale)
        return
    end
    if menu:GetAlpha() ~= 1 then menu:SetAlpha(1) end
    if self.menuUnclamped then menu:SetClampedToScreen(true); self.menuUnclamped = nil end
    self:AnchorFramerate(false)
    if Addon.Layout:Keeps(menu) then return end
    local margin = Addon.db.menuRight
    local x = math.max(margin, UIParent:GetWidth() - width - margin)
    Addon.Layout:SetBottomLeft(menu, x / scale, Addon.db.menuBottom / scale)
end

function Display:ApplyCaps()
    local art = self.art
    if not art then return end
    if art[2] then art[2].texture:SetShown(Addon.db.showLeftCap ~= false) end
    if art[3] then art[3].texture:SetShown(Addon.db.showRightCap ~= false) end
end

local function RecordStockScale(self, frame, scale)
    local base = frame:GetScale()
    local scaled = base * scale
    local setScale = frame.SetScaleBase or frame.SetScale
    setScale(frame, scaled)
    self.stockScales = self.stockScales or {}
    self.stockScales[frame] = { base = base, applied = scaled }
end

function Display:ApplyScale(scale)
    if not scale or math.abs(scale - 1) < 0.001 then return end
    local own, stock = self:Regions()
    local boxes, left, right, bottom = {}, nil, nil, nil
    for index, region in ipairs(own) do
        local regionLeft, regionRight, regionBottom, height = UIBox(region)
        if regionLeft then
            boxes[#boxes + 1] = { region, regionLeft, regionRight, regionBottom, height }
            local slot = index <= #self.slots
            local spare = slot and Addon.Layout.compact
                and ((index >= 11 and index <= 12) or (index >= 21 and index <= 24) or (index >= 33 and index <= 36))
            if not spare then
                left, right = math.min(left or regionLeft, regionLeft), math.max(right or regionRight, regionRight)
                bottom = math.min(bottom or regionBottom, regionBottom)
            end
        end
    end
    if not left then return end
    local stockBoxes = {}
    for _, frame in ipairs(stock) do
        local frameLeft, frameRight, frameBottom, _, ratio = UIBox(frame)
        if frameLeft and ratio > 0 then stockBoxes[#stockBoxes + 1] = { frame, frameLeft, frameRight, frameBottom, ratio } end
    end
    local pivotX, pivotY = (left + right) / 2, bottom
    local function X(x) return pivotX + (x - pivotX) * scale end
    local function Y(y) return pivotY + (y - pivotY) * scale end
    for _, box in ipairs(boxes) do
        local region = box[1]
        if region:IsObjectType("Frame") then
            region:SetScale(scale)
        else
            region:SetSize((box[3] - box[2]) * scale, box[5] * scale)
        end
        MoveX(region, X(box[2]), Y(box[4]))
    end
    for _, box in ipairs(stockBoxes) do
        local frame, ratio = box[1], box[5] * scale
        RecordStockScale(self, frame, scale)
        Addon.Layout:SetBottomLeft(frame, X(box[2]) / ratio, Y(box[4]) / ratio)
    end
    local menu = MicroMenuContainer
    if Addon.Layout.compact and menu and Addon.db.hideMenu ~= true and not Addon.Layout:Keeps(menu) then
        RecordStockScale(self, menu, scale)
        self:PlaceMicroMenuRight()
    end
end

function Display:ResetStockScales()
    if InCombatLockdown() then return end
    for frame, saved in pairs(self.stockScales or {}) do
        if math.abs(frame:GetScale() - saved.applied) < 0.0001 then
            (frame.SetScaleBase or frame.SetScale)(frame, saved.base)
        end
    end
    self.stockScales = nil
end

function Display:GetOffset()
    return (Addon.db.barX or 0) + (self.dragX or 0), (Addon.db.barY or 0) + (self.dragY or 0)
end

local function TravellingFrames()
    local frames = {}
    for _, frame in pairs({ MainStatusTrackingBarContainer, SecondaryStatusTrackingBarContainer }) do
        if frame and not Addon.Layout:Keeps(frame) then frames[#frames + 1] = frame end
    end
    if BagsBar and BagsBar:IsShown() and not Addon.Layout:Keeps(BagsBar) then
        frames[#frames + 1] = BagsBar
    end
    if not Addon.Layout.compact and MicroMenuContainer and Addon.db.hideMenu ~= true
        and MicroMenuContainer:IsShown() and not Addon.Layout:Keeps(MicroMenuContainer) then
        frames[#frames + 1] = MicroMenuContainer
    end
    return frames
end

function Display:Regions()
    local own, stock = {}, {}
    for _, slot in ipairs(self.slots or {}) do own[#own + 1] = slot end
    for _, entry in ipairs(self.art or {}) do own[#own + 1] = entry.texture end
    for _, frame in ipairs(TravellingFrames()) do
        if frame then stock[#stock + 1] = frame end
    end
    return own, stock
end

function Display:Translate(dx, dy)
    dx, dy = dx or 0, dy or 0
    if math.abs(dx) < 0.01 and math.abs(dy) < 0.01 then return end
    local own, stock = self:Regions()
    local places = {}
    for _, list in ipairs({ own, stock }) do
        for _, region in ipairs(list) do
            local left, _, bottom, _, scale = UIBox(region)
            if left and scale and scale > 0 then places[#places + 1] = { region, left, bottom, scale, list == stock } end
        end
    end
    for _, place in ipairs(places) do
        local region, left, bottom, scale = place[1], place[2] + dx, place[3] + dy, place[4]
        if place[5] then
            Addon.Layout:SetBottomLeft(region, left / scale, bottom / scale)
        else
            MoveX(region, left, bottom)
        end
    end
    self.offsetX, self.offsetY = (self.offsetX or 0) + dx, (self.offsetY or 0) + dy
end

function Display:FollowOffset()
    if not self.root or not self.root:IsShown() or not self.offsetX or InCombatLockdown() then return end
    local x, y = self:GetOffset()
    self:Translate(x - self.offsetX, y - self.offsetY)
end

function Display:Bounds()
    if not self.root or not self.root:IsShown() then return end
    local own, stock = self:Regions()
    local left, bottom, right, top
    for _, list in ipairs({ own, stock }) do
        for _, region in ipairs(list) do
            if region:IsShown() and (region.GetAlpha == nil or region:GetAlpha() > 0) then
                local regionLeft, regionRight, regionBottom, height = UIBox(region)
                if regionLeft then
                    left = math.min(left or regionLeft, regionLeft)
                    right = math.max(right or regionRight, regionRight)
                    bottom = math.min(bottom or regionBottom, regionBottom)
                    top = math.max(top or regionBottom + height, regionBottom + height)
                end
            end
        end
    end
    if left then return left, bottom, right, top end
end

-- ---------------------------------------------------------------------------------------------
-- Action editor <-> keyboard bar sync when padKeyboard is enabled
-- ---------------------------------------------------------------------------------------------

local function ActionState(slot)
    local kind, id, sub = GetActionInfo(slot)
    return tostring(kind) .. ":" .. tostring(id) .. ":" .. tostring(sub)
end

local function PickupFlyout(flyoutID)
    if not flyoutID or not C_SpellBook or not C_SpellBook.GetNumSpellBookSkillLines or not Enum or not Enum.SpellBookSpellBank then
        return
    end
    local bank = Enum.SpellBookSpellBank.Player
    local flyoutType = Enum.SpellBookItemType and Enum.SpellBookItemType.Flyout
    if not flyoutType then return end
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() or 0 do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if info and info.itemIndexOffset and info.numSpellBookItems then
            for i = 1, info.numSpellBookItems do
                local idx = info.itemIndexOffset + i
                local item = C_SpellBook.GetSpellBookItemInfo(idx, bank)
                if item and item.itemType == flyoutType and item.actionID == flyoutID then
                    C_SpellBook.PickupSpellBookItem(idx, bank)
                    return
                end
            end
        end
    end
end

local function PickupMount(mountID)
    if not C_MountJournal or not C_MountJournal.Pickup then return end
    if mountID == 0 then C_MountJournal.Pickup(0); return end
    if C_MountJournal.GetDisplayedMountID and C_MountJournal.GetNumDisplayedMounts then
        for i = 1, C_MountJournal.GetNumDisplayedMounts() or 0 do
            if C_MountJournal.GetDisplayedMountID(i) == mountID then
                C_MountJournal.Pickup(i)
                return
            end
        end
    end
    if C_MountJournal.GetMountInfoByID and C_Spell and C_Spell.PickupSpell then
        local _, spellID = C_MountJournal.GetMountInfoByID(mountID)
        if spellID then C_Spell.PickupSpell(spellID) end
    end
end

local function PickupCompanionBySpell(subType, spellID)
    if not subType or not PickupCompanion or not GetNumCompanions or not GetCompanionInfo then return end
    for i = 1, GetNumCompanions(subType) or 0 do
        local _, _, id = GetCompanionInfo(subType, i)
        if id == spellID then
            PickupCompanion(subType, i)
            return
        end
    end
end

local function PickupCopy(slot)
    local kind, id, subType = GetActionInfo(slot)
    ClearCursor()
    if not id then return false end
    if kind == "spell" then
        local pick = (C_Spell and C_Spell.PickupSpell) or PickupSpell
        if pick then pick(id) end
    elseif kind == "item" then
        local pick = (C_Item and C_Item.PickupItem) or PickupItem
        if pick then pick(id) end
    elseif kind == "macro" then PickupMacro(id)
    elseif kind == "flyout" then PickupFlyout(id)
    elseif kind == "summonmount" then PickupMount(id)
    elseif kind == "summonpet" and C_PetJournal and C_PetJournal.PickupPet then C_PetJournal.PickupPet(id)
    elseif kind == "companion" then PickupCompanionBySpell(subType, id)
    elseif kind == "equipmentset" and C_EquipmentSet and C_EquipmentSet.PickupEquipmentSet then
        local setID = type(id) == "string" and C_EquipmentSet.GetEquipmentSetID and C_EquipmentSet.GetEquipmentSetID(id) or id
        if setID then C_EquipmentSet.PickupEquipmentSet(setID) end
    end
    return GetCursorInfo() ~= nil
end

function Display:EditorPairs()
    local native = GamepadMainActionBarFrame
    local base = native and native.PageUnit and native.PageUnit.actionBars
    if not base or not self.slots then return end
    local pairsList = {}
    for group, key in ipairs({ "topBar", "leftBar", "rightBar", "bottomBar" }) do
        local bar = base[key]
        for index = 1, 8 do
            local button = bar and bar.actionButtons and bar.actionButtons[index]
            local pageSlot = button and button.GetGamepadPageUnitSlotID and button:GetGamepadPageUnitSlotID()
            if pageSlot and GamepadActionBarBindingUtil.IsBindablePageUnitSlotID(pageSlot) then
                local storage = GamepadActionBarBindingUtil.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID(1, pageSlot)
                local place = Addon.Input.PadSlot(group, index)
                local template = place and self.slots[place] and self.slots[place].template
                local action = template and template.action
                if storage and Readable(action) and type(action) == "number" and action > 0 then
                    pairsList[#pairsList + 1] = { storage, action }
                end
            end
        end
    end
    return pairsList
end

function Display:SnapshotEditor()
    if InCombatLockdown() or GetCursorInfo() then return end
    local list = self:EditorPairs()
    if not list then return end
    local snapshot = {}
    for _, pair in ipairs(list) do
        local storage, action = pair[1], pair[2]
        if ActionState(storage) ~= ActionState(action) then
            if GetActionInfo(action) then
                if PickupCopy(action) then
                    PlaceAction(storage)
                elseif GetActionInfo(storage) then
                    PickupAction(storage)
                end
            elseif GetActionInfo(storage) then
                PickupAction(storage)
            end
            ClearCursor()
        end
        snapshot[storage] = ActionState(storage)
    end
    self.editorSnapshot = snapshot
end

function Display:SyncEditor()
    local snapshot = self.editorSnapshot
    if not snapshot or InCombatLockdown() or GetCursorInfo() then return end
    self.editorSnapshot = nil
    local moved = 0
    for _, pair in ipairs(self:EditorPairs() or {}) do
        local storage, action = pair[1], pair[2]
        local before = snapshot[storage]
        if before and ActionState(storage) ~= before then
            if GetActionInfo(storage) then
                if not PickupCopy(storage) then PickupAction(storage) end
                PlaceAction(action)
            else
                PickupAction(action)
            end
            ClearCursor()
            moved = moved + 1
        end
    end
    if moved > 0 then
        if Addon.Input then Addon.Input.flyoutsDirty = true end
        Display:InvalidateFlyoutCache()
        Addon:Print(Addon.L.editorSynced:format(moved))
        Addon:QueueRefresh(true)
    end
end
