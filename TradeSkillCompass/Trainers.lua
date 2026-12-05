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
local capitals = {
    [1453] = true, -- Stormwind
    [1454] = true, -- Orgrimmar
    [1455] = true, -- Ironforge
    [1456] = true, -- Thunder Bluff
    [1457] = true, -- Darnassus
    [1458] = true, -- Undercity
}
local function Geography(npc)
    local cached = geography[npc]
    if cached then return cached end
    local map = npc[3]
    local info = MapInfo(map)
    local geo = {zone = info and info.name or addon.trainerMapNames[map] or npc[6],
        capital = capitals[map] and map}
    local ancestor = info
    while ancestor and ancestor.mapType ~= 2 do
        if capitals[ancestor.mapID] then geo.capital = ancestor.mapID end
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

local function TrainerLocation(npc, geo)
    local zone = not npc[4] and npc[6] or geo.zone
    local location = npc[1] .. (zone and (" · " .. zone) or "")
    if npc[4] then location = location .. (" [%.1f, %.1f]"):format(npc[4], npc[5]) end
    return location
end

local function PreferredTrainer(a, b)
    if a.capitalPriority ~= b.capitalPriority then return a.capitalPriority < b.capitalPriority end
    if a.group ~= b.group then return a.group < b.group end
    if a.distance ~= b.distance then return a.distance < b.distance end
    return a.id < b.id
end

function addon.FindTrainer(spell, faction, origin, list)
    if not spell or (faction ~= "Horde" and faction ~= "Alliance") then return end
    origin = origin or addon.TrainerOrigin()
    local side = faction:sub(1, 1)
    local best
    local seen = {}
    local function Consider(id, npc)
        if seen[id] or not npc or (npc[2] ~= side and npc[2] ~= "B") then return end
        seen[id] = true
        local geo = Geography(npc)
        local group, distance = Distance(npc, geo, origin)
        local capital = geo.capital
        local priority = 3
        if capital then
            local inCity = origin.map == capital or (origin.parents and origin.parents[capital])
                or (origin.zone and origin.zone == geo.zone)
            priority = inCity and 1 or 2
        end
        local candidate = {capitalPriority = priority, group = group, distance = distance,
            id = id, npc = npc, geo = geo}
        if list then
            candidate.location = TrainerLocation(npc, geo)
            list[#list + 1] = candidate
        end
        if not best or PreferredTrainer(candidate, best) then best = candidate end
    end
    local visits = addon.market and addon.market.trainerVisits
    for _, id in ipairs(addon.trainersBySpell[spell] or {}) do
        local visit = visits and visits[id]
        Consider(id, visit and visit.npc or addon.trainerNPCs[id])
    end
    for id, visit in pairs(visits or {}) do
        if visit.spells[spell] then Consider(id, visit.npc) end
    end
    if list then table.sort(list, PreferredTrainer) end
    if best then
        return best.location or TrainerLocation(best.npc, best.geo), best.group, best.id, best.geo.capital
    end
end

-- Keep the complete set of known learning methods visible independently
-- of the single method charged to a route step.
function addon.RecipeLearningSources(recipe, skill, options, origin)
    local rows = {}
    local method, ownedBook = addon.RecipeLearningMethod(recipe, skill, options)
    local training = addon.RecipeTrainingSkill(recipe, options)
    local side = options.faction
    local otherFaction
    if not training and recipe.lesson then
        training, otherFaction = recipe.lesson.skill, recipe.lesson.faction
    end
    local trainers = {}
    addon.FindTrainer(recipe.id, otherFaction or side, origin, trainers)
    if training or #trainers > 0 then
        local title = training and ("Trainer · skill %d"):format(training) or "Trainer"
        if otherFaction then title = title .. " · " .. "confirmed for " .. otherFaction end
        local locations = {}
        for _, trainer in ipairs(trainers) do locations[#locations + 1] = trainer.location end
        rows[#rows + 1] = {title = title, method = "trainer", selected = method == "trainer",
            note = #locations > 0 and table.concat(locations, "   •   ") or "Trainer location not recorded."}
    end
    if recipe.source == "starter" then
        rows[#rows + 1] = {title = "Learned automatically with the profession", method = "starter"}
    end
    if recipe.book then
        local notes, seen = {}, {}
        local function Note(text)
            if text and text ~= "" and not seen[text] then
                notes[#notes + 1], seen[text] = text, true
            end
        end
        Note(recipe.detail)
        for _, originText in ipairs(addon.teachingItemOrigins and addon.teachingItemOrigins[recipe.book] or {}) do Note(originText) end
        local book = addon.vendorBooks[recipe.book]
        if book then Note(book[2]) end
        local offers = addon.vendorCatalog and addon.vendorCatalog[side]
        local vendor = offers and offers[recipe.book]
        if vendor then Note(vendor[2] .. (vendor[3] and " · Limited stock" or "")) end
        local observed = options.merchants and options.merchants[recipe.book]
        if observed then Note(observed.name) end
        local auction = options.prices and options.prices[recipe.book]
        if auction and auction.price and auction.price > 0 and not table.concat(notes, " "):lower():find("auction house", 1, true) then
            Note("Listed on the Auction House in your scan.")
        end
        rows[#rows + 1] = {title = options.hasItem(recipe.book) and "Recipe item · already owned" or "Recipe item",
            method = "book", item = recipe.book, skill = recipe.bookSkill, note = table.concat(notes, " · "),
            selected = method == "book" or method == "quest" or ownedBook == recipe.book}
        local alt = recipe.alternateBook
        if alt then
            local notes = {alt.note}
            for _, originText in ipairs(addon.teachingItemOrigins[alt.item] or {}) do notes[#notes + 1] = originText end
            rows[#rows + 1] = {title = options.hasItem(alt.item) and "Recipe item · already owned" or "Recipe item",
                item = alt.item, method = "book", skill = alt.skill, selected = ownedBook == alt.item,
                note = table.concat(notes, " · ")}
        end
    elseif recipe.source ~= "trainer" and recipe.source ~= "starter" then
        rows[#rows + 1] = {title = recipe.detail or "Learning source unconfirmed", method = recipe.source}
    end
    return rows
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
