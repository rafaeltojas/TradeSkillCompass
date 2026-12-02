local addon = {}
for _, file in ipairs({"Recipes", "VendorData", "Disenchant", "Requirements", "Catalog", "TrainerFees", "Planner"}) do
    assert(loadfile(file .. ".lua"))("TradeSkillCompass", addon)
end
local yes = function() return true end
local options = {known=yes, hasItem=yes, hasSpec=yes, skill=1, cap=300, mining=0, level=60,
    prices={}, sellPrices={}, merchants={}, allowGreen=true, outputBinding={}}
local powder, dynamite = addon.recipeByID[3918], addon.recipeByID[3919]
local item = powder.output
options.prices[2835], options.prices[2589] = {price=10}, {price=10}
options.prices[item] = {price=99999} -- Material scan prices must never leak into resale.
options.sellPrices[item] = 3
local function fixed(ranges)
    return addon.PlanRoute(202, ranges[1].from, ranges[#ranges].to, options,
        {ranges=ranges, reached=ranges[#ranges].to})
end
local ranges = {{from=1, to=36, recipe=powder}, {from=36, to=37, recipe=dynamite}}
local vendor = fixed(ranges)
options.auctionResale = {[item]=100, [dynamite.output]=200}
options.outputBinding[item], options.outputBinding[dynamite.output] = 0, 3
local plan = fixed(ranges)
local first, second = unpack(plan.steps)
assert(first.keep > 0 and first.sellQuantity == first.crafts * powder.yield - first.keep)
assert(first.recover == "auction" and first.returned == first.sellQuantity * 95)
assert(second.returned == second.crafts * dynamite.yield * 190)
assert(plan.auction == first.returned + second.returned and plan.net == plan.gross - plan.auction)
assert(plan.gross == vendor.gross and vendor.auction == 0)
options.auctionResale[item] = 1
assert(fixed(ranges).steps[1].recover == "auction") -- Explicit preference even below vendor.
options.includeDisenchant = true
options.disenchant = {[item]={[1000000]=2}}
options.prices[1000000] = {price=20}
options.auctionResale[item] = nil
local missing = fixed(ranges).steps[1]
assert(missing.noAuctionPrice and missing.recover == "disenchant" and missing.returned == 38 * missing.sellQuantity)
options.auctionResale[item] = 100
for _, binding in ipairs({1, 4, 7, false}) do
    options.outputBinding[item] = binding or nil
    local bound = fixed(ranges).steps[1]
    assert(bound.recover == "disenchant" and not bound.noAuctionPrice)
end
options.outputBinding[item] = 2
assert(fixed(ranges).steps[1].recover == "auction")
local full = fixed({ranges[1], {from=36, to=59, recipe=dynamite}})
assert(full.steps[1].sellQuantity == 0 and full.steps[1].returned == 0)

-- Net optimization can change recipes. Upfront optimization still uses outlay.
local other = addon.recipeByID[3926]
other.learn, other.yellow, other.green, other.gray = powder.learn, powder.yellow, powder.green, powder.gray
other.mats = {[2589]=2}
addon.recipes[202] = {powder, other}
options.includeDisenchant, options.auctionResale[item] = false, nil
options.outputBinding[other.output], options.auctionResale[other.output] = 2, 100
assert(addon.PlanRoute(202, 1, 2, options).steps[1].recipe == other)
options.cashMode = true
assert(addon.PlanRoute(202, 1, 2, options).steps[1].recipe == powder)

-- Exercise the real login, preparation and installed Auctionator event shapes.
local login, listener, quotes = nil, nil, {[item]=123}
function CreateFrame()
    return {RegisterEvent=function() end, SetScript=function(_, _, handler) login = handler end}
end
GetNormalizedRealmName = function() return "Test" end
UnitFactionGroup = function() return "Horde" end
UnitLevel = function() return 60 end
GetBuildInfo = function() return "1", 1 end
time = function() return 1000 end
C_Timer = {After=function(delay, callback) if delay == 0 then callback() end end}
C_Item = {GetItemCount=function() return 0 end, GetItemInfo=function()
    return "Craft", nil, 1, 1, 1, nil, nil, nil, "", nil, 3, 7, nil, 2
end}
SlashCmdList = {}
addon.RegisterScanner, addon.UpgradeSavedItemTiers = function() end, function() end
Auctionator = {API={v1={GetAuctionPriceByItemID=function(_, id) return quotes[id] end}},
    EventBus={Register=function(_, target, events) assert(#events == 2); listener = target end},
    FullScan={Events={ScanComplete="full"}}, IncrementalScan={Events={ScanComplete="browse"}}}
assert(loadfile("Main.lua"))("TradeSkillCompass", addon)
login(nil, "PLAYER_LOGIN")
local settings = TradeSkillCompassCharacterDB or CraftPlannerCharacterDB
settings.auctionResale = true
local function prepare()
    local result
    addon.PreparePlanOptions(202, 1, 36, false, true, {prices={[item]={price=99999}}},
        function(opts) result = opts end, function() end)
    return assert(result)
end
assert(prepare().auctionResale[item] == 123)
listener:ReceiveEvent("full", {{replicateInfo={[3]=5,[10]=250,[17]=item}},
    {replicateInfo={[3]=2,[10]=60,[17]=item}}, {replicateInfo={[3]=1,[10]=0,[17]=item}}})
assert(prepare().auctionResale[item] == 30 and prepare().resaleScanAt == 1000)
listener:ReceiveEvent("browse", {{itemKey={itemID=other.output},totalQuantity=4,minPrice=40}})
local fresh = prepare()
assert(not fresh.auctionResale[item] and fresh.auctionResale[other.output] == 40)
settings.auctionResale = false
assert(not prepare().auctionResale)
settings.auctionResale, Auctionator = true, nil
assert(not prepare().auctionResale)
print("PASS Auctionator resale, reserves, binding, fee, fallback, route choice and scan replacement")
