-- Exercise the registered AH event handler and timers without a live auction.
local clock, callbacks, registered = 0, {}, {}
local rows, full, ready, failRequest = {}, false, true, false
local firstRequests, moreRequests = 0, 0
local keyCalls, queriedKeys = 0
local loaded = {}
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
    MakeItemKey = function(id, level) return {itemID=id, itemLevel=level} end,
    SearchForItemKeys = function(keys, sorts)
        assert(#keys > 0 and #keys <= 100 and #sorts == 0)
        keyCalls, queriedKeys = keyCalls + 1, keys
    end,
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
-- Selected-profession browse requests are exact keys, not an unfiltered browse.
-- Cover cold item data, multiple batches and pages, retry, interruption and empty stock.
local catalog = {}
for _, file in ipairs({"Recipes","VendorData","Disenchant","Requirements","Catalog"}) do
    assert(loadfile(file .. ".lua"))("TradeSkillCompass",catalog)
end
local tailor = catalog.ProfessionScanItems(197,0,false)
local aid = catalog.ProfessionScanItems(129,0,false)
assert(tailor[4338] and tailor[4339] and not tailor[16084])
assert(aid[4338] and aid[16084] and not aid[4339])
local smith = catalog.ProfessionScanItems(164,300,false)
assert(smith[2770] and smith[2840] and smith[5956] and smith[12359])
assert(catalog.ProfessionScanItems(185,0,false)[8932])
assert(catalog.ProfessionScanItems(197,0,true)[20725])
for _, profession in ipairs(catalog.professions) do assert(next(catalog.ProfessionScanItems(profession[1],0,false))) end
local targets = {}
for id=20,222 do targets[id] = true end
addon.professions, addon.GetSkill = {{197,"Tailoring"}}, function() return 0 end
addon.ProfessionScanItems = function(profession) assert(profession==197); return targets end
CraftPlannerCharacterDB, TradeSkillCompassCharacterDB = {}, {}
C_Item = {
    GetItemInfo=function(id) if id ~= 222 or loaded[id] then return "Item", nil, nil, 45 end end,
    RequestLoadItemDataByID=function(id) assert(id==222) end,
}
local old = addon.market.snapshot
old.depth = {[2]={tiers={}},[21]={tiers={}},[222]={tiers={}}}
old.prices[21],old.prices[222] = {price=100,quantity=2}, {price=101,quantity=1}
old.count = 3
local outsideDepth = old.depth[2]
local fullRequests = firstRequests
local function batchRows()
    local result = {}
    for _,key in ipairs(queriedKeys) do
        assert(targets[key.itemID] and key.itemLevel == 45)
        if key.itemID ~= 21 then result[#result + 1] = listing(key.itemID, key.itemID, 1) end
    end
    return result
end
addon.ToggleScan(197)
assert(keyCalls==1 and #queriedKeys==100 and firstRequests==fullRequests)
rows,full=batchRows(),true
emit("BROWSE_RESULTS_UPDATED");flush()
assert(keyCalls==2)
emit("BROWSE_RESULTS_UPDATED");flush() -- delayed response for the old batch
assert(keyCalls==2 and addon.market.snapshot==old)
emit("THROTTLED_MESSAGE_DROPPED");flush()
assert(keyCalls==3)
addon.ToggleScan()
assert(not addon.IsScanning() and addon.market.snapshot==old and old.prices[21])
addon.ToggleScan(197)
rows,full={listing(queriedKeys[1].itemID,50,1)},false
emit("BROWSE_RESULTS_UPDATED");flush()
rows,full=batchRows(),true
emit("BROWSE_RESULTS_ADDED",{rows[#rows]});flush()
assert(addon.market.snapshot==old)
loaded[222]=true
for i=1,2 do rows,full=batchRows(),true; emit("BROWSE_RESULTS_UPDATED");flush() end
local mixed=addon.market.snapshot
assert(finished and not addon.IsScanning() and firstRequests==fullRequests and keyCalls==6)
assert(mixed~=old and mixed.fullAt==old.at and mixed.professionScans[197] and mixed.count==203)
assert(mixed.prices[2] == old.prices[2] and mixed.depth[2] == outsideDepth)
assert(not mixed.prices[21] and not mixed.depth[21] and not mixed.depth[222] and mixed.prices[222].price==222)
targets={[222]=true}
addon.ToggleScan(197)
rows,full={},true
emit("BROWSE_RESULTS_UPDATED");flush()
assert(finished and not addon.market.snapshot.prices[222] and addon.market.snapshot.count==202)
-- A cold item with no known key is not treated as sold out.
old=addon.market.snapshot
targets={[222]=true,[20]=true}
old.prices[222]={price=51,quantity=1}
old.count=old.count+1
loaded[222]=false
addon.ToggleScan(197)
rows,full={},true
emit("BROWSE_RESULTS_UPDATED");flush()
clock=clock+7;tick()
assert(finished and status:find("unchecked",1,true) and addon.market.snapshot.prices[222]==old.prices[222])
-- Works as the first scan on a character with no prior snapshot and no listings.
addon.market.snapshot=nil
targets={[20]=true}
addon.ToggleScan(197)
rows,full={},true
emit("BROWSE_RESULTS_UPDATED");flush()
assert(finished and addon.market.snapshot.count==0 and not addon.market.snapshot.fullAt)
print("PASS full and profession scans, target coverage, batching, retry, interruption, cold keys and saved prices")
