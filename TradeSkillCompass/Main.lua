local addonName, addon = ...
local sellPrices
local events = CreateFrame("Frame")
local auctionButton
local WORKING_OVERTIME_NODE = 110290
local legacyConfig, appliedOvertimeRank, overtimeRefreshQueued
local externalSnapshots = {}
local DEFAULT_TSM_PRICE_STRING = "first(dbminbuyout, dbmarket)"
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

local function HasAuctionatorPriceAPI()
    return type(AuctionatorPriceAPI()) == "function"
end

local function TSMPriceAPI()
    local api = TSM_API
    if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then return end
    local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
    if not isLoaded or isLoaded("TradeSkillMaster") then return api end
end

function addon.HasExternalPriceSource()
    return HasAuctionatorPriceAPI() or TSMPriceAPI() ~= nil
end

function addon.GetExternalPriceSource()
    local source = TradeSkillCompassCharacterDB.priceSource
    if source == "auctionator" and HasAuctionatorPriceAPI() then return "Auctionator" end
    if source == "tsm" and TSMPriceAPI() then return "TradeSkillMaster" end
end

function addon.CyclePriceSource()
    local source = addon.GetExternalPriceSource()
    if not source and HasAuctionatorPriceAPI() then
        TradeSkillCompassCharacterDB.priceSource = "auctionator"
    elseif source ~= "TradeSkillMaster" and TSMPriceAPI() then
        TradeSkillCompassCharacterDB.priceSource = "tsm"
    else
        TradeSkillCompassCharacterDB.priceSource = nil
    end
end

function addon.GetTSMPriceString()
    local priceString = TradeSkillCompassCharacterDB.tsmPriceString
    return type(priceString) == "string" and priceString or DEFAULT_TSM_PRICE_STRING
end

local function ValidateTSMPriceString(api, priceString)
    if not priceString:find("%S") then return nil, "Enter a TSM custom price string." end
    if type(api.IsCustomPriceValid) == "function" then
        local ok, valid = pcall(api.IsCustomPriceValid, priceString)
        if not ok or not valid then return nil, "Invalid TSM custom price string." end
    end
    return true
end

function addon.SetTSMPriceString(text)
    local api = TSMPriceAPI()
    if not api then return nil, "TradeSkillMaster prices are unavailable." end
    local priceString = text:match("^%s*(.-)%s*$")
    local valid, err = ValidateTSMPriceString(api, priceString)
    if not valid then return nil, err end
    if priceString ~= addon.GetTSMPriceString() then
        TradeSkillCompassCharacterDB.tsmPriceString = priceString
        externalSnapshots.TradeSkillMaster = nil
    end
    return true
end

function addon.GetPriceSnapshot()
    local source = addon.GetExternalPriceSource()
    if source then return externalSnapshots[source] end
    return addon.market.snapshot
end

function addon.RefreshPriceSnapshot()
    local source = addon.GetExternalPriceSource()
    if not source then return addon.market.snapshot end
    local readPrice
    if source == "TradeSkillMaster" then
        local api, priceString = TSMPriceAPI(), addon.GetTSMPriceString()
        local valid, err = ValidateTSMPriceString(api, priceString)
        if not valid then
            externalSnapshots[source] = nil
            return nil, err
        end
        readPrice = function(item)
            if type(item) ~= "number" or item <= 0 or item % 1 ~= 0 then return end
            local ok, price = pcall(api.GetCustomPriceValue, priceString, "i:" .. item)
            if ok then return price end
        end
    else
        local getPrice = AuctionatorPriceAPI()
        readPrice = function(item) return getPrice(addonName, item) end
    end
    local previous = externalSnapshots[source]
    local prices, depth, count, changed = {}, {}, 0, not previous
    for item in pairs(addon.auctionItems) do
        local price = readPrice(item)
        if type(price) == "number" and price > 0 and price < math.huge then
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
    local snapshot = count > 0 and {prices = prices, count = count, depth = depth, source = source} or nil
    externalSnapshots[source] = snapshot
    return snapshot
end

function addon.MarkAuctionHouseStockChanged(item)
    local function Invalidate(snapshot)
        local entry = snapshot and snapshot.depth and snapshot.depth[item]
        if entry then entry.stale = true end
    end
    Invalidate(addon.market.snapshot)
    for _, snapshot in pairs(externalSnapshots) do Invalidate(snapshot) end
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
        for _, profession in ipairs(addon.professions) do
            local id = profession[1]
            local skill, cap = addon.GetSkill(id)
            if skill > 0 and (cap == 75 or cap == 150 or cap == 225) then
                local rank = addon.GetTrainingRank(id, cap / 75 + 1, faction)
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
    if not GetNumTrainerServices or not GetTrainerServiceCost or not GetTrainerServiceInfo then return end
    for index = 1, GetNumTrainerServices() do
        local price = GetTrainerServiceCost(index)
        if price and price > 0 then
            local link = GetTrainerServiceItemLink and GetTrainerServiceItemLink(index)
            local id = link and tonumber(link:match("spell:(%d+)") or link:match("enchant:(%d+)"))
            if id and addon.recipeByID[id] then
                TradeSkillCompassCharacterDB.trainerFees[id] = price
            end
        end
    end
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
    local needDetails = options.includeDisenchant or (addon.specialtyOutputs[item] and options.hasSpecialtyRange)
    if sellPrices[item] ~= nil and not needDetails then return true end
    local name, _, quality, _, required, _, _, _, slot, _, value, class, _, binding = C_Item.GetItemInfo(item)
    if not name or value == nil then return false end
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
    local requests, pending, seen = {}, {}, {}
    for _, recipe in ipairs(addon.recipes[profession]) do
        local item = recipe.output
        if item and recipe.learn <= target and recipe.gray > startSkill and not seen[item] then
            seen[item] = true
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
