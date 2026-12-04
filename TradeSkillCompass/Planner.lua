local _, addon = ...

local function Ceil(value)
    return math.ceil(value - 0.000001)
end

function addon.WorkingOvertimePercent(rank)
    return math.min(5, math.max(0, math.floor(rank or 0))) * 4
end

local function Chance(recipe, skill, allowGreen, skillUpMultiplier)
    if skill < recipe.learn or skill >= recipe.gray or (not allowGreen and skill >= recipe.green) then
        return nil
    end
    if skill <= recipe.yellow then return 1 end
    local base = (recipe.gray - skill) / (recipe.gray - recipe.yellow)
    return math.min(1, base * (skillUpMultiplier or 1))
end
addon.SkillUpChance = Chance

local Context = {}
Context.__index = Context
local MISSING_COST = 100000000

function Context:FirstCraftSkill(recipe)
    local minimum = 0
    local station = recipe.station
    if station and station.skill and not self.options.allowSharedStations then
        local current = recipe.profession == 186 and self.options.mining or self.options.skill
        if (current or 0) < station.skill then minimum = station.skill end
    end
    local tool = recipe.requiredTool
    if tool and not self.options.hasItem(tool.item) then minimum = math.max(minimum, tool.skill) end
    return minimum
end

function Context:Chance(recipe, skill)
    if skill < self:FirstCraftSkill(recipe) then return end
    return Chance(recipe, skill, self.options.allowGreen, self.skillUpMultiplier)
end

function Context:Vendor(item, isBook)
    local observed = self.options.merchants[item]
    local standard = isBook and addon.vendorBooks[item] or addon.vendorSupplies[item]
    local vendorCatalog = addon.vendorCatalog and addon.vendorCatalog[self.options.faction]
    local catalogOffer = vendorCatalog and vendorCatalog[item]
    if standard and standard[4] and not self.options.hasItem(standard[4]) then return end

    -- A limited vendor can be useful for a one-time unlock, but its stock
    -- cannot cover the material demand of a leveling route.
    local quote
    if standard and (isBook or not standard[3]) then
        local price, name, limited = unpack(standard)
        quote = {cost = price, source = "Vendor", detail = name, limited = limited}
    end
    if catalogOffer and (isBook or not catalogOffer[3]) and (not quote or catalogOffer[1] <= quote.cost) then
        quote = {cost = catalogOffer[1], source = "Vendor", detail = catalogOffer[2], limited = catalogOffer[3]}
    end
    if observed and (isBook or not observed.limited) and (not quote or observed.price < quote.cost) then
        quote = {cost = observed.price, source = "Vendor", detail = observed.name, limited = observed.limited}
    end
    return quote
end

function Context:Buy(item, quantity, isBook, spent)
    local depth = self.options.depth and self.options.depth[item]
    local vendor = self:Vendor(item, isBook)
    local saved = self.options.prices[item]
    local quote = {quantity = 0, total = 0, vendor = vendor, at = depth and depth.at}
    if depth then
        for _, tier in ipairs(depth.tiers) do
            if vendor and tier.price >= vendor.cost then break end
            local skipped = math.min(spent or 0, tier.quantity)
            spent = (spent or 0) - skipped
            local units = math.min(quantity - quote.quantity, tier.quantity - skipped)
            quote.quantity = quote.quantity + units
            quote.total = quote.total + units * tier.price
            if quote.quantity == quantity then break end
        end
    elseif saved and saved.price > 0 and (not vendor or saved.price < vendor.cost) then
        local stock = saved.quantity and math.max(0, saved.quantity - (spent or 0)) or quantity
        quote.quantity = math.min(quantity, stock)
        quote.total = quote.quantity * saved.price
        quote.estimated, quote.own = true, saved.own
    end
    quote.vendorQuantity = vendor and quantity - quote.quantity or 0
    quote.missing = quantity - quote.quantity - quote.vendorQuantity
    quote.cost = quote.total + quote.vendorQuantity * (vendor and vendor.cost or 0)
    return quote
end

function Context:Owned(item, afterSpending)
    if not self.options.stock then return 0, 0 end
    local bags, bank = self.options.stock(item)
    local used = afterSpending and self.ownedSpent[item] or 0
    return math.max(0, bags - used), math.max(0, bank - math.max(0, used - bags))
end

function Context:DirectPrice(item, quantity, isBook)
    local bags, bank = self:Owned(item)
    local missing = math.max(0, quantity - bags - bank)
    if missing == 0 then return 0 end
    local quote = self:Buy(item, missing, isBook)
    if quote.missing == quantity then return end
    return (quote.cost + quote.missing * MISSING_COST) / quantity
end

function Context:CanMake(recipe, skill)
    local usableSkill = recipe.profession == 186 and (self.options.mining or 0) or skill
    return (recipe.profession == self.profession or recipe.profession == 186)
        and recipe.learn <= usableSkill
        and (not recipe.spec or self.options.hasSpec(recipe.spec) or self.options.known(recipe))
        and not (self.options.excluded and self.options.excluded[recipe.id])
        and self:FirstCraftSkill(recipe) <= usableSkill
        and self:CanLearnComponent(recipe, usableSkill)
end

function Context:CanLearnComponent(recipe, skill)
    local method = addon.RecipeLearningMethod(recipe, skill, self.options)
    return method == "known" or method == "starter" or method == "trainer" or method == "owned"
end

function Context:TrainerPrice(recipe)
    local observed = self.options.trainerFees and self.options.trainerFees[recipe.id]
    if observed ~= nil then return observed, "Trainer quote" end
    return (recipe.lesson and recipe.lesson.fee) or (addon.trainerPrices and addon.trainerPrices[recipe.id]), "Reference trainer fee"
end

function Context:ComponentFee(recipe, skill)
    if self.paidFees[recipe.id] or addon.RecipeLearningMethod(recipe, skill, self.options) ~= "trainer" then return 0 end
    return self:TrainerPrice(recipe) or 0
end

function Context:PayTrainer(row, recipe, skill)
    if self.paidFees[recipe.id] or addon.RecipeLearningMethod(recipe, skill, self.options) ~= "trainer" then return end
    self.paidFees[recipe.id] = true
    local fee, source = self:TrainerPrice(recipe)
    row.lessons = row.lessons or {}
    row.lessons[#row.lessons + 1] = {spell = recipe.id, name = recipe.name, fee = fee, source = source}
    if fee == nil then
        row.unknownFee = true
        row.unknownFees = (row.unknownFees or 0) + 1
    else
        row.training = (row.training or 0) + fee
        row.gross = row.gross + fee
        if fee > 0 then self.supplyCache = {} end
    end
end

-- With unit-price tiers, replacing the next batch saves progressively less.
-- A final batch with surplus has to be tested separately.
local function CheapestBatches(quantity, yield, limit, costAt)
    local first, last = 0, math.min(math.floor(quantity / yield), limit)
    while first < last do
        local mid = math.floor((first + last) / 2)
        if costAt(mid + 1) < costAt(mid) then first = mid + 1 else last = mid end
    end
    local cost = costAt(first)
    if limit ~= first then
        local lastCost = costAt(limit)
        if lastCost < cost then return limit, lastCost end
    end
    return first, cost
end

function Context:BuyOrCraft(item, quantity, recipe, reagent, count, available, spent, skill)
    local function Cost(casts)
        local finished = self:Buy(item, math.max(0, quantity - casts * recipe.yield), false,
            spent and spent[item])
        local raw = self:Buy(reagent, math.max(0, casts * count - available), false,
            spent and spent[reagent])
        return finished.cost + raw.cost + MISSING_COST * finished.missing
    end
    local limit = Ceil(quantity / recipe.yield)
    local need = math.max(0, limit * count - available)
    if need > 0 then
        local raw = self:Buy(reagent, need, false, spent and spent[reagent])
        limit = limit - Ceil(raw.missing / count)
    end
    local casts, total = CheapestBatches(quantity, recipe.yield, limit, Cost)
    if casts > 0 then
        total = total + self:ComponentFee(recipe, skill)
        local direct = Cost(0)
        if direct <= total then return 0, direct end
    end
    return casts, total
end

-- Optimize all demand for a family together. Positive batches combine three
-- Lesser, negative batches split one Greater. Zero prefers direct purchases.
function Context:EssenceMix(lesser, needL, needG, live)
    local greater = addon.greaterEssence[lesser]
    local lb, lk = self:Owned(lesser, live)
    local gb, gk = self:Owned(greater, live)
    local netL, netG = needL - lb - lk, needG - gb - gk
    local function Quote(item, net)
        return self:Buy(item, math.max(0, net), false, live and self.spent[item])
    end
    -- Require all conversion inputs to exist, including any reserved intact.
    local splits = Ceil(math.max(0, netL) / 3)
    if splits > 0 then splits = math.max(0, splits - Quote(greater, netG + splits).missing) end
    local combines = math.max(0, netG)
    if combines > 0 then
        combines = math.max(0, combines - Ceil(Quote(lesser, netL + 3 * combines).missing / 3))
    end
    local function Cost(batches)
        local l = Quote(lesser, netL + 3 * batches)
        local g = Quote(greater, netG - batches)
        return l.cost + g.cost + (l.missing + g.missing) * MISSING_COST
    end
    local first, last = -splits, combines
    while first < last do
        local mid = math.floor((first + last) / 2)
        local a, b = Cost(mid), Cost(mid + 1)
        if b < a or (b == a and mid < 0) then first = mid + 1 else last = mid end
    end
    return first, Cost(first)
end

function Context:EssenceCost(lesser, needL, needG)
    if needL == 0 and needG == 0 then return 0 end
    local prices = self.essencePrices[lesser]
    if not prices then prices = {}; self.essencePrices[lesser] = prices end
    local byGreater = prices[needL]
    if not byGreater then byGreater = {}; prices[needL] = byGreater end
    if byGreater[needG] == nil then
        local _, cost = self:EssenceMix(lesser, needL, needG, false)
        byGreater[needG] = cost
    end
    return byGreater[needG]
end

function Context:EssenceCraftCost(lesser, perL, perG, crafts)
    local volumeL, volumeG = self.volume[lesser], self.volume[addon.greaterEssence[lesser]]
    local count
    if perL > 0 and volumeL then count = Ceil(volumeL / perL) end
    if perG > 0 and volumeG then
        local fromGreater = Ceil(volumeG / perG)
        count = count and math.min(count, fromGreater) or fromGreater
    end
    count = math.max(1, count or crafts or 1)
    local l, g = count * perL, count * perG
    local reserveL, reserveG = math.max(0, (volumeL or 0) - l), math.max(0, (volumeG or 0) - g)
    local cost = self:EssenceCost(lesser, reserveL + l, reserveG + g) - self:EssenceCost(lesser, reserveL, reserveG)
    if cost < MISSING_COST * (l + g) then return cost / count end
end

function Context:Supply(item, skill, needed, pool)
    local atSkill = self.supplyCache[skill]
    if not atSkill then
        atSkill = {}
        self.supplyCache[skill] = atSkill
    end
    local cached = atSkill[item]
    if not needed and cached ~= nil then return cached or nil end
    local quantity = needed or self.volume[item] or 1
    local bags, bank = self:Owned(item)
    local toSource = needed or math.max(0, quantity - bags - bank)
    local direct
    if needed then
        local buy = self:Buy(item, needed, false, self.spent[item])
        if buy.missing < needed then direct = (buy.cost + buy.missing * MISSING_COST) / needed end
    else
        direct = self:DirectPrice(item, quantity)
    end
    local quote = direct and {cost = direct}
    if self.resolving[item] then return quote end
    self.resolving[item] = true
    for _, recipe in ipairs(addon.components[item] or {}) do
        if self:CanMake(recipe, skill) then
            local cost, materialGain
            local reagent, count = next(recipe.mats)
            if reagent and not next(recipe.mats, reagent)
                and not addon.greaterEssence[reagent] and not addon.lesserEssence[reagent]
                and (recipe.profession == 186 or not addon.components[reagent]) then
                local rawBags, rawBank = self:Owned(reagent, needed ~= nil)
                local available = rawBags + rawBank
                for _, output in ipairs(pool and pool[reagent] or {}) do available = available + output.quantity end
                local casts, combined = self:BuyOrCraft(item, toSource, recipe, reagent, count, available,
                    needed and self.spent, skill)
                if casts > 0 and combined < quantity * MISSING_COST then
                    local unit = combined / quantity
                    if not quote or unit < quote.cost then
                        local chance = recipe.profession == self.profession and Chance(recipe, skill, true, self.skillUpMultiplier) or 0
                        quote = {cost = unit, recipe = recipe, casts = casts, gain = chance * casts / quantity}
                    end
                end
            else
                cost, materialGain = self:Materials(recipe.mats, skill)
            end
            if cost then
                local fee = toSource > 0 and self:ComponentFee(recipe, skill) or 0
                local unit = (cost / recipe.yield * toSource + fee) / quantity
                if not quote or unit < quote.cost then
                    local chance = recipe.profession == self.profession and Chance(recipe, skill, true, self.skillUpMultiplier) or 0
                    quote = {cost = unit, source = "Craft", recipe = recipe,
                        gain = (chance + materialGain) * toSource / (quantity * recipe.yield)}
                end
            end
        end
    end
    self.resolving[item] = nil
    if not needed then atSkill[item] = quote or false end
    return quote
end

function Context:Materials(mats, skill, crafts)
    local cost, gain = 0, 0
    for item, quantity in pairs(mats or {}) do
        local greater, lesser = addon.greaterEssence[item], addon.lesserEssence[item]
        if greater or lesser then
            -- Mixed recipes are priced once, so both forms cannot claim the same stock.
            if greater or not mats[lesser] then
                lesser = lesser or item
                local amount = self:EssenceCraftCost(lesser, mats[lesser] or 0, mats[addon.greaterEssence[lesser]] or 0, crafts)
                if not amount then return nil end
                cost = cost + amount
            end
        else
            local quote = self:Supply(item, skill)
            if not quote then return nil end
            cost = cost + quantity * quote.cost
            gain = gain + quantity * (quote.gain or 0)
        end
    end
    return cost, gain
end

function Context:Unlock(recipe, previewSpecialty, skill)
    if self.options.known(recipe) then return 0 end
    if recipe.spec and not previewSpecialty and not self.options.hasSpec(recipe.spec) then return end
    local method = addon.RecipeLearningMethod(recipe, skill, self.options)
    if method == "owned" or method == "starter" then return 0 end
    if method == "trainer" then return self:TrainerPrice(recipe) or 0 end
    if method == "book" then return self:DirectPrice(recipe.book, 1, true) end
    if method == "quest" and self.options.level >= 50 then
        return self:Materials(recipe.unlockMats, recipe.learn)
    end
end

local AH_PROCEEDS = 0.95

local function CanAuction(options, item)
    local binding = options.outputBinding and options.outputBinding[item]
    return binding == 0 or binding == 2 or binding == 3
end

function Context:MarketPrice(item)
    local depth = self.options.depth and self.options.depth[item]
    if depth then
        local first = depth.tiers[1]
        if not first then return end
        return first.price
    end
    local saved = self.options.prices[item]
    if saved and saved.price > 0 and not saved.own then return saved.price end
end

function Context:OutputValue(item)
    if not item then return 0 end
    local cached = self.outputValues[item]
    if cached then return cached.price, cached end
    local vendor = self.options.sellPrices[item] or 0
    local outcome = self.options.includeDisenchant and self.options.disenchant and self.options.disenchant[item]
    local estimated
    if outcome then
        estimated = 0
        for material, quantity in pairs(outcome) do
            local price = self:MarketPrice(material)
            if not price then estimated = nil; break end
            estimated = estimated + price * quantity
        end
        if estimated then estimated = estimated * AH_PROCEEDS end
    end
    local value = {price = vendor, method = "vendor", vendor = vendor, disenchant = estimated}
    if estimated and estimated > vendor then value.price, value.method = estimated, "disenchant" end
    if self.options.auctionResale and CanAuction(self.options, item) then
        local quote = self.options.auctionResale[item]
        if quote then
            value.price, value.method = quote * AH_PROCEEDS, "auction"
        else
            value.noAuctionPrice = true
        end
    end
    self.outputValues[item] = value
    return value.price, value
end

function Context:CraftPrice(recipe, skill, crafts)
    local gross, gain = self:Materials(recipe.mats, skill, crafts)
    if not gross then return nil end
    if self.options.cashMode then return gross, gain end
    -- Extra failures should never earn a more favorable score.
    return math.max(0, gross - self:OutputValue(recipe.output) * recipe.yield) + gross * 0.0001, gain
end

local function NewContext(profession, options, volume)
    return setmetatable({
        profession = profession, options = options, supplyCache = {}, resolving = {},
        volume = volume or {}, demand = {}, spent = {}, ownedSpent = {}, outputValues = {}, paidFees = {},
        essencePrices = {}, essenceNeeds = {},
        -- The server's formula is unconfirmed. Estimate the perk as a relative increase.
        skillUpMultiplier = 1 + addon.WorkingOvertimePercent(options.workingOvertimeRank) / 100,
    }, Context)
end

local function Candidates(context)
    local candidates = {}
    for _, recipe in ipairs(addon.recipes[context.profession] or {}) do
        if not recipe.tool and not recipe.cooldown and recipe.gray > recipe.learn
            and not (context.options.excluded and context.options.excluded[recipe.id]) then
            local fee = context:Unlock(recipe, false, recipe.learn)
            local training = addon.RecipeTrainingSkill(recipe, context.options)
            local later = recipe.bookSkill and recipe.bookSkill > recipe.learn and recipe.bookSkill
            local trainerLater = training and training > recipe.learn and training
            if fee ~= nil or later and context:Unlock(recipe, false, later) ~= nil
                or trainerLater and context:Unlock(recipe, false, trainerLater) ~= nil then
                candidates[#candidates + 1] = {recipe = recipe, fee = fee, variable = later or trainerLater}
            end
        end
    end
    return candidates
end

local function UnlockFee(context, candidate, skill)
    if candidate.variable then return context:Unlock(candidate.recipe, false, skill) end
    return candidate.fee
end

-- A backward pass prices the choice of starting a recipe and the choice of
-- continuing it. Both advances depend on the skill before the expected craft.
local function Optimize(context, candidates, startSkill, target)
    local edges = {}
    local reached = target
    for _, candidate in ipairs(candidates) do
        local recipe = candidate.recipe
        local last = math.min(target, context.options.allowGreen and recipe.gray or recipe.green)
        local first = math.max(startSkill, recipe.learn, context:FirstCraftSkill(recipe))
        candidate.batchSkills = math.max(1, last - first)
    end
    for skill = startSkill, target - 1 do
        local choices = {}
        for _, candidate in ipairs(candidates) do
            local recipe = candidate.recipe
            local chance = context:Chance(recipe, skill)
            local fee = chance and UnlockFee(context, candidate, skill)
            if fee ~= nil then
                local price, gain = context:CraftPrice(recipe, skill, candidate.batchSkills)
                if price then choices[#choices + 1] = {candidate = candidate, fee = fee, cost = price / (chance + gain)} end
            end
        end
        if #choices == 0 then
            reached = skill
            break
        end
        edges[skill] = choices
    end

    local best = {[reached] = {cost = 0}}
    local warm = {}
    for skill = reached - 1, startSkill, -1 do
        local current, bestChoice = {}, nil
        for _, edge in ipairs(edges[skill]) do
            local candidate = edge.candidate
            local id = candidate.recipe.id
            local stop = best[skill + 1]
            local keep = warm[id]
            local continue = keep and keep.cost <= stop.cost
            local tail = continue and keep or stop
            local segment = {cost = edge.cost + tail.cost, last = continue and keep.last or skill + 1}
            current[id] = segment
            local fullCost = segment.cost + edge.fee
            if not bestChoice or fullCost < bestChoice.cost then
                bestChoice = {cost = fullCost, recipe = candidate.recipe, last = segment.last}
            end
        end
        best[skill], warm = bestChoice, current
    end

    local steps, skill = {}, startSkill
    while skill < reached do
        local choice = best[skill]
        steps[#steps + 1] = {from = skill, to = choice.last, recipe = choice.recipe}
        skill = choice.last
    end
    return steps, reached
end

local function ExpectedAttempts(context, recipe, from, to)
    local attempts = 0
    for skill = math.floor(from), to - 1 do
        local chance = context:Chance(recipe, skill)
        if not chance then return nil end
        attempts = attempts + (1 - math.max(0, from - skill)) / chance
    end
    return attempts
end

-- Spend each batch at the skill at which it is actually made, after its own
-- reagents and before the finished item. Preserve partial expected points.
local function CreditComponent(context, row, recipe, casts)
    if not row.recipe or recipe.profession ~= context.profession then return end
    local progress = row.componentSkill or row.from
    local before = progress
    while progress < row.to and casts > 0 do
        local skill = math.floor(progress)
        local chance = Chance(recipe, skill, true, context.skillUpMultiplier)
        if not chance then break end
        if chance < 1 then row.estimatedComponentGain = true end
        local needed = (skill + 1 - progress) / chance
        if casts + 0.000001 < needed then
            progress = progress + casts * chance
            break
        end
        casts, progress = casts - needed, skill + 1
    end
    if progress == before then return end
    row.componentSkill = progress
    -- A short range may end while making the reagents for its first item.
    if not row.levelingComponent and progress >= row.from + 1 and context:Chance(recipe, row.from)
        and not (context.options.excluded and context.options.excluded[recipe.id]) then
        row.levelingComponent = recipe
        row.componentEnd = math.min(math.floor(progress), context.options.allowGreen and recipe.gray or recipe.green)
    end
end

local function AddBuy(row, item, quantity, source, total, quote)
    if quantity == 0 then return end
    local key = source .. ":" .. item
    local line = row.buys[key]
    if not line then
        line = {
            id = item, quantity = 0, total = total and 0,
            source = source, detail = quote and quote.detail, limited = quote and quote.limited,
            own = quote and quote.own, estimated = quote and quote.estimated, at = quote and quote.at,
        }
        row.buys[key] = line
    end
    line.quantity = line.quantity + quantity
    if total then
        line.total = line.total + total
        line.price = line.total / line.quantity
        row.gross = row.gross + total
        if line.estimated then row.estimated = true end
    else
        row.missing = (row.missing or 0) + quantity
    end
end

local function BuyDirect(context, row, item, quantity, isBook)
    local quote = context:Buy(item, quantity, isBook, context.spent[item])
    context.spent[item] = (context.spent[item] or 0) + quote.quantity
    AddBuy(row, item, quote.quantity, "AH", quote.total, quote)
    AddBuy(row, item, quote.vendorQuantity, "Vendor", quote.cost - quote.total, quote.vendor)
    AddBuy(row, item, quote.missing, "Unpriced")
end

local function UseOwned(context, row, item, quantity)
    local bags, bank = context:Owned(item, true)
    bags = math.min(quantity, bags)
    bank = math.min(quantity - bags, bank)
    if bags + bank > 0 then
        context.ownedSpent[item] = (context.ownedSpent[item] or 0) + bags + bank
        AddBuy(row, item, bags, "Bags", 0)
        AddBuy(row, item, bank, "Bank", 0)
    end
    return quantity - bags - bank
end

local function Spend(context, row, pool, item, quantity, skill, isBook, direct)
    if not isBook and not direct then
        for _, output in ipairs(pool[item] or {}) do
            local used = math.min(quantity, output.quantity)
            if used > 0 and (output.row or output.producer) ~= row then
                row.fromEarlier = row.fromEarlier or {}
                row.fromEarlier[item] = (row.fromEarlier[item] or 0) + used
                if output.row then output.row.keep = (output.row.keep or 0) + used end
            end
            output.quantity = output.quantity - used
            quantity = quantity - used
            if quantity == 0 then return end
        end
    end
    context.demand[item] = (context.demand[item] or 0) + quantity
    quantity = UseOwned(context, row, item, quantity)
    if quantity == 0 then return end
    if not isBook and (addon.greaterEssence[item] or addon.lesserEssence[item]) then
        local needs = context.essenceNeeds[item] or {total = 0}
        context.essenceNeeds[item] = needs
        needs[#needs + 1] = {row = row, quantity = quantity}
        needs.total = needs.total + quantity
        return
    end
    if isBook or direct or context.resolving[item] then
        BuyDirect(context, row, item, quantity, isBook)
        return
    end
    local quote = context:Supply(item, skill, quantity, pool)
    local recipe = quote and quote.recipe
    local casts = recipe and (quote.casts or Ceil(quantity / recipe.yield)) or 0
    if casts == 0 then
        BuyDirect(context, row, item, quantity)
        return
    end
    local produced = casts * recipe.yield
    if produced < quantity then BuyDirect(context, row, item, quantity - produced) end
    context:PayTrainer(row, recipe, skill)
    context.resolving[item] = true
    local missing = row.missing
    for reagent, count in pairs(recipe.mats) do
        Spend(context, row, pool, reagent, count * casts, skill)
    end
    context.resolving[item] = nil
    if not row.components[recipe.id] then
        row.componentOrder = row.componentOrder or {}
        row.componentOrder[#row.componentOrder + 1] = recipe.id
    end
    row.components[recipe.id] = (row.components[recipe.id] or 0) + casts
    if row.missing == missing then CreditComponent(context, row, recipe, casts) end
    local extra = produced - quantity
    if extra > 0 then
        pool[item] = pool[item] or {}
        table.insert(pool[item], {quantity = extra, producer = row})
    end
end

-- Each side first reserves its own bag/bank stock in Spend. Allocate the
-- winning purchase mix across the selected steps, carrying surplus between rows.
local function AllocateEssences(context, needs, item, batches, input, perIn, perOut, lesser, field)
    if not needs then return end
    local direct = math.max(0, needs.total - batches * perOut)
    local spare = 0
    for _, need in ipairs(needs) do
        local row = need.row
        local buy = math.min(need.quantity, direct)
        if buy > 0 then BuyDirect(context, row, item, buy) end
        direct = direct - buy
        local short = need.quantity - buy - spare
        local count = math.max(0, Ceil(short / perOut))
        if count > 0 then
            local toBuy = UseOwned(context, row, input, count * perIn)
            if toBuy > 0 then BuyDirect(context, row, input, toBuy) end
            row[field] = row[field] or {}
            row[field][lesser] = (row[field][lesser] or 0) + count
        end
        spare = count * perOut - short
    end
end

local function SettleEssences(context)
    for lesser, greater in pairs(addon.greaterEssence) do
        local l, g = context.essenceNeeds[lesser], context.essenceNeeds[greater]
        if l or g then
            local batches = context:EssenceMix(lesser, l and l.total or 0, g and g.total or 0, true)
            AllocateEssences(context, l, lesser, math.max(0, -batches), greater, 1, 3, lesser, "splits")
            AllocateEssences(context, g, greater, math.max(0, batches), lesser, 3, 1, lesser, "combines")
        end
    end
    context.essenceNeeds = {}
end

local function SpendMaterials(context, row, pool, mats, casts, skill)
    for item, count in pairs(mats or {}) do
        Spend(context, row, pool, item, count * casts, skill)
    end
end

local function SpendUnlock(context, row, pool, recipe, trained, skill)
    if trained[recipe.id] or context.options.known(recipe) then return end
    trained[recipe.id] = true
    if context.paidFees[recipe.id] then return end
    local method = addon.RecipeLearningMethod(recipe, skill, context.options)
    row.detail = recipe.detail
    if method == "quest" then
        SpendMaterials(context, row, pool, recipe.unlockMats, 1, skill)
    elseif method == "book" then
        Spend(context, row, pool, recipe.book, 1, skill, true)
    elseif method == "owned" then
        row.detail = "Learn the plan you already own."
    elseif method == "trainer" then
        context:PayTrainer(row, recipe, skill)
    end
end

function addon.GetRecipeRequirements(recipe, requirements)
    requirements = requirements or {}
    if recipe then
        local station, tool = recipe.station, recipe.requiredTool
        if station then requirements[station.name] = station end
        if tool then requirements[tool.name] = tool end
    end
    return requirements
end

local function AddEntry(output, row)
    row.requirements = addon.GetRecipeRequirements(row.recipe)
    for id in pairs(row.components) do
        addon.GetRecipeRequirements(addon.recipeByID[id], row.requirements)
    end
    for key, line in pairs(row.buys) do
        local total = output.shopping[key]
        if not total then
            total = {}
            for field, value in pairs(line) do total[field] = value end
            total.quantity = 0
            total.total = line.total and 0
            output.shopping[key] = total
        end
        total.quantity = total.quantity + line.quantity
        if line.total then
            total.total = total.total + line.total
            total.price = total.total / total.quantity
        end
        if line.estimated then output.estimated = true end
        if line.at and (not output.depthAt or line.at < output.depthAt) then output.depthAt = line.at end
    end
    for lesser, count in pairs(row.splits or {}) do
        output.splits[lesser] = (output.splits[lesser] or 0) + count
    end
    for lesser, count in pairs(row.combines or {}) do
        output.combines[lesser] = (output.combines[lesser] or 0) + count
    end
    output.gross = output.gross + row.gross
    output.missing = output.missing + (row.missing or 0)
    output.unknownFees = output.unknownFees + (row.unknownFees or 0)
end

local function NewStep(from, to)
    return {from = from, to = to, gross = 0, returned = 0, buys = {}, components = {}}
end

local function CopyCounts(counts)
    local copy = {}
    for key, count in pairs(counts) do copy[key] = count end
    return copy
end

-- Price trial batches against the same remaining inventory and auction lots.
-- The trial must not reserve materials, charge lessons or mark earlier output
-- as kept in the real shopping list.
local function PreviewBatch(context, pool, trained, recipe, from, to, crafts)
    local preview = NewContext(context.profession, context.options, context.volume)
    preview.ownedSpent = CopyCounts(context.ownedSpent)
    preview.spent = CopyCounts(context.spent)
    preview.paidFees = CopyCounts(context.paidFees)
    local stock = {}
    for item, entries in pairs(pool) do
        local quantity = 0
        for _, entry in ipairs(entries) do quantity = quantity + entry.quantity end
        if quantity > 0 then stock[item] = {{quantity = quantity}} end
    end
    local row = NewStep(from, to)
    row.recipe = recipe
    SpendUnlock(preview, row, stock, recipe, CopyCounts(trained), from)
    SpendMaterials(preview, row, stock, recipe.mats, crafts, from)
    return row
end

local function HasComponents(mats)
    for item in pairs(mats or {}) do
        if addon.components[item] then return true end
    end
end

local function NextMaterialUnlock(context, mats, skill, limit, visiting)
    for item in pairs(mats) do
        if addon.components[item] and not visiting[item] then
            visiting[item] = true
            for _, part in ipairs(addon.components[item]) do
                if part.profession == context.profession and context:CanMake(part, limit - 1) then
                    local unlock = math.max(part.learn, context:FirstCraftSkill(part))
                    if unlock > skill then
                        limit = math.min(limit, unlock)
                    else
                        limit = NextMaterialUnlock(context, part.mats, skill, limit, visiting)
                    end
                end
            end
            visiting[item] = nil
        end
    end
    return limit
end

local function SizeStep(context, pool, trained, recipe, from, to)
    local upper = Ceil(ExpectedAttempts(context, recipe, from, to))
    if not HasComponents(recipe.mats) and not HasComponents(recipe.unlockMats) then return recipe, to, upper end
    local function Probe(crafts)
        local row = PreviewBatch(context, pool, trained, recipe, from, to, crafts)
        return row, Ceil(ExpectedAttempts(context, recipe, row.componentSkill or from, to))
    end
    local winner, needed = Probe(upper)
    if needed == upper then return recipe, to, upper end
    local low = 1
    -- For example, enough linen bolts to reach 50 leave the same number of
    -- bags to make regardless of how many more gray bolts the batch needs.
    local test = math.max(1, needed)
    while low < upper do
        local trial, remaining = Probe(test)
        if test >= remaining then
            upper, winner = test, trial
        else
            low = test + 1
        end
        test = math.floor((low + upper) / 2)
    end
    if winner.componentSkill == to and winner.levelingComponent then
        local component, last = winner.levelingComponent, winner.componentEnd
        -- Stop at the target even if finishing the parent would take more
        -- materials. Its component may itself have trainable ingredients.
        return SizeStep(context, pool, trained, component, from, last)
    end
    return recipe, to, upper
end

function addon.GetRouteRequirements(plan, from, to)
    local requirements = {}
    for _, step in ipairs(plan.steps) do
        if not from or not to or step.from < to and (step.to > from or step.preparation and step.from >= from) then
            for name, requirement in pairs(step.requirements) do requirements[name] = requirement end
        end
    end
    return requirements
end

local function SpecialtyRange(context, recipe, startSkill, target)
    if not recipe.spec or not recipe.output or recipe.cooldown or recipe.tool or target < 250
        or (recipe.source == "unknown" and not context.options.known(recipe))
        or (context.options.excluded and context.options.excluded[recipe.id]) then return end
    local first = math.max(250, startSkill, recipe.learn, context:FirstCraftSkill(recipe))
    local last = math.min(target, recipe.gray, context.options.allowGreen and target or recipe.green)
    if first < last then return first, last end
end

local function RankTools(context, startSkill, target, cap)
    local options, tools = context.options, {}
    local function AddTool(recipe)
        if not recipe or recipe.learn >= target or options.hasItem(recipe.output) then return end
        local at = math.max(startSkill, recipe.learn)
        tools[at] = tools[at] or {}
        table.insert(tools[at], {recipe = recipe, name = recipe.name,
            detail = "Profession tool · make once."})
    end
    if context.profession == 333 then
        local rodIDs = {7421, 7795, 13628, 13702}
        local highest = 0
        for index, id in ipairs(rodIDs) do
            if options.hasItem(addon.enchantTools[id]) then highest = index end
        end
        if options.hasItem(16207) then highest = #rodIDs end
        for index = highest + 1, #rodIDs do
            AddTool(addon.recipeByID[rodIDs[index]])
        end
    elseif context.profession == 202 then
        AddTool(addon.recipeByID[7430])
        AddTool(addon.recipeByID[12590])
    end
    if context.profession == 164 and not options.hasItem(5956) then
        tools[startSkill] = {{name = "Blacksmith Hammer", book = 5956, detail = "Blacksmithing tool."}}
    end
    for at, step in pairs(addon.GetRankSteps(context.profession, startSkill, target, cap, options.faction)) do
        tools[at] = tools[at] or {}
        table.insert(tools[at], 1, step)
    end
    return tools
end

local function AddPrep(context, output, pool, trained, skill, prep, fallback, limit)
    local row = NewStep(skill, skill)
    row.name, row.detail, row.preparation = prep.name, prep.detail, true
    row.trainingRank, row.toolRecipe = prep.cap, prep.recipe
    if prep.recipe then
        SpendUnlock(context, row, pool, prep.recipe, trained, skill)
        row.detail = prep.detail
        for item, count in pairs(prep.recipe.mats) do
            -- The first rod is needed to make Motes.
            Spend(context, row, pool, item, count, skill, false, prep.recipe.id == 7421 and item == 247786)
        end
        if skill < limit and not row.missing and context:Chance(prep.recipe, skill) == 1
            and context:Materials(prep.recipe.mats, skill, 1) then
            row.to, row.coveredRecipe = skill + 1, fallback
            row.detail = "Profession tool · make once. Its skill point counts toward this range."
        end
    elseif prep.book then
        if not context.options.hasItem(prep.book) then
            Spend(context, row, pool, prep.book, 1, skill, true)
        end
    elseif prep.mats then
        SpendMaterials(context, row, pool, prep.mats, 1, skill)
    elseif prep.fee then
        row.gross, row.training = prep.fee, prep.fee
    end
    output.steps[#output.steps + 1] = row
    return row.to
end

function addon.RoutePriceTargets(profession, startSkill, target, options)
    local context = NewContext(profession, options)
    local targets, visited = {}, {}
    local function Visit(item, skill, book)
        targets[item] = true
        local partner = addon.greaterEssence[item] or addon.lesserEssence[item]
        if partner then targets[partner] = true end
        if book or visited[item] and visited[item] >= skill then return end
        visited[item] = skill
        for _, recipe in ipairs(addon.components[item] or {}) do
            if context:CanMake(recipe, skill) then
                for reagent in pairs(recipe.mats) do Visit(reagent, skill) end
            end
        end
    end
    local function VisitRecipe(recipe, skill, first)
        for item in pairs(recipe.mats) do Visit(item, skill) end
        if options.known(recipe) then return end
        local method = addon.RecipeLearningMethod(recipe, first or skill, options)
        if method == "quest" then
            for item in pairs(recipe.unlockMats) do Visit(item, skill) end
        elseif method == "book" or not method and recipe.bookSkill and skill >= recipe.bookSkill
            and addon.RecipeLearningMethod(recipe, recipe.bookSkill, options) == "book" then
            Visit(recipe.book, skill, true)
        end
    end
    for _, recipe in ipairs(addon.recipes[profession] or {}) do
        local last = math.min(target - 1, recipe.gray - 1,
            options.allowGreen and target - 1 or recipe.green - 1)
        if last >= math.max(startSkill, recipe.learn, context:FirstCraftSkill(recipe)) and not recipe.tool and not recipe.cooldown
            and not (options.excluded and options.excluded[recipe.id])
            and (not recipe.spec or options.known(recipe) or options.hasSpec(recipe.spec))
            and (options.known(recipe) or recipe.unlockMats and options.level >= 50
                or not recipe.unlockMats and (recipe.book or addon.RecipeTrainingSkill(recipe, options) or recipe.source == "starter")) then
            VisitRecipe(recipe, last, math.max(startSkill, recipe.learn, context:FirstCraftSkill(recipe)))
            for material in pairs(options.disenchant and options.disenchant[recipe.output] or {}) do
                Visit(material, last)
            end
        end
        local specialty = SpecialtyRange(context, recipe, startSkill, target)
        if specialty and options.prices[recipe.output] then
            Visit(recipe.output, specialty, true)
            VisitRecipe(recipe, specialty)
        end
    end
    for skill, steps in pairs(RankTools(context, startSkill, target, options.cap)) do
        for _, step in ipairs(steps) do
            if step.recipe then
                VisitRecipe(step.recipe, skill)
            elseif step.book and not options.hasItem(step.book) then
                Visit(step.book, skill, true)
            elseif step.mats then
                for item in pairs(step.mats) do Visit(item, skill) end
            end
        end
    end
    return targets
end

local function AddCraftStep(context, output, pool, trained, recipe, skill, limit)
    limit = NextMaterialUnlock(context, recipe.mats, skill, limit, {})
    local chosen, last, crafts = SizeStep(context, pool, trained, recipe, skill, limit)
    local row = NewStep(skill, last)
    row.recipe, row.name, row.crafts = chosen, chosen.name, crafts
    row.chance = context:Chance(chosen, last - 1)
    SpendUnlock(context, row, pool, chosen, trained, skill)
    SpendMaterials(context, row, pool, chosen.mats, crafts, skill)
    if chosen.output then
        local bucket = pool[chosen.output] or {}
        pool[chosen.output] = bucket
        bucket[#bucket + 1] = {quantity = crafts * chosen.yield, row = row}
    end
    output.steps[#output.steps + 1] = row
    return last
end

local function Present(context, ranges, startSkill, reached, target, cap, toolSteps)
    local output = {
        steps = {}, shopping = {}, splits = {}, combines = {}, gross = 0, vendor = 0, disenchant = 0, auction = 0, unknownFees = 0, missing = 0,
        start = startSkill, reached = reached, target = target,
    }
    toolSteps = toolSteps or RankTools(context, startSkill, reached, cap)
    local pool, trained = {}, {}
    for _, range in ipairs(ranges) do
        local skill = range.from
        while skill < range.to do
            local beforePrep = skill
            for _, prep in ipairs(toolSteps[skill] or {}) do
                skill = AddPrep(context, output, pool, trained, skill, prep, range.recipe, range.to)
            end
            if skill == beforePrep then
                local limit = range.to
                for at in pairs(toolSteps) do
                    if at > skill and at < limit then limit = at end
                end
                skill = AddCraftStep(context, output, pool, trained, range.recipe, skill, limit)
            end
        end
    end
    SettleEssences(context)
    for _, row in ipairs(output.steps) do AddEntry(output, row) end
    for item, entries in pairs(pool) do
        for _, entry in ipairs(entries) do
            if entry.row then
                local row, quantity = entry.row, entry.quantity
                local price, value = context:OutputValue(item)
                row.returned = quantity * price
                row.sellQuantity = quantity
                row.vendorValue = quantity * value.vendor
                row.disenchantValue = value.disenchant and quantity * value.disenchant
                row.recover = value.method
                row.noAuctionPrice = quantity > 0 and value.noAuctionPrice
                output[row.recover] = output[row.recover] + row.returned
            end
        end
    end
    output.net = output.gross - output.vendor - output.disenchant - output.auction
    output.unpriced = output.missing > 0
    return output
end

local function EstimatedSegment(context, candidate, from, to)
    local cost = UnlockFee(context, candidate, from)
    if cost == nil then return end
    for skill = from, to - 1 do
        local chance = context:Chance(candidate.recipe, skill)
        if not chance then return nil end
        local price, gain = context:CraftPrice(candidate.recipe, skill, to - from)
        if not price then return nil end
        cost = cost + price / (chance + gain)
    end
    return cost
end

local function RouteCost(plan, cashMode)
    if cashMode then return plan.gross end
    local cost = plan.gross * 0.0001
    for _, row in ipairs(plan.steps) do cost = cost + math.max(0, row.gross - row.returned) end
    return cost
end

local function BetterRoute(candidate, best, cashMode)
    if not best then return true end
    if candidate.reached ~= best.reached then return candidate.reached > best.reached end
    if candidate.missing ~= best.missing then return candidate.missing < best.missing end
    return RouteCost(candidate, cashMode) < RouteCost(best, cashMode)
end

local function SwapRange(ranges, recipe, first, last)
    local swapped = {}
    local function Append(from, to, item)
        if from >= to then return end
        local previous = swapped[#swapped]
        if previous and previous.recipe == item then
            previous.to = to
        else
            swapped[#swapped + 1] = {from = from, to = to, recipe = item}
        end
    end
    for _, range in ipairs(ranges) do
        if range.from < last and range.to > first then
            Append(range.from, math.max(range.from, first), range.recipe)
            Append(math.max(range.from, first), math.min(range.to, last), recipe)
            Append(math.min(range.to, last), range.to, range.recipe)
        else
            Append(range.from, range.to, range.recipe)
        end
    end
    return swapped
end

local function TrySplittingRoute(profession, options, best, ranges, volume)
    if not options.stock and (not options.depth or not next(options.depth)) then return best, ranges, volume end
    local budget = 64
    for _ = 1, 2 do
        local estimate = NewContext(profession, options)
        local candidates = Candidates(estimate)
        local nextPlan, nextRanges, nextVolume = best, ranges, volume
        for _, range in ipairs(ranges) do
            if budget <= 0 then break end
            local choices = {}
            for _, candidate in ipairs(candidates) do
                local recipe = candidate.recipe
                local first = math.max(range.from, recipe.learn, estimate:FirstCraftSkill(recipe))
                local last = math.min(range.to, recipe.gray, options.allowGreen and range.to or recipe.green)
                if first < last and recipe ~= range.recipe then
                    local score = EstimatedSegment(estimate, candidate, first, first + 1)
                    if score then choices[#choices + 1] = {recipe = recipe, first = first, last = last, score = score} end
                end
            end
            table.sort(choices, function(a, b)
                if a.score == b.score then return a.recipe.id < b.recipe.id end
                return a.score < b.score
            end)
            for index = 1, math.min(#choices, 2) do
                local choice = choices[index]
                local tested = {}
                local function Test(count)
                    if tested[count] then return tested[count] end
                    budget = budget - 1
                    local adjusted = SwapRange(ranges, choice.recipe, choice.first, choice.first + count)
                    local context = NewContext(profession, options, volume)
                    local trial = Present(context, adjusted, best.start, best.reached, best.target, options.cap)
                    tested[count] = trial
                    if BetterRoute(trial, nextPlan, options.cashMode) then
                        nextPlan, nextRanges, nextVolume = trial, adjusted, context.demand
                    end
                    return trial
                end
                local first, last = 1, choice.last - choice.first
                if budget < 2 then break end
                Test(first)
                Test(last)
                -- Also test a partial run where an alternative consumes
                -- only its cheapest tiers or fills a shortfall in the route.
                while first < last and budget >= 2 do
                    local mid = math.floor((first + last) / 2)
                    local lower, higher = Test(mid), Test(mid + 1)
                    if BetterRoute(higher, lower, options.cashMode) then first = mid + 1 else last = mid end
                end
            end
        end
        if nextPlan == best or budget <= 0 then return nextPlan, nextRanges, nextVolume end
        best, ranges, volume = nextPlan, nextRanges, nextVolume
    end
    return best, ranges, volume
end

local function FindRoute(profession, startSkill, target, options)
    local volume, seen = {}, {}
    local best, bestRanges, bestContext
    -- Reprice candidate recipes at route-sized demand. Compare actual
    -- shopping totals, since costs for these routes are not additive per skill.
    for _ = 1, 5 do
        local context = NewContext(profession, options, volume)
        local ranges, reached = Optimize(context, Candidates(context), startSkill, target)
        local parts = {}
        for _, range in ipairs(ranges) do parts[#parts + 1] = range.recipe.id .. ":" .. range.to end
        local key = table.concat(parts, ",")
        if seen[key] then break end
        seen[key] = true
        local result = Present(context, ranges, startSkill, reached, target, options.cap)
        if BetterRoute(result, best, options.cashMode) then
            best, bestRanges, bestContext = result, ranges, context
        end
        volume = context.demand
    end
    return TrySplittingRoute(profession, options, best, bestRanges, bestContext.demand)
end

local function SpecialtyOffers(context, startSkill, target)
    local offers, options = {}, context.options
    for _, recipe in ipairs(addon.recipes[context.profession] or {}) do
        local from, to = SpecialtyRange(context, recipe, startSkill, target)
        if from then
            local price
            if CanAuction(options, recipe.output) then
                if options.auctionResale then price = options.auctionResale[recipe.output]
                else price = context:MarketPrice(recipe.output) end
            end
            local proceeds = price and price * recipe.yield * AH_PROCEEDS
            local _, value = context:OutputValue(recipe.output)
            if proceeds and proceeds > math.max(value.vendor, value.disenchant or 0) * recipe.yield
                and context:Unlock(recipe, true, from) ~= nil then
                local preview = NewStep(from, to)
                local purchase = NewContext(context.profession, options)
                local pool = {}
                SpendUnlock(purchase, preview, pool, recipe, {}, from)
                SettleEssences(purchase)
                local unlock = preview.gross
                SpendMaterials(purchase, preview, pool, recipe.mats, 1, from)
                SettleEssences(purchase)
                if not preview.missing then
                    local market = options.prices[recipe.output]
                    offers[#offers + 1] = {
                        recipe = recipe, from = from, to = to,
                        available = options.known(recipe) or options.hasSpec(recipe.spec),
                        specialty = addon.specializations[recipe.spec] or "Required specialization",
                        listed = market and market.quantity, cash = preview.gross,
                        proceeds = proceeds, unlock = unlock, unknownFee = preview.unknownFee,
                        estimated = preview.estimated, net = proceeds - preview.gross,
                    }
                end
            end
        end
    end
    table.sort(offers, function(a, b)
        if (not not a.available) ~= (not not b.available) then return a.available and true or false end
        if a.net ~= b.net then return a.net > b.net end
        return a.recipe.id < b.recipe.id
    end)
    return offers
end

function addon.PlanRoute(profession, startSkill, target, options, replacement)
    local result, ranges, volume
    if replacement then
        ranges = replacement.ranges
        local context = NewContext(profession, options, replacement.volume)
        result = Present(context, ranges, startSkill, replacement.reached, target, options.cap)
        volume = context.demand
    else
        result, ranges, volume = FindRoute(profession, startSkill, target, options)
    end
    result.volume = volume
    local context = NewContext(profession, options, volume)
    local candidates = Candidates(context)
    local byID, alreadyInRoute = {}, {}
    for _, candidate in ipairs(candidates) do byID[candidate.recipe.id] = candidate end
    for _, range in ipairs(ranges) do alreadyInRoute[range.recipe.id] = true end
    for _, row in ipairs(result.steps) do
        if row.recipe then
            local choices = {}
            local baseline = byID[row.recipe.id] and EstimatedSegment(context, byID[row.recipe.id], row.from, row.to)
                or row.gross
            for _, candidate in ipairs(candidates) do
                if candidate.recipe ~= row.recipe then
                    local estimate = EstimatedSegment(context, candidate, row.from, row.to)
                    if estimate and alreadyInRoute[candidate.recipe.id] then estimate = estimate - UnlockFee(context, candidate, row.from) end
                    if estimate and estimate <= baseline + math.max(500, baseline * 0.25) then
                        choices[#choices + 1] = {
                            recipe = candidate.recipe,
                            estimate = estimate,
                        }
                    end
                end
            end
            table.sort(choices, function(a, b) return a.estimate < b.estimate end)
            for index = #choices, 4, -1 do choices[index] = nil end
            for index = #choices, 1, -1 do
                local choice = choices[index]
                local recipe = choice.recipe
                local previewContext = NewContext(profession, options, volume)
                local preview = Present(previewContext, {{from = row.from, to = row.to, recipe = recipe}},
                    row.from, row.to, row.to, options.cap, {})
                choice.crafts = 0
                for _, step in ipairs(preview.steps) do
                    if step.recipe == recipe then choice.crafts = choice.crafts + step.crafts end
                end
                choice.cash = preview.gross
                choice.balance = -preview.net
                local actual = options.cashMode and choice.cash or math.max(0, -choice.balance)
                local current = options.cashMode and row.gross or math.max(0, row.gross - row.returned)
                if choice.crafts == 0 or preview.unpriced or actual > current + math.max(500, current * 0.25) then
                    table.remove(choices, index)
                end
            end
            row.alternatives = choices
        end
    end
    -- Link additional component crafts to the last leveling step for that
    -- recipe. They are performed and paid for at the later consuming step.
    local previousCraft = {}
    for _, step in ipairs(result.steps) do
        for id, crafts in pairs(step.components) do
            local producer = previousCraft[id]
            if producer then producer.laterCrafts = (producer.laterCrafts or 0) + crafts end
        end
        if step.recipe then previousCraft[step.recipe.id] = step end
    end
    result.specialties = SpecialtyOffers(context, startSkill, target)
    return result
end

local function ReplaceInterval(profession, plan, recipe, from, to, options)
    local ranges = {}
    for _, row in ipairs(plan.steps) do
        local source = row.recipe or row.coveredRecipe
        if source then
            ranges[#ranges + 1] = {from = row.from, to = row.to, recipe = source}
        end
    end
    if recipe then ranges = SwapRange(ranges, recipe, from, to) end
    local result = addon.PlanRoute(profession, plan.start, plan.target, options,
        {ranges = ranges, reached = plan.reached, volume = plan.volume})
    result.customized = true
    return result
end

function addon.RepriceRoute(profession, plan, options)
    if plan.customized then return ReplaceInterval(profession, plan, nil, nil, nil, options) end
    return addon.PlanRoute(profession, plan.start, plan.target, options)
end

function addon.ReplaceStep(profession, plan, selected, recipe, options)
    return ReplaceInterval(profession, plan, recipe, selected.from, selected.to, options)
end

function addon.ApplySpecialty(profession, plan, offer, options)
    local to = math.min(offer.to, plan.reached)
    if not offer.available or offer.from >= to then return plan end
    return ReplaceInterval(profession, plan, offer.recipe, offer.from, to, options)
end

function addon.PlanPurchases(profession, plan, from, to, options, selectedStep, currentSkill)
    if not from or not to or from % 1 ~= 0 or to % 1 ~= 0
        or from < plan.start or to > plan.reached or from >= to then
        return nil, ("Choose a range inside %d–%d."):format(plan.start, plan.reached)
    end
    if currentSkill and options.skill and currentSkill > options.skill and plan.start >= options.skill then
        from = math.max(from, currentSkill)
        if from >= to then return nil, "You have already reached this skill range." end
    end
    local ranges = {}
    for _, step in ipairs(plan.steps) do
        local first, last = math.max(from, step.from), math.min(to, step.to)
        local source = step.recipe or step.coveredRecipe
        if source and first < last and (not selectedStep or step == selectedStep) then
            ranges[#ranges + 1] = {from = first, to = last, recipe = source}
        end
    end
    if #ranges == 0 then return nil, "No recipe in this selection." end
    local context = NewContext(profession, options)
    -- A recipe shops its own ingredients. A range includes preparations at
    -- their original route skill, never moved forward to the selection start.
    local tools = selectedStep and {} or RankTools(context, plan.start, plan.reached, options.cap)
    local preview = Present(context, ranges, from, to, to, options.cap, tools)
    return preview.shopping, nil, addon.GetRouteRequirements(preview), from
end
