local addon = {}
for _, module in ipairs({"Recipes", "VendorData", "Disenchant", "Requirements", "Catalog", "TrainerFees", "Planner"}) do
    assert(loadfile(module .. ".lua"))("TradeSkillCompass", addon)
end

local counted = 0
for profession, recipes in pairs(addon.recipes) do
    for _, recipe in ipairs(recipes) do
        local fee = addon.trainerPrices[recipe.id]
        if recipe.source == "trainer" and not recipe.book then
            assert(type(fee) == "number" and fee >= 0 and fee == math.floor(fee), recipe.name)
            if profession ~= 186 then counted = counted + 1 end
        else
            assert(fee == nil, recipe.name)
        end
    end
end
assert(counted == 405 and addon.trainerPrices[3977] == 200 and addon.trainerPrices[2334] == 250)
for _, id in ipairs({13028, 10841, 18629, 18630}) do assert(addon.trainerPrices[id] == 0) end
for id in pairs(addon.trainerPrices) do assert(addon.recipeByID[id], id) end

local known = {}
-- The two silk recipes are learned separately. The manual is a one-time
-- purchase for the heavy bandage even when both steps appear in the same route.
local silk, heavySilk = addon.recipeByID[7928], addon.recipeByID[7929]
assert(silk.source == "trainer" and silk.learn == 150 and not silk.book)
assert(heavySilk.book == 16112 and heavySilk.learn == 180)
local aidOptions = {known=function() return false end, hasItem=function() return false end,
    hasSpec=function() return false end, skill=150, cap=150, level=35, faction="Horde",
    merchants={}, prices={[4306]={price=200}}, sellPrices={}, allowGreen=true}
local aid = addon.PlanRoute(129, 150, 225, aidOptions, {reached=225, ranges={
    {from=150,to=181,recipe=silk}, {from=181,to=225,recipe=heavySilk},
}})
local silkStep, heavyStep = aid.steps[2], aid.steps[3]
assert(aid.steps[1].trainingRank == 225 and aid.steps[1].buys["Vendor:16084"])
assert(silkStep.recipe == silk and silkStep.training == 5000 and silkStep.lessons[1].spell == 7928)
assert(heavyStep.recipe == heavySilk and heavyStep.buys["Vendor:16112"].quantity == 1)
assert(aid.shopping["Vendor:16112"].quantity == 1)
local silkShopping = assert(addon.PlanPurchases(129, aid, 150, 181, aidOptions, silkStep))
for _, item in pairs(silkShopping) do assert(item.id ~= 16112) end
assert(silkShopping["AH:4306"] and silkShopping["AH:4306"].quantity > 0)

local options = {known=function(r) return known[r.id] end, hasItem=function() return true end,
    hasSpec=function() return false end, level=60, skill=70, cap=300, mining=0,
    allowGreen=true, cashMode=true, merchants={}, prices={}, sellPrices={}, faction="Horde"}
local scope = addon.recipeByID[3977]
local function fixed(recipe, from, to)
    return addon.PlanRoute(recipe.profession, from, to, options,
        {ranges={{from=from, to=from+1, recipe=recipe}, {from=from+1, to=to, recipe=recipe}}, reached=to})
end
local function scopeRoute() return fixed(scope, 69, 72) end
for item in pairs(scope.mats) do options.prices[item] = {price=1} end
local route = scopeRoute()
assert(route.gross == 209 and route.unknownFees == 0)
assert(route.steps[1].lessons[1].source == "Reference trainer fee" and not route.steps[2].training)
options.trainerFees = {[3977]=180}
assert(scopeRoute().gross == 189 and scopeRoute().steps[1].lessons[1].source == "Trainer quote")
options.trainerFees[3977] = 0
assert(scopeRoute().gross == 9)
known[3977] = true
options.trainerFees[3977] = 180
assert(scopeRoute().gross == 9 and not scopeRoute().steps[1].lessons)
known[3977], options.trainerFees = nil, {}

local tea = addon.recipeByID[13028]
local free = fixed(tea, 200, 202)
assert(free.steps[1].training == 0 and free.unknownFees == 0)
local fee = addon.trainerPrices[3977]
addon.trainerPrices[3977] = nil
assert(scopeRoute().unknownFees == 1 and scopeRoute().steps[1].lessons[1].fee == nil)
addon.trainerPrices[3977] = fee

-- Identical crafts should favor the cheaper lesson. Changing the character's
-- quote must change the winning route as well as the price on the list.
local competing = addon.recipeByID[3926]
competing.mats = scope.mats
addon.recipes[202] = {scope, competing}
options.trainerFees[competing.id] = 300
assert(addon.PlanRoute(202, 70, 71, options).steps[1].recipe == scope)
options.trainerFees[competing.id] = 120
assert(addon.PlanRoute(202, 70, 71, options).steps[1].recipe == competing)

-- Buying vs making an intermediate includes its lesson only if we actually
-- make it. A later leveling step using that same recipe must not pay again.
local part = competing.output
addon.components[part] = {competing}
competing.mats, scope.mats = {[2589]=1}, {[part]=2}
options.prices[2589] = {price=10}
options.prices[part] = {price=50}
assert(scopeRoute().steps[1].training == 200)
options.prices[part] = {price=100}
-- Two component crafts and one scope now cover three skill points.
local mixed = addon.PlanRoute(202, 70, 75, options, {ranges={
    {from=70,to=73,recipe=scope}, {from=73,to=75,recipe=competing}}, reached=75})
assert(mixed.steps[1].training == 320 and #mixed.steps[1].lessons == 2)
assert(not mixed.steps[2].training and mixed.gross == 360 and mixed.unknownFees == 0)

-- An untrained miner can save money buying a small lot of finished bars,
-- while the ore and lesson together win on a larger lot.
known[scope.id], options.mining = true, 300
options.prices[3575], options.prices[2772] = {price=200}, {price=25}
local function ironLot(quantity)
    scope.mats = {[3575]=quantity}
    return addon.PlanRoute(202, 70, 71, options, {ranges={{from=70,to=71,recipe=scope}}, reached=71})
end
local small, large = ironLot(2), ironLot(4)
assert(small.gross == 400 and not small.steps[1].training)
assert(large.gross == 600 and large.steps[1].training == 500)
known[3307] = true
assert(ironLot(2).gross == 50)
print("Trainer fee catalog and route tests passed")
