local _, addon = ...

addon.professions = {
    {171, "Alchemy"}, {164, "Blacksmithing"}, {185, "Cooking"},
    {333, "Enchanting"}, {202, "Engineering"}, {129, "First Aid"},
    {165, "Leatherworking"}, {197, "Tailoring"},
}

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
    [16072] = {10000, "Wulan (Horde) / Shandrina (Alliance)"},
    [16084] = {10000, "Balai Lok'Wein (Horde) / Deneb Walker (Alliance)"},
    [16112] = {2200, "Balai Lok'Wein (Horde) / Deneb Walker (Alliance)"},
    [16113] = {5000, "Balai Lok'Wein (Horde) / Deneb Walker (Alliance)"},
    [8030] = {10000, "Magnus Frostwake (equip Spectral Essence)", true, 13544},
    [12819] = {16000, "Magnus Frostwake (equip Spectral Essence)", true, 13544},
    [12838] = {20000, "Magnus Frostwake (equip Spectral Essence)", true, 13544},
    [16243] = {22000, "Lorelae Wintersong, Moonglade", true},
}

local platePlan = {
    [12687] = 26, [12688] = 20, [12690] = 20,
    [12700] = 40, [12701] = 40, [12705] = 60, [12706] = 60,
}

local cookingExpert = {
    book = 16072,
    name = "Expert Cooking",
    detail = "Use the Expert Cookbook before passing 150.",
}
local cookingArtisan = {
    name = "Artisan Cooking",
    detail = "Clamlette Surprise from Dirge Quikcleave in Gadgetzan (level 35, Cooking 225).",
    mats = {[12207] = 12, [7974] = 10, [8932] = 20},
}
local firstAidExpert = {
    book = 16084,
    name = "Expert First Aid",
    detail = "Use Expert First Aid - Under Wraps before passing 150.",
}
local firstAidArtisan = {
    name = "Artisan First Aid",
    detail = "Complete Triage at level 35 and First Aid 225. Horde: Hammerfall. Alliance: Theramore.",
}

function addon.GetRankSteps(profession, startSkill, target, cap)
    local steps = {}
    for _, rank in ipairs({
        {75, "Journeyman", 50, 10, 500}, {150, "Expert", 125, 20, 5000}, {225, "Artisan", 200, 35, 50000},
    }) do
        local threshold, name, learn, level, fee = unpack(rank)
        if startSkill <= threshold and target > threshold and (not cap or cap <= threshold) then
            local special
            if profession == 185 then
                special = threshold == 150 and cookingExpert or threshold == 225 and cookingArtisan
            elseif profession == 129 then
                special = threshold == 150 and firstAidExpert or threshold == 225 and firstAidArtisan
            end
            local step = special or {
                name = name .. " training",
                detail = ("Visit a trainer from skill %d (character level %d)."):format(learn, level),
                fee = fee,
            }
            steps[threshold] = step
        end
    end
    return steps
end

addon.enchantTools = { [7421] = 6218, [7795] = 6339, [13628] = 11130, [13702] = 11145, [20051] = 16207 }
addon.engineeringTools = { [7430] = 6219, [12590] = 10498 }

-- Only repeatable components are eligible for automatic production. Gear,
-- cooldowns and specialization tools stay out of the component cost model.
local components = {}
for _, id in ipairs({
    2840, 2841, 2842, 3575, 3576, 3577, 3860, 3861, 6037, 12359,
    3470, 3478, 3486, 7966, 12644, 2996, 2997, 4305, 4339, 14048,
    2304, 2313, 4265, 4231, 4233, 4236, 8172, 15407,
    4357, 4359, 4361, 4363, 4364, 4371, 4375, 4377, 4382, 4387, 4389,
    10505, 10558, 10559, 10560, 10561, 10562, 15992, 15994, 15995, 16000,
    247786,
}) do
    components[id] = true
end

local throttled = {
    [18560] = true, [17180] = true, [17181] = true, [22866] = true,
    -- Some catalog entries use the product name, so the Transmute prefix is absent.
    [11479] = true, [11480] = true, [17187] = true, [1317279] = true, [25146] = true,
    [17559] = true, [17560] = true, [17561] = true, [17562] = true,
    [17563] = true, [17564] = true, [17565] = true, [17566] = true,
}
local engineeringSpecializations = { [20219] = true, [20222] = true }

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
        if components[output] and not recipe.cooldown and not recipe.tool then
            local list = addon.components[output] or {}
            list[#list + 1] = recipe
            addon.components[output] = list
        end
        recipes[#recipes + 1] = recipe
        addon.recipeByID[id] = recipe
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
for item in pairs(cookingArtisan.mats) do addon.auctionItems[item] = true end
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
addon.recipeData = nil
addon.recipeStations = nil
addon.recipeTools = nil
