local addon, handlers, timers = {}, {}, {}
local rod = 11144
local key = {itemID = rod}
local function noop() end
local function yes() return true end
local function no() return false end
GetTime = function() return 1 end
time = GetTime
GetMoney = function() return 2000000 end
C_Timer = {After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return {Cancel = noop} end}
local function flush()
    while #timers > 0 do table.remove(timers, 1)() end
end
function CreateFrame()
    local events = {}
    return {RegisterEvent = function(_, event) events[event] = true end,
        SetScript = function(_, _, fn) handlers[#handlers + 1] = {events, fn} end}
end
local function emit(event, ...)
    for _, h in ipairs(handlers) do if h[1][event] then h[2](nil, event, ...) end end
end
hooksecurefunc = noop
Enum = {AuctionHouseSortOrder = {Buyout = 1, Price = 2}}
AuctionHouseFrame = {IsShown = yes}
local function offer(id, price, qty)
    return {auctionID = id, buyoutAmount = price, quantity = qty}
end
local rows = {offer(1, 992634, 1), offer(2, 3151, 8), offer(3, 2951, 54), offer(4, 3258, 9),
    offer(5, 2951, 1), offer(6, nil, 4), offer(7, 3, 9), offer(8, 4, 2)}
rows[7].containsOwnerItem, rows[8].containsAccountItem = true, true
local bids = {}
C_AuctionHouse = {
    GetNumItemSearchResults = function() return #rows end,
    GetItemSearchResultInfo = function(_, index) return rows[index] end,
    HasFullItemSearchResults = yes, HasFullCommoditySearchResults = yes, IsThrottledMessageSystemReady = yes,
    GetItemKeyInfo = function() return {isCommodity = false} end, SendSearchQuery = noop,
    StartCommoditiesPurchase = noop, PlaceBid = function(id, price) bids[#bids + 1] = {id, price} end,
}
for _, file in ipairs({"Recipes", "VendorData", "Disenchant", "Requirements", "Catalog", "TrainerFees", "Planner", "MarketDepth", "Purchasing"}) do
    assert(loadfile(file .. ".lua"))("TradeSkillCompass", addon)
end
addon.IsScanning, addon.MarkAuctionHouseStockChanged = no, noop
local prices = {[rod] = {key = key, price = 2951}}
local snapshot = {prices = prices}
assert(addon.CheckPriceTiers(snapshot, {[rod] = true}, noop, noop))
flush(); emit("ITEM_SEARCH_RESULTS_UPDATED", key); flush()
local tiers = snapshot.depth[rod].tiers
assert(#tiers == 4 and tiers[1].price == 2951 and tiers[1].quantity == 55 and tiers[4].price == 992634)

local function options()
    return {prices = prices, depth = snapshot.depth, sellPrices = {}, merchants = {}, trainerFees = {},
        allowGreen = true, skill = 200, cap = 300, level = 60, faction = "Horde", known = yes, hasItem = yes, hasSpec = no}
end
local function range(id, recipe, amount, opts)
    local skill = recipe.learn
    return addon.PlanRoute(id, skill, skill + amount, opts,
        {ranges = {{from = skill, to = skill + amount, recipe = recipe}}, reached = skill + amount})
end

-- Real rod preparation with the other three unit prices in the reported scan.
prices[7971], prices[11135], prices[11137] = {price = 1358}, {price = 2112}, {price = 812}
local opts = options()
opts.hasItem = function(id) return id ~= 11145 and id ~= 16207 end
local prep = addon.PlanRoute(333, 200, 201, opts,
    {ranges = {{from = 200, to = 201, recipe = addon.recipeByID[13661]}}, reached = 201})
local found
for _, step in ipairs(prep.steps) do
    if step.name == "Runed Truesilver Rod" then found = step end
end
assert(found and found.gross == 7233 and found.buys["AH:" .. rod].total == 2951)

-- Reserve across steps and charge each tier only for the units used.
local opts = options()
local recipe = {id = 1, name = "Tier test", learn = 1, yellow = 75, green = 85, gray = 95, mats = {[rod] = 28}, yield = 1}
local plan = addon.PlanRoute(164, 1, 3, opts, {ranges = {{from=1,to=2,recipe=recipe},{from=2,to=3,recipe=recipe}},reached=3})
assert(plan.shopping["AH:" .. rod].quantity == 56 and plan.shopping["AH:" .. rod].total == 55*2951 + 3151)

-- Every profession uses the same book pricing, even if it has no profession tool.
for _, spec in ipairs({{171,2335},{164,3321},{185,18238},{333,25124},{202,3928},{129,7935},{165,9064},{197,2389}}) do
    local recipe = assert(addon.recipeByID[spec[2]])
    local book = assert(recipe.book)
    local opts = options()
    opts.depth = {[book] = {lots = true, at = 1, tiers = {
        {price = 3, quantity = 20, auction = 7}, {price = 1, quantity = 6, auction = 8}, {price = 990000, quantity = 1, auction = 9}}}}
    addon.UpgradeSavedItemTiers(opts)
    addon.UpgradeSavedItemTiers(opts)
    assert(opts.depth[book].tiers[1].price == 1 and not opts.depth[book].lots and opts.depth[book].at == 1)
    opts.known = function(r) return r.id ~= recipe.id end
    opts.hasItem = function(id) return id ~= book end
    for id in pairs(recipe.mats) do opts.prices[id] = {price = 10} end
    local result = range(spec[1], recipe, 1, opts)
    local purchase = assert(result.shopping["AH:" .. book], recipe.name)
    assert(purchase.quantity == 1 and purchase.total == 1, recipe.name)
end

-- Live offers buy one represented auction, wait for confirmation, then search again.
local queue
addon.OnPurchaseQueueChanged = function(current) queue = current end
assert(addon.StartPurchaseQueue({{id = rod, source = "AH", quantity = 2}}, "test", prices))
flush(); emit("ITEM_SEARCH_RESULTS_UPDATED", key)
assert(queue.offer.auction == 3 and queue.offer.quantity == 1 and queue.offer.total == 2951 and #bids == 0)
rows[3].buyoutAmount = 4050
addon.ActOnPurchase()
assert(queue.phase == "paused" and #bids == 0)
addon.ActOnPurchase(); flush(); emit("ITEM_SEARCH_RESULTS_UPDATED", key)
assert(queue.offer.auction == 5 and queue.offer.total == 2951)
addon.ActOnPurchase()
assert(#bids == 1 and bids[1][1] == 5 and bids[1][2] == 2951 and queue.items[1].quantity == 2)
rows[5].buyoutAmount = nil
emit("AUCTION_HOUSE_PURCHASE_COMPLETED", 5); flush(); emit("ITEM_SEARCH_RESULTS_UPDATED", key)
assert(queue.items[1].quantity == 1 and queue.offer.auction == 2 and queue.offer.total == 3151 and #bids == 1)
addon.ActOnPurchase(); emit("AUCTION_HOUSE_PURCHASE_COMPLETED", 2)
assert(queue.phase == "done" and queue.spent == 2951 + 3151)
print("PASS grouped buyouts, rod preparation, multi-tier totals, eight professions, saved data and single-item confirmation")
