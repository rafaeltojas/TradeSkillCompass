local a = {}
for _, module in ipairs({"Recipes","VendorData","Disenchant","Requirements","Catalog","TrainerData","Trainers","TrainerFees","Planner"}) do
    assert(loadfile(module .. ".lua"))("TradeSkillCompass", a)
end

local map, x, y = 1454, 0.795, 0.229
local faction = "Horde"
function UnitFactionGroup() return faction end
function CreateVector2D(vx, vy)
    return {GetXY=function() return vx, vy end}
end
local projection = {
    [1454]={1,0,0}, [1411]={1,0,-500}, [1456]={1,9000,7000},
    [1458]={0,0,0}, [1424]={0,2000,2000}, [1434]={0,10000,9000}, [1455]={0,6000,1000},
    [1412]={1,9000,6500}, [1448]={1,3000,4000}, [1457]={1,8000,9000},
}
C_Map = {
    GetBestMapForUnit=function() return map end,
    GetPlayerMapPosition=function() return x and CreateVector2D(x,y) end,
    GetWorldPosFromMapPos=function(id, pos)
        local space = projection[id]
        if space then
            local px, py = pos:GetXY()
            return space[1], CreateVector2D(space[2]+px*1500, space[3]+py*1000)
        end
    end,
    GetMapInfo=function(id)
        local space = projection[id]
        if space then return {name=a.trainerMapNames[id],mapID=id,mapType=3,parentMapID=space[1]==1 and 1414 or 1415} end
        if id==1414 or id==1415 then return {mapID=id,mapType=2,parentMapID=0} end
    end,
}
local function trainer(spell)
    local _, _, id = a.FindTrainer(spell,faction,a.TrainerOrigin())
    return id
end

-- Two smiths in the same city teach the pants. Only Saru teaches Expert.
assert(trainer(2662) == 1383)
assert(a.GetTrainingRank(164,3,faction,a.TrainerOrigin()).destination:find("Saru Steelfury",1,true))
x,y=0.822,0.230
assert(trainer(2662) == 3355)
map,x,y=1434,0.290,0.755
assert(trainer(2662) == 4596) -- Undercity takes precedence over the local smith.
assert(a.GetTrainingRank(164,3,faction,a.TrainerOrigin()).destination:find("Saru Steelfury",1,true))
faction="Alliance"
assert(trainer(2662)==2836) -- No confirmed Alliance capital trainer for this recipe.
map,x,y=1455,0.526,0.408
assert(a.GetTrainingRank(164,3,faction,a.TrainerOrigin()).destination:find("Bengus Deepforge",1,true))
-- A neutral trainer's service can be used by either side. Opposing trainers cannot.
assert(trainer(3538)~=3355 and not a.FindTrainer(3538,"Neutral",a.TrainerOrigin()))

-- Felwood has Expert and Artisan Alchemy. Only Expert also has capital trainers.
map,x,y=1448,0.515,0.820
for side, instructor in pairs({Horde="Doctor Herbert Halsey", Alliance="Ainethil"}) do
    local rank = a.GetTrainingRank(171,3,side,a.TrainerOrigin())
    assert(rank.recommended:find(instructor,1,true))
    assert(a.GetRankSteps(171,150,151,150,side)[150].detail == rank.detail)
    assert(a.GetTrainingRank(171,4,side,a.TrainerOrigin()).recommended:find("Shurome",1,true))
end

-- The very same recipe ranks Orgrimmar first from Durotar and Thunder Bluff
-- first from Mulgore. All other recorded trainers stay in the recipe list.
faction="Horde"
for _, place in ipairs({{1411,1454},{1412,1456}}) do
    map,x,y=place[1],0.52,0.41
    local choices = {}
    local location, _, id, capital = a.FindTrainer(2662,faction,a.TrainerOrigin(),choices)
    assert(capital == place[2] and choices[1].id == id and choices[1].location == location)
    local sources = a.RecipeLearningSources(a.recipeByID[2662],50,
        {faction=faction, known=function() return false end, hasItem=function() return false end},a.TrainerOrigin())
    assert(sources[1].note:sub(1,#location) == location)
    local foundLocalSmith
    for _, entry in ipairs(choices) do
        if entry.id == 2836 then foundLocalSmith = true end
        if foundLocalSmith then assert(not entry.geo.capital) end
    end
    assert(foundLocalSmith)
end

-- Use world distance on other maps. Unrelated continents can use identical
-- XY coordinates, and must never be compared as if on one map.
faction="Horde"
map,x,y=1411,0.822,0.730
assert(trainer(3538) == 3355)
map,x,y=1458,nil,nil
assert(a.FindTrainer(2964,faction,a.TrainerOrigin()):find("Undercity",1,true))
map=nil
assert(a.GetTrainingRank(164,3,"Alliance",a.TrainerOrigin()).destination:find("Bengus Deepforge",1,true))
assert(not trainer(9999999))
assert(trainer(18629)==12920)
assert(select(3,a.FindTrainer(18629,"Alliance",a.TrainerOrigin()))==12939)
assert(trainer(13028)==8696)
GetRealZoneText=function() return "Uldaman" end
assert(a.GetTrainingRank(333,4,faction,a.TrainerOrigin()).recommended:find("Clear the mobs",1,true))
GetRealZoneText=nil
assert(a.GetTrainingRank(185,3,faction,a.TrainerOrigin()).destination:find("Wulan",1,true))
assert(a.GetTrainingRank(129,4,"Alliance",a.TrainerOrigin()).destination:find("Gustaf",1,true))

-- Learn a previously unrecorded menu entry using the actual trainer event,
-- including free lessons. A target standing nearby is not the active trainer.
map,x,y=1458,0.61,0.31
a.market = {}
local eventHandler
local locationRefreshes = 0
function a.OnTrainerLocationChanged() locationRefreshes = locationRefreshes + 1 end
function CreateFrame() return {RegisterEvent=function() end,SetScript=function(_,_,fn) eventHandler=fn end} end
function UnitGUID(unit) assert(unit=="npc"); return "Creature-0-111-0-99-888888-000123AB45" end
function UnitName(unit) assert(unit=="npc"); return "Test Instructor" end
function GetNumTrainerServices() return 1 end
function GetTrainerServiceCost() return 0 end
function GetTrainerServiceInfo() return "Copper Chain Pants" end
function GetTrainerServiceItemLink() return "|Hspell:2662|h[Copper Chain Pants]|h" end
local db = {trainerFees={}}
CraftPlannerCharacterDB, TradeSkillCompassCharacterDB = db, db
assert(loadfile("Main.lua"))("TradeSkillCompass",a)
eventHandler(nil,"TRAINER_SHOW")
assert(trainer(2662)==888888 and not db.trainerFees[2662])
eventHandler(nil,"TRAINER_UPDATE")
assert(a.market.trainerVisits[888888].spells[2662] and trainer(3538)~=888888)
assert(locationRefreshes == 1)
faction="Alliance"
assert(trainer(2662)~=888888)
print("PASS trainer locations, exact recipes and ranks, factions, world distances, missing positions and observed lessons")
