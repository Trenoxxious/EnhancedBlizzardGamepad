-- Exercise the real restricted snippets and engine script ordering. This is
-- not a substitute for combat/taint verification on the Forever client.
local checks = 0
local function check(ok, message) checks = checks + 1 assert(ok, message) end
local Frame = getmetatable(UIParent)
local restricted = false
local run
local function guard() assert(not combat or restricted, "insecure protected mutation in combat") end
function Frame:SetAttribute(key, value)
    guard()
    self.attributes = self.attributes or {}
    self.attributes[key] = value
    self.restrictedWrites = self.restrictedWrites or {}
    self.restrictedWrites[key] = restricted
    if key == "state-layout" and self:GetAttribute("_onstate-layout") then
        run(self:GetAttribute("_onstate-layout"), self, self, nil, nil, value)
    end
end
function Frame:GetAttribute(key) return self.attributes and self.attributes[key] end
function Frame:SetFrameRef(key, frame) guard() self.refs = self.refs or {} self.refs[key] = frame end
function Frame:GetFrameRef(key) return self.refs and self.refs[key] end
function Frame:RegisterForClicks(...) guard() self.clicks = {...} end
function Frame:SetStatusBarTexture(value) self.texture = value end
function Frame:GetStatusBarTexture()
    if not self.fillTexture then self.fillTexture = self:CreateTexture() end
    return self.fillTexture
end
function Frame:CreateMaskTexture() return CreateFrame("MaskTexture", nil, self) end
function Frame:AddMaskTexture(mask) self.mask = mask end
function Frame:SetTexture(texture, horizontalWrap, verticalWrap)
    self.texture, self.horizontalWrap, self.verticalWrap = texture, horizontalWrap, verticalWrap
end
function Frame:SetTexCoord(...) self.texCoords = {...} end
function Frame:SetAllPoints(relative) self.allPoints = relative end
function Frame:SetVertexColor(...) self.vertexColor = {...} end
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
function Frame:SetGradient(orientation, bottom, top) self.gradient = { orientation = orientation, bottom = bottom, top = top } end
function Frame:SetMinMaxValues(low, high) self.minimum, self.maximum = low, high end
function Frame:SetValue(value) self.value = value end
function Frame:SetStatusBarColor(...) self.color = {...} end
function Frame:SetOrientation(value) self.orientation = value end
function Frame:SetReverseFill(value) self.reverseFill = value end
function Frame:SetShadowColor(...) self.shadowColor = {...} end
function Frame:SetAtlas(atlas) self.atlas = atlas end
function Frame:SetBackdropBorderColor(...) self.borderColor = {...} end
function Frame:GetFrameLevel() return self.level or 4 end
function Frame:SetFrameLevel(value) self.level = value end
function Frame:SetScale(value)
    if self:GetName() == "EBGHealerParty" then guard() end
    self.scale = value
end
local setPoint = Frame.SetPoint
function Frame:SetPoint(point, relative, ...)
    if self:GetName() == "EBGHealerParty" and type(relative) == "table" then
        assert(relative.kind ~= "Texture" and relative.kind ~= "FontString", "Cannot anchor protected frames to regions")
    end
    setPoint(self, point, relative, ...)
end
function Frame:GetCenter()
    if self.centerX then return self.centerX, self.centerY end
    local first, second = self.points[1], self.points[2]
    if first and second and first[1] == "TOPLEFT" and second[1] == "BOTTOMRIGHT" then
        local x1, y1 = first[2]:GetCenter()
        local x2, y2 = second[2]:GetCenter()
        if x1 and x2 then return (x1 + x2) / 2, (y1 + y2) / 2 end
    end
end
local state = { buttons = {} }
local environment = { GetGamePadState = function() return state end }
run = function(body, owner, frame, button, down, newstate)
    local fn = assert(loadstring("return function(self, button, down, newstate) " .. body .. " end"))
    local env = setmetatable({ control = owner }, { __index = function(_, name)
        assert(environment[name], "unexpected restricted global: " .. name)
        return environment[name]
    end })
    setfenv(fn, env)
    local previous = restricted
    restricted = true
    local value = fn()(frame, button, down, newstate)
    restricted = previous
    return value
end
local function driveLayout(frame)
    local previous = restricted
    restricted = true
    frame:SetAttribute("state-layout", "refresh")
    restricted = previous
end
function RegisterStateDriver(frame, stateid, value)
    guard()
    check(stateid == "layout" and value == "refresh", "layout uses one restricted state driver")
    driveLayout(frame)
end
function Frame:Execute(body) guard() return run(body, self, self) end
function Frame:RunAttribute(key) assert(restricted) return run(self:GetAttribute(key), self, self) end
function Frame:CallMethod(name, ...)
    local previous = restricted
    restricted = false
    self[name](self, ...)
    restricted = previous
end
function SecureHandlerWrapScript(frame, script, owner, pre)
    guard()
    local old = frame:GetScript(script)
    frame:SetScript(script, function(self, button, down)
        local replacement = run(pre, owner, self, button, down)
        if replacement == false then return end
        if old then old(self, replacement or button, down) end
    end)
end
local targets, actions, posts = {}, {}, 0
local units = {
    player = { name = "Healer", hp = 90, max = 100 },
    party1 = { name = "Tank", hp = 35, max = 100 },
    party2 = { name = "Mage", hp = 100, max = 100 },
    party3 = { name = "Rogue", hp = 70, max = 100 },
    party4 = { name = "Hunter", hp = 60, max = 100 },
}
local target
function UnitExists(unit) return units[unit] ~= nil end
function UnitName(unit) return units[unit].name end
function UnitClass() return "Priest", "PRIEST" end
function UnitHealth(unit) return units[unit].hp end
function UnitHealthMax(unit) return units[unit].max end
function UnitIsConnected(unit) return not units[unit].offline end
function UnitIsDeadOrGhost(unit) return units[unit].dead end
function UnitIsUnit(unit, other) return other == "target" and target == unit end
environment.UnitExists = UnitExists
environment.PlayerInCombat = function() return combat end
function SecureActionButton_OnClick(self, button, down)
    local unit = self:GetAttribute("*unit-" .. button) or self:GetAttribute("unit")
    local action = self:GetAttribute("*type-" .. button) or self:GetAttribute("*type1")
    if action == "target" and down == (self:GetAttribute("useOnKeyDown") ~= false) and UnitExists(unit) then
        -- Safety invariant for the native-button bridge, not a full taint VM:
        -- both values consumed by the action lookup must be armed securely.
        if button == "EBGHeal" then
            assert(self.restrictedWrites["*type-EBGHeal"] and self.restrictedWrites["*unit-EBGHeal"],
                "native targeting action and unit must be set by the restricted wrapper")
        end
        targets[#targets + 1] = unit target = unit
    end
end
function Frame:Click(button, down)
    button = button or "LeftButton"
    if self.scripts.PreClick then self.scripts.PreClick(self, button, down) end
    if self:GetAttribute("_onclick") then run(self:GetAttribute("_onclick"), self, self, button, down) end
    if self.scripts.OnClick then self.scripts.OnClick(self, button, down) end
    if self.scripts.PostClick then self.scripts.PostClick(self, button, down) end
end
local bindings, overrides, cvars = {}, {}, {}
function GetCVar(key) return cvars[key] or "NONE" end
function GetBindingAction(key) return overrides[key] or bindings[key] or "" end
function ClearOverrideBindings(owner)
    guard()
    for key, value in pairs(overrides) do if value:find("CLICK " .. owner:GetName() .. ":", 1, true) == 1 then overrides[key] = nil end end
end
function SetOverrideBindingClick(owner, priority, key, name, button)
    guard() check(priority == (button == "Direct"), "only explicit dedicated keys override native core bindings")
    overrides[key] = "CLICK " .. name .. ":" .. button
end
local buttonIndices = { PADLSHOULDER = 0, PADRSHOULDER = 1, PADLTRIGGER = 2, PADRTRIGGER = 3 }
C_GamePad = { ButtonBindingToIndex = function(key) return buttonIndices[key] end }
local gameplay = true
GamepadSharedUtility = { InputBindingManager = { IsOnlyCoreBindingSetActive = function() return gameplay end } }
local function makeBar(name)
    local bar = CreateFrame("Frame", name, UIParent)
    bar.Left = CreateFrame("Frame", nil, bar)
    bar.Right = CreateFrame("Frame", nil, bar)
    bar.LeftButtonFrame = bar:CreateTexture()
    for i = 1, 4 do
        local button = CreateFrame("Button", name .. i, bar.Left)
        button.centerX = i == 1 and 244 or i == 3 and 356 or 300
        button.centerY = i == 2 and 139 or i == 4 and 61 or 100
        button:SetAttribute("type", "action")
        button:SetAttribute("action", i)
        button:SetAttribute("useOnKeyDown", true)
        button:SetScript("OnClick", function(_, _, down) actions[#actions + 1] = { name, i, down } end)
        button:SetScript("PostClick", function() posts = posts + 1 end)
        bar.Left["ActionButton" .. i] = button
    end
    return bar
end
local H = ns.Healer
ns.db = { healerEnabled = true }
combat = true
H:Refresh()
check(not H.controller, "late initialization waits until combat ends")
H:ShowTest()
check(not H:IsTesting(), "preview cannot open during combat")
combat = false
H:Refresh()
check(not H.controller, "missing native bars fail closed")
SlashCmdList.EBGHEALMODETEST("")
check(H:IsTesting() and #H.preview.cards == 5 and not H.controller, "solo preview works even before native bars exist")
check(H.preview.cards[2].health.value == 23 and H.preview.cards[5].health.value == 100, "preview fills sample health without party units")
SlashCmdList.EBGHEALMODETEST("off")
check(not H:IsTesting() and not H.preview.capturing, "preview off releases input")
local native = CreateFrame("Frame", "GamepadMainActionBarFrame", UIParent)
local bars = { topBar = makeBar("Top"), leftBar = makeBar("L2"), rightBar = makeBar("R2"), bottomBar = makeBar("Both") }
bars.friendlyTargetingBar, bars.hostileTargetingBar = makeBar("Friendly"), makeBar("Hostile")
native.PageUnit = { actionBars = bars }
bars.topBar.Left:SetAlpha(0.8)
H:Refresh()
check(H.controller and #H.cards == 5 and not H.overlay:IsShown(), "starts off with five prepared unit frames")
check(H.overlay.points[1][2] == bars.topBar.Left.ActionButton2 and H.overlay.points[2][2] == bars.topBar.Left.ActionButton4,
    "live overlay anchors to native button frames, never decorative regions")
for _, card in ipairs(H.cards) do
    check(card.health.orientation == "VERTICAL" and card.health.reverseFill == false, "health fills upward from bottom")
    check(card:GetWidth() == 40 and card:GetHeight() == 40 and card.health.allPoints == card, "square button has edge-to-edge health beneath border")
    check(card.labels:GetFrameLevel() > card.health:GetFrameLevel() and not card.backdrop, "labels stay above health with no custom backdrop or border")
    check(card.border.atlas == "gamepad-actionbar-squareslot-border-normal", "live card uses requested Blizzard gamepad border")
    check((card.background.atlas == (card.unit == "player" and "gamepad-actionbar-squareslot-blank-normal" or ("gamepad-actionbar-squareslot-generic-dpad" .. card.label:lower() .. "-normal"))) and card.background.allPoints == card,
        "native directional art remains behind missing health, with blank art for self")
    check(card.healthMask.atlas == "SquareMask" and card.healthMask.points[1][2] == card.health
        and card.healthMask.points[1][4] == 3 and card.healthMask.points[2][4] == -3
        and card.healthFill.mask == card.healthMask, "rounded mask stays fixed at inner border instead of shrinking with health")
    check(card.healthMask.horizontalWrap == "CLAMPTOBLACKADDITIVE" and card.healthMask.verticalWrap == "CLAMPTOBLACKADDITIVE"
        and not card.healthMask.texCoords, "XML mask preserves native atlas without replacing its texture sheet")
    check(card.healthFill ~= card.health:GetStatusBarTexture() and card.healthFill.allPoints == card.health:GetStatusBarTexture()
        and card.health.color[4] == 0 and card.healthMask:IsShown(),
        "visible masked texture follows transparent status-bar geometry")
    check(card.detail:GetText() == "" and card.selectionGlow.atlas == "gamepad-actionbar-fx-squareglw"
        and not card.selectionGlow:IsShown(), "cards start without direction text or selection glow")
end
check(H.cards[1].points[1][4] == -42 and H.cards[2].points[1][5] == 42
    and H.cards[3].points[1][4] == 42 and H.cards[4].points[1][5] == -42, "D-pad has equal two-pixel gaps around center")
check(H.boundKey == "PADLSTICK", "default shortcut installed on free L3")
local controller = H.controller
local overlayRef = controller:GetFrameRef("overlay")
controller:SetFrameRef("overlay", nil)
controller:SetAttribute("healing", true)
controller:Execute(controller:GetAttribute("apply-mode"))
check(bars.topBar.Left:GetAlpha() == 0.8 and not controller:GetAttribute("visual-active"), "missing overlay cannot hide native D-pad")
controller:SetAttribute("healing", false)
controller:SetFrameRef("overlay", overlayRef)
local function toggleMode(left, right)
    state.buttons[1], state.buttons[2] = left, right
    bars.leftBar.level = 4
    bars.friendlyTargetingBar.level = left and not right and 5 or 4
    bars.hostileTargetingBar.level = 4
    bars.topBar.level = not left and not right and 5 or 4
    controller:Click("LeftButton", true)
    controller:Click("LeftButton", false)
end
toggleMode(false, false)
check(not controller:GetAttribute("healing"), "L3 alone cannot toggle")
toggleMode(true, true)
check(not controller:GetAttribute("healing"), "L1 plus R1 plus L3 cannot toggle")
state.buttons[3] = true
toggleMode(false, false)
check(not controller:GetAttribute("healing"), "old L2 plus L3 shortcut cannot toggle")
toggleMode(true, false)
check(not controller:GetAttribute("healing"), "L1 plus L2 plus L3 cannot toggle")
state.buttons[3], state.buttons[4] = false, true
toggleMode(true, false)
check(not controller:GetAttribute("healing"), "L1 plus R2 plus L3 cannot toggle")
state.buttons[4] = false
combat = true
state.buttons[1] = true
bars.leftBar.level, bars.topBar.level = 4, 4
bars.friendlyTargetingBar.level = 4
controller:Click("LeftButton", true)
controller:Click("LeftButton", false)
check(not controller:GetAttribute("healing"), "UI ownership blocks toggle even during combat")
bars.hostileTargetingBar.level = 5
controller:Click("LeftButton", true)
controller:Click("LeftButton", false)
check(controller:GetAttribute("healing"), "swapped targeting shoulder supports L1 shortcut")
bars.hostileTargetingBar.level, bars.topBar.level = 4, 5
controller:Click("LeftButton", true)
controller:Click("LeftButton", false)
check(not controller:GetAttribute("healing"), "L1 shortcut also works before targeting visual delay ends")
toggleMode(true, false)
check(controller:GetAttribute("healing") and H.overlay:IsShown(), "secure chord enables in combat")
H:UpdateUnits()
check(H.cards[5]:IsVisible() and H.cards[5].nameText:GetText() == "Healer" and H.cards[5].health.value == 90,
    "player is visible in the center even when party slots are unfilled")
local gradient = H.cards[5].healthFill.gradient
check(gradient.orientation == "VERTICAL" and gradient.bottom.g == gradient.top.g * 0.5
    and H.cards[5].health.color[1] == 1, "live health has dark-to-light gradient without a second color tint")
check(bars.topBar.Left:GetAlpha() == 0 and bars.topBar.Right:GetAlpha() == 1, "only unmodified D-pad is faded")
check(bars.leftBar.Left:GetAlpha() == 1 and bars.rightBar.Left:GetAlpha() == 1 and bars.bottomBar.Left:GetAlpha() == 1, "all trigger groups retain their visuals")
state.buttons[1] = false
local expected = { "party4", "party1", "party2", "party3" }
for i, unit in ipairs(expected) do
    local button = bars.topBar.Left["ActionButton" .. i]
    button:Click("LeftButton", true)
    button:Click("LeftButton", false)
    check(targets[#targets] == unit, "native D-pad direction targets " .. unit)
    check(button:GetAttribute("type") == "action" and button:GetAttribute("action") == i, "native action attributes preserved")
end
check(#actions == 0 and #targets == 4 and posts == 8, "healing suppresses actions, targets once, and preserves native PostClick")
for _, bar in ipairs({ bars.leftBar, bars.rightBar, bars.bottomBar }) do
    bar.Left.ActionButton1:Click("LeftButton", true)
    bar.Left.ActionButton1:Click("LeftButton", false)
end
check(#actions == 6 and #targets == 4, "trigger bars preserve both action edges")
units.party4 = nil
bars.topBar.Left.ActionButton1:Click("LeftButton", true)
bars.topBar.Left.ActionButton1:Click("LeftButton", false)
check(#targets == 4 and #actions == 6, "empty slot neither retargets nor casts hidden action")
H:UpdateUnits()
check(H.cards[1].nameText:GetText() == "" and H.cards[1].detail:GetText() == "" and H.cards[1].health.value == 0, "departed party member clears visual")
units.party1.hp = 12
units.party2.offline = true
units.party3.dead = true
H:UpdateUnits()
check(H.cards[2].health.value == 12 and H.cards[2].health.maximum == 100, "health updates without percentages")
check(H.cards[3].detail:GetText() == "Offline" and H.cards[4].detail:GetText() == "Dead", "connection and death displayed")
H.cards[5]:SetScript("OnClick", SecureActionButton_OnClick)
H.cards[5]:Click("LeftButton", false)
check(target == "player", "center supports mouse self-target")
local up = bars.topBar.Left.ActionButton2
up:Click("LeftButton", true)
local targetCount = #targets
toggleMode(true, false)
up:Click("LeftButton", false)
check(#actions == 6 and #targets == targetCount, "healing press still owns release after disabling")
check(not H.overlay:IsShown() and bars.topBar.Left:GetAlpha() == 0.8, "disable restores original alpha")
up:Click("LeftButton", true)
toggleMode(true, false)
up:Click("LeftButton", false)
check(#actions == 8 and actions[7][3] == true and actions[8][3] == false, "native press still gets release after enabling")
controller:Click("LeftButton", true)
local mode = controller:GetAttribute("healing")
controller:Click("LeftButton", true)
check(controller:GetAttribute("healing") == mode, "repeated L3 down toggles only once")
controller:Click("LeftButton", false)
ns.db.healerEnabled = false
H:Refresh()
check(controller:GetAttribute("enabled"), "settings changes wait for combat end")
combat = false
H:Refresh()
check(not controller:GetAttribute("enabled") and not H.boundKey and not H.overlay:IsShown(), "disable cleans up after combat")
ns.db.healerEnabled = true
cvars.GamePadEmulateShift = "PADLSHOULDER"
H:Refresh()
check(H.boundKey == "SHIFT-PADLSTICK" and not overrides.PADLSTICK, "emulated L1 only binds its modified L3")
gameplay = false
H:Refresh()
check(not H.boundKey and not overrides["SHIFT-PADLSTICK"], "UI navigation relinquishes shortcut")
gameplay = true
bindings["SHIFT-PADLSTICK"] = "JUMP"
H:Refresh()
check(not H.boundKey and H:GetStatus():find("already bound"), "existing shortcut is preserved with diagnostic")
bindings["SHIFT-PADLSTICK"] = nil
H:Refresh()
check(H.boundKey, "shortcut resumes after conflict removed")
toggleMode(true, false)
C_InputInterfaceStyle.GetCurrentStyle = function() return 0 end
H:Refresh()
check(not H.boundKey and not H.overlay:IsShown() and not controller:GetAttribute("healing"), "keyboard mode restores native presentation")
SlashCmdList.EBGHEALMODE("on")
check(not controller:GetAttribute("healing") and messages[#messages]:find("controller mode"), "slash explains controller-mode requirement")
C_InputInterfaceStyle.GetCurrentStyle = function() return 1 end
SlashCmdList.EBGHEALMODE("")
check(controller:GetAttribute("healing") and H.overlay:IsShown(), "bare /healmode enables")
SlashCmdList.EBGHEALMODE(" ON ")
check(controller:GetAttribute("healing"), "explicit on is idempotent and accepts spaces/case")
SlashCmdList.EBGHEALMODE("status")
check(controller:GetAttribute("healing") and messages[#messages]:find("On%."), "status reports without toggling")
SlashCmdList.EBGHEALMODE("off")
check(not controller:GetAttribute("healing") and bars.topBar.Left:GetAlpha() == 0.8, "slash off restores native D-pad")
SlashCmdList.EBGHEALMODE("invalid")
check(not controller:GetAttribute("healing") and messages[#messages]:find("Usage"), "invalid slash argument does not toggle")
combat = true
SlashCmdList.EBGHEALMODE("on")
check(not controller:GetAttribute("healing") and messages[#messages]:find("during combat"), "slash combat guard preserves mode and explains secure chord")
SlashCmdList.EBGHEALMODE("status")
check(messages[#messages]:find("Off%."), "slash status works in combat")
combat = false
ns.db.healerEnabled = false
SlashCmdList.EBGHEALMODE("on")
check(not controller:GetAttribute("healing") and messages[#messages]:find("/ebg options"), "slash respects disabled feature")

-- Solo preview must never execute a protected target action, change live mode,
-- or add mock units to the actual party cards.
ns.db.healerEnabled = true
H:SetMode(true)
local liveTargetCount, liveActionCount, liveCardCount = #targets, #actions, #H.cards
local realTarget = target
units.party1, units.party2, units.party3, units.party4 = nil, nil, nil, nil
SlashCmdList.EBGHEALMODETEST(" ON ")
local P = H.preview
check(H:IsTesting() and P.capturing and not H.boundKey, "solo test captures pad and relinquishes real shortcut")
check(controller:GetAttribute("healing") and #H.cards == liveCardCount, "test preserves live healer mode and its cards")
check(P.onDPad and P.canvas.points[1][2] == UIParent and P.canvas.points[1][4] == 300 and P.canvas.points[1][5] == 100,
    "test frames copy actual live D-pad center")
check(bars.topBar.Left:GetAlpha() == 0 and H.overlay:GetAlpha() == 0 and not P.frame.backdrop,
    "placement preview hides underlying native and live cards without a panel background")
check(bars.leftBar.Left:GetAlpha() == 1 and bars.rightBar.Left:GetAlpha() == 1 and bars.bottomBar.Left:GetAlpha() == 1,
    "preview leaves trigger-layer groups visible")
bars.topBar:SetScale(1.5)
P.frame.scripts.OnUpdate(P.frame, 0.2)
check(math.abs(P.canvas.scale - 1.5 * H.overlay.scale) < 0.00001, "placement preview follows native and healing scaling")
bars.topBar:SetScale(1)
bars.topBar.Left.ActionButton2.centerX, bars.topBar.Left.ActionButton4.centerX = 325, 325
P.frame.scripts.OnUpdate(P.frame, 0.2)
check(P.canvas.points[1][4] == 325, "placement preview follows native movement")
bars.topBar.Left.ActionButton2.centerX, bars.topBar.Left.ActionButton4.centerX = 300, 300
for _, card in ipairs(P.cards) do
    check(not card:GetAttribute("*type1") and not card:GetAttribute("unit"), "sample buttons have no secure targeting attributes")
end
local function pad(key, delay)
    now = now + (delay or 0.21)
    P.frame.scripts.OnGamePadButtonDown(P.frame, key)
    P.frame.scripts.OnGamePadButtonUp(P.frame, key)
end
for i, key in ipairs({ "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN" }) do
    pad(key)
    check(P.selected == expected[i] and P.cards[i].border.atlas == "gamepad-actionbar-squareslot-border-selected" and P.cards[i].selectionGlow:IsShown(), "test D-pad selects and lights native border for " .. expected[i])
end
pad("PAD1")
check(P.selected == "player", "test face button selects center")
check(P.cards[5].selectionGlow:IsShown() and P.cards[5].border.atlas == "gamepad-actionbar-squareslot-border-selected"
    and not P.cards[4].selectionGlow:IsShown(), "selection glow moves from ally to self")
P.cards[2]:Click("LeftButton", false)
check(P.selected == "party1" and P.targetText:GetText() == "Test target: Tank", "mouse selects a simulated target")
P.frame.scripts.OnGamePadButtonDown(P.frame, "PADRSHOULDER")
P.frame.scripts.OnGamePadButtonDown(P.frame, "PADRSHOULDER")
P.frame.scripts.OnGamePadButtonUp(P.frame, "PADRSHOULDER")
check(P.scenario == 2 and P.cards[2].health.value == 65, "sample switches once per press and updates health")
P.next:Click("LeftButton", false)
check(P.scenario == 3 and P.cards[1].nameText:GetText() == "" and P.cards[1].detail:GetText() == "", "third sample includes an empty slot")
check(P.cards[3].detail:GetText() == "Offline" and P.cards[4].detail:GetText() == "Dead" and P.cards[4].health.value == 0, "third sample displays offline and dead members")
pad("PADDLEFT")
check(P.selected == "party1", "empty test slot cannot be selected")
pad("PADDDOWN")
check(P.selected == "party3", "dead test member can be selected")
P.previous:Click("LeftButton", false)
check(P.scenario == 2, "mouse previous sample works")
check(#targets == liveTargetCount and #actions == liveActionCount and target == realTarget, "all preview actions preserve the real target and abilities")
gameplay = false
P.frame.scripts.OnUpdate(P.frame, 0.2)
check(not P.capturing, "preview yields controller to native UI")
P.frame.scripts.OnGamePadButtonDown(P.frame, "PADDUP")
check(P.selected == "party3" and P.frame.propagate, "UI D-pad is not consumed by preview")
gameplay = true
P.frame.scripts.OnUpdate(P.frame, 0.2)
pad("PADSYSTEM")
check(P.frame.propagate, "system button remains available during test")
pad("PAD2")
check(not H:IsTesting() and not P.capturing and H.boundKey and controller:GetAttribute("healing"), "closing test restores shortcut and preserves live mode")
check(H.overlay:GetAlpha() == 1 and bars.topBar.Left:GetAlpha() == 0, "closing placement test restores live healer display")
C_InputInterfaceStyle.GetCurrentStyle = function() return 0 end
H:ShowTest()
check(H:IsTesting() and not P.capturing, "mouse preview works without controller mode")
check(not P.onDPad and bars.topBar.Left:GetAlpha() == 0.8, "fallback placement restores native group after controller exit")
P.cards[3]:Click("LeftButton", false)
check(P.selected == "party2", "mouse-only preview selects sample")
SlashCmdList.EBGHEALMODETEST("invalid")
check(H:IsTesting() and messages[#messages]:find("Usage"), "invalid test argument preserves open preview")
SlashCmdList.EBGHEALMODETEST("")
check(not H:IsTesting(), "bare test command closes preview")
C_InputInterfaceStyle.GetCurrentStyle = function() return 1 end
H:SetMode(true)
H:ShowTest()
combat = true
P.frame.scripts.OnEvent(P.frame, "PLAYER_REGEN_DISABLED")
check(not H:IsTesting() and controller:GetAttribute("healing"), "combat closes preview without disabling live healer mode")
combat = false
P.frame.scripts.OnEvent(P.frame, "PLAYER_REGEN_ENABLED")
H:Refresh()
check(not P.capturing and H.boundKey, "post-combat cleanup releases hidden capture and restores shortcut")
H:ShowTest()
SlashCmdList.EBGHEALMODE("off")
check(not H:IsTesting() and not controller:GetAttribute("healing"), "real mode command closes the preview before applying")
H:ShowTest()
check(P.onDPad and bars.topBar.Left:GetAlpha() == 0, "test also covers native D-pad with real healing mode off")
H:CloseTest()
check(bars.topBar.Left:GetAlpha() == 0.8 and not H.overlay:IsShown(), "test restores native alpha when real healing mode is off")

units.party1 = { name = "Tank", hp = 35, max = 100 }
units.party2 = { name = "Mage", hp = 70, max = 100 }
target = "player"
H:SetMode(true)
now = now + 1
H:Refresh()
local function direction(index)
    bars.topBar.Left["ActionButton" .. index]:Click("LeftButton", true)
    bars.topBar.Left["ActionButton" .. index]:Click("LeftButton", false)
end
direction(2)
check(target == "party1", "first up press selects the ally")
local beforeSpam = #targets
now = now + 0.1
H:Refresh()
direction(2)
check(target == "party1" and #targets == beforeSpam, "same direction inside 0.2 seconds is ignored outside combat")
now = now + 0.11
H:Refresh()
direction(2)
check(target == "player", "same direction after buffer retargets self")
now = now + 0.21
H:Refresh()
direction(2)
check(target == "party1", "next accepted same direction returns to ally")
direction(3)
check(target == "party2", "different direction is not blocked by previous direction's buffer")
combat = true
up:Click("LeftButton", true)
beforeSpam = #targets
up:Click("LeftButton", true)
check(target == "party1" and #targets == beforeSpam, "held D-pad repeats cannot toggle target during combat")
up:Click("LeftButton", false)
direction(2)
check(target == "player", "released and repressed direction retargets self in combat")
direction(2)
check(target == "party1", "combat target alternates back to chosen ally")
combat = false
H:ShowTest()
check(P.cards[2].border.atlas == "gamepad-actionbar-squareslot-border-normal", "test cards share the native gamepad border")
check(P.cards[2]:GetWidth() == 40 and P.cards[2]:GetHeight() == 40 and P.cards[2].points[1][5] == 42,
    "test layout shares square dimensions and tight spacing")
gradient = P.cards[2].healthFill.gradient
check(P.cards[2].background.atlas == "gamepad-actionbar-squareslot-generic-dpadup-normal" and gradient.top.r == 0.96
    and gradient.bottom.r == 0.48, "test cards share directional art and class-colored gradient")
check(not P.cards[2].backdrop and P.cards[2].healthFill.mask == P.cards[2].healthMask,
    "test frames also use the mask without a custom border")
pad("PADDUP")
check(P.selected == "party1", "test first direction selects ally")
pad("PADDUP", 0.1)
check(P.selected == "party1", "test ignores direction repeated within buffer")
pad("PADDUP", 0.11)
check(P.selected == "player", "test second accepted direction selects self")
pad("PADDUP", 0.21)
check(P.selected == "party1", "test third accepted direction returns to ally")
pad("PADDRIGHT", 0)
check(P.selected == "party2", "test allows immediate different direction")
H:CloseTest()
gameplay = true
bars.topBar.level, bars.leftBar.level = 5, 4
state.buttons = {}
bindings.PADRSTICK = "INTERACTTARGET"
SlashCmdList.EBGHEALBIND("r3")
check(H.toggleKey == "PADRSTICK" and H.boundKey == "PADRSTICK"
    and overrides.PADRSTICK == "CLICK EBGHealerToggle:Direct", "dedicated R3 reaches secure toggle despite an existing core binding")
check(bindings.PADRSTICK == "INTERACTTARGET", "dedicated key leaves saved native binding untouched")
combat = true
mode = controller:GetAttribute("healing")
controller:Click("Direct", true)
check(controller:GetAttribute("healing") ~= mode, "dedicated toggle works in combat without L1 or mapped device state")
controller:Click("Direct", true)
check(controller:GetAttribute("healing") ~= mode, "dedicated toggle ignores held repeats")
controller:Click("Direct", false)
controller:Click("Direct", true)
controller:Click("Direct", false)
check(controller:GetAttribute("healing") == mode, "dedicated toggle accepts a released and repressed key")
SlashCmdList.EBGHEALBIND("F8")
check(H.toggleKey == "PADRSTICK", "binding changes wait until out of combat")
combat = false
gameplay = false
H:Refresh()
check(not overrides.PADRSTICK and not H.boundKey, "dedicated override yields to UI navigation")
gameplay = true
H:Refresh()
check(H.boundKey == "PADRSTICK", "dedicated override returns to gameplay")
SlashCmdList.EBGHEALBIND("F8")
check(H.boundKey == "F8" and not overrides.PADRSTICK, "keyboard fallback replaces only the addon override")
SlashCmdList.EBGHEALBIND("PADDUP")
check(H.boundKey == "F8" and H.toggleKey == "F8", "invalid binding cannot take over a healing direction")
SlashCmdList.EBGHEALBIND("off")
H:Refresh()
check(not H.boundKey and not overrides.F8 and H:GetStatus():find("shortcut off"), "off clears and reports automatic overrides")
SlashCmdList.EBGHEALBIND("auto")
check(H.toggleKey == nil and H.boundKey == "SHIFT-PADLSTICK", "auto restores modifier-aware L1 and L3 behavior")
check(_G["BINDING_NAME_CLICK EBGHealerToggle:Direct"] == "Toggle Healing Support", "standard CLICK binding has a settings label")
ns.db.healerToggleKey = "PADRSTICK"
H:Refresh()
check(ns.db.healerToggleKey == nil and not overrides.PADRSTICK, "legacy saved shortcut is discarded rather than restoring R3 after reload")

combat = true
state.buttons = {}
bars.topBar.level = 5
driveLayout(controller)
check(H.overlay.scale == 0.9 and controller:GetAttribute("state-layout") == nil,
    "secure layout applies 90 percent and re-arms the next focus check")
state.buttons[3] = true
driveLayout(controller)
check(H.overlay.scale == 0.72, "held trigger shrinks to 72 percent during combat")
state.buttons[3] = false
bars.topBar.level = 4
driveLayout(controller)
check(H.overlay.scale == 0.72, "unfocused HUD stays shrunk without a held modifier")
bars.topBar.level = 5
driveLayout(controller)
check(H.overlay.scale == 0.9, "releasing focus restores 90 percent during combat")
combat = false

H:SetMode(false)
local kb = ns.KB
kb.page = "letters"
kb:Build()
check(kb.frame.heal.icon.atlas == "bags-icon-addslots" and kb.frame.heal:IsShown(), "keyboard exposes the requested healing icon")
kb:SelectKey(1, #kb.grid[1] - 1)
kb:Move(0, -1)
check(kb:OnHealer(), "pad reaches healing from the top keyboard row")
kb:Move(1, 0)
check(kb:OnGear(), "header navigation still reaches Settings")
kb:Move(-1, 0)
check(kb:OnHealer(), "header navigation returns to Healing Support")
kb.frame:Show()
kb.padButton = "PAD1"
kb:RunAction("select")
kb.padButton = nil
check(not controller:GetAttribute("healing") and kb.healerOnRelease == "PAD1", "keyboard healing waits for the selecting button's release")
kb.frame:GetScript("OnGamePadButtonUp")(kb.frame, "PAD1")
check(controller:GetAttribute("healing") and H.sessionR3 and H.toggleKey == "PADRSTICK"
    and not kb.frame:IsShown(), "keyboard button enables healing and closes after accepting selection")
check(ns.db.healerToggleKey == nil and overrides.PADRSTICK == "CLICK EBGHealerToggle:Direct",
    "keyboard reserves R3 without saving a permanent preference")
H:UpdateNotice()
check(H.notice and H.notice:IsShown() and H.notice.text:GetText():find("You are now in Healer Mode!", 1, true), "ten-second session hint appears above party frames")
now = now + 9.9
H:UpdateNotice()
check(H.notice:IsShown(), "session hint lasts for ten seconds")
now = now + 0.11
H:UpdateNotice()
check(not H.notice:IsShown(), "session hint expires")
controller:Click("Direct", true)
controller:Click("Direct", false)
H:Refresh()
check(not controller:GetAttribute("healing") and H.boundKey == "PADRSTICK", "turning healing off preserves the session toggle")
controller:Click("Direct", true)
controller:Click("Direct", false)
H:UpdateNotice()
check(controller:GetAttribute("healing") and H.notice:IsShown(), "R3 can re-enable healing and show the hint again")
combat = true
mode = controller:GetAttribute("healing")
local ok = H:ToggleFromKeyboard()
check(not ok and controller:GetAttribute("healing") == mode, "keyboard activation cannot mutate protected mode in combat")
check(H.sessionR3 and H.boundKey == "PADRSTICK", "blocked keyboard disable preserves the session binding")
combat = false
bindings.PADRSTICK = "TOGGLEPINGSYSTEM"
kb:ToggleHealer()
check(not controller:GetAttribute("healing") and not H.sessionR3 and not H.boundKey,
    "keyboard disable turns off healing and releases the session shortcut")
check(GetBindingAction("PADRSTICK") == "TOGGLEPINGSYSTEM" and not H.pendingHint and not H.notice:IsShown(),
    "keyboard disable restores native Ping and dismisses the hint")
H:Refresh()
check(not overrides.PADRSTICK, "refresh cannot re-arm the ended session")
kb:ToggleHealer()
check(controller:GetAttribute("healing") and H.sessionR3 and H.boundKey == "PADRSTICK",
    "keyboard can start a fresh healing session")
controller:Click("Direct", true)
controller:Click("Direct", false)
kb:PaintGear()
check(not controller:GetAttribute("healing") and kb.frame.heal.hilite:IsShown()
    and kb.frame.heal.tag.text:GetText():find("Restore R3 Ping"),
    "keyboard indicates that R3 is reserved even while healing is off")
kb:ToggleHealer()
check(not controller:GetAttribute("healing") and not H.sessionR3 and GetBindingAction("PADRSTICK") == "TOGGLEPINGSYSTEM",
    "keyboard ends an R3-paused session instead of re-enabling healing")
print("Healing Support: " .. checks .. " checks passed")
