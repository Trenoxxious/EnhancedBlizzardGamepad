local _, ns = ...
local H = ns.Healer
local P = { cards = {}, scenario = 1, selected = "player", directionTimes = {} }
H.preview = P

-- Fixed data only. Preview never reads party health or calls target APIs.
local samples = {
    { title = "Injured party", health = { 42, 23, 68, 91, 100 } },
    { title = "Recovering party", health = { 83, 65, 100, 78, 94 } },
    { title = "Empty, offline, and dead", health = { 0, 15, 55, 0, 100 },
        states = { "Empty", nil, "Offline", "Dead" } },
}
local names = { "Hunter", "Tank", "Mage", "Rogue", "You" }
local colors = { { 0.67, 0.83, 0.45 }, { 0.96, 0.55, 0.73 }, { 0.25, 0.78, 0.92 }, { 1, 0.96, 0.41 }, { 1, 1, 1 } }
local directions = { PADDLEFT = 1, PADDUP = 2, PADDRIGHT = 3, PADDDOWN = 4, PAD1 = 5 }
local passThrough = { PADSYSTEM = true, PADFORWARD = true, PADBACK = true, PADSOCIAL = true }
local backdrop = { edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 }

function H:IsTesting()
    return P.frame and P.frame:IsShown() or false
end

local function RestoreDisplay()
    if P.coveredGroup then
        local alpha = P.groupAlpha
        if P.coveredGroup == H.group and H.controller then
            alpha = H.controller:GetAttribute("visual-active") and 0 or H.controller:GetAttribute("original-alpha")
        end
        P.coveredGroup:SetAlpha(alpha)
        P.coveredGroup, P.groupAlpha = nil, nil
    end
    if P.coveredOverlay then
        P.coveredOverlay:SetAlpha(P.overlayAlpha)
        P.coveredOverlay, P.overlayAlpha = nil, nil
    end
end

local function PlaceOnDPad()
    if InCombatLockdown() or not H:IsTesting() then return end
    local source = H.overlay
    local nativeShown = source and H.group and H.group:GetParent():IsVisible() and ns.IsGamepadActive()
    local x, y
    if nativeShown then x, y = source:GetCenter() end
    P.canvas:ClearAllPoints()
    if x and y then
        -- Copy the live overlay's geometry, without making the unprotected
        -- test window depend on protected native frames for anchoring.
        local scale = source:GetEffectiveScale() / UIParent:GetEffectiveScale()
        P.canvas:SetScale(scale)
        P.canvas:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
        if P.coveredGroup ~= H.group or P.coveredOverlay ~= source then
            RestoreDisplay()
            P.coveredGroup, P.groupAlpha = H.group, H.group:GetAlpha()
            P.coveredOverlay, P.overlayAlpha = source, source:GetAlpha()
        end
        H.group:SetAlpha(0)
        source:SetAlpha(0)
        P.location:SetText("Actual D-pad position and scale")
        P.onDPad = true
    else
        RestoreDisplay()
        P.canvas:SetScale(H.baseScale)
        P.canvas:SetPoint("CENTER", UIParent, "CENTER")
        P.location:SetText("Enable controller HUD for D-pad placement")
        P.onDPad = false
    end
end

local function CanCapture()
    if InCombatLockdown() or not H:IsTesting() or not ns.IsGamepadActive() then return false end
    if ns.KB and ns.KB.frame and ns.KB.frame:IsShown() then return false end
    if ns.Options and ns.Options.IsShown() then return false end
    if ns.Auction and ns.Auction.frame and ns.Auction.frame:IsShown() then return false end
    if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return false end
    local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    return not manager or not manager.IsOnlyCoreBindingSetActive or manager:IsOnlyCoreBindingSetActive()
end

local function RefreshCapture()
    if not P.frame or InCombatLockdown() then return end
    local wanted = CanCapture() and true or false
    if P.capturing ~= wanted then
        P.frame:EnableGamePadButton(wanted)
        P.frame:SetPropagateKeyboardInput(true)
        P.capturing = wanted
    end
    P.help:SetText(wanted and "D-pad: select   A / Cross: self\nL1 / R1: sample   B / Circle: close"
        or "Click a unit to select a test target.\nUse the arrows below to change samples.")
end

local function Render()
    local sample = samples[P.scenario]
    P.subtitle:SetText("TEST " .. P.scenario .. "/" .. #samples .. " - " .. sample.title)
    for i, card in ipairs(P.cards) do
        local state = sample.states and sample.states[i]
        card.nameText:SetText(state == "Empty" and "" or names[i])
        card.detail:SetText(state == "Empty" and "" or state or (sample.health[i] .. "%"))
        card.health:SetMinMaxValues(0, 100)
        card.health:SetValue(sample.health[i])
        H:SetHealthColor(card, unpack(colors[i]))
        card:SetAlpha(state == "Empty" and 0.45 or 1)
        H:SetSelected(card, card.unit == P.selected)
        if card.unit == P.selected then
            P.targetText:SetText("Test target: " .. names[i])
        end
    end
end

local function Select(index, direction)
    if InCombatLockdown() or not H:IsTesting() then return end
    local states = samples[P.scenario].states
    if states and states[index] == "Empty" then return end
    local unit = P.cards[index].unit
    if direction and unit ~= "player" then
        local now = GetTime()
        if P.directionTimes[unit] and now - P.directionTimes[unit] < 0.2 then return end
        P.directionTimes[unit] = now
        if P.selected == unit then unit = "player" end
    end
    P.selected = unit
    Render()
end

local function ChangeSample(delta)
    if InCombatLockdown() or not H:IsTesting() then return end
    P.scenario = (P.scenario - 1 + delta) % #samples + 1
    local states = samples[P.scenario].states
    for i, card in ipairs(P.cards) do
        if states and states[i] == "Empty" and P.selected == card.unit then P.selected = "player" end
    end
    Render()
end

function H:CloseTest()
    if H:IsTesting() then P.frame:Hide() end
end

local function Create()
    local frame = CreateFrame("Frame", "EBGHealerTest", UIParent)
    P.frame = frame
    frame:Hide()
    frame:SetSize(330, 168)
    frame:SetPoint("TOP", UIParent, "TOP", 0, -80)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    title:SetPoint("TOP", 0, -14)
    title:SetText("Healing Support - Solo Test")
    P.subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    P.subtitle:SetPoint("TOP", 0, -36)
    P.location = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    P.location:SetPoint("TOP", 0, -54)
    local canvas = CreateFrame("Frame", nil, frame)
    P.canvas = canvas
    canvas:SetSize(H.partyDisplaySize, H.partyDisplaySize)
    P.cards = H:CreatePreviewCards(canvas)
    for i, card in ipairs(P.cards) do card:SetScript("OnClick", function() Select(i) end) end
    P.targetText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    P.targetText:SetPoint("BOTTOM", 0, 82)
    P.help = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    P.help:SetPoint("BOTTOM", 0, 13)
    local function Button(label, x, action)
        local button = CreateFrame("Button", nil, frame, "BackdropTemplate")
        button:SetSize(92, 25)
        button:SetPoint("BOTTOM", x, 44)
        button:SetBackdrop(backdrop)
        button:SetBackdropBorderColor(0.3, 0.5, 0.45, 1)
        local text = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("CENTER")
        text:SetText(label)
        button:SetScript("OnClick", action)
        return button
    end
    P.previous = Button("< Sample", -103, function() ChangeSample(-1) end)
    P.close = Button("Close test", 0, function() H:CloseTest() end)
    P.next = Button("Sample >", 103, function() ChangeSample(1) end)
    local pressed = {}
    frame:SetScript("OnGamePadButtonDown", function(self, key)
        if InCombatLockdown() then return end
        if not CanCapture() or passThrough[key] then self:SetPropagateKeyboardInput(true) return end
        self:SetPropagateKeyboardInput(false)
        if pressed[key] then return end
        pressed[key] = true
        if directions[key] then Select(directions[key], true)
        elseif key == "PADLSHOULDER" then ChangeSample(-1)
        elseif key == "PADRSHOULDER" then ChangeSample(1) end
    end)
    frame:SetScript("OnGamePadButtonUp", function(self, key)
        if InCombatLockdown() then return end
        local consumed = pressed[key]
        pressed[key] = nil
        self:SetPropagateKeyboardInput(not consumed)
        if consumed and key == "PAD2" then H:CloseTest() end
    end)
    frame:SetScript("OnHide", function()
        wipe(pressed)
        RestoreDisplay()
        RefreshCapture()
        H:Refresh()
    end)
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" and H:IsTesting() then
            H:CloseTest()
            ns.Print("Healing Support test closed for combat.")
        else
            RefreshCapture()
        end
    end)
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.1 then
            elapsed = 0
            PlaceOnDPad()
            RefreshCapture()
        end
    end)
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = "EBGHealerTest" end
end

function H:ShowTest()
    if InCombatLockdown() then ns.Print("Open /healmodetest outside combat.") return end
    H:Refresh()
    if not P.frame then Create() end
    if not H:IsTesting() then P.scenario, P.selected, P.directionTimes = 1, "player", {} end
    P.frame:Show()
    PlaceOnDPad()
    Render()
    RefreshCapture()
    H:Refresh()
end

SLASH_EBGHEALMODETEST1 = "/healmodetest"
SlashCmdList.EBGHEALMODETEST = function(message)
    local command = (message or ""):lower():match("^%s*(.-)%s*$")
    if command == "off" or (command == "" and H:IsTesting()) then H:CloseTest()
    elseif command == "" or command == "on" then H:ShowTest()
    else ns.Print("Usage: /healmodetest [on|off] (no argument toggles the solo preview).") end
end
