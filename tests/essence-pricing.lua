-- Run with Lua 5.1 from the TradeSkillCompass directory.
local addon = {}
for _, name in ipairs({"Recipes", "VendorData", "Disenchant", "Requirements", "Catalog", "TrainerFees", "Planner"}) do
    assert(loadfile(name..".lua"))("TradeSkillCompass", addon)
end
local function yes() return true end
local options = {known=yes, hasItem=yes, hasSpec=yes, level=60, skill=300, cap=300, mining=0,
    allowGreen=true, cashMode=true, merchants={}, trainerFees={}, sellPrices={}, faction="Horde"}
local lesser, greater = 10938, 10939
local function recipe(id, mats)
    return {id=id, name="Test "..id, profession=333, source="trainer", learn=1, yellow=100,
        green=110, gray=120, yield=1, mats=mats}
end
local function offer(price, quantity) return {price=price, quantity=quantity} end
local function qty(plan, source, id)
    local entry=plan.shopping[source..":"..id]
    return entry and entry.quantity or 0
end
local function plan(steps)
    local ranges={}
    for index,materials in ipairs(steps) do
        local r=recipe(index,materials)
        ranges[index]={from=index,to=index+1,recipe=r}
    end
    return addon.PlanRoute(333,1,#steps+1,options,{ranges=ranges,reached=#steps+1})
end
addon.recipes[333]={}
local function reset()
    options.prices, options.depth, options.stock={}, {}, nil
end
for l,g in pairs(addon.greaterEssence) do
    reset()
    options.prices[g]=offer(180)
    local p=plan({{[l]=1},{[l]=2}})
    assert(p.gross==180 and p.missing==0 and p.splits[l]==1 and qty(p,"AH",g)==1)
    assert(p.steps[1].splits[l]==1 and not p.steps[2].splits)
    assert(addon.auctionItems[g] and addon.trackedItems[g])
    reset()
    options.prices[l]=offer(7,6)
    p=plan({{[g]=1},{[g]=1}})
    assert(p.gross==42 and p.missing==0 and p.combines[l]==2 and qty(p,"AH",l)==6)
    assert(p.steps[1].combines[l]==1 and p.steps[2].combines[l]==1 and not p.splits[l])
end

reset()
options.prices[lesser],options.prices[greater]=offer(8),offer(15)
local p=plan({{[lesser]=1},{[lesser]=1},{[lesser]=2}})
assert(p.gross==23 and qty(p,"AH",lesser)==1 and qty(p,"AH",greater)==1)
local onlyOne=addon.PlanPurchases(333,p,1,2,options)
assert(onlyOne["AH:"..lesser].total==8 and not onlyOne["AH:"..greater])
local all=addon.PlanPurchases(333,p,1,4,options)
assert(all["AH:"..greater].total==15 and all["AH:"..lesser].total==8)

reset()
options.depth[lesser]={tiers={offer(1,1),offer(8,15)}}
options.depth[greater]={tiers={offer(9,1),offer(40,2)}}
p=plan({{[lesser]=7}})
assert(p.gross==34 and qty(p,"AH",lesser)==4 and qty(p,"AH",greater)==1 and p.missing==0)
options.depth[greater]={tiers={offer(9,1)}}
options.depth[lesser]={tiers={offer(1,1)}}
p=plan({{[lesser]=7}})
assert(p.gross==10 and p.missing==3 and qty(p,"Unpriced",lesser)==3 and qty(p,"Unpriced",greater)==0)

reset()
options.stock=function(id)
    if id==lesser then return 1,0 end
    if id==greater then return 0,1 end
    return 0,0
end
options.prices[lesser],options.prices[greater]=offer(9),offer(100)
p=plan({{[lesser]=2},{[greater]=1}})
assert(p.gross==9 and qty(p,"Bank",greater)==1 and qty(p,"Bags",lesser)==1 and not p.splits[lesser])
p=plan({{[lesser]=2},{[lesser]=2}})
assert(p.gross==0 and p.splits[lesser]==1 and qty(p,"Bank",greater)==1)
reset()
options.prices[greater]=offer(10,1)
p=plan({{[lesser]=3},{[greater]=1}})
assert(p.gross==10 and p.missing==3 and qty(p,"AH",greater)==1 and not p.splits[lesser])

reset()
local enchant=addon.recipeByID[7428] -- Enchant Bracer - Minor Deflect consumes one Lesser Magic Essence.
local alternative=recipe(900001,{[10940]=1})
addon.recipes[333]={enchant,alternative}
options.prices[greater],options.prices[lesser],options.prices[10940]=offer(210),offer(100),offer(80)
local best=addon.PlanRoute(333,1,4,options)
assert(best.steps[1].recipe==enchant and best.gross==210 and best.splits[lesser]==1)
best=addon.PlanRoute(333,1,2,options)
assert(best.steps[1].recipe==alternative and best.gross==80)
assert(best.steps[1].alternatives[1].recipe==enchant and best.steps[1].alternatives[1].cash==100)
local targets=addon.RoutePriceTargets(333,1,4,options)
assert(targets[lesser] and targets[greater])

reset()
local usesGreater=recipe(900002,{[greater]=1})
addon.recipes[333]={usesGreater}
targets=addon.RoutePriceTargets(333,1,2,options)
assert(targets[lesser] and targets[greater],"Greater-only recipes scan both markets")
options.prices[lesser],options.prices[greater],options.prices[10940]=offer(10),offer(50),offer(35)
addon.recipes[333]={usesGreater,alternative}
best=addon.PlanRoute(333,1,4,options)
assert(best.steps[1].recipe==usesGreater and best.gross==90 and best.combines[lesser]==3)
assert(best.steps[1].alternatives[1].recipe==alternative and best.steps[1].alternatives[1].cash==105)

reset()
addon.recipes[333]={}
options.depth[lesser]={tiers={offer(1,4),offer(20,8)}}
options.depth[greater]={tiers={offer(8,8)}}
p=plan({{[greater]=1},{[lesser]=1},{[greater]=1}})
assert(p.gross==12 and p.combines[lesser]==1 and qty(p,"AH",lesser)==4 and qty(p,"AH",greater)==1)
onlyOne=addon.PlanPurchases(333,p,3,4,options)
assert(onlyOne["AH:"..lesser].quantity==3 and not onlyOne["AH:"..greater])
reset()
options.prices[lesser],options.prices[greater]=offer(10),offer(30)
p=plan({{[lesser]=2,[greater]=2}})
assert(p.gross==80 and not p.combines[lesser] and not p.splits[lesser],"equal prices favor direct purchases")
options.stock=function(id) return id==lesser and 1 or 0,id==lesser and 1 or 0 end
p=plan({{[greater]=1}})
assert(p.gross==10 and p.combines[lesser]==1 and qty(p,"AH",lesser)==1 and qty(p,"Bank",lesser)==1 and qty(p,"Bags",lesser)==1)
reset()
options.prices[lesser]=offer(1,2)
p=plan({{[greater]=1}})
assert(not p.combines[lesser] and qty(p,"Unpriced",greater)==1 and qty(p,"AH",lesser)==0,"never combine an incomplete batch")
options.prices[lesser]=offer(1,3)
p=plan({{[greater]=1},{[lesser]=1}})
assert(not p.combines[lesser] and qty(p,"Unpriced",greater)==1 and qty(p,"AH",lesser)==1,"reserve the Lesser required intact")
print("PASS: bidirectional essence prices, route choice, alternatives, AH tiers, bags/bank and selected-range purchases")

