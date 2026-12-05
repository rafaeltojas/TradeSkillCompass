local _, addon = ...

addon.professions = {
    {171, "Alchemy"}, {164, "Blacksmithing"}, {185, "Cooking"},
    {333, "Enchanting"}, {202, "Engineering"}, {129, "First Aid"},
    {165, "Leatherworking"}, {197, "Tailoring"},
}
addon.professionSpells = {[171]=2259, [164]=2018, [185]=2550, [333]=7411, [202]=4036,
    [129]=3273, [165]=2108, [197]=3908, [186]=2575}

-- Common coin-priced supplies. Observed merchants can add more prices.
addon.vendorSupplies = {
    [159] = {5, "Innkeeper"}, [2320] = {10, "Tailoring Supplies"},
    [2321] = {100, "Tailoring Supplies"}, [2324] = {25, "Tailoring Supplies"},
    [2604] = {50, "Tailoring Supplies"}, [2605] = {100, "Trade Supplies"},
    [2678] = {10, "Cooking Supplies"}, [2880] = {100, "Blacksmithing Supplies"},
    [2894] = {50, "Cooking Supplies"}, [3371] = {20, "Alchemy Supplies"},
    [3372] = {200, "Alchemy Supplies"}, [3466] = {2000, "Blacksmithing Supplies"},
    [3713] = {160, "Cooking Supplies"}, [3857] = {500, "Blacksmithing Supplies"},
    [4289] = {50, "Leatherworking Supplies"}, [4291] = {500, "Tailoring Supplies"},
    [4340] = {350, "Tailoring Supplies"}, [4341] = {500, "Tailoring Supplies"},
    [4342] = {2500, "Tailoring Supplies"}, [4399] = {200, "Engineering Supplies"},
    [4400] = {2000, "Engineering Supplies"}, [4470] = {38, "Enchanting Supplies"},
    [4471] = {134, "Enchanting Supplies"},
    [5956] = {90, "Blacksmithing Supplies"}, [6217] = {124, "Enchanting Supplies"},
    [6260] = {50, "Tailoring Supplies"}, [6261] = {1000, "Tailoring Supplies"},
    [8343] = {2000, "Tailoring Supplies"}, [8925] = {1000, "Alchemy Supplies"},
    [10290] = {2500, "Tailoring Supplies"},
    [11291] = {4500, "Enchanting Supplies"}, [14341] = {5000, "Tailoring Supplies"},
    [18256] = {4000, "Alchemy Supplies"}, [18567] = {150000, "Blacksmithing Supplies"},
    [247786] = {9, "Enchanting Supplies"},
}

addon.vendorBooks = {
    [16072] = {10000, "(Horde) Wulan / (Alliance) Shandrina"},
    [16084] = {10000, "(Horde) Balai Lok'Wein / (Alliance) Deneb Walker"},
    [16112] = {2200, "(Horde) Balai Lok'Wein / (Alliance) Deneb Walker"},
    [16113] = {5000, "(Horde) Balai Lok'Wein / (Alliance) Deneb Walker"},
    [8030] = {10000, "Magnus Frostwake (equip Spectral Essence)", true, 13544},
    [12819] = {16000, "Magnus Frostwake (equip Spectral Essence)", true, 13544},
    [12838] = {20000, "Magnus Frostwake (equip Spectral Essence)", true, 13544},
    [16243] = {22000, "Lorelae Wintersong, Moonglade", true},
}

local platePlan = {
    [12687] = 26, [12688] = 20, [12690] = 20,
    [12700] = 40, [12701] = 40, [12705] = 60, [12706] = 60,
}

-- One reachable destination per faction and rank from the Forever trainer guides.
-- Each pair is Horde, Alliance. A single destination serves both factions.
local cookingTrainers = {"Zamja, The Drag (Orgrimmar) [57.5, 53.9]", "Stephen Ryback, Old Town (Stormwind) [78.2, 53.2]"}
local firstAidTrainers = {"Arnok, Valley of Spirits (Orgrimmar) [34.1, 84.4]", "Nissa Firestone, The Great Forge (Ironforge) [54.9, 58.5]"}
local rankTrainers = {
    [171] = {
        {"Whuut, The Drag (Orgrimmar) [55.8, 33.1]", "Tel'Athir, Mage Quarter (Stormwind) [55.6, 85.6]"},
        {"Yelmak, The Drag (Orgrimmar) [56.7, 33]", "Lilyssia Nightbreeze, Mage Quarter (Stormwind) [55.7, 86.1]"},
        {"Doctor Herbert Halsey, Undercity [47.9, 73.1]", "Ainethil, Darnassus [54.9, 24]"},
        {"Rogvar, Stonard (Swamp of Sorrows) [48.5, 55.8]", "Kylanna Windwhisper, Feathermoon Stronghold (Feralas) [32.6, 43.8]"},
    },
    [164] = {
        {"Ug'thok, Valley of Honor (Orgrimmar) [80.7, 23.6]", "Groum Stonebeard, The Great Forge (Ironforge) [52.1, 41.9]"},
        {"Snarl, Valley of Honor (Orgrimmar) [79.6, 23.2]", "Rotgath Stonebeard, The Great Forge (Ironforge) [51.9, 42.4]"},
        {"Saru Steelfury, Valley of Honor (Orgrimmar) [82.3, 23]", "Bengus Deepforge, The Great Forge (Ironforge) [52.4, 41.2]"},
        {"Brikk Keencraft, Booty Bay (Stranglethorn Vale) [29, 75.5]"},
    },
    [185] = {
        cookingTrainers, cookingTrainers,
        {"Wulan, Shadowprey Village (Desolace) [26.1, 69.7]", "Shandrina, Silverwind Refuge (Ashenvale) [49.5, 67.1]"},
        {"Dirge Quikcleave, Gadgetzan inn (Tanaris) [52.6, 28.0]"},
    },
    [333] = {
        {"Jhag, The Drag (Orgrimmar) [53.5, 38.4]", "Betty Quin, Cordell's Enchanting (Stormwind) [53.1, 73.8]"},
        {"Godan, The Drag (Orgrimmar) [53.9, 38.4]", "Lucan Cordell, Cordell's Enchanting (Stormwind) [53.1, 74.3]"},
        {"Hgarth, Sun Rock Retreat (Stonetalon Mountains) [49.2, 57.1]", "Kitta Firewind, Tower of Azora (Elwynn Forest) [64.9, 70.6]"},
        {"Annora, inside Uldaman (Badlands). Clear the mobs in her room to make her appear"},
    },
    [202] = {
        {"Thund, Valley of Honor (Orgrimmar) [75.9, 24.4]", "Jemma Quikswitch, Tinker Town (Ironforge) [67.8, 44.2]"},
        {"Nogg, Valley of Honor (Orgrimmar) [75.8, 25.4]", "Trixie Quikswitch, Tinker Town (Ironforge) [67.6, 43.1]"},
        {"Roxxik, Valley of Honor (Orgrimmar) [76, 25.1]", "Springspindle Fizzlegear, Tinker Town (Ironforge) [68.5, 43.5]"},
        {"Buzzek Bracketswing, Gadgetzan (Tanaris) [52.3, 27.7]"},
    },
    [129] = {
        firstAidTrainers, firstAidTrainers,
        {"Balai Lok'Wein, Brackenwall Village (Dustwallow Marsh) [36.5, 30.4]", "Deneb Walker, Stromgarde Keep (Arathi Highlands) [27.1, 58.8]"},
        {"Doctor Gregory Victor, Hammerfall (Arathi Highlands) [73.4, 36.8]", "Doctor Gustaf VanHowzen, Theramore Isle (Dustwallow Marsh) [67.8, 49]"},
    },
    [165] = {
        {"Kamari, The Drag (Orgrimmar) [63.2, 44.6]", "Randal Worth, Old Town (Stormwind) [72.2, 62.8]"},
        {"Karolek, The Drag (Orgrimmar) [62.8, 44.3]", "Simon Tanner, Old Town (Stormwind) [71.7, 62.9]"},
        {"Una, Thunder Bluff [41.7, 42.6]", "Telonis, Darnassus [64.4, 21.5]"},
        {"Hahrana Ironhide, Camp Mojache (Feralas) [74.4, 43.1]", "Drakk Stonehand, Aerie Peak (The Hinterlands) [13.4, 43.3]"},
    },
    [197] = {
        {"Snang, The Drag (Orgrimmar) [62.9, 49.4]", "Lawrence Schneider, Mage Quarter (Stormwind) [53.4, 81.5]"},
        {"Magar, The Drag (Orgrimmar) [63.5, 50]", "Sellandus, Stormwind [52.3, 83.4]"},
        {"Josef Gregorian, Undercity [70.8, 30.6]", "Georgio Bolero, Stormwind [53.3, 81.5]"},
        {"Daryl Stack, Tarren Mill (Hillsbrad Foothills) [63.7, 20.8]", "Timothy Worthington, Theramore Isle (Dustwallow Marsh) [66.2, 51.8]"},
    },
}

local ranks = {
    {name = "Apprentice", previous = 0, cap = 75, learn = 0, fee = 10},
    {name = "Journeyman", previous = 75, cap = 150, learn = 50, level = 10, fee = 500},
    {name = "Expert", previous = 150, cap = 225, learn = 125, level = 20, fee = 5000},
    {name = "Artisan", previous = 225, cap = 300, learn = 200, level = 35, fee = 50000},
}
local cookingQuestMats = {[12207] = 12, [7974] = 10, [8932] = 20}
local rankNames = {}
for _, p in ipairs(addon.professions) do rankNames[p[1]] = p[2] end

function addon.GetTrainingRank(profession, index, faction, origin)
    local rank = ranks[index]
    local locations = rankTrainers[profession] and rankTrainers[profession][index]
    if not locations then return end
    local info = {name = rank.name .. " " .. rankNames[profession], cap = rank.cap, previous = rank.previous,
        learn = rank.learn, level = rank.level, fee = rank.fee, horde = locations[1], alliance = locations[2]}
    local action, preposition = "Train", "with"
    if profession == 185 or profession == 129 then
        if index < 4 then info.level = nil end
        if index == 1 then info.fee = 100 end
        if index == 3 then
            info.book, info.fee = profession == 185 and 16072 or 16084, nil
            action = profession == 185 and "Buy and read Expert Cookbook" or "Buy and read Expert First Aid - Under Wraps"
            preposition = "from"
        elseif index == 4 then
            info.learn, info.fee = 225, nil
            if profession == 185 then info.mats = cookingQuestMats end
            action = profession == 185 and "Complete Clamlette Surprise" or "Complete Triage"
            preposition = "for"
        end
    end
    info.method = action == "Train" and "Trainer" or action
    local destination = locations[1]
    if locations[2] then
        if faction == "Alliance" then destination = locations[2]
        elseif faction ~= "Horde" then destination = "Horde: " .. locations[1] .. " / Alliance: " .. locations[2] end
    end
    local spells = addon.rankSpells and addon.rankSpells[profession]
    if action == "Train" and spells and faction then
        local suggested, group, npcID, capital = addon.FindTrainer(spells[index], faction, origin)
        if suggested and (capital or group <= 4) then
            local npc = addon.trainerNPCs[npcID]
            if npc and destination:sub(1, #npc[1] + 1) == npc[1] .. "," then
                suggested = destination
            end
            info.recommended = suggested
            destination = suggested
        end
    end
    info.destination = action .. " " .. preposition .. " " .. destination .. "."
    info.requirements = info.learn == 0 and "No prior skill required" or ("From skill %d"):format(info.learn)
    if info.level then info.requirements = info.requirements .. (" · character level %d"):format(info.level) end
    info.detail = info.destination .. " " .. info.requirements .. "."
    return info
end

function addon.TrainingStatus(rank, skill, cap, level)
    if not rank or not cap or rank.previous ~= cap or skill < rank.learn then return end
    if rank.level and level < rank.level then
        if skill >= cap then return "level" end
    elseif skill >= cap then
        return "required"
    else
        return "available"
    end
end

function addon.GetRankSteps(profession, startSkill, target, cap, faction)
    local steps = {}
    for index, rank in ipairs(ranks) do
        local threshold = rank.previous
        if index == 1 and cap == 0 and startSkill == 1 then
            steps[1] = addon.GetTrainingRank(profession, index, faction)
        elseif startSkill <= threshold and target > threshold and (not cap or cap <= threshold) then
            steps[threshold] = addon.GetTrainingRank(profession, index, faction)
        end
    end
    return steps
end

addon.enchantTools = { [7421] = 6218, [7795] = 6339, [13628] = 11130, [13702] = 11145, [20051] = 16207 }
addon.engineeringTools = { [7430] = 6219, [12590] = 10498 }

local throttled = {
    [18560] = true, [17180] = true, [17181] = true, [22866] = true,
    -- Some catalog entries use the product name, so the Transmute prefix is absent.
    [11479] = true, [11480] = true, [17187] = true, [1317279] = true, [25146] = true,
    [17559] = true, [17560] = true, [17561] = true, [17562] = true,
    [17563] = true, [17564] = true, [17565] = true, [17566] = true,
}
local engineeringSpecializations = { [20219] = true, [20222] = true }

-- Some teaching items coexist with an NPC lesson at a different skill.
-- Entries are the observed training skill, reference fee in copper and, when
-- records are limited to one faction, the side with a confirmed trainer.
local bookLessons = {}
local function RegisterLessons(first, last, skill, fee, faction)
    for id = first, last do
        bookLessons[id] = {skill = skill, fee = fee, faction = faction}
    end
end
RegisterLessons(3450, 3450, 175, 6000) -- Elixir of Lesser Fortitude
RegisterLessons(4094, 4094, 175, 500, "Horde") -- Slagg, Barbecued Buzzard Wing
RegisterLessons(7771, 7771, 70, 200) -- Enchant Cloak - Minor Protection
RegisterLessons(7863, 7863, 125, 1400) -- Enchant Boots - Minor Stamina
RegisterLessons(1252229, 1252231, 35, 100) -- Copper boots
RegisterLessons(1252305, 1252309, 150, 4250) -- Blacksmithing belts
RegisterLessons(1255075, 1255081, 150, 2000) -- Leatherworking belts
RegisterLessons(1255143, 1255146, 35, 500) -- Leatherworking boots and slippers
RegisterLessons(1257368, 1257369, 35, 500) -- Novice sashes
RegisterLessons(1257426, 1257431, 150, 1450) -- Tailoring slippers

function addon.RecipeTrainingSkill(recipe, options)
    local observed = options.trainerSkills and options.trainerSkills[recipe.id]
    if observed then return observed end
    local lesson = recipe.lesson
    if lesson and (not lesson.faction or lesson.faction == options.faction) then return lesson.skill end
    if recipe.source == "trainer" then return recipe.learn end
end

-- This method is shared by the optimizer, the shopping list and the source display.
function addon.RecipeLearningMethod(recipe, skill, options)
    if options.known(recipe) then return "known" end
    if recipe.profession == 186 then skill = options.mining or 0 end
    if recipe.source == "starter" then return "starter" end
    local alternate = recipe.alternateBook
    if alternate and skill >= alternate.skill and options.hasItem(alternate.item) then return "owned", alternate.item end
    local usableBook = recipe.book and skill >= (recipe.bookSkill or recipe.learn)
    if usableBook and options.hasItem(recipe.book) then return "owned", recipe.book end
    local training = addon.RecipeTrainingSkill(recipe, options)
    if training and skill >= training then return "trainer" end
    if recipe.unlockMats then return "quest" end
    if usableBook then return "book" end
end

addon.recipes = {}
addon.trackedItems = {}
addon.auctionItems = {}
addon.specialtyOutputs = {}
addon.components = {}
addon.recipeByID = {}
addon.specializations = {
    [10656] = "Dragonscale Leatherworking", [10658] = "Elemental Leatherworking", [10660] = "Tribal Leatherworking",
    [9787] = "Weaponsmith", [9788] = "Armorsmith", [17039] = "Master Swordsmith",
    [17040] = "Master Hammersmith", [17041] = "Master Axesmith",
    [20219] = "Gnomish Engineering", [20222] = "Goblin Engineering",
}
for profession, rows in pairs(addon.recipeData) do
    local recipes = {}
    addon.recipes[profession] = recipes
    for _, row in ipairs(rows) do
        local id, name, learn, yellow, green, gray, output, count, book, source, detail, mats, spec = unpack(row)
        local recipe = {
            id = id, name = name, learn = learn, yellow = yellow, green = green, gray = gray,
            output = output > 0 and output or nil, yield = count, book = book > 0 and book or nil,
            source = source, detail = detail, mats = mats, spec = spec > 0 and spec or nil,
            profession = profession, cooldown = throttled[id] or name:find("^Transmute:") ~= nil,
            station = addon.recipeStations[id], requiredTool = addon.recipeTools[id],
        }
        recipe.lesson = bookLessons[id]
        recipe.alternateBook = addon.alternateTeachingItems and addon.alternateTeachingItems[id]
        if recipe.lesson or recipe.alternateBook then
            recipe.bookSkill = learn
            recipe.learn = math.min(learn, recipe.lesson and recipe.lesson.skill or learn,
                recipe.alternateBook and recipe.alternateBook.skill or learn)
        end
        if id == 8604 then recipe.source = "starter" end -- Herb Baked Egg is granted with Cooking.
        if recipe.book and source == "quest" and platePlan[recipe.book] then
            recipe.unlockMats = {[12359] = platePlan[recipe.book]}
            recipe.detail = "Derotain Mudsipper, Gadgetzan (requires character level 50)."
        end
        if recipe.spec and engineeringSpecializations[recipe.spec] then
            recipe.detail = recipe.detail .. (recipe.spec == 20219 and " · Gnomish Engineering" or " · Goblin Engineering")
        end
        if addon.enchantTools[id] or addon.engineeringTools[id] then
            recipe.tool = true
        end
        if recipe.book then addon.auctionItems[recipe.book] = true end
        if recipe.spec and recipe.output then
            addon.specialtyOutputs[recipe.output] = true
            addon.auctionItems[recipe.output] = true
        end
        for item in pairs(mats) do addon.auctionItems[item] = true end
        for item in pairs(recipe.unlockMats or {}) do addon.auctionItems[item] = true end
        if recipe.output then addon.trackedItems[recipe.output] = true end
        recipes[#recipes + 1] = recipe
        addon.recipeByID[id] = recipe
    end
end
-- A component can be an oil, a finished piece of gear or any other item
-- actually consumed by a second recipe. Only Mining can supply another profession.
for profession, recipes in pairs(addon.recipes) do
    local consumed = {}
    for _, recipe in ipairs(recipes) do
        for item in pairs(recipe.mats) do consumed[item] = true end
    end
    for _, recipe in ipairs(recipes) do
        local item = recipe.output
        if item and (consumed[item] or profession == 186 and addon.auctionItems[item])
            and not recipe.cooldown and not recipe.tool and not recipe.mats[item] then
            local list = addon.components[item] or {}
            list[#list + 1] = recipe
            addon.components[item] = list
        end
    end
end
-- One Greater and three Lesser of the same family are interchangeable.
addon.greaterEssence = {
    [10938] = 10939, [10998] = 11082, [11134] = 11135,
    [11174] = 11175, [16202] = 16203,
}
addon.lesserEssence = {}
for lesser, greater in pairs(addon.greaterEssence) do
    addon.lesserEssence[greater] = lesser
    addon.auctionItems[lesser], addon.auctionItems[greater] = true, true
end
for item in pairs(addon.disenchantMaterials or {}) do addon.auctionItems[item] = true end
for item in pairs(addon.vendorBooks) do addon.auctionItems[item] = true end
for item in pairs(cookingQuestMats) do addon.auctionItems[item] = true end
for _, item in ipairs({5956, 6219, 10498}) do addon.auctionItems[item] = true end
for item in pairs(addon.auctionItems) do addon.trackedItems[item] = true end
addon.itemNames = addon.itemNames or {}
addon.itemNames[16072] = "Expert Cookbook"
addon.itemNames[16084] = "Expert First Aid - Under Wraps"
addon.itemNames[12207] = "Giant Egg"
addon.itemNames[7974] = "Zesty Clam Meat"
addon.itemNames[8932] = "Alterac Swiss"
addon.itemNames[5956] = "Blacksmith Hammer"
addon.itemNames[6219] = "Arclight Spanner"
addon.itemNames[10498] = "Gyromatic Micro-Adjustor"
-- Build the shopping universe for this profession, including materials that
-- can replace a listed reagent (ore for bars, or the other size of essence).
function addon.ProfessionScanItems(profession, mining, disenchant)
    local items = {}
    local function Add(item)
        if not item or items[item] then return end
        items[item] = true
        local partner = addon.greaterEssence[item] or addon.lesserEssence[item]
        if partner then Add(partner) end
        for _, maker in ipairs(addon.components[item] or {}) do
            if maker.profession == 186 and maker.learn <= mining and mining > 0 then
                for reagent in pairs(maker.mats) do Add(reagent) end
            end
        end
    end
    for _, recipe in ipairs(addon.recipes[profession] or {}) do
        for item in pairs(recipe.mats) do Add(item) end
        for item in pairs(recipe.unlockMats or {}) do Add(item) end
        Add(recipe.book)
        if recipe.spec then Add(recipe.output) end
        if recipe.requiredTool then Add(recipe.requiredTool.item) end
    end
    for _, rank in pairs(addon.GetRankSteps(profession, 1, 300, 0)) do
        Add(rank.book)
        for item in pairs(rank.mats or {}) do Add(item) end
    end
    if profession == 164 then Add(5956) end
    if disenchant then
        for item in pairs(addon.disenchantMaterials) do Add(item) end
    end
    return items
end

addon.recipeData = nil
addon.recipeStations = nil
addon.recipeTools = nil
