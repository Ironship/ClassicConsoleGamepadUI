local ADDON_NAME, Addon = ...
-- Wheels: hold R3 + D-pad, L3 + X, or a custom keybind to open one of five 12-slot radial wheels.
--
-- A wheel maps directly onto WoW action bars 4-8 (Right, Left, Multi-Bar 5, 6, 7), so slot contents
-- live on Blizzard's native action bars and survive toggling Gamepad Mode.
--
-- File split (all attach to Addon.Wheels):
--   Wheels.lua       Core model, action/pet/flyout sync, custom keys, lifecycle
--   WheelsInput.lua  Secure combat click/override layer & virtual-stick blocker
--   WheelsHUD.lua    Visual radial HUD, translucent theme, cooldowns, fill editor
--   WheelsDock.lua   Mini-wheels dock beside spellbook/bags/macros
--   WheelsDiag.lua   /cgp wheels diag | sticks | focus | pet | cd
local Wheels = {}
Addon.Wheels = Wheels
local Util = Addon.Util

local COUNT, SLOTS = 5, 12
local STEP = 360 / SLOTS
-- Two combo groups: R3 + D-pad (wheels 1-4) and L3 + X (wheel 5; X is PAD3).
local GROUPS = {
    { modifier = "PADRSTICK", letter = "R3", keys = { "PADDUP", "PADDRIGHT", "PADDDOWN", "PADDLEFT" } },
    { modifier = "PADLSTICK", letter = "L3", keys = { "PAD3" } },
}
local WHEEL_PLACE = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 1, 4 }, { 2, 1 } }
local FACE_NAME = "ClassicConsoleGamepadUIWheelFace"
local PAGE_NAMES = {
    "RIGHT_ACTIONBAR_PAGE", "LEFT_ACTIONBAR_PAGE",
    "MULTIBAR_5_ACTIONBAR_PAGE", "MULTIBAR_6_ACTIONBAR_PAGE", "MULTIBAR_7_ACTIONBAR_PAGE",
}
local PAGE_FALLBACK = { 3, 4, 13, 14, 15 }
local PER_BAR = 12
local CAMERA_CVARS = { "GamePadCameraYawSpeed", "GamePadCameraPitchSpeed" }

Wheels.COUNT = COUNT
Wheels.SLOTS = SLOTS
Wheels.STEP = STEP
Wheels.GROUPS = GROUPS
Wheels.WHEEL_PLACE = WHEEL_PLACE
Wheels.FACE_NAME = FACE_NAME
Wheels.CAMERA_CVARS = CAMERA_CVARS
Wheels.WEDGE_FILE = "Interface\\AddOns\\" .. tostring(ADDON_NAME) .. "\\Textures\\Wedge30.tga"

local function Text(key) return Addon.L[key] end

function Wheels.KeysOf(wheel)
    local place = WHEEL_PLACE[wheel]
    local group = GROUPS[place[1]]
    return group.modifier, group.keys[place[2]], group.letter
end

function Wheels.Label(wheel)
    local _, key, letter = Wheels.KeysOf(wheel)
    local name = Addon.L["padKey" .. key]
    return letter .. " + " .. (name == "padKey" .. key and key or name)
end

-- Formatted controller glyphs for a wheel's combo ("R3 + D-pad up" fallback).
function Wheels.ComboGlyphs(wheel)
    local modifier, key = Wheels.KeysOf(wheel)
    return Util.KeyGlyph(modifier .. "-" .. key, Wheels.Label(wheel))
end

-- ---------------------------------------------------------------------------------------------
-- Action bar mapping & inspection
-- ---------------------------------------------------------------------------------------------

function Wheels.Base(wheel)
    local page = _G[PAGE_NAMES[wheel]]
    if type(page) ~= "number" then page = PAGE_FALLBACK[wheel] end
    return (page - 1) * PER_BAR
end

function Wheels.ActionOf(wheel, slot)
    return Wheels.Base(wheel) + slot
end

function Wheels.Filled(action)
    local ok, has = pcall(C_ActionBar.HasAction, action)
    if not ok then return false end
    local readable, truth = pcall(function() return has == true end)
    return readable and truth or false
end

function Wheels:Get(wheel, slot)
    local action = Wheels.ActionOf(wheel, slot)
    if Wheels.Filled(action) then return action end
end

-- Name, icon texture ID/path, and flyout flag for an action slot.
function Wheels.Describe(action)
    if type(action) ~= "number" then return end
    local name, icon, isFlyout
    pcall(function()
        local kind, id, subType = GetActionInfo(action)
        if kind == "spell" then
            local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
            local sname = type(info) == "table" and info.name or (GetSpellInfo and (GetSpellInfo(id)))
            if Util.IsReadableString(sname) then name = sname end
        elseif kind == "item" then
            local iname = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
            if Util.IsReadableString(iname) then name = iname end
        elseif kind == "macro" then
            local mname = GetActionText(action)
            if (not Util.IsReadableString(mname) or mname == "") and Util.IsReadableNumber(id) and id > 0 and C_Macro and C_Macro.GetMacroName then
                mname = C_Macro.GetMacroName(id)
            end
            if Util.IsReadableString(mname) then name = mname end
        elseif kind == "summonmount" then
            if Util.IsReadableNumber(id) and id > 0 and C_MountJournal and C_MountJournal.GetMountInfoByID then
                local mname = C_MountJournal.GetMountInfoByID(id)
                if Util.IsReadableString(mname) then name = mname end
            end
        elseif kind == "summonpet" then
            if Util.IsReadable(id) and id and C_PetJournal and C_PetJournal.GetPetInfoByPetID then
                local _, customName, _, _, _, _, _, speciesName = C_PetJournal.GetPetInfoByPetID(id)
                local pname = (Util.IsReadableString(customName) and customName ~= "" and customName)
                    or (Util.IsReadableString(speciesName) and speciesName)
                if pname then name = pname end
            end
        elseif kind == "companion" then
            if Util.IsReadableString(subType) and Util.IsReadableNumber(id) and GetNumCompanions and GetCompanionInfo then
                for i = 1, GetNumCompanions(subType) or 0 do
                    local _, cname, spellID = GetCompanionInfo(subType, i)
                    if spellID == id and Util.IsReadableString(cname) then name = cname; break end
                end
            end
        elseif kind == "equipmentset" then
            if Util.IsReadableString(id) and id ~= "" then
                name = id
            elseif Util.IsReadableNumber(id) and C_EquipmentSet and C_EquipmentSet.GetEquipmentSetInfo then
                local ename = C_EquipmentSet.GetEquipmentSetInfo(id)
                if Util.IsReadableString(ename) then name = ename end
            end
        elseif kind == "flyout" then
            isFlyout = true
            local spells, single, active, flyName = Util.FlyoutSpells(id)
            if single then
                local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(single)
                local fname = type(info) == "table" and info.name or (spells and spells[1] and spells[1].name) or flyName
                if Util.IsReadableString(fname) then name = fname end
            elseif Util.IsReadableString(flyName) then
                name = flyName
            end
            local showID = single or active
            if showID and C_Spell and C_Spell.GetSpellTexture then
                icon = C_Spell.GetSpellTexture(showID)
            end
            if not icon and C_Flyout and C_Flyout.GetFlyoutTexture then
                icon = C_Flyout.GetFlyoutTexture(id)
            end
        end
        if name == "" then name = nil end
        local actionText = GetActionText(action)
        if not Util.IsReadableString(actionText) or actionText == "" then actionText = nil end
        name = name or actionText or (Util.IsReadableString(kind) and kind)
    end)
    if not icon then
        local ok, tex = pcall(GetActionTexture, action)
        icon = ok and tex or 134400
    end
    return name or tostring(action), icon or 134400, isFlyout == true
end

-- ---------------------------------------------------------------------------------------------
-- Optional UsefulPlatesAndTooltips (SpellDamageInfo) damage/healing overlay bridge
-- ---------------------------------------------------------------------------------------------

local function NumbersApi()
    local root = UsefulPlatesAndTooltips_API
    if type(root) ~= "table" or type(root.Get) ~= "function" then return nil end
    local ok, api = pcall(root.Get, "SpellDamageInfo")
    if ok and type(api) == "table" and type(api.RegisterButton) == "function" then return api end
end

function Wheels:SetNumbers(frames, on)
    local api = NumbersApi()
    if not api or not frames then return end
    local want = on and Addon.db.wheelNumbers ~= false
    for _, frame in ipairs(frames) do
        if want then pcall(api.RegisterButton, frame) else pcall(api.UnregisterButton, frame) end
    end
end

function Wheels.RefreshSlotNumbers(slots)
    if Addon.db.wheelNumbers == false then return end
    local api = NumbersApi()
    if not api then return end
    if type(api.RefreshButton) == "function" then
        for _, frame in ipairs(slots) do pcall(api.RefreshButton, frame) end
    elseif type(api.Refresh) == "function" then
        pcall(api.Refresh)
    end
end

-- ---------------------------------------------------------------------------------------------
-- Event watcher: bar/spell/pet changes and cooldown/usability updates
-- ---------------------------------------------------------------------------------------------

local watcher = CreateFrame("Frame")
local STRUCTURAL_EVENTS = {
    "ACTIONBAR_SLOT_CHANGED", "SPELLS_CHANGED", "SPELL_FLYOUT_UPDATE", "PLAYER_REGEN_ENABLED",
    "PET_BAR_UPDATE", "UNIT_PET", "PET_UI_UPDATE", "PET_BAR_UPDATE_USABLE",
}
local STATE_EVENTS = {
    "ACTIONBAR_UPDATE_COOLDOWN", "ACTIONBAR_UPDATE_USABLE", "ACTIONBAR_UPDATE_STATE", "ACTION_USABLE_CHANGED",
    "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "BAG_UPDATE_COOLDOWN", "BAG_UPDATE_DELAYED",
    "PET_BAR_UPDATE_COOLDOWN", "UPDATE_SHAPESHIFT_FORM", "PLAYER_TARGET_CHANGED", "MODIFIER_STATE_CHANGED",
}
local STATE_EVENT_SET = {}
for _, event in ipairs(STRUCTURAL_EVENTS) do pcall(watcher.RegisterEvent, watcher, event) end
for _, event in ipairs(STATE_EVENTS) do
    STATE_EVENT_SET[event] = true
    pcall(watcher.RegisterEvent, watcher, event)
end

watcher:SetScript("OnEvent", function(_, event, unit)
    if STATE_EVENT_SET[event] then
        Wheels.stateDirty = true
        return
    end
    if event == "UNIT_PET" and unit ~= "player" then return end
    Wheels.stale = true
    if event == "ACTIONBAR_SLOT_CHANGED" or event == "SPELLS_CHANGED"
        or event == "SPELL_FLYOUT_UPDATE" or event == "PLAYER_REGEN_ENABLED" then
        Wheels.flyoutsDirty = true
    end
    if event == "PET_BAR_UPDATE" or event == "UNIT_PET" or event == "PET_UI_UPDATE"
        or event == "SPELLS_CHANGED" or event == "PLAYER_REGEN_ENABLED" then
        Wheels.petDirty = true
    end
    if not InCombatLockdown() and not Wheels.syncQueued then
        Wheels.syncQueued = true
        C_Timer.After(0.1, function()
            Wheels.syncQueued = nil
            if InCombatLockdown() then return end
            if Wheels.flyoutsDirty then Wheels:SyncFlyouts() end
            if Wheels.petDirty then Wheels:SyncPet() end
        end)
    end
end)

-- ---------------------------------------------------------------------------------------------
-- Dynamic wheel & pet / flyout attribute synchronization
-- ---------------------------------------------------------------------------------------------

function Wheels:DynamicCategory(wheel)
    if wheel == nil or Addon.Dynamic == nil then return nil end
    return Addon.Dynamic:CategoryOf(wheel)
end

function Wheels:IsPetWheel(wheel)
    return self:DynamicCategory(wheel) == "pet"
end

function Wheels:FirstManualWheel()
    for wheel = 1, COUNT do
        if not self:DynamicCategory(wheel) then return wheel end
    end
    return 1
end

function Wheels:ManualWheelList()
    local free = {}
    for wheel = 1, COUNT do
        if not self:DynamicCategory(wheel) then free[#free + 1] = tostring(wheel) end
    end
    if #free > 0 then return table.concat(free, ", ") end
end

-- Live entry for one slot of a pet dynamic wheel (mirrors secure layer attributes so HUD & combat stay aligned).
function Wheels:PetSlot(wheel, slot)
    if not self:IsPetWheel(wheel) then return nil end
    local dynamic = Addon.Dynamic
    if not dynamic then return nil end
    local layer = self.layer
    if layer and layer:GetAttribute("petmode" .. wheel) then
        local petAct = layer:GetAttribute("petact" .. wheel .. "_" .. slot)
        if petAct then return dynamic.PetActionEntry and dynamic.PetActionEntry(petAct) or nil end
        local petSpell = layer:GetAttribute("petspell" .. wheel .. "_" .. slot)
        if petSpell then
            if type(PetHasActionBar) == "function" and not PetHasActionBar() then return nil end
            local spellID = layer:GetAttribute("petspellid" .. wheel .. "_" .. slot)
            local icon
            if spellID and C_Spell and C_Spell.GetSpellTexture then
                local ok, tex = pcall(C_Spell.GetSpellTexture, spellID)
                if ok then icon = tex end
            end
            return { kind = "spell", id = spellID, name = petSpell, icon = icon, usable = true }
        end
        return nil
    end
    local entries = dynamic.PetEntries and dynamic.PetEntries()
    return entries and entries[slot] or nil
end

local function SetAttrIfChanged(frame, key, value)
    if frame:GetAttribute(key) ~= value then frame:SetAttribute(key, value) end
end

-- Populates petmode / petact / petspell attributes on the secure layer for taint-free combat execution.
function Wheels:SyncPet()
    local layer = self.layer
    if not layer or InCombatLockdown() then
        self.petDirty = true
        return
    end
    local dynamic = Addon.Dynamic
    local petEntries
    local petSlots = (type(NUM_PET_ACTION_SLOTS) == "number" and NUM_PET_ACTION_SLOTS) or 10
    for wheel = 1, COUNT do
        local isPet = self:IsPetWheel(wheel)
        local wasPet = layer:GetAttribute("petmode" .. wheel) == true
        if isPet then
            if not wasPet then layer:SetAttribute("petmode" .. wheel, true) end
            if petEntries == nil then
                petEntries = dynamic and dynamic.PetEntries and dynamic.PetEntries() or {}
            end
            local hasEntries = #petEntries > 0
            for slot = 1, SLOTS do
                local key = wheel .. "_" .. slot
                local act, spell, spellID
                if hasEntries then
                    local entry = petEntries[slot]
                    if entry and entry.kind == "pet" then
                        act = entry.index
                    elseif entry and entry.kind == "spell" then
                        spell, spellID = entry.name, entry.id
                    end
                elseif slot <= petSlots then
                    -- Pre-seed 1..10 when no pet is out so summoning a pet mid-combat still works.
                    act = slot
                end
                SetAttrIfChanged(layer, "petact" .. key, act)
                SetAttrIfChanged(layer, "petspell" .. key, spell)
                SetAttrIfChanged(layer, "petspellid" .. key, spellID)
            end
        elseif wasPet then
            layer:SetAttribute("petmode" .. wheel, nil)
            for slot = 1, SLOTS do
                local key = wheel .. "_" .. slot
                SetAttrIfChanged(layer, "petact" .. key, nil)
                SetAttrIfChanged(layer, "petspell" .. key, nil)
                SetAttrIfChanged(layer, "petspellid" .. key, nil)
            end
        end
    end
    self.petDirty = nil
end

-- Populates flyspell / flycount / fly* attributes on the secure layer for combat-safe flyouts.
function Wheels:SyncFlyouts()
    local layer = self.layer
    if not layer or InCombatLockdown() then return end
    for wheel = 1, COUNT do
        for slot = 1, SLOTS do
            local key = wheel .. "_" .. slot
            local action = Wheels.ActionOf(wheel, slot)
            local single, spells
            local ok, kind, id = pcall(GetActionInfo, action)
            if ok and kind == "flyout" and id then
                spells, single = Util.FlyoutSpells(id)
            end
            local prevCount = layer:GetAttribute("flycount" .. key) or 0
            if single then
                SetAttrIfChanged(layer, "flyspell" .. key, single)
                if prevCount > 0 then
                    layer:SetAttribute("flycount" .. key, nil)
                    for k = 1, prevCount do layer:SetAttribute("fly" .. key .. "_" .. k, nil) end
                end
            elseif spells and #spells >= 2 then
                local count = math.min(#spells, SLOTS)
                SetAttrIfChanged(layer, "flyspell" .. key, nil)
                SetAttrIfChanged(layer, "flycount" .. key, count)
                for k = 1, count do
                    SetAttrIfChanged(layer, "fly" .. key .. "_" .. k, spells[k].id)
                end
                for k = count + 1, prevCount do layer:SetAttribute("fly" .. key .. "_" .. k, nil) end
            else
                SetAttrIfChanged(layer, "flyspell" .. key, nil)
                if prevCount > 0 then
                    layer:SetAttribute("flycount" .. key, nil)
                    for k = 1, prevCount do layer:SetAttribute("fly" .. key .. "_" .. k, nil) end
                end
            end
        end
    end
    self.flyoutsDirty = nil
end

-- ---------------------------------------------------------------------------------------------
-- Slot placement, removal & clear
-- ---------------------------------------------------------------------------------------------

function Wheels:Trace(format, ...)
    if Addon.traceWheels then Addon:Print("wheels: " .. string.format(format, ...)) end
end

function Wheels:WarnDynamic(wheel)
    local category = self:DynamicCategory(wheel)
    if not category then return false end
    local now = GetTime()
    self.lastPlace = now
    if not self.dynWarnAt or now - self.dynWarnAt >= 1.5 then
        self.dynWarnAt = now
        local free = self:ManualWheelList()
        local catName = Text("dynName" .. category)
        if free then
            Addon:Print(string.format(Text("wheelDynamicBlocked"), wheel, catName, free))
        else
            Addon:Print(string.format(Text("wheelDynamicAllBlocked"), wheel, catName))
        end
    end
    return true
end

function Wheels:Place(wheel, slot)
    if InCombatLockdown() then Addon:Print(Text("wheelCombat")); return end
    if self:WarnDynamic(wheel) then return end
    self.lastPlace = GetTime()
    local action = Wheels.ActionOf(wheel, slot)
    self:Trace("place on wheel %s slot %s (action %s), cursor=%s", tostring(wheel), tostring(slot), tostring(action), tostring((GetCursorInfo())))
    if not GetCursorInfo() then return end
    PlaceAction(action)
    self:SyncFlyouts()
    self:Redraw()
    Addon:QueueRefresh(true)
end

function Wheels:Remove(wheel, slot, toCursor)
    if InCombatLockdown() then Addon:Print(Text("wheelCombat")); return end
    if self:WarnDynamic(wheel) then return end
    local action = Wheels.ActionOf(wheel, slot)
    if not Wheels.Filled(action) then return end
    PickupAction(action)
    if not toCursor then ClearCursor() end
    self:SyncFlyouts()
    self:Redraw()
    Addon:QueueRefresh(true)
end

function Wheels:ClearAll()
    if InCombatLockdown() then Addon:Print(Text("wheelCombat")); return end
    ClearCursor()
    for wheel = 1, COUNT do
        for slot = 1, SLOTS do
            local action = Wheels.ActionOf(wheel, slot)
            if Wheels.Filled(action) then PickupAction(action); ClearCursor() end
        end
    end
    self:SyncFlyouts()
    self:Redraw()
    Addon:QueueRefresh(true)
end

-- ---------------------------------------------------------------------------------------------
-- Custom keyboard / mouse keybindings for wheels
-- ---------------------------------------------------------------------------------------------

local function Command(wheel) return "CLICK " .. FACE_NAME .. wheel .. ":LeftButton" end

function Wheels:NameBindings()
    for wheel = 1, COUNT do
        _G["BINDING_NAME_" .. Command(wheel)] = string.format(Text("wheelKeyName"), wheel, Wheels.Label(wheel))
    end
end

function Wheels:KeyOf(wheel)
    local ok, key = pcall(GetBindingKey, Command(wheel))
    if ok and type(key) == "string" and key ~= "" then return key end
end

function Wheels:KeyText(wheel)
    local key = self:KeyOf(wheel)
    if not key then return Text("wheelKeyNone") end
    local ok, shown = pcall(GetBindingText, key, "KEY_")
    return ok and type(shown) == "string" and shown ~= "" and shown or key
end

function Wheels:SetKey(wheel, chord)
    if InCombatLockdown() then Addon:Print(Text("wheelCombat")); return false end
    local command = Command(wheel)
    local old = { GetBindingKey(command) }
    for _, key in ipairs(old) do SetBinding(key) end
    if chord then
        local taken = GetBindingAction(chord)
        if not SetBinding(chord, command) then
            for _, key in ipairs(old) do SetBinding(key, command) end
            Addon:Print(Text("wheelKeyFail"))
            return false
        end
        if type(taken) == "string" and taken ~= "" and taken ~= command then
            local name = GetBindingName and GetBindingName(taken) or taken
            Addon:Print(string.format(Text("wheelKeyTaken"), tostring(name), wheel))
        end
        Addon:Print(string.format(Text("wheelKeyDone"), wheel, self:KeyText(wheel)))
    else
        Addon:Print(string.format(Text("wheelKeyCleared"), wheel))
    end
    Util.SaveBindings()
    return true
end

function Wheels:CaptureInput(key)
    local frame = self.capture
    if not frame or not frame:IsShown() then return false end
    local wheel, done = frame.wheel, frame.done
    if key == "ESCAPE" or key == "LeftButton" or key == "RightButton" then
        frame:Hide()
        return true
    end
    if key == "BACKSPACE" or key == "DELETE" then
        frame:Hide()
        self:SetKey(wheel, nil)
        if done then done() end
        return true
    end
    local chord = Util.CaptureChord(key)
    if not chord then return true end
    frame:Hide()
    self:SetKey(wheel, chord)
    if done then done() end
    return true
end

function Wheels:CaptureKey(wheel, done)
    if InCombatLockdown() then Addon:Print(Text("wheelCombat")); return end
    local frame = self.capture
    if not frame then
        frame = CreateFrame("Frame", "ClassicConsoleGamepadUIWheelKeyCatcher", UIParent)
        frame:SetAllPoints(UIParent)
        frame:SetFrameStrata("FULLSCREEN_DIALOG")
        frame:EnableKeyboard(true)
        frame:EnableMouse(true)
        frame:Hide()
        local shade = frame:CreateTexture(nil, "BACKGROUND")
        shade:SetAllPoints()
        shade:SetColorTexture(0, 0, 0, 0.55)
        frame.Text = Addon.Fonts:String(frame, "OVERLAY", "HighlightLarge")
        frame.Text:SetPoint("CENTER", 0, 60)
        frame.Text:SetWidth(700)
        frame.Text:SetJustifyH("CENTER")
        frame:SetScript("OnKeyDown", function(f, key)
            local taken = self:CaptureInput(key)
            if not InCombatLockdown() and f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(not taken) end
        end)
        frame:SetScript("OnGamePadButtonDown", function(f, key)
            local taken = self:CaptureInput(key)
            if not InCombatLockdown() and f.SetPropagateKeyboardInput then f:SetPropagateKeyboardInput(not taken) end
        end)
        frame:SetScript("OnMouseDown", function(_, button) self:CaptureInput(button) end)
        frame:RegisterEvent("PLAYER_REGEN_DISABLED")
        frame:SetScript("OnEvent", function(f) f:Hide() end)
        frame:SetScript("OnHide", function(f)
            if not InCombatLockdown() and f.EnableGamePadButton then pcall(f.EnableGamePadButton, f, false) end
        end)
        self.capture = frame
    end
    if not InCombatLockdown() and frame.EnableGamePadButton then pcall(frame.EnableGamePadButton, frame, true) end
    frame.wheel, frame.done = wheel, done
    frame.Text:SetText(string.format(Text("wheelKeyCapture"), wheel, Wheels.Label(wheel)))
    frame:Show()
end

-- ---------------------------------------------------------------------------------------------
-- Legacy camera-CVar recovery, migrations, refresh & recovery commands
-- ---------------------------------------------------------------------------------------------

-- Restores GamePad camera speeds if an older build crashed while holding them at 0.
function Wheels:RestoreCamera()
    local db = Addon.db
    if not db or type(db.wheelSavedCamera) ~= "table" then return end
    if type(SetCVar) == "function" then
        for name, value in pairs(db.wheelSavedCamera) do pcall(SetCVar, name, value) end
    end
    db.wheelSavedCamera = nil
end

local function MigrateSettings()
    local db = Addon.db
    if db.wheelBlockRev ~= 4 then
        db.wheelBlock, db.wheelBlockRev = "hard", 4
    end
    if db.wheelCombosRev ~= 2 then
        db.wheelCombos, db.wheelCombosRev = false, 2
    end
    if db.wheelSafeRestoreRev ~= 1 then
        db.wheelSafeRestoreRev = 1
        if db.wheels == true then
            db.wheelNumbers = true
            db.wheelsDockFocus = true
            if (db.wheelDynFood or 0) > 0 or (db.wheelDynUse or 0) > 0
                or (db.wheelDynProf or 0) > 0 or (db.wheelDynPet or 0) > 0 then
                db.wheelDynamic = true
                if Addon.Dynamic and Addon.Dynamic.Request then Addon.Dynamic:Request(0.2) end
            end
        end
    end
end

function Wheels:Refresh(gamepad)
    if not self.cameraChecked then
        self.cameraChecked = true
        self:RestoreCamera()
        MigrateSettings()
    end
    local dockOk, dockError = pcall(self.UpdateDock, self, gamepad)
    if not dockOk then Addon:Note("Wheels:UpdateDock", dockError) end
    if InCombatLockdown() then return end
    local want = gamepad and Addon.db.wheels == true and not Addon.nativeView
    if want and not self.layer then self:Create() end
    local layer = self.layer
    if not layer then return end
    if want then
        local pad = Addon.Input and Addon.Input.PadFree
        if (pad and not pad()) or (Addon.Input and Addon.Input.bindingMode) or self.previewing then
            want = false
        end
    end
    if not want then
        self:SetSticks(false)
        self.holding = nil
        if layer:GetAttribute("enabled") then layer:SetAttribute("enabled", false) end
        if layer:IsShown() then layer:Hide() end
        if not self.previewing then self:SetOpen(nil) end
        return
    end
    self:SyncStickConfig()
    local combos = Addon.db.wheelCombos == true
    local combosChanged = layer:GetAttribute("combos") ~= combos
    if combosChanged then layer:SetAttribute("combos", combos) end
    local toggle = Addon.db.wheelToggle == true
    if layer:GetAttribute("toggle") ~= toggle then
        if layer:GetAttribute("openwheel") then self:Cancel() end
        layer:SetAttribute("toggle", toggle)
    end
    if not layer:GetAttribute("enabled") then layer:SetAttribute("enabled", true) end
    if self.flyoutsDirty then self:SyncFlyouts() end
    if self.petDirty then self:SyncPet() end
    if not layer:IsShown() then
        layer:Show()
    elseif (combosChanged and (not combos or not (Addon.Input and Addon.Input.ForeignPadOverridden and Addon.Input:ForeignPadOverridden())))
        or self:BindingLost() then
        Addon:Trace("Wheels:BindingLost")
        self:ReapplyLayer()
    end
end

function Wheels:Safe()
    local db = Addon.db
    db.wheelBlock, db.wheelsDockFocus, db.wheelToggle, db.wheelsDockAlways, db.wheelCombos = "off", false, false, false, false
    self:Reset()
    Addon:QueueRefresh(true)
    Addon:Print("wheels safe: no stick or camera stopping, no window-list entry, no open-choose-confirm mode, no always-up small wheels, and R3/L3 combos are off. Numbers and dynamic wheels were not touched.")
end

function Wheels:Reset()
    self.holding = nil
    if self.hud then self:SetOpen(nil) end
    self:RestoreCamera()
    self:StopSticks()
    self:JoinFocus(false)
    Addon:Print("wheels reset: stick listener off, small wheels removed from the window list. Game focus was not touched (/cgp wheels unfocus does that).")
end

function Wheels:Unfocus()
    local manager = type(GamepadMode) == "table" and GamepadMode.FrameControlsManager or nil
    if type(manager) ~= "table" or type(manager.SetUIFocusState) ~= "function" then
        Addon:Print("wheels unfocus: the game's window system is not there")
        return
    end
    if manager.isUIFocused ~= true then
        Addon:Print("wheels unfocus: the game does not think the interface has the focus (nothing done)")
        return
    end
    local ok = Util.Barrier(manager.SetUIFocusState, manager, false)
    Addon:Print("wheels unfocus: " .. (ok and "the focus was given back to the character" or "the game refused"))
end

function Wheels:Changed(key)
    if key == "wheels" and Addon.db.wheels ~= true then
        if self.previewing then self:Preview(false)
        elseif self.hud then self:SetOpen(nil) end
        if self.dock then self.dock:Hide() end
    end
    if key == "wheelCameraOnly" then self.sticksAt = nil end
    self:ApplyLayout()
    if self.PaintDockTheme then self:PaintDockTheme() end
    if key == "wheelNames" or key == "wheelHints" or key == "wheelToggle" then self:DrawCenter() end
    if key == "wheelWedges" and self.hud then
        self:ApplyStyle()
        self:Redraw()
        self:ApplySlotScales()
    end
    if key:sub(1, 8) == "wheelDyn" and Addon.Dynamic then
        self.petDirty = true
        if not InCombatLockdown() then self:SyncPet() end
        Addon.Dynamic:Reset()
        Addon.Dynamic:Request(0.2)
        self:RedrawDock()
        self:Redraw()
    end
    if key == "wheelNumbers" then
        if self.hud then self:SetNumbers(self.hud.slots, true) end
        if self.dock and self.dock:IsShown() then self:SetNumbers(self.dock.slots, true) end
    end
    if key == "wheelsDock" and self.dock and not Addon.db.wheelsDock then self.dock:Hide() end
end
