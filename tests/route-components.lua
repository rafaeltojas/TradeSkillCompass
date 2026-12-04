local addon = {}
for _, m in ipairs({"Recipes","VendorData","Disenchant","Requirements","Catalog","TrainerFees","Planner"}) do
    assert(loadfile(m .. ".lua"))("TradeSkillCompass", addon)
end
local yes = function() return true end
local no = function() return false end
local owned = {}
local options = {known=yes, hasItem=yes, hasSpec=no, cap=300, skill=1, level=60, mining=0,
    allowGreen=true, prices={}, sellPrices={[4357]=3}, merchants={}, stock=function(id) return owned[id] or 0, 0 end}
for _, item in ipairs({2589, 2835, 2840, 3859, 3575, 7912}) do options.prices[item]={price=10} end
options.prices[4357] = {price=300}
local function fixed(first, second)
    return addon.PlanRoute(202, first.from, second.to, options,
        {ranges={first,second}, reached=second.to})
end
local powder = {from=1, to=36, recipe=addon.recipeByID[3918]}
local dynamite = {from=36, to=59, recipe=addon.recipeByID[3919]}
local plan = fixed(powder, dynamite)
local source, consumer = unpack(plan.steps)
local needed = consumer.crafts * consumer.recipe.mats[4357]
assert(source.crafts == 50 and needed == 79 and source.keep == 50)
assert(source.laterCrafts == 29 and consumer.fromEarlier[4357] == 50 and consumer.components[3918] == 29)
assert(math.floor(consumer.componentSkill) == 39)
assert(plan.shopping["AH:2835"].quantity == needed and source.returned == 0)
assert(not plan.shopping["AH:4357"] and plan.shopping["AH:2589"].quantity == needed)
local function shop(plan, step)
    return assert(addon.PlanPurchases(202, plan, step.from, step.to, options, step))
end
-- Shop from actual bags, including when the player has fewer than the planned 50.
owned[4357] = 48
local selected = shop(plan, consumer)
assert(selected["AH:2835"].quantity == 31 and selected["Bags:4357"].quantity == 48)
owned[4357] = nil
-- The deficit can also be purchased when cheaper. Don't label those as later crafts.
options.prices[4357].price = 1
local bought = fixed(powder, dynamite)
assert(bought.steps[1].keep == 50 and not bought.steps[1].laterCrafts)
assert(bought.shopping["AH:4357"].quantity == 34 and bought.shopping["AH:2835"].quantity == 50)
-- Partial use leaves only the unused powder eligible for resale.
local partial = fixed(powder, {from=36, to=37, recipe=dynamite.recipe})
assert(partial.steps[1].keep == partial.steps[2].crafts)
assert(partial.steps[1].returned == (50 - partial.steps[1].keep) * 3)

-- The full route schedules the spanner at the start and the adjustor at 175.
-- Selecting a recipe must never replay either tool or the preceding Iron Strut.
options.hasItem = no
local tools = fixed({from=174,to=175,recipe=addon.recipeByID[3958]},
    {from=175,to=177,recipe=addon.recipeByID[12585]})
local solid = tools.steps[#tools.steps]
local function bars(list, copper, steel)
    assert((list["AH:2840"] and list["AH:2840"].quantity or 0) == copper)
    assert((list["AH:3859"] and list["AH:3859"].quantity or 0) == steel)
end
bars(tools.shopping, 6, 4)
local materials = shop(tools, solid)
bars(materials, 0, 0)
assert(materials["AH:7912"].quantity == solid.crafts * 2 and not materials["AH:3575"])
bars(assert(addon.PlanPurchases(202,tools,175,177,options)), 0, 4)
bars(assert(addon.PlanPurchases(202,tools,176,177,options)), 0, 0)
bars(assert(addon.PlanPurchases(202,tools,174,177,options)), 6, 4)
-- Actual tool ownership can change after route generation.
options.hasItem = function(id) return id == 10498 end
bars(assert(addon.PlanPurchases(202,tools,174,177,options)), 6, 0)
print("PASS component reserves, later crafts, resale, live bag counts and isolated recipe/range purchases")
