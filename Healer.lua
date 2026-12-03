local ADDON, ns = ...
local H = { cards = {}, debounceUntil = {}, status = "Waiting for the gamepad action bars" }
ns.Healer = H
_G["BINDING_NAME_CLICK EBGHealerToggle:Direct"] = "Toggle Healing Support"

-- Native button order is Left, Up, Right, Down. Never wrap the trigger bars,
-- replace their bindings, or call the native input manager's mutating methods.
local slots = {
    { unit = "party4", label = "Left", index = 1, key = "PADDLEFT" },
    { unit = "party1", label = "Up", index = 2, key = "PADDUP" },
    { unit = "party2", label = "Right", index = 3, key = "PADDRIGHT" },
    { unit = "party3", label = "Down", index = 4, key = "PADDDOWN" },
}
local CARD_SIZE, CARD_GAP = 40, 2
local pitch = CARD_SIZE + CARD_GAP
local offsets = { { -pitch, 0 }, { 0, pitch }, { pitch, 0 }, { 0, -pitch } }
H.partyDisplaySize = CARD_SIZE + 2 * pitch
H.baseScale = 0.9

-- The native bar exposes focus through its frame level. Re-arm this constant
-- state after each pass so Blizzard's state driver checks it on its next tick.
-- Only restricted code resizes the protected unit buttons, including in combat.
local updateLayout = [[
    local overlay = self:GetFrameRef("overlay")
    if not overlay then return end
    local focused = self:GetFrameRef("top-bar"):GetFrameLevel() > 4
    local state = GetGamePadState()
    if state and state.buttons then
        if state.buttons[self:GetAttribute("left-trigger")]
            or state.buttons[self:GetAttribute("right-trigger")]
            or state.buttons[self:GetAttribute("left-shoulder")]
            or state.buttons[self:GetAttribute("right-shoulder")] then focused = false end
    end
    local scale = focused and 0.9 or 0.72
    if self:GetAttribute("display-scale") ~= scale then
        overlay:SetScale(scale)
        self:SetAttribute("display-scale", scale)
    end
    local ready = focused and self:GetAttribute("enabled") and self:GetAttribute("healing")
        and self:GetAttribute("gameplay") and self:GetFrameRef("top-bar"):IsVisible()
        and self:GetFrameRef("bar"):IsVisible() or false
    self:SetAttribute("targeting-ready", ready)
    for i = 1, 4 do
        local target = self:GetFrameRef("target-" .. i)
        if target and not target:GetAttribute("held") then
            -- Don't intercept the release of a native action already held
            -- when healing mode or focus changes.
            local pressed = state and state.buttons and state.buttons[target:GetAttribute("pad-index")]
            local bind = ready and (target:GetAttribute("bound") or not pressed) or false
            if bind ~= (target:GetAttribute("bound") or false) then
                target:ClearBindings()
                if bind then target:SetBindingClick(true, target:GetAttribute("pad-key"), target:GetName(), "LeftButton") end
                target:SetAttribute("bound", bind)
            end
        end
    end
]]

local applyMode = [[
    local active = (self:GetAttribute("healing") and self:GetAttribute("enabled")) and true or false
    local group = self:GetFrameRef("group")
    local overlay = self:GetFrameRef("overlay")
    if not group or not overlay then return end
    if active == self:GetAttribute("visual-active") then return end
    if active then
        overlay:Show()
        group:SetAlpha(0)
    else
        group:SetAlpha(self:GetAttribute("original-alpha"))
        overlay:Hide()
    end
    self:SetAttribute("visual-active", active)
    self:SetAttribute("selected-unit", nil)
    self:RunAttribute("update-layout")
    self:CallMethod("ModeChanged", active)
]]

local toggle = [[
    if not down then self:SetAttribute("pressed", false) return end
    if self:GetAttribute("pressed") then return end
    self:SetAttribute("pressed", true)
    if not self:GetAttribute("enabled") or not self:GetFrameRef("bar"):IsVisible() then return end
    -- Blizzard lowers all core bars when UI navigation owns the controller.
    -- L1 may select either targeting bar (depending on shoulder preferences),
    -- or leave the top bar active during the targeting visual delay.
    local inactiveLevel = self:GetFrameRef("trigger-bar"):GetFrameLevel()
    local friendly = self:GetFrameRef("friendly-bar")
    local hostile = self:GetFrameRef("hostile-bar")
    if self:GetFrameRef("top-bar"):GetFrameLevel() <= inactiveLevel
        and (not friendly or friendly:GetFrameLevel() <= inactiveLevel)
        and (not hostile or hostile:GetFrameLevel() <= inactiveLevel) then return end
    if button ~= "Direct" then
        local state = GetGamePadState()
        if not state or not state.buttons or not state.buttons[self:GetAttribute("left-shoulder")]
            or state.buttons[self:GetAttribute("right-shoulder")]
            or state.buttons[self:GetAttribute("left-trigger")]
            or state.buttons[self:GetAttribute("right-trigger")] then return end
    end
    self:SetAttribute("healing", not self:GetAttribute("healing"))
    self:RunAttribute("apply-mode")
]]

-- Keep an already-started native action's release with that action. The wrapper
-- only suppresses hidden unmodified abilities during binding transitions; it
-- never performs targeting or replaces Blizzard's PostClick handler.
local beforeAction = [[
    local key = "ebg-heal-held-" .. button
    local held = self:GetAttribute(key)
    if not down then
        self:SetAttribute(key, nil)
        if held then return false end
        return
    end
    if held == nil then
        self:SetAttribute(key, control:GetAttribute("enabled") and control:GetAttribute("healing") and true or false)
    end
    if self:GetAttribute(key) then return false end
]]

-- Hardware CLICK bindings enter this inherited SecureActionButtonTemplate
-- handler on the initial press. Never install a binding halfway through a tap.
local beforeTarget = [[
    if not down then
        self:SetAttribute("held", nil)
        self:ClearBindings()
        self:SetAttribute("bound", nil)
        control:RunAttribute("update-layout")
        return false
    end
    if self:GetAttribute("held") then return false end
    self:SetAttribute("held", true)
    -- Retain release ownership if a modifier or healing mode changes mid-press.
    for i = 1, 8 do
        self:SetBindingClick(true, control:GetAttribute("key-prefix-" .. i) .. self:GetAttribute("pad-key"),
            self:GetName(), "LeftButton")
    end
    control:RunAttribute("update-layout")
    if not control:GetAttribute("targeting-ready") then return false end
    local ally = self:GetAttribute("ebg-heal-unit")
    if not ally or not UnitExists(ally) then return false end
    -- The restricted environment has no clock. Outside combat an ordinary
    -- timer can expire this attribute; combat uses the physical release gate.
    if not PlayerInCombat() and control:GetAttribute("debounce-" .. ally) then return false end
    local unit = ally
    if control:GetAttribute("selected-unit") == ally then unit = "player" end
    self:SetAttribute("unit", unit)
    control:SetAttribute("selected-unit", unit)
    control:SetAttribute("debounce-" .. ally, true)
    control:CallMethod("NoteSelection", ally)
]]

local function CreateCard(parent, unit, label, preview)
    local card = CreateFrame("Button", nil, parent, not preview and "SecureActionButtonTemplate" or nil)
    card:SetSize(CARD_SIZE, CARD_SIZE)
    card:RegisterForClicks("AnyUp")
    if not preview then
        card:SetAttribute("*type1", "target")
        card:SetAttribute("unit", unit)
        card:SetAttribute("useOnKeyDown", false)
    end
    card.unit = unit
    card.label = label
    card.background = card:CreateTexture(nil, "BACKGROUND")
    card.background:SetAllPoints(card)
    card.background:SetAtlas(unit == "player" and "gamepad-actionbar-squareslot-blank-normal"
        or ("gamepad-actionbar-squareslot-generic-dpad" .. label:lower() .. "-normal"), false)
    card.health = CreateFrame("StatusBar", nil, card, "EBGHealerHealthTemplate")
    card.health:SetAllPoints(card)
    card.health:SetOrientation("VERTICAL")
    card.health:SetReverseFill(false)
    card.health:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    -- Use the status bar only to size the fill. Its engine-rendered texture
    -- does not reliably honor masks; an ordinary texture follows its geometry
    -- without reading or calculating potentially restricted health values.
    card.health:SetStatusBarColor(1, 1, 1, 0)
    card.healthFill = card.health.Fill
    card.healthFill:SetAllPoints(card.health:GetStatusBarTexture())
    -- XML applies the atlas, clamp modes and native three-pixel inset together.
    -- Do not replace the atlas with its full sheet or enlarge it past the rim.
    card.healthMask = card.health.Mask
    card.health:SetMinMaxValues(0, 1)
    card.health:SetValue(0)
    card.health:EnableMouse(false)
    -- Child frames draw above their parent's font strings. Put labels on a
    -- separate layer above the full-frame health fill so they stay readable.
    local labels = CreateFrame("Frame", nil, card)
    labels:SetAllPoints(card)
    labels:SetFrameLevel(card.health:GetFrameLevel() + 1)
    labels:EnableMouse(false)
    card.labels = labels
    card.border = labels:CreateTexture(nil, "OVERLAY")
    card.border:SetAllPoints(card)
    card.border:SetAtlas("gamepad-actionbar-squareslot-border-normal", false)
    card.selectionGlow = labels:CreateTexture(nil, "OVERLAY", nil, 1)
    card.selectionGlow:SetAtlas("gamepad-actionbar-fx-squareglw", false)
    card.selectionGlow:SetPoint("TOPLEFT", card, "TOPLEFT", -5, 5)
    card.selectionGlow:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 5, -5)
    card.selectionGlow:SetBlendMode("ADD")
    card.selectionGlow:Hide()
    card.nameText = labels:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.nameText:SetPoint("TOPLEFT", 3, -3)
    card.nameText:SetPoint("TOPRIGHT", -3, -3)
    card.nameText:SetWordWrap(false)
    card.nameText:SetText("")
    card.nameText:SetShadowColor(0, 0, 0, 1)
    card.nameText:SetShadowOffset(1, -1)
    card.detail = labels:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    card.detail:SetPoint("BOTTOM", 0, 3)
    card.detail:SetText("")
    card.detail:SetShadowColor(0, 0, 0, 1)
    card.detail:SetShadowOffset(1, -1)
    card:Show()
    return card
end

function H:SetHealthColor(card, r, g, b)
    if card.healthRed == r and card.healthGreen == g and card.healthBlue == b then return end
    card.healthRed, card.healthGreen, card.healthBlue = r, g, b
    -- Only art colors are used here, never restricted health values.
    card.healthFill:SetGradient("VERTICAL",
        CreateColor(r * 0.5, g * 0.5, b * 0.5, 1), CreateColor(r, g, b, 1))
end

function H:SetSelected(card, selected)
    card.border:SetAtlas(selected and "gamepad-actionbar-squareslot-border-selected"
        or "gamepad-actionbar-squareslot-border-normal", false)
    card.selectionGlow:SetShown(selected)
end

-- Preview uses the same card art, dimensions, and positions, with plain buttons
-- that cannot execute unit-target actions or alter the live party display.
function H:CreatePreviewCards(parent)
    local cards = {}
    for i, slot in ipairs(slots) do
        cards[i] = CreateCard(parent, slot.unit, slot.label, true)
        cards[i]:SetPoint("CENTER", parent, "CENTER", offsets[i][1], offsets[i][2])
    end
    cards[5] = CreateCard(parent, "player", "You", true)
    cards[5]:SetPoint("CENTER", parent, "CENTER")
    return cards
end

function H:UpdateUnits()
    if not self.overlay or not self.overlay:IsVisible() then return end
    for _, card in ipairs(self.cards) do
        local unit = card.unit
        local exists = UnitExists(unit)
        card.nameText:SetText(exists and (UnitName(unit) or "") or "")
        local detail = ""
        local r, g, b = 0.2, 0.8, 0.45
        if exists then
            local _, class = UnitClass(unit)
            local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
            if color then r, g, b = color.r, color.g, color.b end
            if not UnitIsConnected(unit) then detail = "Offline"
            elseif UnitIsDeadOrGhost(unit) then detail = "Dead" end
        end
        card.detail:SetText(detail)
        self:SetHealthColor(card, r, g, b)
        -- Pass health straight to the widget; never divide or branch on values
        -- which may be secret on clients with restricted combat information.
        local maximum, health = 1, 0
        if exists then maximum, health = UnitHealthMax(unit), UnitHealth(unit) end
        card.health:SetMinMaxValues(0, maximum)
        card.health:SetValue(health)
        card:SetAlpha(exists and 1 or 0.45)
        self:SetSelected(card, exists and UnitIsUnit(unit, "target") or false)
    end
end

function H:Initialize()
    if self.controller then return true end
    if InCombatLockdown() then return false end
    local bar = GamepadMainActionBarFrame
    local top = bar and bar.PageUnit and bar.PageUnit.actionBars and bar.PageUnit.actionBars.topBar
    local triggerBar = bar and bar.PageUnit and bar.PageUnit.actionBars and bar.PageUnit.actionBars.leftBar
    local group = top and top.Left
    if not group or not triggerBar or not SecureHandlerWrapScript or not SecureActionButton_OnClick
        or not C_GamePad or not C_GamePad.ButtonBindingToIndex then return false end
    for _, slot in ipairs(slots) do
        if not group["ActionButton" .. slot.index] then return false end
    end
    local left = C_GamePad.ButtonBindingToIndex("PADLTRIGGER")
    local right = C_GamePad.ButtonBindingToIndex("PADRTRIGGER")
    local leftShoulder = C_GamePad.ButtonBindingToIndex("PADLSHOULDER")
    local rightShoulder = C_GamePad.ButtonBindingToIndex("PADRSHOULDER")
    if left == nil or right == nil or leftShoulder == nil or rightShoulder == nil then return false end

    local controller = CreateFrame("Button", "EBGHealerToggle", UIParent, "SecureHandlerClickTemplate,SecureHandlerStateTemplate")
    controller:RegisterForClicks("AnyDown", "AnyUp")
    controller:SetAttribute("enabled", true)
    controller:SetAttribute("healing", false)
    controller:SetAttribute("visual-active", false)
    controller:SetAttribute("left-trigger", left + 1)
    controller:SetAttribute("right-trigger", right + 1)
    controller:SetAttribute("left-shoulder", leftShoulder + 1)
    controller:SetAttribute("right-shoulder", rightShoulder + 1)
    for i, prefix in ipairs({ "", "SHIFT-", "CTRL-", "ALT-", "CTRL-SHIFT-", "ALT-SHIFT-", "ALT-CTRL-", "ALT-CTRL-SHIFT-" }) do
        controller:SetAttribute("key-prefix-" .. i, prefix)
    end
    controller:SetAttribute("original-alpha", group:GetAlpha())
    controller:SetAttribute("apply-mode", applyMode)
    controller:SetAttribute("_onclick", toggle)
    controller:SetAttribute("update-layout", updateLayout)
    controller:SetAttribute("_onstate-layout", [[
        if newstate ~= "refresh" then return end
        self:RunAttribute("update-layout")
        self:SetAttribute("state-layout", nil)
    ]])
    controller.ModeChanged = function(_, active)
        -- Only ToggleFromKeyboard starts a new session and arms its hint.
        -- R3 changes the D-pad layer within that session without repeating it.
        if not active and H.notice then H.notice:Hide() end
    end
    controller.NoteSelection = function(_, ally)
        H.debounceUntil[ally] = GetTime() + 0.2
    end
    controller:SetFrameRef("bar", bar)
    controller:SetFrameRef("top-bar", top)
    controller:SetFrameRef("trigger-bar", triggerBar)
    local bars = bar.PageUnit.actionBars
    if bars.friendlyTargetingBar then controller:SetFrameRef("friendly-bar", bars.friendlyTargetingBar) end
    if bars.hostileTargetingBar then controller:SetFrameRef("hostile-bar", bars.hostileTargetingBar) end
    controller:SetFrameRef("group", group)
    local overlay = CreateFrame("Frame", "EBGHealerParty", top, "SecureHandlerBaseTemplate")
    overlay:SetSize(H.partyDisplaySize, H.partyDisplaySize)
    overlay:SetScale(H.baseScale)
    -- Protected frames cannot anchor to decorative textures. These two real
    -- buttons define the D-pad center and follow native layout changes.
    overlay:SetPoint("TOPLEFT", group.ActionButton2, "CENTER", -H.partyDisplaySize / 2 + 6, CARD_SIZE / 2)
    overlay:SetPoint("BOTTOMRIGHT", group.ActionButton4, "CENTER", H.partyDisplaySize / 2 + 6, -CARD_SIZE / 2)
    overlay:SetFrameLevel(top:GetFrameLevel() + 10)
    overlay:EnableMouse(false)
    overlay:Hide()
    controller:SetFrameRef("overlay", overlay)
    local cards, targetButtons = {}, {}
    for i, slot in ipairs(slots) do
        local native = group["ActionButton" .. slot.index]
        local card = CreateCard(overlay, slot.unit, slot.label)
        cards[#cards + 1] = card
        card:SetPoint("CENTER", overlay, "CENTER", offsets[i][1], offsets[i][2])
        -- Keep these shown independently of the overlay so a mode change
        -- cannot discard the release of an already-owned physical press.
        local target = CreateFrame("Button", "EBGHealerTarget" .. i, UIParent,
            "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
        target:SetSize(1, 1)
        target:EnableMouse(false)
        target:RegisterForClicks("AnyDown", "AnyUp")
        target:SetAttribute("*type1", "target")
        target:SetAttribute("useOnKeyDown", true)
        target:SetAttribute("ebg-heal-unit", slot.unit)
        target:SetAttribute("pad-key", slot.key)
        target:SetAttribute("pad-index", C_GamePad.ButtonBindingToIndex(slot.key) + 1)
        controller:SetFrameRef("target-" .. i, target)
        targetButtons[i] = target
        SecureHandlerWrapScript(target, "OnClick", controller, beforeTarget)
        SecureHandlerWrapScript(native, "OnClick", controller, beforeAction)
    end
    local center = CreateCard(overlay, "player", "You")
    cards[#cards + 1] = center
    center:SetPoint("CENTER", overlay, "CENTER")
    for _, card in ipairs(cards) do
        SecureHandlerWrapScript(card, "PreClick", controller, [[
            if button == "LeftButton" and not down and UnitExists(self:GetAttribute("unit")) then
                control:SetAttribute("selected-unit", self:GetAttribute("unit"))
            end
        ]])
    end
    overlay:HookScript("OnShow", function() self:UpdateUnits() end)
    -- Publish only after every frame and reference is ready. A setup failure
    -- must never leave a usable toggle that hides the native D-pad on its own.
    self.controller, self.bar, self.group = controller, bar, group
    self.topBar = top
    self.overlay, self.cards = overlay, cards
    self.targetButtons = targetButtons
    controller:Execute(updateLayout)
    RegisterStateDriver(controller, "layout", "refresh")
    -- Native focus notifications give immediate out-of-combat routing updates.
    -- The restricted state driver continues updating ownership during combat.
    if hooksecurefunc and bar.UpdateActionBarFocusedState then
        hooksecurefunc(bar, "UpdateActionBarFocusedState", function() H:Refresh() end)
    end
    if hooksecurefunc then
        -- Observe the actual native focus change, including changes made by
        -- PageUnit directly rather than through the main bar's update method.
        hooksecurefunc(top, "SetFrameLevel", function() H:RefreshLayout() end)
    end
    return true
end

function H:RefreshLayout()
    if not self.controller or InCombatLockdown() then return end
    local top = self.topBar
    local focused = top:GetFrameLevel() > 4
    local state = C_GamePad.GetDeviceMappedState and C_GamePad.GetDeviceMappedState()
    if state and state.buttons then
        for _, key in ipairs({ "left-trigger", "right-trigger", "left-shoulder", "right-shoulder" }) do
            if state.buttons[self.controller:GetAttribute(key)] then focused = false break end
        end
    end
    local scale = focused and 0.9 or 0.72
    if self.controller:GetAttribute("display-scale") ~= scale then self.controller:Execute(updateLayout) end
end

-- Respect modifier emulation without changing any controller CVars. With no
-- emulated keyboard modifier, L3 must be free: a secure conditional shortcut
-- cannot replay an arbitrary existing binding when its chord does not match.
local function ShortcutKey()
    local prefix = ""
    for _, mod in ipairs({ { "Alt", "ALT-" }, { "Ctrl", "CTRL-" }, { "Shift", "SHIFT-" } }) do
        local value = GetCVar and GetCVar("GamePadEmulate" .. mod[1])
        if value and value:upper() == "PADLSHOULDER" then prefix = prefix .. mod[2] end
    end
    return prefix .. "PADLSTICK"
end

local function GameplayAvailable()
    if H.IsTesting and H:IsTesting() then return false end
    if not ns.IsGamepadActive() then return false end
    local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    if manager and manager.IsOnlyCoreBindingSetActive and not manager:IsOnlyCoreBindingSetActive() then return false end
    if ns.KB and ns.KB.frame and ns.KB.frame:IsShown() then return false end
    if ns.Options and ns.Options.IsShown() then return false end
    if ns.Auction and ns.Auction.frame and ns.Auction.frame:IsShown() then return false end
    if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return false end
    return true
end

function H:Refresh()
    if InCombatLockdown() or not ns.db or self.refreshing then return end
    -- Binding choices now belong only to this UI session, including /healbind.
    ns.db.healerToggleKey = nil
    if not self:Initialize() then return end
    local now = GetTime()
    for _, slot in ipairs(slots) do
        local key = "debounce-" .. slot.unit
        if self.controller:GetAttribute(key) and now >= (self.debounceUntil[slot.unit] or 0) then
            self.controller:SetAttribute(key, false)
        end
    end
    -- Outside combat, include target changes made through other UI controls.
    local selected
    if UnitIsUnit("player", "target") then selected = "player" end
    for _, slot in ipairs(slots) do
        if UnitIsUnit(slot.unit, "target") then selected = slot.unit break end
    end
    if self.controller:GetAttribute("selected-unit") ~= selected then self.controller:SetAttribute("selected-unit", selected) end
    local enabled = ns.db.healerEnabled ~= false and ns.IsGamepadActive()
    if self.controller:GetAttribute("enabled") ~= enabled then
        self.controller:SetAttribute("enabled", enabled)
        if not enabled then self.controller:SetAttribute("healing", false) end
        self.controller:Execute(applyMode)
    end
    self.controller:SetAttribute("gameplay", GameplayAvailable())
    self.controller:Execute(updateLayout)
    local preference = self.toggleKey
    local direct = preference and preference ~= "off" and true or false
    local key = enabled and preference ~= "off" and GameplayAvailable() and self.bar:IsVisible()
        and (direct and preference or ShortcutKey()) or nil
    if key == self.boundKey and direct == self.directBinding then
        if not key then
            self.status = preference == "off" and "Automatic shortcut off; use your Toggle Healing Support key binding"
                or (enabled and "Shortcut paused while navigating UI" or "Disabled")
        end
        return
    end
    self.refreshing = true
    ClearOverrideBindings(self.controller)
    self.boundKey = nil
    self.directBinding = direct
    self.controller:SetAttribute("pressed", false)
    if not key then
        self.status = preference == "off" and "Automatic shortcut off; use your Toggle Healing Support key binding"
            or (enabled and "Shortcut paused while navigating UI" or "Disabled")
        self.refreshing = false
        return
    end
    local existing = GetBindingAction and GetBindingAction(key, true)
    if not direct and existing and existing ~= "" and existing ~= "CLICK EBGHealerToggle:LeftButton" then
        self.status = key .. " is already bound to " .. existing .. "; use /healbind r3 or another dedicated key"
        self.refreshing = false
        return
    end
    -- An explicitly chosen dedicated key must take precedence over native core
    -- bindings. It is released while navigating UI; ordinary bindings are not edited.
    SetOverrideBindingClick(self.controller, direct, key, "EBGHealerToggle", direct and "Direct" or "LeftButton")
    self.boundKey = key
    self.status = direct and (key .. " toggles Healing Support (dedicated key)") or "L1 + L3 toggles Healing Support"
    self.refreshing = false
end

function H:ToggleFromKeyboard()
    local active = self.controller and self.controller:GetAttribute("healing")
    -- The keyboard controls the whole session; R3 only controls its current
    -- healing state. End the session even if R3 already switched healing off.
    local disable = active or self.sessionR3
    local ok, message = self:SetMode(not disable)
    if ok then
        if disable then
            self.toggleKey, self.sessionR3 = "off", false
            self.pendingHint = false
            if self.notice then self.notice:Hide() end
        else
            self.toggleKey, self.sessionR3 = "PADRSTICK", true
            self.pendingHint = true
        end
        self:Refresh()
    end
    return ok, message
end

function H:UpdateNotice()
    local active = self.controller and self.controller:GetAttribute("visual-active")
    if not active or not self.overlay or not self.overlay:IsVisible() then
        if self.notice then self.notice:Hide() end
        return
    end
    if self.pendingHint and GameplayAvailable() then
        if not self.notice then
            local notice = CreateFrame("Frame", "EBGHealerNotice", UIParent, "BackdropTemplate")
            notice:SetSize(380, 112)
            notice:SetFrameStrata("TOOLTIP")
            notice:SetClampedToScreen(true)
            notice:EnableMouse(false)
            notice:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
                insets = { left = 3, right = 3, top = 3, bottom = 3 } })
            notice:SetBackdropColor(0.04, 0.04, 0.04, 0.95)
            notice.text = notice:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            notice.text:SetPoint("TOPLEFT", 10, -8)
            notice.text:SetPoint("BOTTOMRIGHT", -10, 8)
            notice.text:SetWordWrap(true)
            notice.text:SetText("You are now in Healer Mode!\n\nWhile in Healer Mode, R3 switches between normal D-Pad functionality and party healing functionalty.\nExiting Healer Mode will switch R3 back to its normal functionality.")
            self.notice = notice
        end
        self.pendingHint = false
        self.noticeUntil = GetTime() + 10
        self.notice:Show()
    end
    if self.notice and self.notice:IsShown() then
        if GetTime() >= (self.noticeUntil or 0) then self.notice:Hide() return end
        local x, y = self.overlay:GetCenter()
        if x and y then
            local scale = self.overlay:GetEffectiveScale() / UIParent:GetEffectiveScale()
            self.notice:ClearAllPoints()
            self.notice:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x * scale, (y + H.partyDisplaySize / 2) * scale + 8)
        end
    end
end

function H:GetStatus()
    return (self.controller and self.controller:GetAttribute("healing") and "On. " or "Off. ") .. self.status
end

function H:SetMode(enabled)
    if InCombatLockdown() then
        return false, "Use your Healing Support binding during combat; /healmode works outside combat."
    end
    if self.CloseTest then self:CloseTest() end
    self:Refresh()
    local controller = self.controller
    if not controller then return false, "Healing Support is waiting for the native gamepad action bars." end
    if ns.db.healerEnabled == false then return false, "Enable Healing Support in /ebg options first." end
    if not controller:GetAttribute("enabled") then return false, "Enable controller mode before using Healing Support." end
    if enabled == nil then enabled = not controller:GetAttribute("healing") end
    controller:SetAttribute("healing", enabled)
    controller:Execute(applyMode)
    self:UpdateUnits()
    return true, "Healing Support " .. (enabled and "on." or "off.")
end

SLASH_EBGHEALMODE1 = "/healmode"
SlashCmdList.EBGHEALMODE = function(message)
    local command = (message or ""):lower():match("^%s*(.-)%s*$")
    if command == "status" then
        H:Refresh()
        ns.Print("Healing Support: " .. H:GetStatus())
    elseif command == "" or command == "on" or command == "off" then
        local enabled
        if command ~= "" then enabled = command == "on" end
        local _, result = H:SetMode(enabled)
        ns.Print(result)
    else
        ns.Print("Usage: /healmode [on|off|status] (no argument toggles).")
    end
end

SLASH_EBGHEALBIND1 = "/healbind"
SlashCmdList.EBGHEALBIND = function(message)
    local key = (message or ""):upper():match("^%s*(.-)%s*$")
    if key == "" then
        ns.Print("Healing Support: " .. H:GetStatus() .. ". /healbind r3, l3, F1-F12, auto, or off.")
        return
    end
    if InCombatLockdown() then ns.Print("Change the Healing Support binding outside combat.") return end
    local aliases = { R3 = "PADRSTICK", L3 = "PADLSTICK" }
    key = aliases[key] or key
    local fkey = tonumber(key:match("^F(%d+)$"))
    if key ~= "AUTO" and key ~= "OFF" and key ~= "PADRSTICK" and key ~= "PADLSTICK"
        and not (fkey and fkey >= 1 and fkey <= 12) then
        ns.Print("Usage: /healbind r3|l3|F1-F12|auto|off")
        return
    end
    if key == "AUTO" then H.toggleKey = nil
    else H.toggleKey = key == "OFF" and "off" or key end
    H.sessionR3 = key == "PADRSTICK"
    if not H.sessionR3 then
        H.pendingHint = false
        if H.notice then H.notice:Hide() end
    end
    H:Refresh()
    ns.Print("Healing Support: " .. H:GetStatus())
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "ADDON_LOADED", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS", "CVAR_UPDATE",
    "GAME_PAD_ACTIVE_CHANGED", "GAME_PAD_CONNECTED", "GAME_PAD_DISCONNECTED", "GROUP_ROSTER_UPDATE",
    "PLAYER_TARGET_CHANGED", "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_NAME_UPDATE", "UNIT_CONNECTION", "UNIT_FLAGS" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    if event:find("^UNIT_") or event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_TARGET_CHANGED" then
        H:UpdateUnits()
    else
        H:Refresh()
    end
end)
local elapsed = 0
events:SetScript("OnUpdate", function(_, dt)
    -- Catch mapped input changes on the next rendered frame, rather than
    -- waiting for the heavier 0.1-second refresh. Combat remains restricted.
    H:RefreshLayout()
    elapsed = elapsed + dt
    if elapsed < 0.1 then return end
    elapsed = 0
    H:Refresh()
    H:UpdateNotice()
end)
