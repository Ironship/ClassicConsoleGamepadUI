local _, Addon = ...
-- Radial Wheel HUD: translucent glass styling, layered backdrop opacity, slot frames,
-- cooldown/usability rendering, stick selection, countdown bar, fill editor, and tooltips.
local Wheels = Addon.Wheels
if not Wheels then return end
local Util = Addon.Util

local COUNT = Wheels.COUNT
local SLOTS = Wheels.SLOTS
local STEP = Wheels.STEP
local RADIUS = 128
local GCD_SECONDS = 2

local function Text(key) return Addon.L[key] end

-- ---------------------------------------------------------------------------------------------
-- Visual Theme (single source of truth for wheel & dock colors and semi-transparencies)
-- ---------------------------------------------------------------------------------------------

-- Surface alphas below are base opacities multiplied by wheelBackdropAlpha (default 0.70), so
-- spell icons, cooldown sweeps, and typography stay 100% crisp while surfaces remain translucent.
local THEME = {
    -- Wedge fills (Wedge30.tga floats directly with no opaque backing disc behind it).
    wedge = {
        filled   = { 0.05, 0.05, 0.08, 0.78 },
        empty    = { 0.04, 0.04, 0.07, 0.36 },
        selected = { 0.84, 0.64, 0.22, 0.72 },
        active   = { 0.55, 0.42, 0.14, 0.74 },
        dim      = { 0.52, 0.40, 0.18, 0.48 },
        drop     = { 0.16, 0.58, 0.28, 0.78 },
        blocked  = { 0.62, 0.16, 0.14, 0.78 },
    },
    -- Round-mode slot rings (also drives dock mini-wheel slot bezels).
    ring = {
        filled   = { 0.64, 0.52, 0.32, 0.90 },
        empty    = { 0.55, 0.45, 0.28, 0.32 },
        selected = { 1.00, 0.82, 0.38, 1.00 },
        active   = { 1.00, 0.85, 0.25, 1.00 },
        dim      = { 0.74, 0.58, 0.28, 0.85 },
        drop     = { 0.45, 0.96, 0.52, 1.00 },
        blocked  = { 0.96, 0.34, 0.30, 1.00 },
    },
    -- Crisp 3px bezel around filled icons in wedge mode when highlighted.
    iconBezel = {
        selected = { 1.00, 0.82, 0.38, 0.94 },
        active   = { 1.00, 0.84, 0.28, 0.80 },
        dim      = { 0.78, 0.62, 0.30, 0.65 },
        drop     = { 0.45, 0.96, 0.52, 0.95 },
        blocked  = { 0.96, 0.34, 0.30, 0.95 },
    },
    -- Round-mode & hub surfaces (scaled by backdropAlpha).
    roundRim    = { 0.62, 0.50, 0.28, 0.34 },
    roundDisc   = { 0.03, 0.03, 0.05, 0.58 },
    roundHub    = { 0.02, 0.02, 0.04, 0.44 },
    wedgeHub    = { 0.03, 0.03, 0.05, 0.26 },
    editHub     = { 0.04, 0.035, 0.05, 0.72 },
    slotDiscOn  = { 0.05, 0.05, 0.07, 0.86 },
    slotDiscOff = { 0.04, 0.04, 0.06, 0.42 },
    emptyDot    = { 0.82, 0.78, 0.70, 0.26 },
    bandFill    = { 0.03, 0.03, 0.05, 0.80 },
    bandLine    = { 0.86, 0.72, 0.42, 0.76 },
    dotActive   = { 1.00, 0.82, 0.30, 1.00 },
    dotIdle     = { 0.56, 0.60, 0.66, 0.46 },
    timerTrack  = { 0.02, 0.02, 0.03, 0.50 },
    timerFill   = { 1.00, 0.82, 0.38, 0.95 },
    nameActive  = { 1.00, 0.88, 0.54 },
    nameEmpty   = { 0.64, 0.64, 0.68 },
    descColor   = { 0.85, 0.86, 0.90 },
    hintColor   = { 0.74, 0.70, 0.62 },
}
Wheels.THEME = THEME

function Wheels:Wedges()
    return Addon.db.wheelWedges ~= false
end

function Wheels:BackdropAlpha()
    local v = Addon.db and Addon.db.wheelBackdropAlpha
    if type(v) ~= "number" or v ~= v then return 0.70 end
    return Util.Clamp(v, 0.15, 1.0)
end

local function WheelOf(frame)
    return frame.wheel or Wheels.open or 1
end
Wheels.WheelOf = WheelOf

local function SlotOffset(slot, radius)
    local angle = math.rad((slot - 1) * STEP)
    radius = radius or RADIUS
    return radius * math.sin(angle), radius * math.cos(angle)
end

-- ---------------------------------------------------------------------------------------------
-- Slot frame builder & interaction wiring
-- ---------------------------------------------------------------------------------------------

function Wheels.CreateSlotFrame(parent, slot, size, radius)
    size = size or 52
    local frame = CreateFrame("Button", nil, parent)
    frame:SetSize(size, size)
    local x, y = SlotOffset(slot, radius)
    frame:SetPoint("CENTER", parent, "CENTER", x, y)

    -- Round-mode slot chrome (hidden in wedge mode).
    frame.Ring = Util.Circle(frame, size + 6, 0.64, 0.52, 0.32, 0.90, "BACKGROUND", 1)
    frame.Ring:SetPoint("CENTER")
    frame.Disc = Util.Circle(frame, size, 0.05, 0.05, 0.07, 0.86, "BACKGROUND", 2)
    frame.Disc:SetPoint("CENTER")

    -- Wedge-mode accents: thin gold bezel behind selected filled icon, subtle dot when empty.
    frame.SelectRing = Util.Circle(frame, size + 8, 1.00, 0.82, 0.38, 0.94, "BACKGROUND", 5)
    frame.SelectRing:SetPoint("CENTER")
    frame.SelectRing:Hide()
    frame.EmptyDot = Util.Circle(frame, size >= 40 and 6 or 4, 0.82, 0.78, 0.70, 0.26, "ARTWORK", 0)
    frame.EmptyDot:SetPoint("CENTER")
    frame.EmptyDot:Hide()

    frame.Icon = frame:CreateTexture(nil, "ARTWORK", nil, 1)
    frame.Icon:SetSize(size - 6, size - 6)
    frame.Icon:SetPoint("CENTER")
    frame.Icon:SetTexCoord(0.09, 0.91, 0.09, 0.91)
    local mask = frame:CreateMaskTexture()
    mask:SetTexture(Util.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(frame.Icon)
    frame.Icon:AddMaskTexture(mask)

    local cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    cooldown:SetAllPoints(frame.Icon)
    cooldown:SetDrawEdge(false)
    cooldown:SetHideCountdownNumbers(size < 40)
    pcall(cooldown.EnableMouse, cooldown, false)
    pcall(cooldown.SetDrawBling, cooldown, false)
    pcall(cooldown.SetSwipeTexture, cooldown, Util.CIRCLE_MASK, 0, 0, 0, 0.64)
    pcall(cooldown.SetScript, cooldown, "OnCooldownDone", function() Wheels.stateDirty = true end)
    frame.Cooldown = cooldown

    local labels = CreateFrame("Frame", nil, frame)
    labels:SetAllPoints(frame)
    labels:SetFrameLevel(cooldown:GetFrameLevel() + 2)
    pcall(labels.EnableMouse, labels, false)

    frame.FlyoutArrow = labels:CreateTexture(nil, "OVERLAY", nil, 2)
    frame.FlyoutArrow:SetSize(size >= 40 and 15 or 10, size >= 40 and 6 or 4)
    frame.FlyoutArrow:SetPoint("TOP", frame, "TOP", 0, size >= 40 and 4 or 3)
    if frame.FlyoutArrow.SetAtlas then frame.FlyoutArrow:SetAtlas("UI-HUD-ActionBar-Flyout", false) end
    frame.FlyoutArrow:Hide()

    if size >= 40 then
        frame.Number = Addon.Fonts:String(labels, "OVERLAY", "HighlightSmall")
        frame.Number:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -2, -2)
        frame.Count = labels:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        frame.Count:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    end
    frame.slot = slot
    return frame
end

function Wheels:WireSlot(frame)
    local slot = frame.slot
    frame:RegisterForDrag("LeftButton")
    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame:SetScript("OnReceiveDrag", function()
        self.lastDragAt = GetTime()
        self:Trace("slot %d of wheel %s got OnReceiveDrag", slot, tostring(WheelOf(frame)))
        self:Place(WheelOf(frame), slot)
    end)
    frame:SetScript("OnDragStart", function()
        self:Trace("slot %d of wheel %s got OnDragStart", slot, tostring(WheelOf(frame)))
        self:Remove(WheelOf(frame), slot, true)
    end)
    frame:SetScript("OnClick", function(_, button)
        local wheel = WheelOf(frame)
        self:Trace("slot %d of wheel %s got OnClick %s, cursor=%s", slot, tostring(wheel), tostring(button), tostring((GetCursorInfo())))
        if self.lastDragAt and GetTime() - self.lastDragAt < 0.05 then return end
        if GetCursorInfo() then self:Place(wheel, slot)
        elseif button == "RightButton" then self:Remove(wheel, slot, false) end
    end)
    frame:SetScript("OnEnter", function(f)
        local wheel = WheelOf(frame)
        if self:IsPetWheel(wheel) then
            self:Tooltip(f, self:PetSlot(wheel, slot), true)
        else
            self:Tooltip(f, self:Get(wheel, slot))
        end
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.OnSmartNavClick = function()
        if GetCursorInfo() then self:Place(WheelOf(frame), slot) else self:Remove(WheelOf(frame), slot, true) end
        return true
    end
    frame.MouseDown = function() end
    frame.MouseUp = function(_, button)
        if button == "RightButton" then self:Remove(WheelOf(frame), slot, false) end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Feathered 3-segment translucent banner (22% left fade | 56% flat center | 22% right fade)
-- ---------------------------------------------------------------------------------------------

local function CreateBand(parent, width, height)
    local band = CreateFrame("Frame", nil, parent)
    band:SetSize(width, height)
    local wing = math.floor(width * 0.22)

    local left = band:CreateTexture(nil, "BACKGROUND")
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(wing)

    local right = band:CreateTexture(nil, "BACKGROUND")
    right:SetPoint("TOPRIGHT")
    right:SetPoint("BOTTOMRIGHT")
    right:SetWidth(wing)

    local mid = band:CreateTexture(nil, "BACKGROUND")
    mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
    mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    mid:SetTexture(Util.WHITE)

    local function Hairline(anchorL, anchorR)
        local l = band:CreateTexture(nil, "BORDER")
        l:SetHeight(1)
        l:SetPoint(anchorL)
        l:SetWidth(wing)

        local r = band:CreateTexture(nil, "BORDER")
        r:SetHeight(1)
        r:SetPoint(anchorR)
        r:SetWidth(wing)

        local c = band:CreateTexture(nil, "BORDER")
        c:SetHeight(1)
        c:SetPoint("LEFT", l, "RIGHT")
        c:SetPoint("RIGHT", r, "LEFT")
        c:SetTexture(Util.WHITE)
        return { l = l, c = c, r = r }
    end

    band.fill = { l = left, c = mid, r = right }
    band.lines = { Hairline("TOPLEFT", "TOPRIGHT"), Hairline("BOTTOMLEFT", "BOTTOMRIGHT") }
    return band
end

local function PaintBand(band, backdropAlpha)
    local f = THEME.bandFill
    local a = f[4] * backdropAlpha
    Util.SetHorizontalGradient(band.fill.l, f[1], f[2], f[3], 0, a)
    band.fill.c:SetVertexColor(f[1], f[2], f[3], a)
    Util.SetHorizontalGradient(band.fill.r, f[1], f[2], f[3], a, 0)

    local l = THEME.bandLine
    local la = l[4] * (0.45 + 0.55 * backdropAlpha)
    for _, line in ipairs(band.lines) do
        Util.SetHorizontalGradient(line.l, l[1], l[2], l[3], 0, la)
        line.c:SetVertexColor(l[1], l[2], l[3], la)
        Util.SetHorizontalGradient(line.r, l[1], l[2], l[3], la, 0)
    end
end

-- ---------------------------------------------------------------------------------------------
-- HUD creation, layout, style & painting
-- ---------------------------------------------------------------------------------------------

function Wheels:CreateHUD()
    if self.hud then return end
    local hud = CreateFrame("Frame", "ClassicConsoleGamepadUIWheel", UIParent)
    hud:SetSize(360, 360)
    hud:SetFrameStrata("HIGH")
    hud:EnableMouse(false)
    hud:Hide()

    -- Backdrop rings: Rim & Disc are shown only in round mode (never stacked behind wedges).
    hud.Rim = Util.Circle(hud, 366, 0.62, 0.50, 0.28, 0.34, "BACKGROUND", 0)
    hud.Rim:SetPoint("CENTER")
    hud.Disc = Util.Circle(hud, 360, 0.03, 0.03, 0.05, 0.58, "BACKGROUND", 1)
    hud.Disc:SetPoint("CENTER")
    hud.Hub = Util.Circle(hud, 134, 0.03, 0.03, 0.05, 0.26, "BACKGROUND", 2)
    hud.Hub:SetPoint("CENTER")

    -- Child frame above slots & bands so center/bottom text is never obscured.
    local text = CreateFrame("Frame", nil, hud)
    text:SetAllPoints(hud)
    text:SetFrameLevel(hud:GetFrameLevel() + 5)
    hud.Text = text

    hud.Name = Addon.Fonts:String(text, "OVERLAY", "Normal")
    hud.Name:SetPoint("CENTER", hud, "CENTER", 0, 12)
    hud.Name:SetWidth(124)

    hud.Description = Addon.Fonts:String(text, "OVERLAY", "HighlightSmall")
    hud.Description:SetJustifyH("CENTER")
    hud.Description:SetWordWrap(true)
    hud.Description:SetTextColor(THEME.descColor[1], THEME.descColor[2], THEME.descColor[3])
    pcall(hud.Description.SetMaxLines, hud.Description, 2)

    hud.Hint = Addon.Fonts:String(text, "OVERLAY", "HighlightSmall")
    hud.Hint:SetPoint("TOP", hud.Name, "BOTTOM", 0, -6)
    hud.Hint:SetWidth(124)
    hud.Hint:SetTextColor(THEME.hintColor[1], THEME.hintColor[2], THEME.hintColor[3])

    hud.Wedges = {}
    for slot = 1, SLOTS do
        local wedge = hud:CreateTexture(nil, "BACKGROUND", nil, 3)
        wedge:SetTexture(Wheels.WEDGE_FILE)
        wedge:SetSize(360, 360)
        wedge:SetPoint("CENTER")
        wedge:SetRotation(-math.rad((slot - 1) * STEP))
        hud.Wedges[slot] = wedge
    end

    hud.Top = CreateBand(hud, 420, 62)
    hud.Top:SetPoint("BOTTOM", hud, "TOP", 0, 16)
    hud.Top.Title = Addon.Fonts:String(hud.Top, "OVERLAY", "Normal")
    hud.Top.Title:SetPoint("TOP", 0, -10)
    hud.Top.Dots = {}
    for page = 1, COUNT do
        local dot = Util.Circle(hud.Top, 10, 0.56, 0.60, 0.66, 0.46, "ARTWORK", 1)
        dot:SetPoint("CENTER", hud.Top, "BOTTOM", (page - (COUNT + 1) / 2) * 20, 18)
        hud.Top.Dots[page] = dot
    end
    hud.Top.LB = Addon.Fonts:String(hud.Top, "OVERLAY", "HighlightSmall")
    hud.Top.LB:SetPoint("CENTER", hud.Top, "BOTTOM", -(COUNT + 1) * 10 - 18, 18)
    hud.Top.RB = Addon.Fonts:String(hud.Top, "OVERLAY", "HighlightSmall")
    hud.Top.RB:SetPoint("CENTER", hud.Top, "BOTTOM", (COUNT + 1) * 10 + 18, 18)

    hud.Bottom = CreateBand(hud, 420, 74)
    hud.Bottom:SetPoint("TOP", hud, "BOTTOM", 0, -16)

    hud.slots = {}
    for slot = 1, SLOTS do
        local frame = Wheels.CreateSlotFrame(hud, slot)
        frame.action = Wheels.ActionOf(1, slot)
        frame.hudIndex = slot
        frame.Wedge = hud.Wedges[slot]
        hud.slots[slot] = frame
        frame:EnableMouse(false)
        self:WireSlot(frame)
    end
    self:SetNumbers(hud.slots, true)

    hud:SetScript("OnHide", function()
        if self.previewing then
            self.previewing = nil
            self:SetEditing(false)
        end
    end)
    hud:RegisterEvent("PLAYER_REGEN_DISABLED")
    hud:RegisterEvent("PLAYER_REGEN_ENABLED")
    hud:SetScript("OnEvent", function(f, event)
        if event == "PLAYER_REGEN_DISABLED" and self.previewing then
            self.clearPadOnCombatEnd = true
            self:Preview(false)
        elseif event == "PLAYER_REGEN_ENABLED" and self.clearPadOnCombatEnd then
            self.clearPadOnCombatEnd = nil
            if not self.previewing and f.EnableGamePadButton then pcall(f.EnableGamePadButton, f, false) end
        end
    end)
    tinsert(UISpecialFrames, "ClassicConsoleGamepadUIWheel")
    self.hud = hud
    self:ApplyLayout()
end

function Wheels:ApplySlotScales()
    local hud = self.hud
    if not hud then return end
    local base = Addon.db.wheelSlotScale or 1
    local pop = self:Wedges() and 1.10 or 1.18
    for slot, frame in ipairs(hud.slots) do
        local scale = base * (slot == self.selected and pop or 1)
        frame:SetScale(scale)
        local x, y = SlotOffset(slot, RADIUS)
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", hud, "CENTER", x / scale, y / scale)
    end
end

function Wheels:PaintBackdrop()
    local hud = self.hud
    if not hud then return end
    local bd = self:BackdropAlpha()
    local wedges = self:Wedges()

    -- Round-mode outer ring/disc are hidden in wedge mode so wedges float cleanly with crisp seams.
    hud.Rim:SetShown(not wedges)
    hud.Disc:SetShown(not wedges)
    if not wedges then
        local r, d = THEME.roundRim, THEME.roundDisc
        hud.Rim:SetVertexColor(r[1], r[2], r[3], r[4] * bd)
        hud.Disc:SetVertexColor(d[1], d[2], d[3], d[4] * bd)
    end

    local hubColor = self.previewing and THEME.editHub or (wedges and THEME.wedgeHub or THEME.roundHub)
    hud.Hub:SetVertexColor(hubColor[1], hubColor[2], hubColor[3], hubColor[4] * bd)

    PaintBand(hud.Top, bd)
    PaintBand(hud.Bottom, bd)
    if hud.TimerTrack then
        local t = THEME.timerTrack
        hud.TimerTrack:SetVertexColor(t[1], t[2], t[3], t[4] * bd)
    end
    for _, frame in ipairs(hud.slots) do self:Paint(frame) end
end

function Wheels:ApplyLayout()
    local hud = self.hud
    if not hud then return end
    local db = Addon.db
    hud:SetScale(db.wheelScale)
    hud:SetAlpha(db.wheelAlpha)
    hud:ClearAllPoints()
    hud:SetPoint("CENTER", UIParent, "CENTER", db.wheelX, db.wheelY)
    self:ApplySlotScales()
    self:ApplyStyle()
end

function Wheels:Paint(frame)
    local mode, hasContent
    local wheel = WheelOf(frame)
    if frame.hudIndex and self.flyoutSpells then
        hasContent = self.flyoutSpells[frame.slot] ~= nil
    elseif self:IsPetWheel(wheel) then
        local entry = self:PetSlot(wheel, frame.slot)
        hasContent = entry ~= nil
        if entry and entry.isActive then mode = "active" end
    else
        hasContent = self:Get(wheel, frame.slot) ~= nil
    end

    if frame.dropHint then
        mode = self:DynamicCategory(wheel) and "blocked" or "drop"
    elseif frame.hudIndex and frame.hudIndex == self.selected then
        mode = self.dimmed and "dim" or "selected"
    elseif not mode then
        mode = hasContent and "filled" or "empty"
    end

    local bd = self:BackdropAlpha()
    local ring = THEME.ring[mode]
    local ringAlpha = mode == "empty" and (ring[4] * bd) or ring[4]
    frame.Ring:SetVertexColor(ring[1], ring[2], ring[3], ringAlpha)

    local disc = hasContent and THEME.slotDiscOn or THEME.slotDiscOff
    frame.Disc:SetVertexColor(disc[1], disc[2], disc[3], disc[4] * bd)

    if frame.Wedge then
        local wedge = THEME.wedge[mode]
        frame.Wedge:SetVertexColor(wedge[1], wedge[2], wedge[3], wedge[4] * bd)
    end
    if frame.SelectRing then
        local bezel = self:Wedges() and hasContent and THEME.iconBezel[mode] or nil
        if bezel then
            frame.SelectRing:SetVertexColor(bezel[1], bezel[2], bezel[3], bezel[4])
            frame.SelectRing:Show()
        else
            frame.SelectRing:Hide()
        end
    end
    if frame.EmptyDot then
        local showDot = frame.Wedge ~= nil and self:Wedges() and not hasContent
        frame.EmptyDot:SetShown(showDot)
        if showDot then
            local dot = THEME.emptyDot
            frame.EmptyDot:SetVertexColor(dot[1], dot[2], dot[3], dot[4] * (0.45 + 0.55 * bd))
        end
    end
end

-- ---------------------------------------------------------------------------------------------
-- Cooldown & usability state
-- ---------------------------------------------------------------------------------------------

local function DurationObject(kind, id)
    if kind == "action" then
        if C_ActionBar and C_ActionBar.GetActionCooldownDuration then
            local ok, object = pcall(C_ActionBar.GetActionCooldownDuration, id)
            return ok and object or nil
        end
    elseif kind == "item" and C_Item and C_Item.GetItemCooldownDuration then
        local ok, object = pcall(C_Item.GetItemCooldownDuration, id)
        return ok and object or nil
    elseif C_Spell and C_Spell.GetSpellCooldownDuration then
        local ok, object = pcall(C_Spell.GetSpellCooldownDuration, id)
        return ok and object or nil
    end
end

local function ApplyInfo(cooldown, info, kind, id)
    if type(info) ~= "table" or (Util.IsReadable(info.isActive) and not info.isActive) then
        cooldown:Clear()
        return false
    end
    local start, duration, rate = info.startTime, info.duration, info.modRate
    if Util.IsReadableNumber(start) and Util.IsReadableNumber(duration) and Util.IsReadable(rate) then
        if start > 0 and duration > 0 then
            cooldown:SetCooldown(start, duration, type(rate) == "number" and rate > 0 and rate or 1)
            return duration > GCD_SECONDS
        end
        cooldown:Clear()
        return false
    end
    local object = DurationObject(kind, id)
    if object then
        cooldown:SetCooldownFromDurationObject(object)
        return not (Util.IsReadable(info.isOnGCD) and info.isOnGCD == true)
    end
    cooldown:Clear()
    return false
end

local function ActionState(frame, action)
    local ok, info = pcall(C_ActionBar.GetActionCooldown, action)
    local long = ok and ApplyInfo(frame.Cooldown, info, "action", action) or false
    if not ok then frame.Cooldown:Clear() end
    local okKind, kind, id = pcall(GetActionInfo, action)
    if okKind and kind == "item" and type(id) == "number" then
        local getItemCooldown = C_Item and C_Item.GetItemCooldown or GetItemCooldown
        if type(getItemCooldown) == "function" then
            local itemOK, start, duration, enabled, rate = pcall(getItemCooldown, id)
            if itemOK and Util.IsReadableNumber(start) and Util.IsReadableNumber(duration)
                and Util.IsReadable(enabled) and Util.IsReadable(rate) then
                if start > 0 and duration > 0 and enabled ~= 0 and enabled ~= false then
                    frame.Cooldown:SetCooldown(start, duration, type(rate) == "number" and rate > 0 and rate or 1)
                    long = duration > GCD_SECONDS
                end
            elseif itemOK then
                local object = DurationObject("item", id) or DurationObject("action", action)
                if object then
                    frame.Cooldown:SetCooldownFromDurationObject(object)
                    long = true
                end
            end
        end
    elseif okKind and kind == "spell" and type(id) == "number" and C_Spell and C_Spell.GetSpellCooldown then
        local spellOK, spellInfo = pcall(C_Spell.GetSpellCooldown, id)
        if spellOK and type(spellInfo) == "table" and (not Util.IsReadable(spellInfo.isActive) or spellInfo.isActive == true) then
            long = ApplyInfo(frame.Cooldown, spellInfo, "spell", id)
        end
    end
    local usable, lacking = Util.UsableOf(pcall(C_ActionBar.IsUsableAction, action))
    local outOfRange = Util.ActionOutOfRange(action)
    local countText, depleted = Util.ActionCount(action)
    return long, usable, lacking, outOfRange, countText, depleted
end

local function SpellState(frame, spellID)
    local long = false
    if type(spellID) == "number" and C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
        if ok then long = ApplyInfo(frame.Cooldown, info, "spell", spellID) else frame.Cooldown:Clear() end
    else
        frame.Cooldown:Clear()
    end
    if frame.cdUsable ~= nil then return long, frame.cdUsable, false, false, "", false end
    if type(spellID) ~= "number" or not (C_Spell and C_Spell.IsSpellUsable) then return long, true, false, false, "", false end
    local usable, lacking = Util.UsableOf(pcall(C_Spell.IsSpellUsable, spellID))
    return long, usable, lacking, false, "", false
end

local function PetState(frame, index)
    local cooldown = frame.Cooldown
    local ok, start, duration, enable = pcall(GetPetActionCooldown, index)
    if ok and Util.IsReadableNumber(start) and Util.IsReadableNumber(duration) and Util.IsReadable(enable)
        and enable and enable ~= 0 and start > 0 and duration > 0 then
        cooldown:SetCooldown(start, duration)
        return duration > GCD_SECONDS, frame.cdUsable ~= false, false, false, "", false
    end
    cooldown:Clear()
    return false, frame.cdUsable ~= false, false, false, "", false
end

local function PaintIcon(frame, long, usable, lacking, outOfRange, depleted)
    local icon = frame.Icon
    if long or depleted then
        icon:SetDesaturated(true)
        local shade = depleted and 0.45 or 0.6
        icon:SetVertexColor(shade, shade, shade, 1)
        return
    end
    icon:SetDesaturated(false)
    if usable then
        if outOfRange then
            icon:SetVertexColor(1, 0.35, 0.35, 1)
        else
            icon:SetVertexColor(1, 1, 1, 1)
        end
    elseif lacking then
        icon:SetVertexColor(0.5, 0.5, 1, 1)
    else
        icon:SetVertexColor(0.4, 0.4, 0.4, 1)
    end
end

local function PaintCount(frame, text, depleted)
    if not frame.Count then return end
    frame.Count:SetText(text or "")
    if depleted then
        frame.Count:SetTextColor(1, 0.35, 0.35)
    else
        frame.Count:SetTextColor(1, 1, 1)
    end
end

local function ReadState(frame)
    local long, usable, lacking, outOfRange, countText, depleted = false, true, false, false, "", false
    if frame.cdAction then
        long, usable, lacking, outOfRange, countText, depleted = ActionState(frame, frame.cdAction)
    elseif frame.cdSpell then
        long, usable, lacking, outOfRange, countText, depleted = SpellState(frame, frame.cdSpell)
    elseif frame.cdPet then
        long, usable, lacking, outOfRange, countText, depleted = PetState(frame, frame.cdPet)
    else
        frame.Cooldown:Clear()
    end
    frame.cdLong = long
    PaintIcon(frame, long, usable, lacking, outOfRange, depleted)
    PaintCount(frame, countText, depleted)
end

function Wheels:UpdateState(frame)
    if not frame.Cooldown then return end
    local ok, err = pcall(ReadState, frame)
    if not ok then
        self.stateError = tostring(err)
        pcall(frame.Cooldown.Clear, frame.Cooldown)
        pcall(PaintIcon, frame, false, true, false, false, false)
        pcall(PaintCount, frame, "", false)
    end
end

function Wheels:RefreshStates()
    local hud, dock = self.hud, self.dock
    if hud and self.open and hud:IsShown() then
        for _, frame in ipairs(hud.slots) do self:UpdateState(frame) end
    end
    if dock and dock:IsShown() then
        for _, frame in ipairs(dock.slots) do self:UpdateState(frame) end
    end
end

-- Unified slot presenter used by action bars, flyout sub-wheels, pet wheels, and dock minis.
function Wheels:PresentSlot(frame, icon, cdAction, cdSpell, cdPet, cdUsable, isFlyout)
    frame.Icon:SetTexture(icon)
    frame.cdAction, frame.cdSpell, frame.cdPet, frame.cdUsable = cdAction, cdSpell, cdPet, cdUsable
    self:UpdateState(frame)
    if frame.FlyoutArrow then frame.FlyoutArrow:SetShown(icon ~= nil and isFlyout == true) end
    self:Paint(frame)
end

function Wheels:ShowActionSlot(frame, entry)
    local _, icon, isFlyout = Wheels.Describe(entry)
    self:PresentSlot(frame, entry and icon or nil, type(entry) == "number" and entry or nil, nil, nil, nil, isFlyout)
end

function Wheels:ShowPetSlot(frame, entry)
    local petIdx = entry and entry.kind == "pet" and entry.index or nil
    local spellID = entry and entry.kind == "spell" and entry.id or nil
    local usable = entry and (entry.usable ~= false) or nil
    self:PresentSlot(frame, entry and (entry.icon or 134400) or nil, nil, spellID, petIdx, usable, false)
end

function Wheels:ShowFlyoutSlot(frame, spell)
    local tex
    if spell and spell.id and C_Spell and C_Spell.GetSpellTexture then
        local ok, icon = pcall(C_Spell.GetSpellTexture, spell.id)
        tex = ok and icon or nil
    end
    self:PresentSlot(frame, spell and (tex or 134400) or nil, nil, spell and spell.id or nil, nil, nil, false)
end

-- ---------------------------------------------------------------------------------------------
-- Selection, style layout, header/center text & countdown
-- ---------------------------------------------------------------------------------------------

function Wheels:PublishPick(slot)
    local face = self.faces and self.opened and self.faces[self.opened]
    if face and not InCombatLockdown() and face:GetAttribute("pickslot") ~= slot then
        face:SetAttribute("pickslot", slot)
    end
end

function Wheels:Select(slot)
    local hud = self.hud
    if not hud or self.selected == slot then return end
    self.selected = slot
    self.dimmed = nil
    self:PublishPick(slot)
    self:ApplySlotScales()
    for _, frame in ipairs(hud.slots) do self:Paint(frame) end
    self:DrawCenter()
end

function Wheels:ApplyStyle()
    local hud = self.hud
    if not hud then return end
    local wedges = self:Wedges()
    for _, wedge in ipairs(hud.Wedges) do wedge:SetShown(wedges) end
    local iconSize = wedges and 54 or 46
    for _, frame in ipairs(hud.slots) do
        frame.Ring:SetShown(not wedges)
        frame.Disc:SetShown(not wedges)
        if frame.Number then frame.Number:SetShown(not wedges) end
        frame.Icon:SetSize(iconSize, iconSize)
        if frame.SelectRing then frame.SelectRing:SetSize(iconSize + 6, iconSize + 6) end
    end
    hud.Top:SetShown(wedges)
    hud.Bottom:SetShown(wedges and not self.previewing)
    hud.Name:ClearAllPoints()
    hud.Description:ClearAllPoints()
    hud.Hint:ClearAllPoints()
    if wedges and not self.previewing then
        hud.Name:SetPoint("TOP", hud.Bottom, "TOP", 0, -8)
        hud.Name:SetWidth(360)
        hud.Description:SetPoint("TOP", hud.Name, "BOTTOM", 0, -2)
        hud.Description:SetSize(360, 32)
        hud.Hint:SetPoint("BOTTOM", hud.Bottom, "BOTTOM", 0, 6)
        hud.Hint:SetWidth(360)
    else
        hud.Name:SetPoint("CENTER", hud, "CENTER", 0, 12)
        hud.Name:SetWidth(124)
        hud.Description:SetPoint("TOP", hud.Name, "BOTTOM", 0, -2)
        hud.Description:SetSize(124, 24)
        hud.Hint:SetPoint("TOP", hud.Name, "BOTTOM", 0, -6)
        hud.Hint:SetWidth(124)
    end
    if hud.TimerTrack then
        hud.TimerTrack:ClearAllPoints()
        hud.TimerTrack:SetPoint("CENTER", hud, "CENTER", 0, (wedges and not self.previewing) and 0 or -36)
    end
    self:PaintBackdrop()
    self:DrawCenter()
end

function Wheels:DrawHeader()
    local hud = self.hud
    if not hud or not hud.Top or not self.open then return end
    if self.flyoutSpells then
        hud.Top.Title:SetText(self.flyoutName or Text("wheelFlyout"))
        for _, dot in ipairs(hud.Top.Dots) do dot:Hide() end
        hud.Top.LB:SetText("")
        hud.Top.RB:SetText("")
        return
    end
    local title = string.format(Text("wheelsBar"), self.open + 3) .. "  ·  " .. Wheels.ComboGlyphs(self.open)
    local category = self:DynamicCategory(self.open)
    if category then title = title .. "  ·  " .. Text("dynName" .. category) end
    hud.Top.Title:SetText(title)
    local activeColor, idleColor = THEME.dotActive, THEME.dotIdle
    for page, dot in ipairs(hud.Top.Dots) do
        dot:Show()
        local isCurrent = page == self.open
        local c = isCurrent and activeColor or idleColor
        dot:SetSize(isCurrent and 12 or 9, isCurrent and 12 or 9)
        dot:SetVertexColor(c[1], c[2], c[3], c[4])
    end
    hud.Top.LB:SetText(Util.KeyGlyph("PADLSHOULDER", "LB"))
    hud.Top.RB:SetText(Util.KeyGlyph("PADRSHOULDER", "RB"))
end

local function ResolveSelectedText()
    local name, spellID
    if Wheels.flyoutSpells then
        local spell = Wheels.selected and Wheels.flyoutSpells[Wheels.selected]
        if spell then
            local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spell.id)
            name = (type(info) == "table" and info.name) or spell.name or tostring(spell.id)
            spellID = spell.id
        end
    elseif Wheels.open and Wheels:IsPetWheel(Wheels.open) then
        local entry = Wheels.selected and Wheels:PetSlot(Wheels.open, Wheels.selected)
        name = entry and entry.name
        if entry and entry.kind == "spell" then spellID = entry.id end
    else
        local entry = Wheels.selected and Wheels.open and Wheels:Get(Wheels.open, Wheels.selected)
        name = entry and Wheels.Describe(entry)
        if entry then
            local ok, kind, id = pcall(GetActionInfo, entry)
            if ok and kind == "spell" then
                spellID = id
            elseif ok and kind == "item" and id then
                local getItemSpell = C_Item and C_Item.GetItemSpell or GetItemSpell
                if type(getItemSpell) == "function" then
                    local okSpell, _, itemSpellID = pcall(getItemSpell, id)
                    if okSpell and Util.IsReadableNumber(itemSpellID) then spellID = itemSpellID end
                end
            elseif ok and kind == "macro" and id then
                if type(GetMacroSpell) == "function" then
                    local okSpell, macroSpellID = pcall(GetMacroSpell, id)
                    if okSpell and Util.IsReadableNumber(macroSpellID) then spellID = macroSpellID end
                end
                if not spellID and type(GetMacroItem) == "function" then
                    local okItem, itemName, itemLink = pcall(GetMacroItem, id)
                    local targetItem = okItem and ((Util.IsReadableString(itemLink) and itemLink ~= "" and itemLink)
                        or (Util.IsReadableString(itemName) and itemName ~= "" and itemName)) or nil
                    local getItemSpell = targetItem and ((C_Item and C_Item.GetItemSpell) or GetItemSpell)
                    if type(getItemSpell) == "function" then
                        local okSpell, _, itemSpellID = pcall(getItemSpell, targetItem)
                        if okSpell and Util.IsReadableNumber(itemSpellID) then spellID = itemSpellID end
                    end
                end
            elseif ok and kind == "flyout" and id then
                local _, single = Util.FlyoutSpells(id)
                if single then spellID = single end
            end
        end
    end
    local description = Util.SpellDescription(spellID)
    if type(description) == "string" then
        description = description:gsub("[\r\n]+", " "):gsub("  +", " ")
        if description == "" then description = nil end
    else
        description = nil
    end
    return name, description
end

function Wheels:DrawCenter()
    local hud, db = self.hud, Addon.db
    if not hud then return end
    self:DrawHeader()
    local name, description = ResolveSelectedText()
    local nameColor = name and THEME.nameActive or THEME.nameEmpty
    hud.Name:SetTextColor(nameColor[1], nameColor[2], nameColor[3])
    hud.Description:SetText(description or "")
    hud.Description:SetShown(self:Wedges() and not self.previewing and description ~= nil)

    if self:Wedges() and not self.previewing then
        hud.Name:SetText(db.wheelNames and (name or (self.selected and Text("wheelEmpty")) or "") or "")
        if db.wheelHints then
            hud.Hint:SetText(Text((db.wheelToggle or self.flyoutSpells) and "wheelHintToggle" or "wheelHintHold"))
        else
            hud.Hint:SetText("")
        end
        return
    end
    if self.previewing then
        hud.Name:SetTextColor(THEME.nameActive[1], THEME.nameActive[2], THEME.nameActive[3])
        hud.Name:SetText(Text("wheelEditHub"))
    else
        hud.Name:SetText(db.wheelNames and (name or (self.selected and Text("wheelEmpty")) or "") or "")
    end
    if (db.wheelHints or self.previewing) and self.open then
        hud.Hint:SetText(self.flyoutSpells and Text("wheelHintToggle") or Wheels.ComboGlyphs(self.open))
    else
        hud.Hint:SetText("")
    end
end

function Wheels:Freshen()
    if self.stale then
        self.stale, self.stateDirty = nil, nil
        self:Redraw()
    elseif self.stateDirty then
        self.stateDirty = nil
        self:RefreshStates()
    end
end

local function KeepSeconds()
    local ms = tonumber(Addon.db.wheelKeep) or 800
    return math.max(0.1, ms / 1000)
end

function Wheels:DrawCountdown(left)
    local hud = self.hud
    if not hud then return end
    if not hud.TimerTrack then
        local track = hud.Text:CreateTexture(nil, "ARTWORK")
        track:SetTexture(Util.WHITE)
        local t = THEME.timerTrack
        track:SetVertexColor(t[1], t[2], t[3], t[4] * self:BackdropAlpha())
        track:SetSize(84, 4)
        track:SetPoint("CENTER", hud, "CENTER", 0, (self:Wedges() and not self.previewing) and 0 or -36)
        track:Hide()
        local bar = hud.Text:CreateTexture(nil, "OVERLAY")
        bar:SetTexture(Util.WHITE)
        local f = THEME.timerFill
        bar:SetVertexColor(f[1], f[2], f[3], f[4])
        bar:SetHeight(4)
        bar:SetPoint("CENTER", track, "CENTER")
        bar:Hide()
        hud.TimerTrack, hud.Timer = track, bar
    end
    if left then
        hud.TimerTrack:Show()
        hud.Timer:SetWidth(math.max(2, 84 * left))
        hud.Timer:Show()
    else
        hud.TimerTrack:Hide()
        hud.Timer:Hide()
    end
    local dim = left ~= nil
    if self.dimmed ~= dim then
        self.dimmed = dim
        local frame = self.selected and hud.slots[self.selected]
        if frame then self:Paint(frame) end
    end
end

local function HideTimer(hud)
    if hud and hud.Timer then hud.Timer:Hide() end
    if hud and hud.TimerTrack then hud.TimerTrack:Hide() end
end

local function Update()
    Wheels:Freshen()
    if Wheels.holding and GetTime() - (Wheels.holdingAt or 0) > Wheels.MAX_HOLD then
        if not (Addon.db.wheelToggle and InCombatLockdown()) then
            Wheels.holding = nil
            Wheels:SetSticks(false)
            if Addon.db.wheelToggle then Wheels:Cancel() end
        end
    end
    local len, x, y = Wheels:Stick()
    local slot = Wheels.SlotOf(len, x, y)
    local now = GetTime()
    local keep = (Wheels.previewing or InCombatLockdown()) and 0 or KeepSeconds()
    local waited = Wheels.latchAt and now - Wheels.latchAt or 0
    if slot then
        Wheels.latch, Wheels.latchAt = slot, now
        waited = 0
    elseif Wheels.latch and waited > keep then
        Wheels.latch = nil
    end
    Wheels:Select(slot or Wheels.latch)
    Wheels:DrawCountdown((not slot and Wheels.latch and keep > 0) and math.max(0, 1 - waited / keep) or nil)
    if Wheels.previewing then Wheels:WatchCursor() end
end

function Wheels:SetOpen(wheel)
    if wheel == nil and self.previewing then wheel = self:FirstManualWheel() end
    if not wheel then
        self.open, self.opened, self.selected, self.latch, self.dimmed = nil, nil, nil, nil, nil
        self.flyoutID, self.flyoutSpells, self.flyoutName = nil, nil, nil
        self.holding = nil
        self:SetSticks(false)
        HideTimer(self.hud)
        if self.hud then self.hud:SetScript("OnUpdate", nil); self.hud:Hide() end
        if Addon.Input and not InCombatLockdown() then Addon.Input:SyncPadBindings() end
        return
    end
    self:CreateHUD()
    self.open, self.opened, self.selected, self.latch, self.dimmed = wheel, wheel, nil, nil, nil
    HideTimer(self.hud)
    if self.stickEvents then wipe(self.stickEvents) end
    self:SetNumbers(self.hud.slots, true)
    self:ApplySlotScales()
    self:Redraw()
    self.hud:SetScript("OnUpdate", Update)
    self.hud:Show()
    if Addon.Input and not InCombatLockdown() then Addon.Input:SyncPadBindings() end
end

function Wheels:SetFlyout(flyoutID)
    if type(flyoutID) == "number" and flyoutID > 0 then
        local spells, _, _, flyName = Util.FlyoutSpells(flyoutID)
        self.flyoutID = flyoutID
        self.flyoutSpells = spells or {}
        self.flyoutName = flyName
        self.selected, self.latch, self.dimmed = nil, nil, nil
        self.holdingAt = GetTime()
        HideTimer(self.hud)
        if self.open then self:Redraw() end
    else
        self.flyoutID, self.flyoutSpells, self.flyoutName = nil, nil, nil
        if self.open then self:Redraw() end
    end
end

function Wheels:SetPage(page)
    if not self.open or type(page) ~= "number" or page == self.open then return end
    self.open = page
    self:Redraw()
    if SOUNDKIT and SOUNDKIT.GAMEPAD_RADIAL_MENU_TAB_OVER then pcall(PlaySound, SOUNDKIT.GAMEPAD_RADIAL_MENU_TAB_OVER) end
end

function Wheels:Redraw()
    local hud = self.hud
    if hud and self.open then
        local isFlyout = self.flyoutSpells ~= nil
        local isPet = not isFlyout and self:IsPetWheel(self.open)
        for slot, frame in ipairs(hud.slots) do
            if isFlyout then
                frame.action = nil
                self:ShowFlyoutSlot(frame, self.flyoutSpells[slot])
            elseif isPet then
                frame.action = nil
                self:ShowPetSlot(frame, self:PetSlot(self.open, slot))
            else
                frame.action = Wheels.ActionOf(self.open, slot)
                self:ShowActionSlot(frame, self:Get(self.open, slot))
            end
            if frame.Number then frame.Number:SetText(tostring(slot)) end
        end
        Wheels.RefreshSlotNumbers(hud.slots)
        self:DrawCenter()
    end
    self:RedrawDock()
    self.stateDirty = nil
end

-- ---------------------------------------------------------------------------------------------
-- Fill-mode editor & tooltips
-- ---------------------------------------------------------------------------------------------

function Wheels:Preview(on)
    if on then
        self.previewing = true
        self.watch = { mouseWasDown = IsMouseButtonDown("LeftButton") and true or false }
        self:CreateHUD()
        self:SetEditing(true)
        self:SetOpen(self:FirstManualWheel())
    else
        self.previewing = nil
        self:SetEditing(false)
        self:SetOpen(nil)
    end
    Addon:QueueRefresh(true)
end

function Wheels:Toggle()
    self:Preview(not self.previewing)
end

function Wheels:SetEditing(on)
    local hud = self.hud
    if not hud then return end
    if on and not self.editBuilt then
        self.editBuilt = true
        hud.Note = Addon.Fonts:String(hud, "OVERLAY", "DisableSmall")
        hud.Note:SetPoint("TOP", hud, "BOTTOM", 0, -6)
        hud.Note:SetWidth(340)
        hud.Tabs = {}
        for wheel = 1, COUNT do
            local tab = CreateFrame("Button", nil, hud, "UIPanelButtonTemplate")
            Addon.Fonts:Button(tab, true)
            tab:SetSize(84, 22)
            tab:SetPoint("TOPLEFT", hud, "BOTTOMLEFT", 8 + ((wheel - 1) % 4) * 86, -38 - math.floor((wheel - 1) / 4) * 24)
            tab:SetScript("OnClick", function() self:SetOpen(wheel) end)
            hud.Tabs[wheel] = tab
        end
        hud.Done = CreateFrame("Button", nil, hud, "UIPanelButtonTemplate")
        Addon.Fonts:Button(hud.Done)
        hud.Done:SetSize(120, 24)
        hud.Done:SetPoint("TOP", hud, "BOTTOM", 0, -92)
        hud.Done:SetScript("OnClick", function() self:Preview(false) end)
        hud:SetScript("OnGamePadButtonDown", function(f, button)
            if not self.previewing then return end
            local handled = false
            if button == "PAD2" then
                self:Preview(false)
                handled = true
            elseif button == "PADLSHOULDER" or button == "PADDLEFT" then
                self:SetPage(((self.open or 1) - 2) % COUNT + 1)
                handled = true
            elseif button == "PADRSHOULDER" or button == "PADDRIGHT" then
                self:SetPage(((self.open or 1) % COUNT) + 1)
                handled = true
            end
            if not InCombatLockdown() and f.SetPropagateKeyboardInput then
                f:SetPropagateKeyboardInput(not handled)
            end
        end)
    end
    if not InCombatLockdown() and hud.EnableGamePadButton then pcall(hud.EnableGamePadButton, hud, on and true or false) end
    hud:EnableMouse(on and true or false)
    hud:SetFrameStrata(on and "DIALOG" or "HIGH")
    for _, frame in ipairs(hud.slots) do frame:EnableMouse(on and true or false) end
    if self.editBuilt then
        hud.Note:SetText(on and Text("wheelsEditorNote") or "")
        hud.Done:SetText(Text("wheelsDone"))
        for wheel, tab in ipairs(hud.Tabs) do
            tab:SetText(Wheels.Label(wheel))
            tab:SetShown(on and true or false)
        end
        hud.Note:SetShown(on and true or false)
        hud.Done:SetShown(on and true or false)
    end
    self:ApplyStyle()
end

local function PetTooltip(entry)
    local ok
    if entry.kind == "pet" and entry.index then
        ok = pcall(GameTooltip.SetPetAction, GameTooltip, entry.index)
    elseif entry.kind == "spell" and entry.id then
        ok = pcall(GameTooltip.SetSpellByID, GameTooltip, entry.id)
    end
    local lines = ok and GameTooltip.NumLines and GameTooltip:NumLines() or nil
    if not (ok and (lines == nil or lines > 0)) then
        if GameTooltip.ClearLines then GameTooltip:ClearLines() end
        GameTooltip:SetText(entry.name or tostring(entry.rawName or ""), 1, 1, 1)
    end
end

function Wheels:Tooltip(frame, action, isPet)
    GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
    local category = self:DynamicCategory(WheelOf(frame))
    if isPet then
        if type(action) == "table" then
            PetTooltip(action)
        else
            GameTooltip:SetText(string.format(Text("wheelDropDynamic"), Text("dynNamepet")))
        end
    elseif action then
        if not pcall(GameTooltip.SetAction, GameTooltip, action) then GameTooltip:SetText((Wheels.Describe(action))) end
    elseif category then
        GameTooltip:SetText(string.format(Text("wheelDropDynamic"), Text("dynName" .. category)))
    else
        GameTooltip:SetText(Text("wheelDropHere"))
    end
    GameTooltip:Show()
end
