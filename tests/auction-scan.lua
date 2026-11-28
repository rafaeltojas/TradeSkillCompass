-- Exercise the registered AH event handler and timers without a live auction.
local clock, callbacks, registered = 0, {}, {}
local rows, full, ready, failRequest = {}, false, true, false
local firstRequests, moreRequests = 0, 0
local handler, tick, ticker

GetTime = function() return clock end
time = GetTime
AuctionHouseFrame = {IsShown = function() return true end}
C_Timer = {
    After = function(_, fn) callbacks[#callbacks + 1] = fn end,
    NewTicker = function(_, fn)
        tick = fn
        ticker = {Cancel = function(self) self.canceled = true end}
        return ticker
    end,
}
function CreateFrame()
    return {
        RegisterEvent = function(_, name) registered[name] = true end,
        SetScript = function(_, _, fn) handler = fn end,
    }
end
function hooksecurefunc(api, name, hook)
    local original = api[name]
    api[name] = function(...) original(...); hook(...) end
end
C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return ready end,
    SendBrowseQuery = function()
        firstRequests = firstRequests + 1
        if failRequest then error("request rejected") end
    end,
    RequestMoreBrowseResults = function() moreRequests = moreRequests + 1 end,
    GetBrowseResults = function() return rows end,
    HasFullBrowseResults = function() return full end,
}

local function emit(event, payload)
    local name = "AUCTION_HOUSE_" .. event
    assert(registered[name], name)
    handler(nil, name, payload)
end
local function flush()
    local batch = callbacks
    callbacks = {}
    for _, fn in ipairs(batch) do fn() end
end
local function listing(id, price, amount)
    return {itemKey = {itemID = id}, minPrice = price, totalQuantity = amount}
end
local addon = {market = {}, auctionItems = {[1] = true, [2] = true}}
addon.IsPurchaseQueueActive = function() return false end
addon.IsCheckingPrices = function() return false end
local finished, status
addon.OnScanStatus = function(text, success) status, finished = text, success end
assert(loadfile("Scan.lua"))("TradeSkillCompass", addon)
addon.RegisterScanner()

ready = false
addon.ToggleScan()
assert(addon.IsScanning() and firstRequests == 0)
ready = true
emit("THROTTLED_SYSTEM_READY"); flush()
assert(firstRequests == 1)
emit("BROWSE_RESULTS_UPDATED")
assert(addon.IsScanning() and moreRequests == 0)
local a, b, c = listing(1, 30, 5), listing(2, 60, 4), listing(1, 20, 2)
rows = {a}
emit("BROWSE_RESULTS_UPDATED"); flush()
emit("BROWSE_RESULTS_UPDATED"); flush() -- same page repeated
assert(moreRequests == 1)
rows = {a,b}
emit("BROWSE_RESULTS_ADDED", {b}); flush()
rows = {a,b,c}
emit("BROWSE_RESULTS_UPDATED"); flush() -- cumulative middle page
assert(moreRequests == 3)
rows[4], full = listing(999, 1, 7), true
emit("BROWSE_RESULTS_ADDED", {rows[4]})
local saved = addon.market.snapshot
assert(finished and ticker.canceled and not addon.IsScanning() and saved.count == 2)
assert(saved.prices[1].price == 20 and saved.prices[1].quantity == 7 and saved.prices[2].quantity == 4)

local function interrupted()
    assert(not addon.IsScanning() and ticker.canceled and not finished and addon.market.snapshot == saved, status)
end
for _, event in ipairs({"CLOSED", "DISABLED", "BROWSE_FAILURE"}) do
    addon.ToggleScan(); emit(event); interrupted()
end
rows, full = {a}, false
addon.ToggleScan(); emit("BROWSE_RESULTS_UPDATED")
addon.ToggleScan(); interrupted()
addon.ToggleScan(); flush() -- callback left by canceled scan cannot advance the new scan
assert(moreRequests == 3 and addon.IsScanning())
C_AuctionHouse.SendBrowseQuery({}); interrupted()
addon.ToggleScan(); clock = clock + 26; tick(); interrupted()
failRequest = true
addon.ToggleScan(); interrupted()
failRequest = false
addon.ToggleScan()
local initial = firstRequests
emit("THROTTLED_MESSAGE_DROPPED"); flush()
assert(addon.IsScanning() and firstRequests == initial + 1)
emit("THROTTLED_MESSAGE_DROPPED"); interrupted()
rows, full = {}, true
addon.ToggleScan(); emit("BROWSE_RESULTS_UPDATED"); interrupted()
rows = {b}
addon.ToggleScan(); emit("BROWSE_RESULTS_UPDATED")
assert(finished and addon.market.snapshot ~= saved and addon.market.snapshot.count == 1)
print("PASS auction scan pagination, cancellation, timeout, retry, saved prices and restart")
