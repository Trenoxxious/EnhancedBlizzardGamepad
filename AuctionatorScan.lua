local ADDON, ns = ...

-- Optional bridge: Auctionator owns the scan, cooldown, and price database.
-- EBG only starts its scan controller and observes progress notifications.
local Scan = {}
ns.AuctionatorScan = Scan
local bus, eventKinds, active, starting
local message = ""
local function Changed() if Scan.changed then Scan.changed() end end
local function State()
    return type(_G.Auctionator) == "table" and Auctionator.State or nil
end
local function NativeBusy()
    local state = State()
    return state and ((state.FullScanFrameRef and state.FullScanFrameRef.inProgress)
        or (state.IncrementalScanFrameRef and state.IncrementalScanFrameRef.doingFullScan)) or false
end
function Scan.IsBusy() return active or starting or NativeBusy() or false end

local function Claim()
    active = true
    local data = ns.AuctionData
    -- Both scanners can replace shared auction results. Never let those results
    -- become actionable EBG listings, even if a scan started through autoscan.
    data.busy, data.mode, data.rows, data.more = false, "invalid", {}, false
    data.searched, data.pending, data.itemKey = false, false, nil
    if ns.AuctionTransactions then ns.AuctionTransactions.SearchChanged() end
    data.message = "Auctionator is scanning. Search again after it finishes."
end

function Scan:ReceiveEvent(event, value)
    local kind = eventKinds and eventKinds[event]
    if kind == "ScanStart" then
        Claim()
        message = "Auctionator scan: 0%"
    elseif kind == "ScanProgress" then
        if not active then Claim() end
        local progress = type(value) == "number" and value == value and value or 0
        message = ("Auctionator scan: %d%%"):format(math.floor(math.max(0, math.min(1, progress)) * 100))
    elseif kind == "ScanComplete" or kind == "ScanFailed" then
        active, starting = false, false
        message = kind == "ScanComplete" and "Auctionator scan complete." or "Auctionator scan failed."
        ns.AuctionData.message = message .. " Search again for current listings."
    else return end
    Changed()
end

function Scan.Connect()
    local addon = _G.Auctionator
    if type(addon) ~= "table" or not addon.EventBus or type(addon.EventBus.Register) ~= "function" then return false end
    if bus == addon.EventBus then return true end
    local events, kinds = {}, {}
    for _, group in ipairs({ "FullScan", "IncrementalScan" }) do
        local definitions = addon[group] and addon[group].Events
        for _, kind in ipairs({ "ScanStart", "ScanProgress", "ScanComplete", "ScanFailed" }) do
            local event = definitions and definitions[kind]
            if type(event) == "string" and not kinds[event] then
                kinds[event] = kind
                events[#events + 1] = event
            end
        end
    end
    if #events == 0 then return false end
    eventKinds = kinds
    local ok = pcall(addon.EventBus.Register, addon.EventBus, Scan, events)
    if ok then bus = addon.EventBus end
    return ok
end

local function Controller()
    local state = State()
    if not state then return nil end
    local controller = state.FullScanFrameRef
    if state.IncrementalScanFrameRef then
        local config = Auctionator.Config
        local option = config and config.Options and config.Options.REPLICATE_SCAN
        if not option or type(config.Get) ~= "function" then return nil end
        local ok, replicate = pcall(config.Get, option)
        if not ok then return nil end
        controller = replicate and state.FullScanFrameRef or state.IncrementalScanFrameRef
    end
    if controller and type(controller.InitiateScan) == "function" then return controller end
end
function Scan.Available() return bus ~= nil and Controller() ~= nil end

function Scan.CanStart()
    local controller = Controller()
    if not bus or not controller then return false, "Auctionator scan unavailable." end
    if not ns.AuctionData.active or InCombatLockdown() then return false, "Visit an auctioneer outside combat." end
    if Scan.IsBusy() then return false, message ~= "" and message or "Auctionator is scanning." end
    if ns.AuctionData.busy then return false, "Wait for the auction search to finish." end
    if ns.AuctionTransactions and ns.AuctionTransactions.current then return false, "Finish or close the current transaction first." end
    if type(controller.CanInitiate) == "function" then
        local ok, ready = pcall(controller.CanInitiate, controller)
        if not ok then return false, "Auctionator scan readiness unavailable." end
        if not ready then
            if type(controller.NextScanMessage) == "function" then
                local success, text = pcall(controller.NextScanMessage, controller)
                if success and type(text) == "string" then return false, text end
            end
            return false, "Auctionator scan is on cooldown."
        end
    end
    return true
end

function Scan.Start()
    Scan.Connect()
    local ready, reason = Scan.CanStart()
    if not ready then ns.Print(reason) return false end
    local controller = Controller()
    starting = true
    local ok, err = pcall(controller.InitiateScan, controller)
    starting = false
    if not active and NativeBusy() then Claim() end
    if not ok then
        if not NativeBusy() then active = false end
        message = "Auctionator scan error."
        ns.Print(message .. " " .. tostring(err))
    elseif not active then
        message = "Auctionator did not start a scan. Check its scan cooldown."
        ns.Print(message)
    end
    Changed()
    return ok and active or false
end
function Scan.Status()
    return message ~= "" and message or (Scan.IsBusy() and "Auctionator is scanning." or "")
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("ADDON_LOADED")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("AUCTION_HOUSE_CLOSED")
watcher:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_CLOSED" then
        active, starting, message = false, false, ""
        Changed()
    else Scan.Connect() end
end)
local elapsed, lastState = 0
watcher:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.25 or not ns.AuctionData.active then return end
    elapsed = 0
    Scan.Connect()
    if not active and NativeBusy() then Claim() message = "Auctionator is scanning." end
    local ready, reason = Scan.CanStart()
    local state = tostring(Scan.Available()) .. tostring(ready) .. (reason or "") .. message
    if state ~= lastState then lastState = state Changed() end
end)
