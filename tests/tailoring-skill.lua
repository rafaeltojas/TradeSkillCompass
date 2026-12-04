local addon = {}
for _, file in ipairs({"Recipes","VendorData","Disenchant","Requirements","Catalog","TrainerFees","Planner"}) do
    assert(loadfile(file .. ".lua"))("TradeSkillCompass", addon)
end
local yes, no = function() return true end, function() return false end
local bags, bank = {}, {}
local options = {known=yes, hasItem=yes, hasSpec=no, cap=300, skill=1, level=60, mining=0,
    faction="Horde", allowGreen=true, prices={}, merchants={}, sellPrices={},
    stock=function(id) return bags[id] or 0, bank[id] or 0 end}
for id in pairs(addon.trackedItems) do
    if not addon.components[id] then options.prices[id] = {price=10} end
end
local function route(id, from, to)
    local recipe = addon.recipeByID[id]
    return addon.PlanRoute(197,from,to,options,{ranges={{recipe=recipe,from=from,to=to}},reached=to})
end
local function qty(list,key)
    return list[key] and list[key].quantity or 0
end
local function shop(plan, liveSkill)
    return assert(addon.PlanPurchases(197,plan,plan.start,plan.reached,options,plan.steps[1],liveSkill))
end

-- Reproduce the 1–65 Linen Bag report. Count only the bags made after the bolts.
local linen = route(3755,1,65)
local step = linen.steps[1]
assert(step.componentSkill == 50 and step.crafts == 117 and step.components[2963] == 351)
assert(qty(linen.shopping,"AH:2589") == 702 and qty(shop(linen),"AH:2589") == 702)
assert(qty(linen.shopping,"AH:2320") + qty(linen.shopping,"Vendor:2320") == 351)

-- Owning or buying finished bolts gives no new skill, including bank stock.
bags[2996], bank[2996] = 200, 325
local stocked = route(3755,1,65).steps[1]
assert(not stocked.componentSkill and stocked.crafts == 175 and not next(stocked.components))
local afterBolts = shop(linen,50)
assert(qty(afterBolts,"AH:2589") == 0 and qty(afterBolts,"Bags:2996") + qty(afterBolts,"Bank:2996") == 351)
bags[2996], bank[2996] = nil, nil
options.prices[2996] = {price=1}
assert(route(3755,1,65).steps[1].crafts == 175)
options.prices[2996] = nil
-- A mixed batch only earns skill on the part that is actually crafted.
bags[2996], bank[2996] = 260, 20
local mixed = route(3755,1,65)
local mix = mixed.steps[1]
assert(mix.componentSkill > 1 and mix.componentSkill < 50 and mix.crafts < 175)
assert(mix.components[2963] + 280 == 3 * mix.crafts)
assert(qty(shop(mixed),"AH:2589") == mix.components[2963] * 2)
bags[2996], bank[2996] = nil, nil

-- Woolen Bags unlock at 50. Buy bolts before 55 and make them after 55.
options.prices[2997] = {price=200}
local earlyWool = route(3757,50,90)
assert(earlyWool.steps[1].to == 55 and not earlyWool.steps[1].componentSkill)
assert(qty(earlyWool.steps[1].buys,"AH:2997") == 15)
assert(earlyWool.steps[2].from == 55 and earlyWool.steps[2].componentSkill > 55)
options.prices[2997] = nil

-- Test each later cloth tier both while its bolt can advance skill and after
-- it turns gray. Actual crafts, shopping, and the full 1–300 route must agree.
for _,case in ipairs({{2964,3757,55,90},{3839,1257401,100,135},
                       {3865,12089,140,170},{18401,18402,210,240}}) do
    local bolt, garment = addon.recipeByID[case[1]], addon.recipeByID[case[2]]
    local crafted = route(garment.id,case[3],case[4])
    local row = crafted.steps[1]
    assert(row.recipe == garment and row.componentSkill > case[3] and row.componentSkill <= bolt.gray, garment.name)
    assert(row.components[bolt.id] == row.crafts * garment.mats[bolt.output], bolt.name)
    bank[bolt.output] = 10000
    assert(route(garment.id,case[3],case[4]).steps[1].crafts > row.crafts)
    bank[bolt.output] = nil
    local gray = route(garment.id,bolt.gray,case[4]).steps[1]
    assert(gray.crafts <= row.crafts and not gray.componentSkill)
end
-- Mageweave bolts are gray before Black Mageweave Leggings can be learned.
-- Compare the two actual shopping baskets, including the marginal cloth tiers.
local function checkLeggings(bolts, cloth, expectedBolts, expectedCloth)
    options.depth = {[4339]={tiers=bolts}, [4338]={tiers=cloth}}
    local p = route(12049,170,180)
    assert(p.steps[1].crafts == 10 and not p.steps[1].componentSkill)
    local purchases = shop(p)
    for _,list in ipairs({p.shopping,purchases}) do
        assert(qty(list,"AH:4339") == expectedBolts, "ready-made mageweave bolts: " .. qty(list,"AH:4339"))
        assert(qty(list,"AH:4338") == expectedCloth, "raw mageweave: " .. qty(list,"AH:4338"))
    end
    return p
end
local function tier(price, quantity) return {price=price, quantity=quantity} end
checkLeggings({tier(1750,20)}, {tier(475,100)}, 20, 0)
checkLeggings({tier(2410,81)}, {tier(450,756)}, 0, 100)
local split = checkLeggings({tier(1750,7),tier(2500,20)}, {tier(475,100)}, 7, 65)
assert(split.shopping["AH:4339"].total + split.shopping["AH:4338"].total == 43125)
checkLeggings({tier(1750,20)}, {tier(100,5),tier(475,95)}, 19, 5)
checkLeggings({tier(2500,20)}, {tier(100,9)}, 19, 5)
bank[4338] = 10
checkLeggings({tier(1750,20)}, {tier(475,100)}, 18, 0)
bank[4338],options.depth = nil,nil

local short = route(3755,1,2)
assert(#short.steps == 1 and short.steps[1].recipe.id == 2963 and short.steps[1].crafts == 1)
assert(qty(short.shopping,"AH:2589") == 2 and not short.shopping["Vendor:2320"])
local plain = route(3755,50,65)
assert(plain.steps[1].crafts == 117 and not plain.steps[1].componentSkill)
options.workingOvertimeRank = 5
assert(route(3755,1,65).steps[1].crafts < 117)
options.workingOvertimeRank = 0
local full = addon.PlanRoute(197,1,300,options)
assert(full.reached == 300 and not full.unpriced)
local list = assert(addon.PlanPurchases(197,full,1,300,options))
for key,line in pairs(full.shopping) do assert(qty(list,key) == line.quantity,key) end
for key,line in pairs(list) do assert(qty(full.shopping,key) == line.quantity,key) end
print("PASS tailoring skill 1-300, all five bolt tiers, skill caps, owned and purchased bolts, shopping and talent")
