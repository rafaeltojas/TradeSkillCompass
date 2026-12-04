local a = {}
for _, file in ipairs({"Recipes","VendorData","Disenchant","Requirements","Catalog","TrainerFees","Planner"}) do
    assert(loadfile(file .. ".lua"))("TradeSkillCompass", a)
end
local yes, no = function() return true end, function() return false end
local bank = {}
local options = {known=yes, hasItem=yes, hasSpec=no, skill=1, cap=300, level=60, mining=0,
    faction="Horde", allowGreen=true, prices={}, merchants={}, sellPrices={},
    stock=function(id) return 0, bank[id] or 0 end}
for item in pairs(a.trackedItems) do options.prices[item] = {price=10} end

local function route(id, from, to)
    local recipe = a.recipeByID[id]
    return a.PlanRoute(recipe.profession, from, to, options, {reached=to,
        ranges={{recipe=recipe, from=from, to=to}}})
end
local function checkShopping(profession, plan)
    local shopping = assert(a.PlanPurchases(profession, plan, plan.start, plan.reached, options))
    for key, line in pairs(plan.shopping) do
        assert(shopping[key] and shopping[key].quantity == line.quantity and shopping[key].total == line.total, key)
    end
    for key in pairs(shopping) do assert(plan.shopping[key], key) end
end

-- Exercise actual recipe pairs with overlapping skill-ups. Only a self-made
-- ingredient gives points. Stock, cheap finished items and skipped recipes must not.
for _, pair in ipairs({
    {7179, 7836, 90, 100},  -- Blackmouth Oil -> Draught of Water Breathing
    {7845, 7837, 140, 155}, -- Fire Oil -> Elixir of Fire Power (multiple oils per cast)
    {3937, 3973, 105, 119}, -- Silver Contact -> Large Copper Bomb (five contacts per cast)
    {2149, 2881, 1, 21},    -- Light Leather -> Handstitched Leather Boots
    {3766, 3763, 100, 114}, -- Fine Leather Belt -> Dark Leather Belt
    {9983, 3320, 30, 45},   -- Rough Grinding Stone -> Copper Claymore
}) do
    local id, part, from, to = pair[1], a.recipeByID[pair[2]], pair[3], pair[4]
    local quote = options.prices[part.output]
    quote.price = 1000
    local made = route(id, from, to)
    local first = made.steps[1]
    assert(first.recipe.id == id and first.components[part.id] and first.componentSkill > from, part.name)
    local units = first.crafts * first.recipe.mats[part.output]
    assert(first.components[part.id] == math.ceil(units / part.yield), part.name)
    checkShopping(part.profession, made)
    bank[part.output] = 1000
    local held = route(id, from, to).steps[1]
    assert(held.crafts > first.crafts and not held.components[part.id] and not held.componentSkill, part.name)
    bank[part.output] = nil
    quote.price = 1
    local bought = route(id, from, to).steps[1]
    assert(bought.crafts == held.crafts and bought.buys["AH:" .. part.output], part.name)
    options.excluded = {[part.id]=true}
    quote.price = 1000
    assert(not route(id, from, to).steps[1].components[part.id])
    options.excluded, quote.price = nil, 10
end

-- Boots require leather, which can itself come from scraps. Use the actual
-- input units, including when two conversion recipes are needed in sequence.
options.prices[2318].price, options.prices[2319].price = 1000, 2000
local nested = route(2167, 100, 108) -- Gray Leather Boots
local step = nested.steps[1]
local order = {}
for index, id in ipairs(step.componentOrder) do order[id] = index end
assert(order[2881] < order[20648] and not step.componentSkill)
assert(nested.shopping["AH:2934"].quantity == step.components[2881] * a.recipeByID[2881].mats[2934])
checkShopping(165, nested)
options.prices[2318].price, options.prices[2319].price = 10, 10

-- A required one-time tool can cover a whole skill step. Range shopping and
-- repricing still work if the player acquired the tool outside this route.
options.hasItem = function(item) return item ~= 11145 and item ~= 16207 end
local rod = route(13661, 200, 201)
assert(#rod.steps == 1 and rod.steps[1].name == "Runed Truesilver Rod" and rod.steps[1].to == 201)
checkShopping(333, rod)
rod.customized = true
options.hasItem = yes
local afterPurchase = a.RepriceRoute(333, rod, options)
assert(#afterPurchase.steps == 1 and afterPurchase.steps[1].recipe.id == 13661)

-- Mining is a different profession. Smelting bars must never grant smithing
-- skill, even when the player can make all the bars from ore.
options.prices[2840].price = 1000
options.mining = 300
local smelted = route(2662, 1, 10).steps[1] -- Copper Chain Pants
assert(smelted.components[2657] and not smelted.componentSkill and smelted.crafts == 9)
options.mining = nil
assert(not route(2662, 1, 10).steps[1].components[2657])
options.prices[2840].price, options.mining = 10, 0

for _, profession in ipairs(a.professions) do
    local consumed = {}
    for _, parent in ipairs(a.recipes[profession[1]]) do
        for item in pairs(parent.mats) do consumed[item] = true end
    end
    for _, part in ipairs(a.recipes[profession[1]]) do
        if consumed[part.output] and not part.tool and not part.cooldown and not part.mats[part.output] then
            local found = false
            for _, maker in ipairs(a.components[part.output] or {}) do
                if maker == part then found = true end
            end
            assert(found, profession[2] .. " missing component " .. part.name)
        end
    end
    local plan = a.PlanRoute(profession[1], 1, 300, options)
    assert(plan.reached == 300 and not plan.unpriced, profession[2])
    checkShopping(profession[1], plan)
end
print("PASS chained profession crafts, stock, yields, shopping, tool skill-ups and eight full leveling routes")
