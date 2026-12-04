-- Run with Lua 5.1 from the installed addon directory.
local addon = {}
for _, file in ipairs({"Recipes", "VendorData", "Disenchant", "Requirements", "Catalog", "TrainerFees", "Planner"}) do
    assert(loadfile(file .. ".lua"))("TradeSkillCompass", addon)
end

-- Faction labels precede vendor names, including a name that starts with H.
assert(addon.recipeByID[17554].detail == "(Horde) Kor'geld · Orgrimmar / (Alliance) Soolie Berryfizz · Ironforge")
assert(addon.recipeByID[9937].detail == "(Alliance) Harggan · The Hinterlands / (Horde) Gharash")
assert(addon.recipeByID[3939].detail:find(" / Jinky Twizzlefixxit", 1, true))
assert(addon.vendorBooks[16072][2] == "(Horde) Wulan / (Alliance) Shandrina")

for _, profession in ipairs(addon.professions) do
    local id = profession[1]
    for _, faction in ipairs({"Horde", "Alliance"}) do
        local steps = addon.GetRankSteps(id, 1, 300, 0, faction)
        for index, at in ipairs({1, 75, 150, 225}) do
            local rank = assert(steps[at])
            assert(rank.cap == index * 75 and rank.name:find(profession[2], 1, true))
            local destination = faction == "Alliance" and rank.alliance or rank.horde
            assert(rank.destination:find(destination, 1, true))
            if rank.alliance then
                local other = faction == "Horde" and rank.alliance or rank.horde
                assert(not rank.destination:find(other, 1, true))
            end
        end
    end
end

assert(not next(addon.GetRankSteps(164, 200, 225, 225, "Horde")))
assert(not next(addon.GetRankSteps(164, 225, 300, 300, "Alliance")))
assert(not addon.GetRankSteps(164, 1, 2, 75, "Horde")[1])
local smith = addon.GetRankSteps(164, 225, 226, 225, "Horde")[225]
assert(smith.fee == 50000 and smith.destination:find("Brikk Keencraft", 1, true))
assert(not addon.TrainingStatus(smith, 199, 225, 60))
assert(not addon.TrainingStatus(smith, 200, 225, 34))
assert(addon.TrainingStatus(smith, 200, 225, 35) == "available")
assert(addon.TrainingStatus(smith, 225, 225, 34) == "level")
assert(addon.TrainingStatus(smith, 225, 225, 35) == "required")
assert(not addon.TrainingStatus(smith, 225, 300, 35))
for _, id in ipairs({129, 185}) do
    local steps = addon.GetRankSteps(id, 50, 300, 75, "Alliance")
    assert(addon.TrainingStatus(steps[75], 50, 75, 1) == "available")
    assert(steps[150].book == (id == 129 and 16084 or 16072))
    assert(addon.TrainingStatus(steps[150], 125, 150, 1) == "available")
    assert(not addon.TrainingStatus(steps[225], 224, 225, 60))
    assert(addon.TrainingStatus(steps[225], 225, 225, 35) == "required")
    assert(not steps[225].fee)
end
local cook = addon.GetTrainingRank(185, 4, "Alliance")
assert(cook.mats[8932] == 20 and cook.mats[7974] == 10 and cook.mats[12207] == 12)

-- Check the calculated route includes the transition before the crossing craft.
local function yes() return true end
local opt = {known=yes, hasItem=yes, hasSpec=yes, skill=224, cap=225, faction="Alliance",
    level=60, merchants={}, trainerFees={}, prices={}, depth={}, sellPrices={}, allowGreen=true}
local recipe = {id=1, name="Test", profession=164, source="trainer", learn=1, yellow=250,
    green=270, gray=290, yield=1, mats={}}
local route = addon.PlanRoute(164, 224, 226, opt, {ranges={{from=224,to=226,recipe=recipe}}, reached=226})
assert(#route.steps == 3 and route.steps[1].to == 225 and route.steps[3].from == 225)
assert(route.steps[2].trainingRank == 300 and route.steps[2].training == 50000)
assert(route.gross == 50000 and route.steps[2].detail:find("Booty Bay", 1, true))

-- Exercise the actual event handler, including repeat events, saved notices and level-ups.
local handler, timer, skill, cap, level = nil, nil, 199, 225, 35
function CreateFrame()
    return {RegisterEvent=function() end, SetScript=function(_, _, fn) handler = fn end}
end
function UnitLevel() return level end
function UnitFactionGroup() return "Alliance" end
function GetProfessions() return 4 end
function GetProfessionInfo() return "Blacksmithing", nil, skill, cap, nil, nil, 164 end
C_Timer = {After=function(_, fn) assert(not timer); timer = fn end}
local messages = {}
UIErrorsFrame = {AddMessage=function(_, value) messages[#messages+1] = value end}
addon.OnTrainingUpdated = function() end
addon.market = {}
TradeSkillCompassCharacterDB = {rankNotices={}}
CraftPlannerCharacterDB = TradeSkillCompassCharacterDB
local function loadMain() assert(loadfile("Main.lua"))("TradeSkillCompass", addon) end
local function update(event)
    handler(nil, event or "SKILL_LINES_CHANGED")
    handler(nil, event or "SKILL_LINES_CHANGED")
    assert(timer)()
    timer = nil
end
loadMain()
update()
assert(#messages == 0)
skill = 200
update()
assert(#messages == 1 and messages[1]:find("Training available", 1, true))
loadMain()
update()
assert(#messages == 1)
skill, level = 225, 34
update()
assert(#messages == 2 and messages[2]:find("Reach level 35", 1, true))
level = 35
update("PLAYER_LEVEL_UP")
assert(#messages == 3 and messages[3]:find("Brikk Keencraft", 1, true))
cap = 300
update()
assert(#messages == 3)
print("Profession training tests passed")
