local _, addon = ...

-- Reference outcomes for Forever. The server rolls the actual loot.
-- Last required level, dust and mean quantity, essence and mean quantity, shard.
local brackets = {
    {10, 10940, 1.5, 10938, 1.5},
    {15, 10940, 2.5, 10939, 1.5, 10978},
    {20, 10940, 5, 10998, 1.5, 10978},
    {25, 11083, 1.5, 11082, 1.5, 11084},
    {30, 11083, 3.5, 11134, 1.5, 11138},
    {35, 11137, 1.5, 11135, 1.5, 11139},
    {40, 11137, 3.5, 11174, 1.5, 11177},
    {45, 11176, 1.5, 11175, 1.5, 11178},
    {50, 11176, 3.5, 16202, 1.5, 14343},
    {55, 16204, 1.5, 16203, 1.5, 14344},
    {60, 16204, 3.5, 16203, 2, 14344},
}
local NEXUS_CRYSTAL = 20725
addon.disenchantMaterials = {[NEXUS_CRYSTAL] = true}
for _, bracket in ipairs(brackets) do
    addon.disenchantMaterials[bracket[2]] = true
    addon.disenchantMaterials[bracket[4]] = true
    if bracket[6] then addon.disenchantMaterials[bracket[6]] = true end
end

function addon.DisenchantOutcome(quality, requiredLevel, equipSlot, class)
    if not quality or quality < 2 or quality > 4 or not requiredLevel
        or requiredLevel < 1 or requiredLevel > 60 or (class ~= 2 and class ~= 4)
        or not equipSlot or equipSlot == "" or equipSlot == "INVTYPE_BODY" or equipSlot == "INVTYPE_TABARD" then
        return
    end
    for _, bracket in ipairs(brackets) do
        if requiredLevel <= bracket[1] then
            local _, dust, dustCount, essence, essenceCount, shard = unpack(bracket)
            if quality == 4 and requiredLevel >= 51 then return {[NEXUS_CRYSTAL] = 1} end
            if quality >= 3 then return shard and {[shard] = 1} end
            local dustChance = class == 2 and 0.20 or 0.75
            local essenceChance = class == 2 and 0.75 or 0.20
            local outcome = {
                [dust] = dustCount * dustChance / (shard and 1 or 0.95),
                [essence] = essenceCount * essenceChance / (shard and 1 or 0.95),
            }
            if shard then outcome[shard] = 0.05 end
            return outcome
        end
    end
end
