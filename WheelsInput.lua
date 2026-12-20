local _, Addon = ...
-- Secure combat click/override layer and selective virtual-stick blocker for Wheels.
--
-- Combat model:
--   A SecureHandlerShowHideTemplate layer owns R3/L3 override bindings (when wheelCombos is on) and five
--   SecureActionButtonTemplate face buttons (also bound to custom keys via "CLICK <face>:LeftButton").
--   Pressing opens the wheel; releasing reads GetGamePadState() in restricted Lua, resolves the slot, and
--   turns the release into a native action/spell/pet click.
--
-- Camera stick blocking:
--   The client fires raw sticks (Left, Right, Gyro) then virtual twins (Movement, Camera, Look) in order.
--   Two plain frames created out of combat consume only the desired virtual stick(s) without blocking walking:
--     1. eater   (BACKGROUND, SetPropagateKeyboardInput(true))  observes raw sticks and arms the blocker
--     2. blocker (TOOLTIP,    SetPropagateKeyboardInput(false)) shown only for the exact virtual stick to eat
local Wheels = Addon.Wheels
if not Wheels then return end

local COUNT = Wheels.COUNT
local SLOTS = Wheels.SLOTS
local STEP = Wheels.STEP
local GROUPS = Wheels.GROUPS
local WHEEL_PLACE = Wheels.WHEEL_PLACE
local FACE_NAME = Wheels.FACE_NAME

local THRESHOLD = 0.35
local WALK_GRACE = 0.25
local MAX_HOLD = 20
Wheels.MAX_HOLD = MAX_HOLD

-- ---------------------------------------------------------------------------------------------
-- Stick direction -> slot (1 at 12 o'clock, clockwise every 30 degrees; x right, y up)
-- ---------------------------------------------------------------------------------------------

function Wheels.SlotOf(len, x, y)
    if not len or len <= THRESHOLD then return nil end
    local theta = math.deg((math.atan2 or math.atan)(x, y))
    if theta < 0 then theta = theta + 360 end
    return math.floor((theta + STEP / 2) / STEP) % SLOTS + 1
end

function Wheels:CameraOnly()
    return Addon.db.wheelCameraOnly ~= false
end

function Wheels:FindSticks()
    local ok, state = pcall(C_GamePad.GetDeviceMappedState)
    local count = ok and type(state) == "table" and tonumber(state.stickCount) or 0
    local move, camera
    for index = 1, count do
        local named, name = pcall(C_GamePad.StickIndexToConfigName, index - 1)
        if named then
            if name == "Movement" then move = index elseif name == "Camera" then camera = index end
        end
    end
    self.stickMove, self.stickCamera = move or 1, camera or 2
end

function Wheels:SyncStickConfig()
    local now = GetTime()
    if self.sticksAt and now - self.sticksAt <= 2 then return end
    self.sticksAt = now
    self:FindSticks()
    local camOnly = self:CameraOnly()
    for _, modifier in ipairs(self.mods or {}) do
        if modifier:GetAttribute("stickmove") ~= self.stickMove then modifier:SetAttribute("stickmove", self.stickMove) end
        if modifier:GetAttribute("stickcamera") ~= self.stickCamera then modifier:SetAttribute("stickcamera", self.stickCamera) end
        if modifier:GetAttribute("camonly") ~= camOnly then modifier:SetAttribute("camonly", camOnly) end
    end
end

-- Furthest-pushed active stick: length, x, y.
-- Hold-mode Wheel 5 (L3 + X) allows Left Stick too so the thumb holding L3 can aim while right thumb holds X.
function Wheels:Stick()
    local ok, state = pcall(C_GamePad.GetDeviceMappedState)
    local best, bx, by = 0, 0, 0
    local camOnly = self:CameraOnly() and not (not Addon.db.wheelToggle and self.opened == 5)
    if ok and type(state) == "table" and type(state.sticks) == "table" then
        for _, index in ipairs(camOnly and { self.stickCamera or 2 } or { self.stickMove or 1, self.stickCamera or 2 }) do
            local stick = state.sticks[index]
            if type(stick) == "table" and type(stick.len) == "number" and stick.len > best then
                best, bx, by = stick.len, stick.x or 0, stick.y or 0
            end
        end
    end
    local events = self.holding and self.stickEvents
    if events then
        for _, name in ipairs(camOnly and { "Camera" } or { "Movement", "Camera" }) do
            local event = events[name]
            if event then
                local len = math.sqrt(event.x * event.x + event.y * event.y)
                if len > best then best, bx, by = len, event.x, event.y end
            end
        end
    end
    return best, bx, by
end

-- ---------------------------------------------------------------------------------------------
-- Restricted secure snippets (no function keyword, no table constructors)
-- ---------------------------------------------------------------------------------------------

local MODIFIER_CLICK = [[
    local layer = self:GetFrameRef("layer")
    if down then
        if not layer:GetAttribute("enabled") then return end
        for i = 1, self:GetAttribute("faces") do
            self:SetBindingClick(true, self:GetAttribute("face" .. i), self:GetAttribute("button" .. i), "LeftButton")
        end
        self:SetAttribute("closeafter", nil)
    elseif self:GetAttribute("facedown") then
        self:SetAttribute("closeafter", true)
    else
        for i = 1, self:GetAttribute("faces") do self:ClearBinding(self:GetAttribute("face" .. i)) end
    end
]]

local FACE_CLICK = [[
    self:SetAttribute("type", nil)
    local wheel = self:GetAttribute("wheel")
    local layer = control:GetFrameRef("layer")
    if not layer:GetAttribute("enabled") then
        control:SetAttribute("facedown", nil)
        self:SetAttribute("cgppressed", nil)
        return false
    end
    local toggle = layer:GetAttribute("toggle")
    local openwheel = layer:GetAttribute("openwheel")
    local activeFlyout = layer:GetAttribute("flyout")
    if down then
        if not activeFlyout and not (toggle and openwheel) then
            control:SetAttribute("facedown", wheel)
            self:SetAttribute("pickslot", nil)
            layer:SetAttribute("flyout", nil)
            layer:SetAttribute("flyoutid", nil)
            layer:SetAttribute("page", wheel)
            if toggle then layer:SetAttribute("openwheel", wheel) end
            layer:RunAttribute("openbind", wheel)
            self:SetAttribute("cgppressed", true)
            return false
        end
    elseif toggle or activeFlyout then
        control:SetAttribute("facedown", nil)
        if control:GetAttribute("closeafter") then
            control:SetAttribute("closeafter", nil)
            for i = 1, control:GetAttribute("faces") do control:ClearBinding(control:GetAttribute("face" .. i)) end
        end
        return false
    elseif not control:GetAttribute("facedown") then
        return false
    end
    local openface = (openwheel and layer:GetFrameRef("face" .. openwheel)) or self
    local pick = openface:GetAttribute("pickslot")
    control:SetAttribute("facedown", nil)
    local page = layer:GetAttribute("page") or wheel
    local x, y, best = 0, 0, 0
    local state = GetGamePadState()
    if state and state.sticks then
        local camOnly = control:GetAttribute("camonly") and not (not toggle and wheel == 5)
        for k = 1, 2 do
            local index = (k == 2 or not camOnly) and control:GetAttribute(k == 1 and "stickmove" or "stickcamera")
            local stick = index and state.sticks[index]
            if stick and stick.len and stick.len > best then best, x, y = stick.len, stick.x, stick.y end
        end
    end
    local slot
    if best > 0.35 then
        local theta = deg(atan2(x, y))
        if theta < 0 then theta = theta + 360 end
        slot = floor((theta + 15) / 30) % 12 + 1
    end
    if not PlayerInCombat() and pick then slot = pick end
    if control:GetAttribute("closeafter") then
        control:SetAttribute("closeafter", nil)
        for i = 1, control:GetAttribute("faces") do control:ClearBinding(control:GetAttribute("face" .. i)) end
    end
    control:SetAttribute("diag", format("%s %.2f %.2f %.2f slot=%s wheel=%s page=%s pick=%s fly=%s",
        state and "state" or "nostate", best, x, y, tostring(slot), tostring(wheel), tostring(page), tostring(pick), tostring(activeFlyout)))

    local castType, castValue
    if activeFlyout then
        local spell = slot and layer:GetAttribute("fly" .. activeFlyout .. "_" .. slot)
        if spell then castType, castValue = "spell", spell end
    elseif layer:GetAttribute("petmode" .. page) then
        local petAct = slot and layer:GetAttribute("petact" .. page .. "_" .. slot)
        local petSpell = slot and not petAct and layer:GetAttribute("petspell" .. page .. "_" .. slot)
        control:SetAttribute("diag", format("%s pet: slot=%s act=%s spell=%s",
            tostring(control:GetAttribute("diag")), tostring(slot), tostring(petAct), tostring(petSpell)))
        if petAct then
            castType, castValue = "pet", petAct
        elseif petSpell then
            castType, castValue = "spell", petSpell
        end
    else
        local base = layer:GetAttribute("base" .. page)
        local action = slot and base and (base + slot)
        local kind, id
        if action then kind, id = GetActionInfo(action) end
        if kind == "flyout" then
            local key = page .. "_" .. slot
            local single = layer:GetAttribute("flyspell" .. key)
            if single then
                castType, castValue = "spell", single
            else
                local count = layer:GetAttribute("flycount" .. key)
                if count and count > 0 then
                    local owner = openwheel or wheel
                    local ownerFace = layer:GetFrameRef("face" .. owner) or openface
                    layer:SetAttribute("flyout", key)
                    layer:SetAttribute("flyoutid", id)
                    layer:SetAttribute("openwheel", owner)
                    layer:SetAttribute("page", page)
                    ownerFace:SetAttribute("pickslot", nil)
                    layer:RunAttribute("openbind", owner)
                    ownerFace:SetAttribute("cgppressed", true)
                    return false
                end
            end
        elseif kind then
            castType, castValue = "action", action
        end
    end

    layer:SetAttribute("flyout", nil)
    layer:SetAttribute("flyoutid", nil)
    layer:SetAttribute("openwheel", nil)
    layer:SetAttribute("page", nil)
    layer:RunAttribute("closebind")
    openface:SetAttribute("cgppressed", nil)
    self:SetAttribute("cgppressed", nil)
    if not castType then return false end
    self:SetAttribute("type", castType)
    self:SetAttribute(castType == "spell" and "spell" or "action", castValue)
    self:SetAttribute("useOnKeyDown", down and true or false)
    return "LeftButton"
]]

local OPEN_BIND = [[
    local wheel = ...
    if self:GetAttribute("flyout") then
        self:ClearBinding("PADLSHOULDER")
        self:ClearBinding("PADRSHOULDER")
    else
        self:SetBindingClick(true, "PADLSHOULDER", self:GetAttribute("pageprev"), "LeftButton")
        self:SetBindingClick(true, "PADRSHOULDER", self:GetAttribute("pagenext"), "LeftButton")
    end
    if self:GetAttribute("toggle") or self:GetAttribute("flyout") then
        self:SetBindingClick(true, "PAD1", self:GetAttribute("facename" .. wheel), "LeftButton")
        self:SetBindingClick(true, "PAD2", self:GetAttribute("cancelname"), "LeftButton")
    end
]]

local CLOSE_BIND = [[
    self:ClearBinding("PADLSHOULDER")
    self:ClearBinding("PADRSHOULDER")
    self:ClearBinding("PAD1")
    self:ClearBinding("PAD2")
]]

local CLOSE_WHEEL = [[
    self:SetAttribute("flyout", nil)
    self:SetAttribute("flyoutid", nil)
    self:SetAttribute("openwheel", nil)
    self:SetAttribute("page", nil)
    self:RunAttribute("closebind")
    for w = 1, self:GetAttribute("pages") do
        local face = self:GetFrameRef("face" .. w)
        if face then face:SetAttribute("cgppressed", nil) end
    end
    for g = 1, 2 do
        local modifier = self:GetFrameRef("mod" .. g)
        if modifier then modifier:SetAttribute("facedown", nil) end
    end
]]

local PAGE_CLICK = [[
    if not down then return end
    local layer = self:GetFrameRef("layer")
    if layer:GetAttribute("flyout") then return end
    local page = layer:GetAttribute("page")
    if not page then return end
    page = page + self:GetAttribute("dir")
    local pages = layer:GetAttribute("pages")
    if page < 1 then page = pages elseif page > pages then page = 1 end
    layer:SetAttribute("page", page)
]]

local CANCEL_CLICK = [[
    if down then self:GetFrameRef("layer"):RunAttribute("closewheel") end
]]

local LAYER_SHOW = [[
    self:ClearBindings()
    if self:GetAttribute("enabled") and self:GetAttribute("combos") then
        for g = 1, 2 do
            self:SetBindingClick(true, self:GetAttribute("modkey" .. g), self:GetAttribute("modname" .. g), "LeftButton")
        end
    end
    local open = self:GetAttribute("openwheel") or self:GetAttribute("page")
    if self:GetAttribute("enabled") and open then
        self:RunAttribute("openbind", open)
    end
]]

local LAYER_HIDE = [[
    self:RunAttribute("closewheel")
    self:ClearBindings()
    for g = 1, 2 do
        local modifier = self:GetFrameRef("mod" .. g)
        modifier:ClearBindings()
        modifier:SetAttribute("facedown", nil)
        modifier:SetAttribute("closeafter", nil)
    end
]]

function Wheels:Create()
    if self.layer or InCombatLockdown() then return end
    self:NameBindings()
    self:CreateEater()
    local layer = CreateFrame("Frame", "ClassicConsoleGamepadUIWheels", UIParent, "SecureHandlerShowHideTemplate")
    layer:SetSize(1, 1)
    layer:SetPoint("CENTER")
    layer:Hide()
    self.layer, self.mods, self.faces = layer, {}, {}
    if Addon.Input and Addon.Input.RegisterWheelLayer then Addon.Input:RegisterWheelLayer(layer) end
    layer:SetAttribute("_onshow", LAYER_SHOW)
    layer:SetAttribute("_onhide", LAYER_HIDE)
    layer:SetAttribute("openbind", OPEN_BIND)
    layer:SetAttribute("closebind", CLOSE_BIND)
    layer:SetAttribute("closewheel", CLOSE_WHEEL)
    layer:SetAttribute("pages", COUNT)
    layer:HookScript("OnAttributeChanged", function(_, attr, value)
        if attr == "page" then self:SetPage(value)
        elseif attr == "flyoutid" then self:SetFlyout(value) end
    end)

    local function Handler(name, snippet, dir)
        local button = CreateFrame("Button", name, layer, "SecureHandlerClickTemplate")
        button:SetSize(1, 1)
        button:SetPoint("CENTER")
        button:RegisterForClicks("AnyDown", "AnyUp")
        button:SetFrameRef("layer", layer)
        button:SetAttribute("_onclick", snippet)
        if dir then button:SetAttribute("dir", dir) end
        return button
    end
    layer:SetAttribute("pageprev", Handler("ClassicConsoleGamepadUIWheelPagePrev", PAGE_CLICK, -1):GetName())
    layer:SetAttribute("pagenext", Handler("ClassicConsoleGamepadUIWheelPageNext", PAGE_CLICK, 1):GetName())
    layer:SetAttribute("cancelname", Handler("ClassicConsoleGamepadUIWheelCancel", CANCEL_CLICK):GetName())

    self:FindSticks()
    local camOnly = self:CameraOnly()
    for g, group in ipairs(GROUPS) do
        local modifier = CreateFrame("Button", "ClassicConsoleGamepadUIWheelMod" .. g, layer, "SecureHandlerClickTemplate")
        modifier:SetSize(1, 1)
        modifier:SetPoint("CENTER")
        modifier:RegisterForClicks("AnyDown", "AnyUp")
        self.mods[g] = modifier
        layer:SetFrameRef("mod" .. g, modifier)
        modifier:SetFrameRef("layer", layer)
        layer:SetAttribute("modkey" .. g, group.modifier)
        layer:SetAttribute("modname" .. g, modifier:GetName())
        modifier:SetAttribute("_onclick", MODIFIER_CLICK)
        modifier:SetAttribute("faces", #group.keys)
        modifier:SetAttribute("stickmove", self.stickMove)
        modifier:SetAttribute("stickcamera", self.stickCamera)
        modifier:SetAttribute("camonly", camOnly)
    end
    for wheel = 1, COUNT do
        local g, n = WHEEL_PLACE[wheel][1], WHEEL_PLACE[wheel][2]
        local modifier = self.mods[g]
        local face = CreateFrame("Button", FACE_NAME .. wheel, layer, "SecureActionButtonTemplate")
        face:SetSize(1, 1)
        face:SetPoint("CENTER")
        face:SetAttribute("wheel", wheel)
        layer:SetFrameRef("face" .. wheel, face)
        layer:SetAttribute("facename" .. wheel, face:GetName())
        layer:SetAttribute("base" .. wheel, Wheels.Base(wheel))
        face:SetAttribute("checkselfcast", true)
        face:SetAttribute("checkfocuscast", true)
        face:SetAttribute("checkmouseovercast", true)
        face:RegisterForClicks("AnyDown", "AnyUp")
        SecureHandlerWrapScript(face, "OnClick", modifier, FACE_CLICK)
        SecureHandlerWrapScript(face, "OnHide", modifier, [[control:SetAttribute("facedown", nil); self:SetAttribute("cgppressed", nil)]])
        face:HookScript("PostClick", function(f, button, down)
            if not Addon.traceWheels then return end
            self:Trace("button of wheel %d %s %s: type=%s action=%s | %s", wheel, tostring(button), down and "down" or "up",
                tostring(f:GetAttribute("type")), tostring(f:GetAttribute("action")), tostring(modifier:GetAttribute("diag")))
        end)
        face:SetScript("OnAttributeChanged", function(_, attr, value)
            if attr == "cgppressed" then
                local held = value == true
                if held and self.open and self.flyoutSpells ~= nil then
                    self.holding, self.holdingAt = true, GetTime()
                    self:SetSticks(true)
                else
                    self:SetOpen(held and wheel or nil)
                    self.holding, self.holdingAt = held or nil, GetTime()
                    self:SetSticks(held)
                end
            end
        end)
        modifier:SetAttribute("face" .. n, GROUPS[g].keys[n])
        modifier:SetAttribute("button" .. n, face:GetName())
        self.faces[wheel] = face
    end
    self:SyncFlyouts()
    self:SyncPet()
end

function Wheels:Cancel()
    if self.layer and not InCombatLockdown() then self.layer:Execute(CLOSE_WHEEL) end
end

function Wheels:ReapplyLayer()
    if self.layer and not InCombatLockdown() then self.layer:Execute(LAYER_SHOW) end
end

function Wheels:BindingLost()
    if Addon.db.wheelCombos ~= true or self.open then return false end
    local now = GetTime()
    if self.bindingCheck and now - self.bindingCheck < 1 then return false end
    self.bindingCheck = now
    if Addon.Input and Addon.Input.ForeignPadOverridden and Addon.Input:ForeignPadOverridden() then
        return false
    end
    for g, group in ipairs(GROUPS) do
        local ok, action = pcall(GetBindingAction, group.modifier, true)
        local expected = "CLICK " .. self.mods[g]:GetName() .. ":LeftButton"
        if ok and action ~= expected then
            if type(action) == "string" and action:sub(1, 6) == "CLICK "
                and not action:find("^CLICK ClassicConsoleGamepadUI") then
                return false
            end
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------------------------
-- Selective virtual-stick blocker
-- ---------------------------------------------------------------------------------------------

local RAW_ORDER = { "Left", "Right", "Gyro" }
local VIRTUAL_STICK = { Left = "Movement", Right = "Camera", Gyro = "Look" }
local WANTED_CAMERA = { Right = true }
local WANTED_BOTH = { Left = true, Right = true }

function Wheels:BlockMode()
    local mode = Addon.db.wheelBlock
    if mode == "listener" or mode == "hard" or mode == "both" or mode == "off" then return mode end
    return "hard"
end

function Wheels:LowerBlocker()
    if self.stickPending then wipe(self.stickPending) end
    if self.blocker then self.blocker:Hide() end
end

function Wheels:OnStickFrameEnd()
    if self.stickSeen then wipe(self.stickSeen) end
    self.stickArmed = nil
    if self.blocker and self.blocker:IsShown() then self:LowerBlocker() end
end

function Wheels:RaiseBlocker(wanted, stick)
    self.stickPending[VIRTUAL_STICK[stick]] = true
    local waitFor
    for _, raw in ipairs(RAW_ORDER) do
        if raw == stick then break end
        if self.stickSeen[raw] and not wanted[raw] then
            waitFor = VIRTUAL_STICK[raw]
        end
    end
    if waitFor then
        self.stickArmed = waitFor
    elseif self.blocker then
        self.blocker:Show()
    end
end

function Wheels:OnStick(stick, x, y, len)
    x, y = x or 0, y or 0
    len = len or math.sqrt(x * x + y * y)
    local now = GetTime()
    if (stick == "Movement" or stick == "Left") and (x * x + y * y) > 0.01 then self.walkingAt = now end
    if self.holding then
        if stick == "Camera" or stick == "Right" then
            self.stickEvents.Camera = { x = x, y = y, t = now }
        elseif stick == "Movement" or stick == "Left" then
            self.stickEvents.Movement = { x = x, y = y, t = now }
        end
    end
    local virtual = VIRTUAL_STICK[stick]
    if not virtual then
        if stick == self.stickArmed then
            self.stickArmed = nil
            if self.blocker then self.blocker:Show() end
        end
        return
    end
    self.stickSeen[stick] = true
    if not self.holding or now - (self.holdingAt or 0) >= MAX_HOLD then return end
    local mode = self:BlockMode()
    if mode == "off" then return end
    if mode == "listener" and now - (self.walkingAt or -10) < WALK_GRACE then return end
    local wanted = mode == "both" and WANTED_BOTH or WANTED_CAMERA
    if wanted[stick] and len > 0 then self:RaiseBlocker(wanted, stick) end
end

function Wheels:OnBlockerStick(stick, x, y, len)
    if VIRTUAL_STICK[stick] then return self:OnStick(stick, x, y, len) end
    if self.holding and (stick == "Camera" or stick == "Movement") then
        self.stickEvents[stick] = { x = x or 0, y = y or 0, t = GetTime() }
    end
    self.stickPending[stick] = nil
    if not next(self.stickPending) and self.blocker then self.blocker:Hide() end
end

function Wheels:CreateEater()
    if self.eater then return end
    self.stickEvents, self.stickSeen, self.stickPending, self.stickArmed = {}, {}, {}, nil
    local eater = CreateFrame("Frame", "ClassicConsoleGamepadUIWheelSticks", UIParent)
    eater:SetSize(1, 1)
    eater:SetPoint("CENTER")
    eater:SetFrameStrata("BACKGROUND")
    if eater.SetPropagateKeyboardInput and not InCombatLockdown() then pcall(eater.SetPropagateKeyboardInput, eater, true) end
    eater:RegisterEvent("PLAYER_LOGOUT")
    eater:SetScript("OnEvent", function() self:RestoreCamera() end)
    eater:SetScript("OnGamePadStick", function(_, stick, x, y, len) self:OnStick(stick, x, y, len) end)
    if eater.EnableGamePadStick then pcall(eater.EnableGamePadStick, eater, false) end
    eater:Hide()

    local blocker = CreateFrame("Frame", "ClassicConsoleGamepadUIWheelStickBlocker", UIParent)
    blocker:SetSize(1, 1)
    blocker:SetPoint("CENTER")
    blocker:SetFrameStrata("TOOLTIP")
    if blocker.SetPropagateKeyboardInput and not InCombatLockdown() then pcall(blocker.SetPropagateKeyboardInput, blocker, false) end
    blocker:SetScript("OnGamePadStick", function(_, stick, x, y, len) self:OnBlockerStick(stick, x, y, len) end)
    if blocker.EnableGamePadStick then pcall(blocker.EnableGamePadStick, blocker, false) end
    blocker:Hide()

    self.sticksOn = false
    self.eater, self.blocker = eater, blocker
end

function Wheels:StopSticks()
    self:LowerBlocker()
    if self.stickSeen then wipe(self.stickSeen) end
    self.stickArmed = nil
    if self.blocker and self.blocker.EnableGamePadStick then pcall(self.blocker.EnableGamePadStick, self.blocker, false) end
    if self.eater then
        self.eater:SetScript("OnUpdate", nil)
        if self.eater.EnableGamePadStick then pcall(self.eater.EnableGamePadStick, self.eater, false) end
        self.eater:Hide()
    end
    self.sticksOn = false
end

function Wheels:SetSticks(on)
    local mode = self:BlockMode()
    local eater, blocker = self.eater, self.blocker
    local listen = on and (mode == "listener" or mode == "hard" or mode == "both") and true or false
    if not eater or not eater.EnableGamePadStick then return end
    if (self.sticksOn or false) == listen and eater:IsShown() == listen then return end
    if listen then
        if self.stickSeen then wipe(self.stickSeen) end
        if self.stickPending then wipe(self.stickPending) end
        self.stickArmed = nil
        eater:Show()
        eater:SetScript("OnUpdate", function() self:OnStickFrameEnd() end)
        if blocker then
            blocker:Hide()
            if blocker.EnableGamePadStick then pcall(blocker.EnableGamePadStick, blocker, true) end
        end
        if pcall(eater.EnableGamePadStick, eater, true) then self.sticksOn = true end
    else
        self:StopSticks()
    end
end
