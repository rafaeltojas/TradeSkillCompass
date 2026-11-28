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

-- Exercise the planner's price sources with the Auction House closed.
AuctionHouseFrame = nil
local native = addon.market.snapshot
local settings = {}
TradeSkillCompassCharacterDB = settings
assert(loadfile("Main.lua"))("TradeSkillCompass", addon)
assert(not addon.HasExternalPriceSource() and not addon.GetExternalPriceSource())
assert(addon.GetPriceSnapshot() == native and addon.RefreshPriceSnapshot() == native)
settings.priceSource = "tsm"
assert(not addon.GetExternalPriceSource() and addon.GetPriceSnapshot() == native)

local loaded = true
local function isLoaded(name)
    assert(name == "TradeSkillMaster")
    return loaded
end
C_AddOns = {IsAddOnLoaded = isLoaded}
TSM_API = {}
assert(not addon.HasExternalPriceSource() and addon.RefreshPriceSnapshot() == native)

local default = "first(dbminbuyout, dbmarket)"
local custom = "max(50% dbmarket, 10s)"
local expression, quotes, queried = default, {}, {}
TSM_API.IsCustomPriceValid = function(value)
    if value == "broken" then error("validator failed") end
    return value == default or value == custom
end
TSM_API.GetCustomPriceValue = function(value, item)
    assert(value == expression)
    queried[item] = (queried[item] or 0) + 1
    if item == "i:2592" then error("item rejected") end
    return quotes[item]
end
loaded = false
assert(not addon.HasExternalPriceSource() and addon.RefreshPriceSnapshot() == native and not next(queried))
loaded = true
C_AddOns, IsAddOnLoaded = nil, isLoaded
assert(addon.HasExternalPriceSource() and addon.GetExternalPriceSource() == "TradeSkillMaster")
C_AddOns, IsAddOnLoaded = {IsAddOnLoaded = isLoaded}, nil
assert(addon.GetTSMPriceString() == default)

for _, file in ipairs({"Recipes", "VendorData", "Disenchant", "Requirements", "Catalog", "TrainerFees", "Planner"}) do
    assert(loadfile(file .. ".lua"))("TradeSkillCompass", addon)
end
addon.auctionItems = {[2840] = true, [2770] = true, [2589] = true, [2592] = true, [4306] = true, [4338] = true,
    [14047] = true, [14256] = true, [0] = true, [1.5] = true, invalid = true}
Auctionator = {API = {v1 = {GetAuctionPriceByItemID = function(caller, item)
    assert(caller == "TradeSkillCompass")
    if item == 2840 then return 175 end
end}}}
settings.priceSource = nil
addon.CyclePriceSource()
assert(settings.priceSource == "auctionator" and addon.GetExternalPriceSource() == "Auctionator")
local auctionator = assert(addon.RefreshPriceSnapshot())
assert(auctionator.source == "Auctionator" and auctionator.count == 1 and auctionator.prices[2840].price == 175)
auctionator.depth[2840] = {tiers = {{price = 175, quantity = 1}}}
assert(addon.RefreshPriceSnapshot() == auctionator)

addon.CyclePriceSource()
assert(settings.priceSource == "tsm" and addon.GetExternalPriceSource() == "TradeSkillMaster")
assert(addon.GetPriceSnapshot() == nil)
assert(addon.RefreshPriceSnapshot() == nil) -- A valid expression can have no AuctionDB data.
for _, item in ipairs({2840, 2770, 2589, 2592, 4306, 4338, 14047, 14256}) do
    assert(queried["i:" .. item] == 1)
    queried["i:" .. item] = nil
end
assert(not next(queried)) -- Invalid catalog keys never reach the API.
quotes = {["i:2840"] = 123, ["i:2770"] = 205, ["i:2589"] = 0, ["i:4306"] = -1,
    ["i:4338"] = "123", ["i:14256"] = math.huge}
local tsm = assert(addon.RefreshPriceSnapshot())
assert(tsm == addon.GetPriceSnapshot() and tsm.source == "TradeSkillMaster" and tsm.count == 2)
assert(tsm.prices[2840].price == 123 and tsm.prices[2840].quantity == nil and not next(tsm.depth))

local function pricedRoute(snapshot)
    local function yes() return true end
    local recipe = {id = 1, name = "Price test", profession = 164, learn = 1, yellow = 20, green = 30, gray = 40,
        mats = {[2840] = 3}, yield = 1}
    local options = {prices = snapshot.prices, depth = snapshot.depth, faction = "Horde", skill = 1, cap = 75, mining = 0,
        level = 60, merchants = {}, sellPrices = {}, trainerFees = {}, known = yes, hasItem = yes, hasSpec = yes}
    return addon.PlanRoute(164, 1, 2, options, {ranges = {{from = 1, to = 2, recipe = recipe}}, reached = 2})
end
local purchase = assert(pricedRoute(tsm).shopping["AH:2840"])
assert(purchase.quantity == 3 and purchase.total == 369 and purchase.estimated)
assert(addon.RefreshPriceSnapshot() == tsm)
local copperDepth = {tiers = {{price = 123, quantity = 3}}}
local oreDepth = {tiers = {{price = 205, quantity = 4}}}
tsm.depth[2840], tsm.depth[2770] = copperDepth, oreDepth
addon.MarkAuctionHouseStockChanged(2840)
assert(copperDepth.stale and auctionator.depth[2840].stale)
quotes["i:2840"] = 457
local refreshed = assert(addon.RefreshPriceSnapshot())
assert(refreshed ~= tsm and refreshed.depth[2840] == nil and refreshed.depth[2770] == oreDepth)
assert(pricedRoute(refreshed).shopping["AH:2840"].total == 1371)
quotes["i:2840"] = nil
local partial = assert(addon.RefreshPriceSnapshot())
local unpriced = pricedRoute(partial)
assert(partial.count == 1 and not partial.prices[2840])
assert(unpriced.unpriced and unpriced.shopping["Unpriced:2840"].quantity == 3)
quotes["i:2840"] = 457
refreshed = assert(addon.RefreshPriceSnapshot())

for _, invalid in ipairs({"  ", "first(", "broken"}) do
    local ok, err = addon.SetTSMPriceString(invalid)
    assert(not ok and err and settings.tsmPriceString == nil and addon.GetPriceSnapshot() == refreshed)
end
assert(addon.SetTSMPriceString("  " .. custom .. "  "))
assert(settings.tsmPriceString == custom and addon.GetTSMPriceString() == custom and addon.GetPriceSnapshot() == nil)
expression = custom
assert(addon.RefreshPriceSnapshot().prices[2840].price == 457)
addon.CyclePriceSource()
assert(settings.priceSource == nil and addon.GetPriceSnapshot() == native and addon.RefreshPriceSnapshot() == native)
addon.CyclePriceSource()
assert(addon.RefreshPriceSnapshot() == auctionator)
addon.CyclePriceSource()
assert(addon.GetTSMPriceString() == custom and addon.RefreshPriceSnapshot().source == "TradeSkillMaster")

settings.tsmPriceString = "first("
local previousQueries = queried["i:2840"]
local invalidSnapshot, err = addon.RefreshPriceSnapshot()
assert(not invalidSnapshot and err and not addon.GetPriceSnapshot() and queried["i:2840"] == previousQueries)
assert(addon.SetTSMPriceString(custom))
TSM_API.IsCustomPriceValid = nil
assert(addon.RefreshPriceSnapshot().prices[2840].price == 457)
assert(loadfile("Main.lua"))("TradeSkillCompass", addon)
assert(addon.GetTSMPriceString() == custom and addon.GetExternalPriceSource() == "TradeSkillMaster")
assert(not addon.GetPriceSnapshot() and addon.RefreshPriceSnapshot().prices[2840].price == 457)
TSM_API = nil
assert(settings.priceSource == "tsm" and addon.GetPriceSnapshot() == native)
Auctionator = nil
assert(not addon.HasExternalPriceSource() and addon.RefreshPriceSnapshot() == native)
print("PASS TSM availability, settings, source switching, refresh, estimates, and Auctionator and Compass fallbacks")
