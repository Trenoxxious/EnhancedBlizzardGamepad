local count = 0
local function check(value, description) count = count + 1 assert(value, description) end
Emit("ADDON_LOADED", "EnhancedBlizzardGamepad")
Emit("PLAYER_LOGIN")
ns.db.auctionAuto = false
local native = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
Emit("AUCTION_HOUSE_SHOW")
ns.Auction.Open()
local scan, data, panel = ns.AuctionatorScan, ns.AuctionData, ns.Auction.frame
check(not scan.Available() and not panel.auctionatorScan:IsShown(), "scan control hidden without Auctionator")
check(not scan.Start(), "missing Auctionator fails without errors")
local replicate, ready, fullCalls, incrementalCalls = true, true, 0, 0
local subscriptions, registrationCount = {}, 0
local function Fire(event, value)
    for subscriber, events in pairs(subscriptions) do
        for _, name in ipairs(events) do if name == event then subscriber:ReceiveEvent(event, value) end end
    end
end
local fullEvents = { ScanStart = "full-start", ScanProgress = "full-progress", ScanComplete = "full-complete", ScanFailed = "full-failed" }
local incrementalEvents = { ScanStart = "incremental-start", ScanProgress = "incremental-progress", ScanComplete = "incremental-complete", ScanFailed = "incremental-failed" }
local full = {
    CanInitiate = function() return ready end,
    NextScanMessage = function() return "Next scan in 5 minutes." end,
    InitiateScan = function(self)
        fullCalls = fullCalls + 1
        self.inProgress = true
        Fire(fullEvents.ScanStart)
    end,
}
local incremental = { InitiateScan = function(self)
    incrementalCalls = incrementalCalls + 1
    -- Some versions send the request before emitting their start event.
    check(not data.Search("interleaved"), "scan startup blocks reentrant EBG queries")
    C_AuctionHouse.SendBrowseQuery({ searchString = "" })
    self.doingFullScan = true
    Fire(incrementalEvents.ScanStart)
end }
Auctionator = {
    State = { FullScanFrameRef = full, IncrementalScanFrameRef = incremental },
    Config = { Options = { REPLICATE_SCAN = "replicate" }, Get = function() return replicate end },
    FullScan = { Events = fullEvents }, IncrementalScan = { Events = incrementalEvents },
    EventBus = { Register = function(_, subscriber, events)
        registrationCount = registrationCount + 1
        subscriptions[subscriber] = events
    end },
}
Emit("ADDON_LOADED", "Auctionator")
Tick(0.3)
check(scan.Available() and panel.auctionatorScan:IsShown(), "late-loaded Auctionator adds scan button")
scan.Connect() scan.Connect()
check(registrationCount == 1, "event subscription is registered once")
ready = false
Tick(0.3)
check(panel.auctionatorScan.disabled and panel.auctionatorStatus:GetText():find("5 minutes", 1, true), "native cooldown disables scan and explains when to retry")
panel.auctionatorScan:GetScript("OnClick")(panel.auctionatorScan)
check(fullCalls == 0, "disabled mouse button cannot start a cooldown scan")
ready = true
Tick(0.3)
data.busy = true
check(not scan.Start() and fullCalls == 0, "in-flight EBG query prevents scan")
data.busy = false
ns.AuctionTransactions.current = { phase = "sending" }
check(not scan.Start() and fullCalls == 0, "pending transaction prevents scan")
ns.AuctionTransactions.current = nil
combat = true
check(not scan.Start() and fullCalls == 0, "combat prevents scan")
combat = false
data.rows, data.mode, data.searched = { { name = "Old item" } }, "browse", true
panel.auctionatorScan:GetScript("OnEnter")(panel.auctionatorScan)
panel:GetScript("OnGamePadButtonDown")(panel, "PAD1")
check(fullCalls == 0, "controller selection waits for release")
panel:GetScript("OnGamePadButtonUp")(panel, "PAD1")
check(fullCalls == 1 and incrementalCalls == 0 and scan.IsBusy(), "A starts configured full scan")
check(native:IsShown() and native:GetAlpha() == 0 and panel:IsShown(), "scan keeps auctioneer and EBG panel open")
check(#data.rows == 0 and data.mode == "invalid", "scan invalidates actionable listings")
Fire(fullEvents.ScanProgress, 0.53)
check(panel.status:GetText() == "Auctionator scan: 53%", "progress is visible on the panel")
check(panel.auctionatorScan.disabled and panel.refresh.disabled and panel.search.disabled, "scan disables conflicting controls")
check(not scan.Start() and fullCalls == 1, "repeated start cannot launch a second scan")
local before = #auctionCalls
check(not data.Search("ore") and not data.Owned() and #auctionCalls == before, "search and owned queries wait for scan")
data.more = true
check(not data.More() and #auctionCalls == before, "pagination waits for scan")
check(not ns.AuctionTransactions.Open("buy", { auctionID = 123 }), "stale listings cannot open a transaction during scan")
full.inProgress = false
check(scan.IsBusy(), "processing remains locked until completion event")
Fire(fullEvents.ScanComplete)
check(not scan.IsBusy() and not panel.auctionatorScan.disabled, "completion releases scan lock")
check(panel.auctionatorStatus:GetText():find("complete", 1, true), "completion status remains visible")
check(data.Search("ore"), "normal search resumes after scan")
Emit("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
replicate = false
panel.auctionatorScan:GetScript("OnClick")(panel.auctionatorScan)
check(incrementalCalls == 1 and fullCalls == 1, "mouse scan respects Auctionator summary-scan configuration")
check(scan.IsBusy() and data.mode == "invalid", "summary scan results do not become EBG listings")
incremental.doingFullScan = false
Fire(incrementalEvents.ScanFailed)
check(not scan.IsBusy() and scan.Status():find("failed", 1, true), "failure unlocks controls and reports failure")
Fire(fullEvents.ScanStart)
check(scan.IsBusy(), "external autoscan also locks EBG queries")
Fire(fullEvents.ScanComplete)
full.inProgress = true
check(scan.IsBusy(), "active native scanner detected even before start notification")
full.inProgress = false
local oldStart = incremental.InitiateScan
incremental.InitiateScan = function() error("scanner unavailable") end
check(not scan.Start() and not scan.IsBusy(), "start error does not leave EBG locked")
incremental.InitiateScan = function() end
check(not scan.Start() and not scan.IsBusy(), "declined scan does not leave EBG locked")
incremental.InitiateScan = oldStart
check(scan.Start(), "scan can retry after an error")
incremental.doingFullScan = false
Emit("AUCTION_HOUSE_CLOSED")
check(not scan.IsBusy() and not panel:IsShown(), "leaving auctioneer clears bridge state")
check(not scan.Start(), "cannot start scan away from auctioneer")
-- Legacy Auctionator only exposes a full scan controller.
Auctionator.State.IncrementalScanFrameRef = nil
Auctionator.Config = nil
Emit("AUCTION_HOUSE_SHOW")
check(scan.Start() and fullCalls == 2, "legacy controller works without summary-scan configuration")
full.inProgress = false
Fire(fullEvents.ScanComplete)
print("Auctionator integration checks: " .. count)
