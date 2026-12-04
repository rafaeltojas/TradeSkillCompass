local a = {}
for _, name in ipairs({"Recipes", "VendorData", "Requirements", "RecipeOrigins", "Catalog", "TrainerData", "Trainers", "TrainerFees", "Planner"}) do
    assert(loadfile(name .. ".lua"))("TradeSkillCompass", a)
end

local owned, known = {}, {}
local options = {known = function(r) return known[r.id] end, hasItem = function(id) return owned[id] end,
    hasSpec = function() return false end, faction = "Horde", skill = 150, level = 60, cap = 300,
    merchants = {}, prices = {}, sellPrices = {}, allowGreen = true, cashMode = true, allowSharedStations = true}
local function routeFor(r, skill)
    for item in pairs(r.mats) do options.prices[item] = {price = 1} end
    local previous = a.recipes[r.profession]
    a.recipes[r.profession] = {r}
    local route = a.PlanRoute(r.profession, skill, skill + 1, options)
    a.recipes[r.profession] = previous
    return route
end
local function checkNoBook(plan, recipe)
    for _, item in pairs(plan.shopping) do assert(item.id ~= recipe.book, recipe.name) end
    local shopping = assert(a.PlanPurchases(recipe.profession, plan, plan.start, plan.reached, options, plan.steps[1]))
    for _, item in pairs(shopping) do assert(item.id ~= recipe.book, recipe.name) end
end

-- Audit by exact spell for every profession rather than matching similarly named recipes.
local dual = 0
for _, recipes in pairs(a.recipes) do
    for _, r in ipairs(recipes) do
        if r.book and a.trainersBySpell[r.id] then
            dual = dual + 1
            assert(r.lesson, r.name)
            for _, faction in ipairs({"Horde", "Alliance"}) do
                options.faction = faction
                local locations = {}
                a.FindTrainer(r.id, faction, {}, locations)
                if #locations > 0 then
                    assert(a.RecipeLearningMethod(r, r.lesson.skill, options) == "trainer", r.name)
                    local sources = a.RecipeLearningSources(r, r.lesson.skill, options, {})
                    assert(sources[1].method == "trainer" and sources[2].item == r.book)
                    assert(sources[1].note:find(locations[1].location, 1, true))
                end
            end
        end
    end
end
assert(dual == 31)
-- The vendor may be cheaper than training. The requested trainer preference still applies.
local elixir = a.recipeByID[3450]
options.prices[elixir.book] = {price = 1}
options.trainerFees = {[3450] = 5400}
options.faction = "Horde"
local route = routeFor(elixir, 175)
assert(route.reached == 176 and route.steps[1].training == 5400)
checkNoBook(route, elixir)
assert(not a.RoutePriceTargets(171, 175, 176, options)[elixir.book])
owned[elixir.book] = true
route = routeFor(elixir, 175)
assert(not route.steps[1].lessons)
checkNoBook(route, elixir)
owned[elixir.book], known[elixir.id] = nil, true
local sources = a.RecipeLearningSources(elixir, 175, options, {})
assert(#sources == 2 and not sources[1].selected and not sources[2].selected)
known[elixir.id] = nil

local wing = a.recipeByID[4094]
options.prices[wing.book] = {price = 1}
assert(routeFor(wing, 175).steps[1].training == 500)
options.faction = "Alliance"
route = routeFor(wing, 175)
assert(route.shopping["AH:" .. wing.book] and not route.steps[1].lessons)
sources = a.RecipeLearningSources(wing, 175, options, {})
assert(sources[1].title:find("Horde") and sources[2].note:find("Barbecued Buzzard Wings"))
-- An exact quote and skill from an Alliance trainer can supersede the catalog.
options.trainerSkills, options.trainerFees = {[4094] = 177}, {[4094] = 415}
assert(routeFor(wing, 176).shopping["AH:" .. wing.book])
route = routeFor(wing, 177)
assert(route.steps[1].training == 415)
checkNoBook(route, wing)
options.trainerSkills, options.trainerFees = nil, nil

local sash, slippers = a.recipeByID[1257368], a.recipeByID[1257430]
owned[sash.book] = true
assert(routeFor(sash, 35).steps[1].training == 500)
assert(not routeFor(sash, 50).steps[1].lessons)
owned[sash.book] = nil
options.prices[slippers.book] = {price = 12}
route = routeFor(slippers, 140)
assert(route.shopping["AH:" .. slippers.book].total == 12)
sources = a.RecipeLearningSources(slippers, 140, options, {})
assert(sources[1].title:find("150") and not sources[1].selected and sources[2].skill == 140)
assert(a.RecipeLearningMethod(slippers, 150, options) == "trainer")
assert(a.RoutePriceTargets(197, 140, 141, options)[slippers.book])

local egg = a.recipeByID[8604]
route = routeFor(egg, 1)
assert(route.reached == 2 and not route.steps[1].lessons)
checkNoBook(route, egg)
sources = a.RecipeLearningSources(egg, 1, options, {})
assert(sources[1].method == "starter" and sources[2].item == egg.book)
local heavy = a.recipeByID[7929]
assert(a.RecipeLearningMethod(heavy, 180, options) == "book")
assert(a.RecipeLearningSources(heavy, 180, options, {})[1].item == 16112)

local tea, gloves = a.recipeByID[9513], a.recipeByID[12063]
owned[18160], owned[254682] = true, true
assert(select(2, a.RecipeLearningMethod(tea, 60, options)) == 18160)
checkNoBook(routeFor(tea, 60), tea)
sources = a.RecipeLearningSources(tea, 60, options, {})
assert(sources[2].note:find("Klaven's Tower", 1, true) and sources[2].selected and not sources[1].selected)
assert(routeFor(gloves, 185).reached == 186)
owned[254682] = nil
assert(routeFor(gloves, 185).reached == 185)
print("PASS recipe sources across professions, exact trainer fees, faction, skill gates, starter recipes and optional teaching items")
