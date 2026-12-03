local name, Addon = ...
-- Taint tracking, blocked-action capture, trace ring buffer, debug overlay,
-- and /cgp status | taint reports. Attaches directly to Addon so callers stay simple.

local TRACE_SIZE = 16
local trace, traceHead = {}, 0
local lastSaved, capturedBlock, lastObservedBlock, firstTaintCaptured

function Addon:Trace(label)
    traceHead = traceHead % TRACE_SIZE + 1
    trace[traceHead] = { GetTime(), label }
end

function Addon:TraceSnapshot()
    local now, out = GetTime(), {}
    for i = 1, #trace do
        local entry = trace[(traceHead + i - 1) % #trace + 1]
        out[#out + 1] = string.format("%+.2fs %s", entry[1] - now, entry[2])
    end
    return out
end

function Addon:HasFirstTaint()
    return firstTaintCaptured == true
end

local function ScanRoots()
    local native = GamepadMainActionBarFrame
    local unit = native and native.PageUnit
    local bindings = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    return {
        { "FrameControlsManager", GamepadMode and GamepadMode.FrameControlsManager },
        { "SmartNavigation", SmartNavigation },
        { "InputBindingManager", bindings },
        { "GamepadMainActionBarFrame", native },
        { "PageUnit", unit },
        { "PopupHandler", GamepadMode and GamepadMode.PopupHandler },
        { "GameTooltip", GameTooltip },
        { "ChatFrame1", ChatFrame1 },
        { "ChatFrame1EditBox", ChatFrame1EditBox },
        { "SettingsPanel", SettingsPanel },
        { "EditModeManagerFrame", EditModeManagerFrame },
        { "MainActionBar", MainActionBar },
        { "GamepadActionBarEditFrame", GamepadActionBarEditFrame },
        { "EventRegistry", EventRegistry },
    }
end

-- Reads field ownership only (issecurevariable never writes).
function Addon:ScanTaint(maxDepth)
    local ours, others, seen, budget = {}, {}, {}, 30000
    local foreign, critical = {}, 4
    others.foreign = foreign
    if not issecurevariable then return ours, others end
    local function Walk(label, object, depth, named)
        if type(object) ~= "table" or seen[object] or budget <= 0 then return end
        seen[object] = true
        for key, value in pairs(object) do
            budget = budget - 1
            local keyType = type(key)
            if keyType == "string" or keyType == "number" then
                local ok, secure, owner = pcall(issecurevariable, object, key)
                if ok and secure == false then
                    if owner == name then
                        ours[#ours + 1] = label .. "." .. tostring(key)
                    else
                        owner = tostring(owner)
                        others[owner] = (others[owner] or 0) + 1
                        if named and #foreign < 40 then
                            foreign[#foreign + 1] = label .. "." .. tostring(key) .. " = " .. owner
                        end
                    end
                end
                if depth < maxDepth and type(value) == "table" and keyType == "string" then
                    Walk(label .. "." .. key, value, depth + 1, named)
                end
            end
            if budget <= 0 then return end
        end
    end
    for index, root in ipairs(ScanRoots()) do Walk(root[1], root[2], 0, index <= critical) end
    table.sort(ours)
    table.sort(foreign)
    return ours, others
end

-- Key lists preallocated once so clean CheckNativeTaint passes allocate zero garbage.
local TAINT_CHAT = { "SELECTED_CHAT_FRAME", "ACTIVE_CHAT_EDIT_BOX", "LAST_ACTIVE_CHAT_EDIT_BOX" }
local TAINT_FOCUS = { "focusedFrame", "isUIFocused", "topSuspendedFrame", "fallThroughCatcherActive" }
local TAINT_NAVIGATION = { "activeInfo", "activePanels", "currentDirections", "selectButtonSequence" }
local TAINT_BINDINGS = { "currentCoreBindingActive", "bindingSetStack", "coreBindingListenerFunctions" }
local TAINT_ACTIVE = { "PAD1", "PAD2", "PAD3", "PAD4", "PADDUP", "PADFORWARD", "PADBACK" }
local TAINT_UNIT = { "activeBar" }

local function CheckFields(fields, label, object, keys)
    if type(object) ~= "table" then return fields end
    for i = 1, #keys do
        local key = keys[i]
        local secure, owner = issecurevariable(object, key)
        if not secure and owner == name then
            fields = fields or {}
            fields[#fields + 1] = label .. "." .. key
        end
    end
    return fields
end

function Addon:CheckNativeTaint(stage)
    if firstTaintCaptured or not self.diagnostics or not issecurevariable then return end
    local bindings = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    local unit = GamepadMainActionBarFrame and GamepadMainActionBarFrame.PageUnit
    local fields = CheckFields(nil, "_G", _G, TAINT_CHAT)
    fields = CheckFields(fields, "FrameControlsManager", GamepadMode and GamepadMode.FrameControlsManager, TAINT_FOCUS)
    fields = CheckFields(fields, "SmartNavigation", SmartNavigation, TAINT_NAVIGATION)
    fields = CheckFields(fields, "InputBindingManager", bindings, TAINT_BINDINGS)
    fields = CheckFields(fields, "InputBindingManager.activeBindings", bindings and bindings.activeBindings, TAINT_ACTIVE)
    fields = CheckFields(fields, "PageUnit", unit, TAINT_UNIT)
    if not fields then return end
    firstTaintCaptured = true
    local deep = self:ScanTaint(2)
    self.diagnostics.firstTaint = {
        version = self.version,
        time = date("%Y-%m-%d %H:%M:%S"),
        stage = stage,
        fields = fields,
        deepFields = deep,
        trace = self:TraceSnapshot(),
        stack = debugstack(2, 20, 0),
    }
end

local foreignWarned = {}
local function WarnForeign(addon, action)
    if type(addon) ~= "string" or addon == "" or foreignWarned[addon] then return end
    if not action:find("SetPreferredGamepadInteractTarget", 1, true) then return end
    foreignWarned[addon] = true
    Addon:Print(Addon.L.foreignTaint:format(addon, addon))
end

function Addon:CaptureBlockedAction(event, addon, action)
    lastObservedBlock = { event = event, addon = addon, action = action }
    if addon ~= name and type(action) == "string" then WarnForeign(addon, action) end
    if not self.diagnostics or addon ~= name or type(action) ~= "string" then return end
    local list = self.diagnostics.blocked
    if type(list) ~= "table" or list.version ~= self.version then
        list = { version = self.version }
        self.diagnostics.blocked = list
    end
    if #list >= 6 then return end
    local report = {
        time = date("%Y-%m-%d %H:%M:%S"),
        event = event,
        action = action,
        combat = InCombatLockdown() and true or false,
        trace = self:TraceSnapshot(),
        stack = debugstack(2, 24, 0),
    }
    if not capturedBlock then
        capturedBlock = true
        report.fields = self:ScanTaint(2)
        report.clientVersion, report.clientBuild = GetBuildInfo()
    end
    list[#list + 1] = report
    C_Timer.After(0, function()
        if C_AddOns and C_AddOns.SaveAddOns then pcall(C_AddOns.SaveAddOns) end
    end)
end

function Addon:Note(stage, err)
    local diag = self.diagnostics
    if not diag then return end
    local message = err and tostring(err) or nil
    local native = GamepadMainActionBarFrame
    local shown = false
    if native then
        local ok, value = pcall(native.IsShown, native)
        shown = ok and value == true
    end
    local changed = diag.stage ~= stage or diag.error ~= message
        or diag.version ~= self.version or diag.tocVersion ~= self.tocVersion
        or diag.debug ~= self.db.debug or diag.nativeShown ~= shown
        or diag.classic ~= self.classicVisible or diag.gamepad ~= self:IsGamepadMode()
        or diag.input ~= (self.Input and self.Input.state)
        or diag.blockedBy ~= (self.Input and self.Input.blockedBy)
        or diag.displayReason ~= (self.Display and self.Display.reason)
        or diag.inputError ~= (self.Input and self.Input.lastError)
        or diag.mouseRestoreError ~= (self.Input and self.Input.mouseRestoreError)
        or diag.inputCleanupError ~= (self.Input and self.Input.cleanupError)
        or diag.enabled ~= self.db.enabled or diag.compact ~= self.db.compact
        or diag.nativeView ~= self.nativeView or diag.wanted ~= self.wanted
    if message and (not diag.lastError or diag.lastError.stage ~= stage or diag.lastError.error ~= message) then
        diag.lastError = {
            stage = stage, error = message, time = date("%Y-%m-%d %H:%M:%S"), stack = debugstack(2, 20, 0),
        }
        self:Print(stage .. ": " .. message)
    end
    if not changed and not self.db.debug then return end
    diag.stage, diag.error = stage, message
    diag.version, diag.tocVersion, diag.debug = self.version, self.tocVersion, self.db.debug
    diag.time = date("%Y-%m-%d %H:%M:%S")
    diag.gamepad = self:IsGamepadMode()
    diag.enabled, diag.compact = self.db and self.db.enabled, self.db and self.db.compact
    diag.conflict, diag.nativeView, diag.wanted, diag.classic = self.conflict, self.nativeView, self.wanted, self.classicVisible
    diag.input = self.Input and self.Input.state
    diag.inputError = self.Input and self.Input.lastError
    diag.mouseRestoreError = self.Input and self.Input.mouseRestoreError
    diag.inputCleanupError = self.Input and self.Input.cleanupError
    diag.blockedBy = self.Input and self.Input.blockedBy
    diag.displayReason = self.Display and self.Display.reason
    diag.nativeShown = shown
    self.db.diagnostics = diag
    if self.db.debug and not self.debugText then
        local frame = CreateFrame("Frame", nil, UIParent)
        frame:SetPoint("TOP", 0, -120)
        frame:SetSize(1000, 40)
        local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        text:SetPoint("CENTER")
        text:SetTextColor(1, 0.85, 0.2)
        self.debugText = text
    end
    if not self.db.debug or not self:IsGamepadMode() then
        if self.debugText then self.debugText:Hide() end
    else
        local reason = tostring(diag.displayReason or "?")
        local errText = tostring(diag.mouseRestoreError or diag.inputCleanupError or diag.error
            or diag.inputError or (diag.lastError and diag.lastError.error) or "-")
        if #errText > 120 then errText = errText:sub(1, 120) end
        self.debugText:SetText(self.version .. " | display=" .. reason .. " | input=" .. tostring(diag.input)
            .. " | blocked=" .. tostring(diag.blockedBy or "-") .. " | err=" .. errText)
        self.debugText:Show()
    end
    local now = GetTime and GetTime() or 0
    if not message and not self.db.debug then return end
    if not changed or (lastSaved and now - lastSaved < 5) then return end
    lastSaved = now
    if C_AddOns and C_AddOns.SaveAddOns then pcall(C_AddOns.SaveAddOns) end
end

function Addon:PrintTaintScan()
    local ours, others = self:ScanTaint(2)
    local summary, foreign = {}, others.foreign or {}
    others.foreign = nil
    for owner, count in pairs(others) do summary[#summary + 1] = owner .. " " .. count end
    table.sort(summary)
    self.diagnostics.lastScan = {
        time = date("%Y-%m-%d %H:%M:%S"), fields = ours, others = summary, foreign = foreign, trace = self:TraceSnapshot(),
    }
    self:Print(#ours .. " native fields tainted by this addon" .. (#ours > 0 and ":" or " (none)."))
    for i = 1, math.min(#ours, 20) do print("  " .. ours[i]) end
    if #ours > 20 then print("  ... " .. (#ours - 20) .. " more in the saved variables") end
    if #summary > 0 then self:Print("Other addons: " .. table.concat(summary, ", ")) end
    if #foreign > 0 then
        self:Print(#foreign .. " gamepad focus/navigation/binding fields tainted by other addons:")
        for i = 1, math.min(#foreign, 12) do print("  " .. foreign[i]) end
        if #foreign > 12 then print("  ... " .. (#foreign - 12) .. " more in the saved variables") end
    end
    C_Timer.After(0, function()
        if C_AddOns and C_AddOns.SaveAddOns then pcall(C_AddOns.SaveAddOns) end
    end)
end

function Addon:PrintStatus()
    local native = GamepadMainActionBarFrame
    local nativeShown = false
    if native then
        local ok, value = pcall(native.IsShown, native)
        nativeShown = ok and value == true
    end
    self:Print(self.version .. " | gamepad " .. (self:IsGamepadMode() and "on" or "off")
        .. " | classic " .. (self.classicVisible and "on" or "off"))
    self:Print("enabled=" .. tostring(self.db.enabled) .. " compact=" .. tostring(self.db.compact)
        .. " conflict=" .. tostring(self.conflict or "none") .. " nativeView=" .. tostring(self.nativeView)
        .. " nativeShown=" .. tostring(nativeShown)
        .. " input=" .. tostring(self.Input and self.Input.state)
        .. " rebound=" .. tostring(self.Input and self.Input.rebound or 0)
        .. " display=" .. tostring(self.Display and self.Display.reason))
    local diag = self.diagnostics
    self:Print("last=" .. tostring(diag and diag.stage) .. " error=" .. tostring(diag and diag.error)
        .. " input=" .. tostring(diag and diag.input) .. " blockedBy=" .. tostring(diag and diag.blockedBy)
        .. " inputError=" .. tostring(diag and diag.inputError) .. " at " .. tostring(diag and diag.time))
    if diag and diag.lastError then
        self:Print("Last error: " .. diag.lastError.stage .. ": " .. diag.lastError.error .. " at " .. diag.lastError.time)
    end
    if diag and (diag.mouseRestoreError or diag.inputCleanupError) then
        self:Print("Cleanup error: " .. tostring(diag.mouseRestoreError or diag.inputCleanupError))
    end
    local blocked = diag and diag.blocked
    if type(blocked) == "table" and #blocked > 0 then
        self:Print("Blocked actions this session: " .. #blocked .. " (first: " .. blocked[1].action
            .. " at " .. blocked[1].time .. "). Details are saved with the diagnostics.")
    end
    if lastObservedBlock then
        self:Print("Last blocked action since reload: " .. tostring(lastObservedBlock.event)
            .. ", addon: " .. tostring(lastObservedBlock.addon) .. ", function: " .. tostring(lastObservedBlock.action))
    end
    local first = diag and diag.firstTaint
    if first then self:Print("First observed native taint: " .. first.stage .. " at " .. first.time) end
    self:Note("status")
end
