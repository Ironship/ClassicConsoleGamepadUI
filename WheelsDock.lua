local _, Addon = ...
-- Mini-wheels dock beside SpellBook, Bags, MacroFrame, and Collections for fast drag-and-drop
-- and LT/RT gamepad navigation, styled with the same translucent glass theme as WheelsHUD.
local Wheels = Addon.Wheels
if not Wheels then return end
local Util = Addon.Util

local COUNT = Wheels.COUNT
local SLOTS = Wheels.SLOTS
local DOCK = { slot = 24, radius = 60, face = 152, cellW = 156, cellH = 178, head = 40, pad = 8 }
local BOUNDS_EXTRA = 320

local BAG_FRAMES = {
    "ContainerFrameCombinedBags", "PadBagPanel",
    "Baganator_CategoryViewBackpackViewFrame", "Baganator_SingleViewBackpackViewFrame",
    "BetterBagsBagBackpack", "BagnonInventory1", "CombuctorInventory1",
    "ArkInventoryFrame1", "ElvUI_ContainerFrame", "AdiBagsContainer1", "LiteBagBackpack",
}
for i = 1, 13 do BAG_FRAMES[#BAG_FRAMES + 1] = "ContainerFrame" .. i end

local function Text(key) return Addon.L[key] end

local function Shown(frame)
    return type(frame) == "table" and frame.IsShown ~= nil and frame:IsShown() == true
end

local function IsOver(frame)
    if frame.IsMouseOver then return frame:IsMouseOver() end
    return MouseIsOver(frame)
end

-- ---------------------------------------------------------------------------------------------
-- Cursor drop watcher (shared by fill-mode HUD and mini-wheels dock)
-- ---------------------------------------------------------------------------------------------

function Wheels:WatchSlots(slots, state)
    local carrying = GetCursorInfo() ~= nil
    local over
    for _, frame in ipairs(slots) do
        local hit = carrying and IsOver(frame) or false
        if hit then over = frame end
        if hit ~= (frame.dropHint or false) then
            frame.dropHint = hit
            self:Paint(frame)
        end
    end
    local down = IsMouseButtonDown("LeftButton") and true or false
    local was = state.mouseWasDown
    state.mouseWasDown = down
    if was and not down and carrying and over then
        local wheel = Wheels.WheelOf(over)
        if self.lastPlace and GetTime() - self.lastPlace < 0.4 then
            self:Trace("released over slot %d of wheel %s, already placed by its scripts", over.slot, tostring(wheel))
        else
            self:Trace("released over slot %d of wheel %s with %s on cursor, placing directly", over.slot, tostring(wheel), tostring((GetCursorInfo())))
            self:Place(wheel, over.slot)
        end
    elseif was and not down and carrying then
        self:Trace("released with %s on cursor, not over a slot", tostring((GetCursorInfo())))
    end
end

function Wheels:WatchCursor()
    self.watch = self.watch or {}
    self:WatchSlots(self.hud.slots, self.watch)
end

-- ---------------------------------------------------------------------------------------------
-- Dock creation & matching translucent styling
-- ---------------------------------------------------------------------------------------------

function Wheels:PaintDockTheme()
    local dock = self.dock
    if not dock then return end
    local bd = self:BackdropAlpha()
    local focused = dock.isFocused == true
    local borderAlpha = focused and 1.0 or (0.48 + 0.42 * bd)
    if focused then
        dock.Rim:SetColorTexture(1.00, 0.82, 0.38, borderAlpha)
    else
        dock.Rim:SetColorTexture(0.62, 0.50, 0.30, borderAlpha)
    end
    dock.Fill:SetColorTexture(0.03, 0.03, 0.05, 0.86 * bd)
    if dock.Divider then
        local l = Wheels.THEME.bandLine
        Util.SetHorizontalGradient(dock.Divider.l, l[1], l[2], l[3], 0, l[4] * borderAlpha)
        dock.Divider.c:SetVertexColor(l[1], l[2], l[3], l[4] * borderAlpha)
        Util.SetHorizontalGradient(dock.Divider.r, l[1], l[2], l[3], l[4] * borderAlpha, 0)
    end
    for _, mini in ipairs(dock.minis) do
        mini.Ring:SetVertexColor(0.56, 0.46, 0.28, 0.42 * bd)
        mini.Disc:SetVertexColor(0.05, 0.05, 0.08, 0.68 * bd)
    end
    for _, frame in ipairs(dock.slots) do self:Paint(frame) end
    dock:SetAlpha(Addon.db.wheelAlpha or 1)
end

local function UpdateDockTexts(dock)
    if dock.PickupMacro then dock.PickupMacro:SetText(Text("wheelPickupMacro")) end
    dock.Title:SetText(Text("wheelsDockTitle"))
    dock.Note:SetText(Text("wheelsDockNote"))
    for wheel, mini in ipairs(dock.minis) do
        mini.Label:SetText(Wheels.ComboGlyphs(wheel) .. "  -  " .. string.format(Text("wheelsBar"), wheel + 3))
    end
end

function Wheels:CreateDock()
    if self.dock then return end
    local d = DOCK
    local dockW = 2 * d.cellW + 2 * d.pad
    local dock = CreateFrame("Frame", "ClassicConsoleGamepadUIWheelDock", UIParent)
    dock:SetSize(dockW, d.head + 3 * d.cellH + d.pad)
    dock:SetFrameStrata("DIALOG")
    dock:SetFrameLevel(50)
    dock:EnableMouse(true)
    dock:Hide()

    local rim = dock:CreateTexture(nil, "BACKGROUND", nil, 0)
    rim:SetAllPoints()
    local fill = dock:CreateTexture(nil, "BACKGROUND", nil, 1)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    dock.Rim, dock.Fill = rim, fill

    dock.Title = Addon.Fonts:String(dock, "OVERLAY", "HighlightSmall")
    dock.Title:SetPoint("TOP", 0, -9)
    dock.Title:SetWidth(2 * d.cellW)

    -- Subtle feathered gold divider under the dock header.
    local divW = math.floor(dockW * 0.20)
    local dl = dock:CreateTexture(nil, "BORDER")
    dl:SetHeight(1); dl:SetPoint("TOPLEFT", 8, -32); dl:SetWidth(divW)
    local dr = dock:CreateTexture(nil, "BORDER")
    dr:SetHeight(1); dr:SetPoint("TOPRIGHT", -8, -32); dr:SetWidth(divW)
    local dc = dock:CreateTexture(nil, "BORDER")
    dc:SetHeight(1); dc:SetPoint("LEFT", dl, "RIGHT"); dc:SetPoint("RIGHT", dr, "LEFT"); dc:SetTexture(Util.WHITE)
    dock.Divider = { l = dl, c = dc, r = dr }

    dock.minis, dock.slots, dock.watch = {}, {}, {}
    local function Cell(index)
        local mini = CreateFrame("Frame", nil, dock)
        mini:SetSize(d.cellW, d.cellH)
        mini:SetPoint("TOPLEFT", dock, "TOPLEFT",
            d.pad + ((index - 1) % 2) * d.cellW,
            -d.head - math.floor((index - 1) / 2) * d.cellH)
        return mini
    end

    for wheel = 1, COUNT do
        local mini = Cell(wheel)
        mini.Label = Addon.Fonts:String(mini, "OVERLAY", "HighlightSmall")
        mini.Label:SetPoint("TOP", 0, -2)
        local face = CreateFrame("Frame", nil, mini)
        face:SetSize(d.face, d.face)
        face:SetPoint("TOP", 0, -20)
        mini.Ring = Util.Circle(face, d.face, 0.56, 0.46, 0.28, 0.42, "BACKGROUND", 0)
        mini.Ring:SetPoint("CENTER")
        mini.Disc = Util.Circle(face, d.face - 4, 0.05, 0.05, 0.08, 0.68, "BACKGROUND", 1)
        mini.Disc:SetPoint("CENTER")
        mini.Kind = Addon.Fonts:String(face, "OVERLAY", "HighlightSmall")
        mini.Kind:SetPoint("CENTER")
        mini.Kind:SetWidth(78)
        mini.Kind:SetJustifyH("CENTER")
        mini.Kind:SetTextColor(1, 0.82, 0.4)
        for slot = 1, SLOTS do
            local frame = Wheels.CreateSlotFrame(face, slot, d.slot, d.radius)
            frame.wheel = wheel
            frame.action = Wheels.ActionOf(wheel, slot)
            frame:EnableMouse(true)
            self:WireSlot(frame)
            dock.slots[#dock.slots + 1] = frame
        end
        dock.minis[wheel] = mini
    end

    local extra = Cell(COUNT + 1)
    local pickMacro = CreateFrame("Button", nil, extra, "UIPanelButtonTemplate")
    Addon.Fonts:Button(pickMacro)
    pickMacro:SetSize(d.cellW - 20, 24)
    pickMacro:SetPoint("TOP", extra, "TOP", 0, -6)
    local function PickupSelectedMacro()
        if InCombatLockdown() then Addon:Print(Text("wheelCombat")); return end
        if not (MacroFrame and MacroFrame.GetSelectedIndex and MacroFrame.GetMacroDataIndex and PickupMacro) then return end
        local idx = MacroFrame:GetSelectedIndex()
        if not idx then return end
        local actual = MacroFrame:GetMacroDataIndex(idx)
        if type(actual) == "number" and actual > 0 then
            PickupMacro(actual)
            Addon:QueueRefresh(true)
        end
    end
    pickMacro:SetScript("OnClick", PickupSelectedMacro)
    pickMacro.OnSmartNavClick = function() PickupSelectedMacro(); return true end
    pickMacro:Hide()
    dock.PickupMacro = pickMacro

    local note = Addon.Fonts:String(extra, "OVERLAY", "DisableSmall")
    note:SetPoint("TOPLEFT", 10, -34)
    note:SetPoint("TOPRIGHT", -10, -34)
    note:SetJustifyH("LEFT")
    dock.Note = note

    dock:SetScript("OnUpdate", function() self:Freshen(); self:WatchSlots(dock.slots, dock.watch) end)
    dock.FocusGamepad = function() dock.isFocused = true; self:PaintDockTheme() end
    dock.UnfocusGamepad = function() dock.isFocused = false; self:PaintDockTheme() end
    dock.SmartNavigationCloseHandler = function()
        if GetCursorInfo() ~= nil then
            ClearCursor()
            return true
        elseif self.previewing then
            self:Preview(false)
            return true
        end
        return false
    end
    dock:SetScript("OnShow", function()
        dock.watch.mouseWasDown = IsMouseButtonDown("LeftButton") and true or false
        self:PaintDockTheme()
        self:JoinFocus(true)
        self:SetNumbers(dock.slots, true)
    end)
    dock:SetScript("OnHide", function()
        dock.isFocused = false
        self:JoinFocus(false)
        self:SetNumbers(dock.slots, false)
    end)
    self.dock = dock
    self:PaintDockTheme()
end

function Wheels:JoinFocus(shown)
    local mode = GamepadMode
    local manager = type(mode) == "table" and mode.FrameControlsManager or nil
    if type(manager) ~= "table" or not self.dock then return end
    if shown then
        if Addon.db.wheelsDockFocus ~= true or self.joined or manager.isUIFocused ~= true or type(manager.FrameShown) ~= "function" then return end
        if Util.Barrier(manager.FrameShown, manager, self.dock, false, false) then self.joined = true end
    elseif self.joined then
        self.joined = nil
        if type(manager.FrameHidden) == "function" then Util.Barrier(manager.FrameHidden, manager, self.dock) end
    end
end

function Wheels:RedrawDock()
    local dock = self.dock
    if not dock then return end
    for wheel, mini in ipairs(dock.minis) do
        local category = self:DynamicCategory(wheel)
        mini.Kind:SetText(category and Text("dynName" .. category) or "")
    end
    for _, frame in ipairs(dock.slots) do
        frame.dropHint = false
        if self:IsPetWheel(frame.wheel) then
            frame.action = nil
            self:ShowPetSlot(frame, self:PetSlot(frame.wheel, frame.slot))
        else
            frame.action = Wheels.ActionOf(frame.wheel, frame.slot)
            self:ShowActionSlot(frame, self:Get(frame.wheel, frame.slot))
        end
    end
    if dock:IsShown() then Wheels.RefreshSlotNumbers(dock.slots) end
end

-- ---------------------------------------------------------------------------------------------
-- Dock placement beside open source windows
-- ---------------------------------------------------------------------------------------------

local function Carrying()
    local ok, kind = pcall(GetCursorInfo)
    return ok and type(kind) == "string" and kind ~= "money" and kind ~= "merchant"
end

local function DragWindows()
    local sources = {}
    local owner = PlayerSpellsFrame
    local book = owner and owner.SpellBookFrame
    if not owner then owner = SpellBookFrame; book = owner end
    if Shown(owner) and Shown(book) then sources[#sources + 1] = owner end
    for _, name in ipairs(BAG_FRAMES) do
        local frame = _G[name]
        if Shown(frame) then sources[#sources + 1] = frame end
    end
    if Shown(MacroFrame) then sources[#sources + 1] = MacroFrame end
    if Shown(CollectionsJournal) then sources[#sources + 1] = CollectionsJournal end
    local around = {}
    for index, frame in ipairs(sources) do around[index] = frame end
    if (#sources > 0 or Carrying()) and Shown(CharacterFrame) then around[#around + 1] = CharacterFrame end
    if #sources > 0 and Shown(SpellFlyout) and not SpellFlyout.isActionBar then around[#around + 1] = SpellFlyout end
    return sources, around
end

local function Edges(frame)
    local l, r, t = frame:GetLeft(), frame:GetRight(), frame:GetTop()
    if l and r and t and frame.GetBoundsRect then
        local ok, bl, _, bw = pcall(frame.GetBoundsRect, frame)
        if ok and type(bl) == "number" and type(bw) == "number" then
            l = math.min(l, bl)
            r = math.max(r, math.min(bl + bw, r + BOUNDS_EXTRA))
        end
    end
    return l, r, t
end

local function Around(windows)
    local ui = UIParent:GetEffectiveScale()
    local left, right, top
    for _, frame in ipairs(windows) do
        local l, r, t = Edges(frame)
        if l and r and t then
            local scale = frame:GetEffectiveScale() / ui
            l, r, t = l * scale, r * scale, t * scale
            left, right, top = math.min(left or l, l), math.max(right or r, r), math.max(top or t, t)
        end
    end
    return left, right, top
end

local function DockSignature(windows, left, right, top)
    return string.format("%d %d %d %d", #windows, left or 0, right or 0, top or UIParent:GetHeight())
end

function Wheels:PlaceDock(windows)
    local dock = self.dock
    local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
    local scale = math.min(1, screenH * 0.94 / dock:GetHeight())
    dock:SetScale(scale)
    local left, right, top = Around(windows)
    self.dockAt = DockSignature(windows, left, right, top)
    local width, height = dock:GetWidth() * scale, dock:GetHeight() * scale
    local x
    if not left then
        x = math.max(0, screenW - width - 24)
        top = (screenH + height) / 2
    else
        local roomRight, roomLeft = right + 6 + width <= screenW, left - 6 - width >= 0
        local towardRight = (left + right) / 2 <= screenW / 2
        if towardRight and roomRight then x = right + 6
        elseif not towardRight and roomLeft then x = left - 6 - width
        elseif roomRight then x = right + 6
        elseif roomLeft then x = left - 6 - width
        else x = math.max(0, screenW - width) end
        top = math.min(screenH, math.max(top, height))
    end
    dock:ClearAllPoints()
    dock:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, top / scale)
end

function Wheels:UpdateDock(gamepad)
    local around
    if (gamepad or self.previewing) and Addon.db.wheels == true and Addon.db.wheelsDock ~= false and not Addon.nativeView then
        local carrying = Carrying()
        if carrying or self.previewing or Addon.db.wheelsDockAlways == true then
            local sources, windows = DragWindows()
            if carrying or self.previewing or #sources > 0 then around = windows end
        end
    end
    if not around then
        if self.dock and self.dock:IsShown() then self.dock:Hide() end
        return
    end
    self:CreateDock()
    local dock = self.dock
    if dock.PickupMacro then
        dock.PickupMacro:SetText(Text("wheelPickupMacro"))
        dock.PickupMacro:SetShown(Shown(MacroFrame))
    end
    if dock:IsShown() and not self.joined then self:JoinFocus(true) end
    if dock:IsShown() then
        local left, right, top = Around(around)
        if DockSignature(around, left, right, top) ~= self.dockAt then
            self:PlaceDock(around)
        end
        return
    end
    self:PlaceDock(around)
    UpdateDockTexts(dock)
    self:RedrawDock()
    dock:Show()
end

function Wheels:Relocalize()
    self:NameBindings()
    if self.hud and self.hud:IsShown() then self:DrawCenter() end
    if self.editBuilt and self.hud then
        local on = self.previewing and true or false
        self.hud.Note:SetText(on and Text("wheelsEditorNote") or "")
        self.hud.Done:SetText(Text("wheelsDone"))
        for wheel, tab in ipairs(self.hud.Tabs) do tab:SetText(Wheels.Label(wheel)) end
    end
    if self.dock and self.dock:IsShown() then
        UpdateDockTexts(self.dock)
        self:RedrawDock()
    end
end
