local addonName, addon = ...
local sellPrices
local events = CreateFrame("Frame")
local auctionButton
local WORKING_OVERTIME_NODE = 110290
local legacyConfig, appliedOvertimeRank, overtimeRefreshQueued
local auctionatorSnapshot
local outputLoad
local OUTPUT_WAIT = 0.20
local OUTPUT_TIMEOUT = 6

local function MarketKey()
    local realm = GetNormalizedRealmName()
    local faction = UnitFactionGroup("player")
    return (realm or GetRealmName() or "unknown") .. ":" .. (faction or "unknown")
end

local function InitMarket()
    TradeSkillCompassDB = TradeSkillCompassDB or {}
    TradeSkillCompassDB.markets = TradeSkillCompassDB.markets or {}
    TradeSkillCompassCharacterDB = TradeSkillCompassCharacterDB or {}
    TradeSkillCompassCharacterDB.trainerSkills = TradeSkillCompassCharacterDB.trainerSkills or {}
    TradeSkillCompassCharacterDB.known = TradeSkillCompassCharacterDB.known or {}
    TradeSkillCompassCharacterDB.trainerFees = TradeSkillCompassCharacterDB.trainerFees or {}
    TradeSkillCompassCharacterDB.rankNotices = TradeSkillCompassCharacterDB.rankNotices or {}
    local key = MarketKey()
    TradeSkillCompassDB.markets[key] = TradeSkillCompassDB.markets[key] or {merchants = {}}
    addon.market = TradeSkillCompassDB.markets[key]
    addon.UpgradeSavedItemTiers(addon.market.snapshot)
    local build = select(2, GetBuildInfo())
    local prices = TradeSkillCompassDB.vendorValues
    if not prices or prices.build ~= build then
        prices = {build = build, items = {}}
        TradeSkillCompassDB.vendorValues = prices
    end
    sellPrices = prices.items
end

local function AuctionatorPriceAPI()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    return api and api.GetAuctionPriceByItemID
end

function addon.HasAuctionatorPriceAPI()
    return type(AuctionatorPriceAPI()) == "function"
end

-- Auctionator's price API retains older quotes for items absent from a scan.
-- Keep the completed scan's tradable listings so those old quotes cannot leak in.
local function RegisterAuctionatorScans()
    if not addon.HasAuctionatorPriceAPI() or not Auctionator.EventBus then return end
    local events = {}
    for _, module in ipairs({"FullScan", "IncrementalScan"}) do
        local scan = Auctionator[module]
        if scan and scan.Events and scan.Events.ScanComplete then
            events[#events + 1] = scan.Events.ScanComplete
        end
    end
    if #events == 0 then return end
    Auctionator.EventBus:Register({ReceiveEvent = function(_, _, rows)
        if type(rows) ~= "table" then return end
        local prices, recognized = {}, #rows == 0
        for _, row in ipairs(rows) do
            local item, price
            if row.itemKey then
                recognized = true
                item = row.itemKey.itemID
                if (row.totalQuantity or 0) > 0 then price = row.minPrice end
            elseif row.replicateInfo then
                recognized = true
                local info = row.replicateInfo
                item = info[17]
                if (info[3] or 0) > 0 and info[10] then price = info[10] / info[3] end
            end
            if addon.trackedItems[item] and price and price > 0 and (not prices[item] or price < prices[item]) then
                prices[item] = price
            end
        end
        addon.market.auctionatorResale = recognized and {at = time(), prices = prices} or nil
        if addon.OnResaleScan then addon.OnResaleScan() end
    end}, events)
end

function addon.UsingAuctionatorPrices()
    return TradeSkillCompassCharacterDB.priceSource == "auctionator" and addon.HasAuctionatorPriceAPI()
end

function addon.GetPriceSnapshot()
    if addon.UsingAuctionatorPrices() then return auctionatorSnapshot end
    return addon.market.snapshot
end

function addon.RefreshPriceSnapshot()
    if not addon.UsingAuctionatorPrices() then return addon.market.snapshot end
    local readPrice = AuctionatorPriceAPI()
    local previous = auctionatorSnapshot
    local prices, depth, count, changed = {}, {}, 0, not previous
    for item in pairs(addon.auctionItems) do
        local price = readPrice(addonName, item)
        if type(price) == "number" and price > 0 then
            local old = previous and previous.prices[item]
            prices[item] = {price = price}
            count = count + 1
            if old and old.price == price then
                depth[item] = previous.depth[item]
            else
                changed = true
            end
        end
    end
    if not changed and previous.count == count then return previous end
    auctionatorSnapshot = count > 0 and {prices = prices, count = count, depth = depth, source = "Auctionator"} or nil
    return auctionatorSnapshot
end

function addon.MarkAuctionHouseStockChanged(item)
    local function Invalidate(snapshot)
        local entry = snapshot and snapshot.depth and snapshot.depth[item]
        if entry then entry.stale = true end
    end
    Invalidate(addon.market.snapshot)
    Invalidate(auctionatorSnapshot)
end

function addon.RefreshInventory(options)
    local stock = {}
    local count = C_Item.GetItemCount or GetItemCount
    local inBags
    if C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo then
        inBags = {}
        for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
            for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
                local row = C_Container.GetContainerItemInfo(bag, slot)
                if row and row.itemID and row.stackCount then
                    inBags[row.itemID] = (inBags[row.itemID] or 0) + row.stackCount
                end
            end
        end
    end
    options.stock = function(item)
        local saved = stock[item]
        if not saved then
            local carried = count and count(item, false, false, false, false) or 0
            local total = count and count(item, true, false, true, false) or carried
            local bags = inBags and (inBags[item] or 0) or carried
            saved = {bags, math.max(0, total - carried)}
            stock[item] = saved
        end
        return unpack(saved)
    end
    options.hasItem = function(item)
        local bags, bank = options.stock(item)
        return bags + bank > 0
    end
end

local function IsKnownSpell(id)
    return id > 0 and ((IsPlayerSpell and IsPlayerSpell(id))
        or (IsSpellKnown and IsSpellKnown(id)))
end

function addon.GetWorkingOvertimeRank()
    if not C_Traits or not C_Traits.GetConfigIDByTreeID or not C_Traits.GetNodeInfo then return end
    local constants = Constants and Constants.LegacyConsts
    local tree = constants and constants.LEGACY_TREE_PROFESSIONS_ID or 1187
    local config = C_Traits.GetConfigIDByTreeID(tree)
    if not config or config == 0 then return 0 end
    if config ~= legacyConfig then
        legacyConfig, appliedOvertimeRank = config, nil
    end
    local node = C_Traits.GetNodeInfo(config, WORKING_OVERTIME_NODE)
    if not node then return end

    local purchases, refunds
    if C_Traits.GetStagedChanges then purchases, refunds = C_Traits.GetStagedChanges(config) end
    if (purchases and tContains(purchases, WORKING_OVERTIME_NODE))
        or (refunds and tContains(refunds, WORKING_OVERTIME_NODE)) then
        if node.entryIDsWithCommittedRanks and not next(node.entryIDsWithCommittedRanks) then return 0, true end
        return appliedOvertimeRank, true
    end

    local rank = node.activeRank or node.currentRank
    if type(rank) ~= "number" then return end
    appliedOvertimeRank = math.min(5, math.max(0, math.floor(rank)))
    return appliedOvertimeRank
end

local function RefreshWorkingOvertime()
    if overtimeRefreshQueued then return end
    overtimeRefreshQueued = true
    C_Timer.After(0, function()
        overtimeRefreshQueued = false
        addon.OnWorkingOvertimeChanged(addon.GetWorkingOvertimeRank())
    end)
end

function addon.GetSkill(id)
    if GetProfessions and GetProfessionInfo then
        local indexes = {GetProfessions()}
        for slot = 1, 6 do
            if indexes[slot] then
                local _, _, skill, cap, _, _, skillLine = GetProfessionInfo(indexes[slot])
                if skillLine == id then return skill or 0, cap end
            end
        end
    end
    local trade = C_TradeSkillUI
    if trade and trade.GetProfessionInfoBySkillLineID then
        local row = trade.GetProfessionInfoBySkillLineID(id)
        if row and row.skillLevel and row.skillLevel > 0 then
            return row.skillLevel, row.maxSkillLevel
        end
    end
    if GetNumSkillLines and GetSkillLineInfo and addon.professionSpells[id] then
        local spell = addon.professionSpells[id]
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell)
            or GetSpellInfo and GetSpellInfo(spell)
        for index = 1, GetNumSkillLines() do
            local label, header, _, skill, _, _, cap = GetSkillLineInfo(index)
            if name and label == name and not header then return skill or 0, cap end
        end
    end
    return 0
end

local trainingRefreshQueued
local function QueueTrainingCheck()
    if trainingRefreshQueued then return end
    trainingRefreshQueued = true
    C_Timer.After(0.2, function()
        trainingRefreshQueued = false
        local notices = TradeSkillCompassCharacterDB.rankNotices
        local faction, level = UnitFactionGroup("player"), UnitLevel("player")
        if not faction or not level or level < 1 then return end
        local origin = addon.TrainerOrigin and addon.TrainerOrigin()
        for _, profession in ipairs(addon.professions) do
            local id = profession[1]
            local skill, cap = addon.GetSkill(id)
            if skill > 0 and (cap == 75 or cap == 150 or cap == 225) then
                local rank = addon.GetTrainingRank(id, cap / 75 + 1, faction, origin)
                local status = addon.TrainingStatus(rank, skill, cap, level)
                if status then
                    local key = cap .. ":" .. status
                    if notices[id] ~= key then
                        local lead = status == "available" and "Training available" or "Skill cap reached"
                        local hint = status == "level" and ("Reach level %d. "):format(rank.level) or ""
                        UIErrorsFrame:AddMessage(("%s · %s (%d/%d)\n%s%s"):format(
                            lead, rank.name, skill, cap, hint, rank.destination), 1, 0.82, 0.35)
                        notices[id] = key
                    end
                else
                    notices[id] = nil
                end
            end
        end
        addon.OnTrainingUpdated()
    end)
end

local function SaveKnownRecipes()
    local trade = C_TradeSkillUI
    if not trade or not trade.GetBaseProfessionInfo or not trade.GetAllRecipeIDs or not trade.GetRecipeInfo
        or (trade.IsTradeSkillLinked and trade.IsTradeSkillLinked())
        or (trade.IsTradeSkillGuild and trade.IsTradeSkillGuild())
        or (trade.IsNPCCrafting and trade.IsNPCCrafting()) then
        return
    end
    local profession = trade.GetBaseProfessionInfo()
    if not profession or not addon.recipes[profession.professionID] then return end
    local ids = trade.GetAllRecipeIDs()
    if not ids or #ids == 0 then return end
    local known = {}
    for _, id in ipairs(ids) do
        local row = trade.GetRecipeInfo(id)
        if row and row.learned then known[id] = true end
    end
    if next(known) then TradeSkillCompassCharacterDB.known[profession.professionID] = known end
end

local function CaptureTrainer()
    if not GetNumTrainerServices or not GetTrainerServiceItemLink then return end
    local services = {}
    for index = 1, GetNumTrainerServices() do
        local link = GetTrainerServiceItemLink(index)
        local id = link and tonumber(link:match("spell:(%d+)") or link:match("enchant:(%d+)"))
        if id then
            services[id] = true
            if addon.recipeByID[id] and GetTrainerServiceSkillReq then
                local _, rank = GetTrainerServiceSkillReq(index)
                if type(rank) == "number" and rank > 0 then
                    TradeSkillCompassCharacterDB.trainerSkills[id] = rank
                end
            end
            local price = GetTrainerServiceCost and GetTrainerServiceCost(index)
            if price and price > 0 and addon.recipeByID[id] then
                TradeSkillCompassCharacterDB.trainerFees[id] = price
            end
        end
    end
    if addon.RecordTrainerServices(services) then addon.OnTrainerLocationChanged() end
end

local function ObserveMerchant()
    if not MerchantFrame or not MerchantFrame:IsShown() or not GetMerchantNumItems
        or not C_MerchantFrame or not C_MerchantFrame.GetItemInfo then return end
    local merchant = UnitName("npc") or "Merchant"
    for index = 1, GetMerchantNumItems() do
        local id = GetMerchantItemID(index)
        if id and addon.trackedItems[id] then
            local info = C_MerchantFrame.GetItemInfo(index)
            if info and info.price > 0 and info.stackCount > 0 and info.isPurchasable
                and not info.hasExtendedCost and not info.currencyID and info.numAvailable ~= 0 then
                local price = math.ceil(info.price / info.stackCount)
                local limited = info.numAvailable > 0
                local old = addon.market.merchants[id]
                if not old or (old.limited and not limited)
                    or (limited == (old.limited == true) and old.price >= price) then
                    addon.market.merchants[id] = {price = price, name = merchant, limited = limited}
                end
            end
        end
    end
end

local function ReadOutput(item, options)
    local needDetails = options.auctionResale or options.includeDisenchant or (addon.specialtyOutputs[item] and options.hasSpecialtyRange)
    if sellPrices[item] ~= nil and not needDetails then return true end
    local name, _, quality, _, required, _, _, _, slot, _, value, class, _, binding = C_Item.GetItemInfo(item)
    if not name or value == nil or (options.auctionResale and binding == nil) then return false end
    sellPrices[item] = value
    options.outputBinding[item] = binding
    if options.includeDisenchant then
        options.disenchant[item] = addon.DisenchantOutcome(quality, required, slot, class)
    end
    return true
end

local function CompleteOutputWait(load)
    local complete = load.complete
    load.complete = nil
    complete(load.options)
end

local function NotifyOutputChange(load)
    if load.complete then
        if load.options.pendingValues == 0 then CompleteOutputWait(load) end
    elseif not load.refreshQueued then
        load.refreshQueued = true
        C_Timer.After(0.15, function()
            if outputLoad ~= load then return end
            load.refreshQueued = nil
            load.onChange(load.options)
        end)
    end
end

local function ResolveOutput(load, item, failed)
    local waiting = load.items[item]
    if waiting == nil then return false end
    local options = load.options
    if ReadOutput(item, options) then
        load.items[item] = nil
        local counter = waiting and "pendingValues" or "unavailableValues"
        options[counter] = options[counter] - 1
    elseif waiting and failed then
        load.items[item] = false
        options.pendingValues = options.pendingValues - 1
        options.unavailableValues = options.unavailableValues + 1
    else
        return false
    end
    return true
end

local function OutputDataLoaded(item, success)
    local load = outputLoad
    if not load or load.items[item] == nil then return end
    local queued = next(load.results)
    load.results[item] = success ~= false or load.results[item] == true
    if queued then return end
    C_Timer.After(0, function()
        if outputLoad ~= load then return end
        local results, changed = load.results, false
        load.results = {}
        for id, loaded in pairs(results) do
            if ResolveOutput(load, id, not loaded) then changed = true end
        end
        if changed then NotifyOutputChange(load) end
    end)
end

function addon.PreparePlanOptions(profession, startSkill, target, cash, green, snapshot, complete, onChange)
    outputLoad = nil
    local skill, cap = addon.GetSkill(profession)
    local known = TradeSkillCompassCharacterDB.known[profession] or {}
    local mining = addon.GetSkill(186)
    local hasSpec = {}
    local overtimeRank = TradeSkillCompassCharacterDB.includeWorkingOvertime ~= false and addon.GetWorkingOvertimeRank() or 0
    snapshot.depth = snapshot.depth or {}
    local options = {
        prices = snapshot.prices, depth = snapshot.depth, priceSource = snapshot.source, merchants = addon.market.merchants,
        trainerSkills = TradeSkillCompassCharacterDB.trainerSkills,
        trainerFees = TradeSkillCompassCharacterDB.trainerFees, sellPrices = sellPrices,
        skill = skill, cap = skill == 0 and startSkill == 1 and 0 or
            (skill > 0 and startSkill >= skill and cap or nil), mining = mining, level = UnitLevel("player") or 1,
        faction = UnitFactionGroup("player"),
        cashMode = cash, allowGreen = green, workingOvertimeRank = overtimeRank,
        includeDisenchant = TradeSkillCompassCharacterDB.includeDisenchant == true and addon.GetSkill(333) > 0,
        hasSpecialtyRange = target >= 250, disenchant = {}, outputBinding = {},
        pendingValues = 0, unavailableValues = 0,
        known = function(recipe)
            local learned = recipe.profession ~= profession and TradeSkillCompassCharacterDB.known[recipe.profession] or known
            return learned[recipe.id] or IsKnownSpell(recipe.id)
        end,
        hasSpec = function(spec)
            if hasSpec[spec] == nil then hasSpec[spec] = IsKnownSpell(spec) and true or false end
            return hasSpec[spec]
        end,
    }
    addon.RefreshInventory(options)
    local readAuctionPrice = AuctionatorPriceAPI()
    local resaleScan = addon.market.auctionatorResale
    if readAuctionPrice and TradeSkillCompassCharacterDB.auctionResale then
        options.auctionResale = {}
        options.resaleScanAt = resaleScan and resaleScan.at
    end
    local requests, pending, seen = {}, {}, {}
    for _, recipe in ipairs(addon.recipes[profession]) do
        local item = recipe.output
        if item and recipe.learn <= target and recipe.gray > startSkill and not seen[item] then
            seen[item] = true
            if options.auctionResale then
                local price
                if resaleScan then
                    price = resaleScan.prices[item]
                else
                    price = readAuctionPrice(addonName, item)
                end
                if type(price) == "number" and price > 0 then options.auctionResale[item] = price end
            end
            if not ReadOutput(item, options) then
                if C_Item.RequestLoadItemDataByID
                    and (not C_Item.DoesItemExistByID or C_Item.DoesItemExistByID(item)) then
                    requests[#requests + 1] = item
                    pending[item] = true
                else
                    options.unavailableValues = options.unavailableValues + 1
                end
            end
        end
    end
    if #requests == 0 then
        C_Timer.After(0, function() complete(options) end)
        return
    end
    options.pendingValues = #requests
    local load = {items = pending, results = {}, options = options, complete = complete, onChange = onChange}
    outputLoad = load
    local nextIndex = 1
    local function RequestBatch()
        if outputLoad ~= load then return end
        local last = math.min(nextIndex + 39, #requests)
        for index = nextIndex, last do
            local item = requests[index]
            if load.items[item] then C_Item.RequestLoadItemDataByID(item) end
        end
        nextIndex = last + 1
        if nextIndex <= #requests then
            C_Timer.After(0.10, RequestBatch)
        else
            C_Timer.After(OUTPUT_TIMEOUT, function()
                if outputLoad ~= load then return end
                local changed = false
                for item in pairs(load.items) do
                    if ResolveOutput(load, item, true) then changed = true end
                end
                if changed then NotifyOutputChange(load) end
            end)
        end
    end
    C_Timer.After(0, RequestBatch)
    C_Timer.After(OUTPUT_WAIT, function()
        if outputLoad ~= load or not load.complete then return end
        for item in pairs(load.items) do ResolveOutput(load, item, false) end
        CompleteOutputWait(load)
    end)
end

local function CreateAuctionButton()
    if auctionButton or not AuctionHouseFrame then return end
    auctionButton = CreateFrame("Button", "TradeSkillCompassAuctionButton", AuctionHouseFrame, "UIPanelButtonTemplate")
    auctionButton:SetSize(124, 24)
    auctionButton:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 6, -54)
    auctionButton:SetText("TradeSkill Compass")
    auctionButton:SetScript("OnClick", addon.OpenPanel)
end

local function CreateMinimapButton()
    if not Minimap then return end
    local button = CreateFrame("Button", addonName .. "MinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:SetHighlightTexture(136477)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("RightButton")
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture(136467)
    background:SetSize(22, 22)
    background:SetPoint("CENTER")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(136241)
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture(136430)
    border:SetSize(50, 50)
    border:SetPoint("TOPLEFT")

    local function Position()
        if button:GetParent() ~= Minimap then return end
        local angle = math.rad(TradeSkillCompassCharacterDB.minimapAngle or 210)
        button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * (Minimap:GetWidth() / 2 + 3),
            math.sin(angle) * (Minimap:GetHeight() / 2 + 3))
    end
    button:SetScript("OnClick", addon.OpenPanel)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("TradeSkill Compass")
        local help = self:GetParent() == Minimap and "Left-click to open. Right-drag to move." or "Left-click to open."
        GameTooltip:AddLine(help, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local cx, cy = Minimap:GetCenter()
            if not cx then return end
            local x, y = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            TradeSkillCompassCharacterDB.minimapAngle = math.deg(math.atan2(y / scale - cy, x / scale - cx))
            Position()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    Minimap:HookScript("OnSizeChanged", Position)
    Position()
end

events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("TRADE_SKILL_SHOW")
events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("ZONE_CHANGED")
events:RegisterEvent("ZONE_CHANGED_INDOORS")
events:RegisterEvent("PLAYER_STOPPED_MOVING")
events:RegisterEvent("TRAINER_SHOW")
events:RegisterEvent("TRAINER_UPDATE")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
if C_Traits then
    events:RegisterEvent("TRAIT_CONFIG_CREATED")
    events:RegisterEvent("TRAIT_CONFIG_UPDATED")
    events:RegisterEvent("TRAIT_NODE_CHANGED")
end
events:SetScript("OnEvent", function(_, event, id, success)
    if event == "PLAYER_LOGIN" then
        InitMarket()
        RegisterAuctionatorScans()
        QueueTrainingCheck()
        addon.GetWorkingOvertimeRank()
        addon.RegisterScanner()
        CreateMinimapButton()
        CreateAuctionButton()
        SLASH_CRAFTPLANNER1 = "/tscompass"
        SLASH_CRAFTPLANNER2 = "/craftplan"
        SlashCmdList.CRAFTPLANNER = addon.OpenPanel
    elseif event == "AUCTION_HOUSE_SHOW" then
        C_Timer.After(0, CreateAuctionButton)
    elseif not addon.market then
        return
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA"
        or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "PLAYER_STOPPED_MOVING" then
        addon.OnTrainerLocationChanged()
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        OutputDataLoaded(id, success)
    elseif event == "SKILL_LINES_CHANGED" or event == "PLAYER_LEVEL_UP" then
        QueueTrainingCheck()
    elseif event == "TRAIT_CONFIG_CREATED" or event == "TRAIT_CONFIG_UPDATED" then
        RefreshWorkingOvertime()
    elseif event == "TRAIT_NODE_CHANGED" then
        if id == WORKING_OVERTIME_NODE then RefreshWorkingOvertime() end
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        if event == "TRADE_SKILL_SHOW" then QueueTrainingCheck() end
        C_Timer.After(0, SaveKnownRecipes)
    elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        CaptureTrainer()
    else
        ObserveMerchant()
    end
end)
