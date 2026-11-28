local _, addon = ...
local AH = C_AuctionHouse
local FRESH_SECONDS = 600
local REQUEST_TIMEOUT = 8
local THROTTLE_TIMEOUT = 65
local RETRY_DELAY = 0.25
local PROGRESS_INTERVAL = 0.25
local scan
local Advance

local function SortedTiers(prices)
    local tiers = {}
    for price, quantity in pairs(prices) do tiers[#tiers + 1] = {price = price, quantity = quantity} end
    table.sort(tiers, function(a, b) return a.price < b.price end)
    return tiers
end

function addon.CommodityTiers(id)
    local prices = {}
    for index = 1, AH.GetNumCommoditySearchResults(id) do
        local row = AH.GetCommoditySearchResultInfo(id, index)
        if row and row.unitPrice > 0 and not row.containsAccountItem then
            local own = row.numOwnerItems or (row.containsOwnerItem and row.quantity or 0)
            if row.quantity > own then
                prices[row.unitPrice] = (prices[row.unitPrice] or 0) + row.quantity - own
            end
        end
    end
    return SortedTiers(prices)
end

-- Item search groups identical auctions. The buyout and auction ID are for one item.
function addon.ItemBuyout(row)
    if row and row.auctionID and row.buyoutAmount and row.buyoutAmount > 0 and row.quantity > 0
        and not row.containsOwnerItem and not row.containsAccountItem then
        return row.buyoutAmount
    end
end

local function ItemTiers(key)
    local prices = {}
    for index = 1, AH.GetNumItemSearchResults(key) do
        local row = AH.GetItemSearchResultInfo(key, index)
        local price = addon.ItemBuyout(row)
        if price then prices[price] = (prices[price] or 0) + row.quantity end
    end
    return SortedTiers(prices)
end

function addon.UpgradeSavedItemTiers(snapshot)
    if not snapshot or not snapshot.depth then return end
    for _, entry in pairs(snapshot.depth) do
        if entry.lots then
            local prices = {}
            for _, row in ipairs(entry.tiers) do
                prices[row.price] = (prices[row.price] or 0) + row.quantity
            end
            entry.tiers = SortedTiers(prices)
            entry.lots = nil
        end
    end
end

function addon.SameAuctionKey(a, b)
    return a and b and a.itemID == b.itemID and (a.itemLevel or 0) == (b.itemLevel or 0)
        and (a.itemSuffix or 0) == (b.itemSuffix or 0) and (a.battlePetSpeciesID or 0) == (b.battlePetSpeciesID or 0)
end

function addon.IsCheckingPrices()
    return scan ~= nil
end

local function Finish(reason)
    local current = scan
    scan = nil
    current.ticker:Cancel()
    -- The caller can immediately calculate or start another job.
    C_Timer.After(0, function() current.complete(reason) end)
end

function addon.CancelPriceCheck()
    if scan then Finish("Price check stopped") end
end

local function Wake()
    local current = scan
    if not current or current.scheduled or current.phase == "waiting" then return end
    current.scheduled = true
    -- Finish dispatching AH events and hooks before sending the next request.
    C_Timer.After(0, function()
        if scan ~= current then return end
        current.scheduled = nil
        Advance()
    end)
end

local function Next()
    scan.index = scan.index + 1
    if scan.index > #scan.items then
        Finish(scan.missed > 0 and ("%d listing searches unavailable"):format(scan.missed) or nil)
        return
    end
    local now = GetTime()
    scan.phase, scan.retried, scan.retryAt = "ready", nil, nil
    if now >= scan.nextProgress then
        scan.nextProgress = now + PROGRESS_INTERVAL
        scan.status(scan.index - 1, #scan.items)
    end
    Wake()
end

local function Miss()
    scan.missed = scan.missed + 1
    Next()
end

local function Receive(commodity, key)
    if not scan or (scan.phase ~= "waiting" and scan.phase ~= "page") then return end
    local item = scan.items[scan.index]
    if item.commodity ~= commodity then return end
    if commodity then
        if key ~= item.id then return end
    elseif not addon.SameAuctionKey(key, item.key) then
        return
    end
    local full = commodity and AH.HasFullCommoditySearchResults(key)
        or not commodity and AH.HasFullItemSearchResults(key)
    if not full then
        if scan.phase == "page" then return end
        scan.phase, scan.retried = "page", nil
        Wake()
        return
    end
    local tiers = commodity and addon.CommodityTiers(key) or ItemTiers(key)
    scan.depth[item.id] = {tiers = tiers, at = time()}
    Next()
end

local function ReadItemKind(item)
    local info = AH.GetItemKeyInfo(item.key)
    if info then item.commodity = info.isCommodity and true or false end
end

local function NextSearchItem(current)
    local index = current.index
    local item = current.items[index]
    if item.commodity == nil then ReadItemKind(item) end
    if item.commodity ~= nil then return item end
    -- Item-key requests start together. A cold key can wait while other items are queried.
    for position = index + 1, #current.items do
        local candidate = current.items[position]
        if candidate.commodity ~= nil then
            current.items[index], current.items[position] = candidate, item
            return candidate
        end
    end
end

Advance = function()
    local current = scan
    if not current or current.sending then return end
    local now = GetTime()
    local phase = current.phase
    if phase == "waiting" then
        if now >= current.deadline then Miss() end
        return
    end
    if current.retryAt and now < current.retryAt then return end
    local item = phase == "page" and current.items[current.index] or NextSearchItem(current)
    if not item then
        if now >= current.metadataDeadline then Miss() end
        return
    end
    if not AH.IsThrottledMessageSystemReady() then
        current.blockedAt = current.blockedAt or now
        if now - current.blockedAt >= THROTTLE_TIMEOUT then
            Finish("The Auction House is busy. Using saved prices for the remaining items.")
        end
        return
    end
    current.blockedAt, current.retryAt = nil, nil
    local method, argument, sorts, separate
    if phase == "page" then
        method = item.commodity and AH.RequestMoreCommoditySearchResults or AH.RequestMoreItemSearchResults
        argument = item.commodity and item.id or item.key
    else
        local order = Enum.AuctionHouseSortOrder
        method, argument = AH.SendSearchQuery, item.key
        sorts = {{sortOrder = item.commodity and order.Price or order.Buyout, reverseSort = false}}
        separate = not item.commodity
    end
    current.phase, current.sentPhase, current.deadline, current.sending = "waiting", phase, now + REQUEST_TIMEOUT, true
    local ok, full
    if phase == "page" then
        ok, full = pcall(method, argument)
    else
        ok = pcall(method, argument, sorts, separate)
    end
    current.sending = false
    if scan ~= current or scan.items[scan.index] ~= item or scan.phase ~= "waiting" then return end
    if not ok then
        Miss()
    elseif full then
        Receive(item.commodity, argument)
    end
end

function addon.CheckPriceTiers(snapshot, targets, status, complete)
    if scan or addon.IsScanning() or addon.IsPurchaseQueueActive() or not AuctionHouseFrame
        or not AuctionHouseFrame:IsShown() or not AH or not AH.SendSearchQuery or not AH.GetItemKeyInfo
        or not AH.IsThrottledMessageSystemReady or not AH.HasFullCommoditySearchResults
        or not AH.HasFullItemSearchResults then return false end
    snapshot.depth = snapshot.depth or {}
    local items, byID, now = {}, {}, time()
    for id in pairs(targets) do
        local saved = snapshot.depth[id]
        local entry = snapshot.prices[id]
        if (entry or saved) and (not saved or saved.stale or now - saved.at >= FRESH_SECONDS) then
            local item = {id = id, key = entry and entry.key or AH.MakeItemKey(id), listed = entry ~= nil}
            byID[id] = item
            items[#items + 1] = item
            ReadItemKind(item)
        end
    end
    if #items == 0 then return false end
    table.sort(items, function(a, b)
        if a.listed ~= b.listed then return a.listed end
        return a.id < b.id
    end)
    local started = GetTime()
    scan = {items = items, byID = byID, depth = snapshot.depth, complete = complete, status = status,
        index = 0, missed = 0, nextProgress = started, metadataDeadline = started + REQUEST_TIMEOUT}
    -- Fallback for timeouts and missing readiness events.
    scan.ticker = C_Timer.NewTicker(0.12, Advance)
    Next()
    return true
end

if AH and AH.SendSearchQuery then
    local events = CreateFrame("Frame")
    local results = {COMMODITY_SEARCH_RESULTS_UPDATED = true, COMMODITY_SEARCH_RESULTS_ADDED = true,
        ITEM_SEARCH_RESULTS_UPDATED = false, ITEM_SEARCH_RESULTS_ADDED = false}
    for event in pairs(results) do events:RegisterEvent(event) end
    for _, event in ipairs({"AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_DISABLED",
        "ITEM_KEY_ITEM_INFO_RECEIVED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
        "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
        "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED"}) do events:RegisterEvent(event) end
    events:SetScript("OnEvent", function(_, event, payload)
        if not scan then return end
        if results[event] ~= nil then
            Receive(results[event], payload)
        elseif event == "ITEM_KEY_ITEM_INFO_RECEIVED" then
            local item = payload and scan.byID[payload.itemID]
            if item and item.commodity == nil and addon.SameAuctionKey(item.key, payload) then
                ReadItemKind(item)
                Wake()
            end
        elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED" then
            Wake()
        elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
            if scan.phase == "waiting" then
                if scan.retried then
                    Miss()
                else
                    scan.phase, scan.retried, scan.retryAt = scan.sentPhase, true, GetTime() + RETRY_DELAY
                end
            end
        else
            Finish("The Auction House closed")
        end
    end)
    for _, method in ipairs({"SendSearchQuery", "SendBrowseQuery", "RequestMoreBrowseResults",
        "SearchForItemKeys", "SearchForFavorites", "SendSellSearchQuery", "ReplicateItems",
        "RequestMoreCommoditySearchResults", "RequestMoreItemSearchResults", "StartCommoditiesPurchase", "PlaceBid"}) do
        if AH[method] then
            hooksecurefunc(AH, method, function()
                if scan and not scan.sending then Finish("Another Auction House search interrupted the price check") end
            end)
        end
    end
end
