local _, addon = ...

addon.rankSpells = {
    [171] = {2259, 3101, 3464, 11611}, [164] = {2018, 3100, 3538, 9785},
    [185] = {2550, 3102}, [333] = {7411, 7412, 7413, 13920},
    [202] = {4036, 4037, 4038, 12656}, [129] = {3273, 3274},
    [165] = {2108, 3104, 3811, 10662}, [197] = {3908, 3909, 3910, 12180},
}
local isRank = {}
for _, ranks in pairs(addon.rankSpells) do
    for _, spell in ipairs(ranks) do isRank[spell] = true end
end

local function MapInfo(id)
    return id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
end

local function WorldPosition(map, pos)
    if map and pos and C_Map and C_Map.GetWorldPosFromMapPos then
        local plane, world = C_Map.GetWorldPosFromMapPos(map, pos)
        if world then return plane, world:GetXY() end
    end
end

function addon.TrainerOrigin()
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    local origin = {map=map, zone=GetRealZoneText and GetRealZoneText(), parents={}}
    local info = MapInfo(map)
    while info and info.mapID and not origin.parents[info.mapID] do
        origin.parents[info.mapID] = true
        if info.mapType == 2 then origin.continent = info.mapID end
        info = info.parentMapID and info.parentMapID > 0 and MapInfo(info.parentMapID)
    end
    if pos then
        local x, y = pos:GetXY()
        if x and y and (x ~= 0 or y ~= 0) then
            origin.x, origin.y = x * 100, y * 100
            origin.plane, origin.wx, origin.wy = WorldPosition(map, pos)
        end
    end
    return origin
end

local geography = setmetatable({}, {__mode="k"})
local function Geography(npc)
    local cached = geography[npc]
    if cached then return cached end
    local map = npc[3]
    local info = MapInfo(map)
    local geo = {zone = info and info.name or addon.trainerMapNames[map] or npc[6]}
    local ancestor = info
    while ancestor and ancestor.mapType ~= 2 do
        local parent = ancestor.parentMapID
        if not parent or parent <= 0 or parent == ancestor.mapID then break end
        ancestor = MapInfo(parent)
    end
    if ancestor and ancestor.mapType == 2 then geo.continent = ancestor.mapID end
    if npc[4] and CreateVector2D then
        geo.plane, geo.wx, geo.wy = WorldPosition(map, CreateVector2D(npc[4] / 100, npc[5] / 100))
    end
    if geo.wx then geography[npc] = geo end
    return geo
end

local function Distance(npc, geo, origin)
    if geo.wx and origin.wx and origin.plane == geo.plane then
        return 1, (geo.wx - origin.wx)^2 + (geo.wy - origin.wy)^2
    end
    if (npc[3] and npc[3] == origin.map) or (geo.zone and geo.zone == origin.zone) then
        if npc[3] == origin.map and npc[4] and origin.x then
            return 2, ((npc[4] - origin.x) * 1.5)^2 + (npc[5] - origin.y)^2
        end
        return 2, math.huge
    end
    if npc[3] and origin.parents and origin.parents[npc[3]] then return 3, 0 end
    if geo.continent and geo.continent == origin.continent then return 4, 0 end
    return 5, 0
end

function addon.FindTrainer(spell, faction, origin)
    if not spell or (faction ~= "Horde" and faction ~= "Alliance") then return end
    origin = origin or addon.TrainerOrigin()
    local side = faction:sub(1, 1)
    local best, bestGeo, bestGroup, bestDistance, bestID
    local function Consider(id, npc)
        if not npc or (npc[2] ~= side and npc[2] ~= "B") then return end
        local geo = Geography(npc)
        local group, distance = Distance(npc, geo, origin)
        if not best or group < bestGroup or group == bestGroup and
            (distance < bestDistance or distance == bestDistance and id < bestID) then
            best, bestGeo, bestGroup, bestDistance, bestID = npc, geo, group, distance, id
        end
    end
    local visits = addon.market and addon.market.trainerVisits
    for _, id in ipairs(addon.trainersBySpell[spell] or {}) do
        local visit = visits and visits[id]
        Consider(id, visit and visit.npc or addon.trainerNPCs[id])
    end
    for id, visit in pairs(visits or {}) do
        if visit.spells[spell] then Consider(id, visit.npc) end
    end
    if best then
        local zone = not best[4] and best[6] or bestGeo.zone
        local location = best[1] .. (zone and (" · " .. zone) or "")
        if best[4] then location = location .. (" [%.1f, %.1f]"):format(best[4], best[5]) end
        return location, bestGroup, bestID
    end
end

function addon.RecordTrainerServices(spells)
    if not next(spells) or not addon.market or not UnitGUID or not UnitName then return end
    local guid, name = UnitGUID("npc"), UnitName("npc")
    local id = guid and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
    local faction = UnitFactionGroup("player")
    if not id or not name or (faction ~= "Alliance" and faction ~= "Horde") then return end
    local pos = addon.TrainerOrigin()
    local npc = pos.x and {name, faction:sub(1,1), pos.map, pos.x, pos.y, pos.zone}
        or addon.trainerNPCs[id]
    if not npc then return end
    local visits = addon.market.trainerVisits or {}
    local changed = false
    for spell in pairs(spells) do
        if isRank[spell] or addon.recipeByID[spell] then
            local visit = visits[id]
            if not visit then
                visit = {npc=npc, spells={}}
                visits[id] = visit
            end
            if not visit.spells[spell] then
                visit.spells[spell] = true
                changed = true
            end
        end
    end
    addon.market.trainerVisits = visits
    return changed
end
