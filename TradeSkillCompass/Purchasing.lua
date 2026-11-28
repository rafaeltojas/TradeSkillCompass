local addonName, addon = ...
local AH = C_AuctionHouse
local REQUEST_TIMEOUT = 15
local SEARCH_TIMEOUT = 5
local QUOTE_TIMEOUT = 12
local queue, Listings, Tick

local function SetPhase(phase, status, timeout)
    queue.phase, queue.status = phase, status
    queue.deadline = timeout and GetTime() + timeout or nil
end

local function State(phase, status, timeout)
    SetPhase(phase, status, timeout)
    addon.OnPurchaseQueueChanged(queue)
end

local function Request(method, ...)
    local current = queue
    local requesting = current.requesting
    current.requesting = true
    local ok, result = pcall(AH[method], ...)
    current.requesting = requesting
    return ok, result
end

local function ReleaseQuote()
    if not queue.ownsQuote then return end
    queue.ownsQuote = false
    Request("CancelCommoditiesPurchase")
end

local function Pause(status)
    local current = queue
    current.offer, current.page = nil, nil
    State("paused", status)
    ReleaseQuote()
end

local function AHIsOpen()
    return AuctionHouseFrame and AuctionHouseFrame:IsShown()
end

local function Wake()
    local current = queue
    if current.wakeScheduled then return end
    current.wakeScheduled = true
    C_Timer.After(0, function()
        if queue ~= current then return end
        current.wakeScheduled = false
        Tick()
    end)
end

local function Ready(status)
    State("ready", status, REQUEST_TIMEOUT)
    Wake()
end

local function Search()
    local item = queue.items[queue.index]
    queue.offer, queue.page = nil, nil
    if not item then
        State("done", queue.skipped > 0 and "Queue complete. Some materials were skipped." or "All purchases confirmed.")
        return
    end
    queue.attempts, queue.lookupUsed, queue.moreBrowse = 0, false, false
    Ready("Waiting for the Auction House…")
end

local function RetrySearch(failed)
    queue.page = nil
    if queue.phase == "searching" and queue.attempts < 2 then
        Ready("Retrying the live search…")
    elseif not queue.lookupUsed and AH.SendBrowseQuery then
        queue.lookupUsed = true
        State("findKey", "Looking up the material by name…", REQUEST_TIMEOUT)
        Wake()
    else
        Pause(failed or "The Auction House did not return listings. Refresh or skip this item.")
    end
end

local function QuoteExpired(status)
    ReleaseQuote()
    State("offer", status)
end

Tick = function()
    if not queue or not queue.deadline then return end
    if GetTime() >= queue.deadline then
        if queue.phase == "buying" then
            State("uncertain", "Purchase response timed out. Check your mail and gold before buying this item again.")
        elseif queue.phase == "quoting" or queue.phase == "quoted" then
            QuoteExpired("The final quote was unavailable or expired. Click Get quote for a fresh price.")
        elseif queue.phase == "findingKey" or queue.phase == "findKey" then
            Pause("The Auction House did not confirm the material for this search. Refresh or skip it.")
        else
            RetrySearch()
        end
        return
    end
    if (queue.phase ~= "ready" and queue.phase ~= "page" and queue.phase ~= "findKey")
        or not AH.IsThrottledMessageSystemReady() then return end
    local item = queue.items[queue.index]
    if not AHIsOpen() then
        Pause("Open the Auction House and refresh to continue.")
        return
    end
    if queue.phase == "findKey" then
        local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item.id)
            or (addon.itemNames and addon.itemNames[item.id])
        if not name then return end
        State("findingKey", "Waiting for the exact-name search…", SEARCH_TIMEOUT)
        local exact = Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.ExactMatch
        local ok
        if queue.moreBrowse then
            ok = Request("RequestMoreBrowseResults")
        else
            ok = Request("SendBrowseQuery", {searchString = name, sorts = {}, filters = exact and {exact} or {}, itemClassFilters = {}})
        end
        if not ok then Pause("The Auction House could not look up the material by name.") end
        return
    end
    local page = queue.page
    local info = not page and AH.GetItemKeyInfo(item.key)
    if not page and not info then
        if not item.hasBrowseKey and not queue.lookupUsed then RetrySearch() end
        return
    end
    State("searching", "Looking up live listings…", SEARCH_TIMEOUT)
    local ok, full
    if page then
        local commodity = page == "RequestMoreCommoditySearchResults"
        local key = commodity and item.id or item.key
        ok, full = Request(page, key)
        if ok and full and queue.phase == "searching" then Listings(commodity, key) end
    else
        local sort = Enum.AuctionHouseSortOrder
        local order = info.isCommodity and sort.Price or sort.Buyout
        queue.attempts = queue.attempts + 1
        ok = Request("SendSearchQuery", item.key, {{sortOrder = order, reverseSort = false}}, not info.isCommodity)
    end
    if not ok then RetrySearch("The Auction House could not search for this item. Refresh or skip it.") end
end

local function SameKey(a, b)
    return addon.SameAuctionKey(a, b)
end

local function BrowseKey(rows)
    local item = queue.items[queue.index]
    local best
    for _, row in ipairs(rows or {}) do
        local key = row.itemKey
        if key and key.itemID == item.id and (key.itemSuffix or 0) == 0 and (key.battlePetSpeciesID or 0) == 0
            and row.totalQuantity > 0 and row.minPrice > 0 and (not best or row.minPrice < best.minPrice) then
            best = row
        end
    end
    if best then
        item.key, item.hasBrowseKey = best.itemKey, true
        queue.attempts = 0
        Ready("Looking up live listings…")
    elseif AH.HasFullBrowseResults() then
        Pause("No matching listings found for this material. Refresh or skip it.")
    else
        queue.moreBrowse = true
        State("findKey", "Looking up more matches…", REQUEST_TIMEOUT)
        Wake()
    end
end

local function CommodityOffer(item)
    local quantity, total = 0, 0
    for _, row in ipairs(addon.CommodityTiers(item.id)) do
        local used = math.min(item.quantity - quantity, row.quantity)
        quantity, total = quantity + used, total + used * row.price
        if quantity == item.quantity then break end
    end
    if quantity > 0 then return {quantity = quantity, total = total, commodity = true} end
end

local function ItemOffer(item)
    local best
    for index = 1, AH.GetNumItemSearchResults(item.key) do
        local row = AH.GetItemSearchResultInfo(item.key, index)
        if row and row.auctionID and row.buyoutAmount and row.buyoutAmount > 0 and row.quantity > 0
            and row.quantity <= item.quantity and not row.containsOwnerItem and not row.containsAccountItem then
            if not best or row.buyoutAmount * best.quantity < best.total * row.quantity
                or (row.buyoutAmount * best.quantity == best.total * row.quantity and row.quantity > best.quantity) then
                best = {auction = row.auctionID, quantity = row.quantity, total = row.buyoutAmount}
            end
        end
    end
    return best
end

Listings = function(commodity, key)
    local item = queue.items[queue.index]
    if commodity then
        if key ~= item.id then return end
        local offer = CommodityOffer(item)
        if not offer and AH.HasSearchResults and not AH.HasSearchResults(AH.MakeItemKey(item.id)) then
            RetrySearch()
            return
        end
        if (not offer or offer.quantity < item.quantity) and not AH.HasFullCommoditySearchResults(item.id) then
            queue.page = "RequestMoreCommoditySearchResults"
            State("page", "Looking up more listings…", REQUEST_TIMEOUT)
            Wake()
            return
        end
        queue.offer = offer
    else
        if not SameKey(item.key, key) then return end
        local offer = ItemOffer(item)
        if not offer and AH.HasSearchResults and not AH.HasSearchResults(item.key) then
            RetrySearch()
            return
        end
        -- With one unit left, ascending buyout order already gives the cheapest eligible listing.
        if not (offer and item.quantity == 1) and not AH.HasFullItemSearchResults(item.key) then
            queue.page = "RequestMoreItemSearchResults"
            State("page", "Looking up more listings…", REQUEST_TIMEOUT)
            Wake()
            return
        end
        queue.offer = offer
    end
    queue.page = nil
    local offer = queue.offer
    if not offer then
        Pause("No buyout or lot that fits the remaining quantity. Refresh or skip it.")
        return
    end
    local status = "Cheapest eligible listings found."
    if offer.quantity < item.quantity then
        status = "This lot covers only part of the remaining quantity."
    elseif item.referencePrice and offer.total > item.referencePrice * offer.quantity then
        status = "Live total is above the saved estimate. Review before buying."
    end
    local nextItem = queue.items[queue.index + 1]
    if nextItem then AH.GetItemKeyInfo(nextItem.key) end
    State("offer", status)
end

local function Purchased(quantity)
    local item = queue.items[queue.index]
    local offer = queue.offer
    if quantity and quantity ~= offer.quantity then
        State("uncertain", "The Auction House reported a different quantity. Check your mail before continuing.")
        return
    end
    addon.MarkAuctionHouseStockChanged(item.id)
    item.quantity = item.quantity - offer.quantity
    queue.spent = queue.spent + offer.total
    if item.quantity == 0 then queue.index = queue.index + 1 end
    Search()
end

function addon.IsPurchaseQueueActive()
    return queue ~= nil and queue.phase ~= "done"
end

function addon.StartPurchaseQueue(purchases, label, prices)
    if not AHIsOpen() then return false, "Open the Auction House to shop this selection." end
    if addon.IsScanning() or addon.IsCheckingPrices() then
        return false, "Wait for the price check to finish or stop it first."
    end
    if not AH or not AH.SendSearchQuery or not AH.StartCommoditiesPurchase or not AH.PlaceBid then
        return false, "The Auction House purchase API is unavailable."
    end
    if queue then return false, "Close the current purchase queue first." end
    local items, byID = {}, {}
    for _, purchase in ipairs(purchases) do
        if (purchase.source == "AH" or purchase.source == "Unpriced") and purchase.quantity > 0 then
            local item = byID[purchase.id]
            if not item then
                local price = prices[purchase.id]
                item = {id = purchase.id, quantity = 0, key = price and price.key or AH.MakeItemKey(purchase.id),
                    hasBrowseKey = price and price.key ~= nil,
                    referencePrice = purchase.price or (price and price.price)}
                byID[item.id] = item
                items[#items + 1] = item
            end
            item.quantity = item.quantity + purchase.quantity
        end
    end
    if #items == 0 then return false, "No Auction House purchases needed after checking your bags and bank." end
    queue = {items = items, index = 1, label = label, spent = 0, skipped = 0}
    queue.ticker = C_Timer.NewTicker(0.10, Tick)
    Search()
    return true
end

function addon.ClosePurchaseQueue()
    if queue and queue.phase == "buying" then return false end
    if queue then
        ReleaseQuote()
        queue.ticker:Cancel()
        queue = nil
    end
    return true
end

function addon.SkipPurchase()
    if not queue or queue.phase == "buying" or queue.phase == "uncertain" or queue.phase == "done" then return end
    ReleaseQuote()
    queue.index, queue.skipped = queue.index + 1, queue.skipped + 1
    Search()
end

local function SendFromButton(phase, status, method, ...)
    local current = queue
    -- Forever can block a protected action if its button is hidden or disabled before the call.
    SetPhase(phase, status, REQUEST_TIMEOUT)
    local ok = Request(method, ...)
    if queue == current and current.phase == phase then
        addon.OnPurchaseQueueChanged(current)
    end
    return ok
end

function addon.ActOnPurchase()
    if not queue then return end
    local phase = queue.phase
    if phase ~= "paused" and phase ~= "offer" and phase ~= "quoted" then return end
    if not AHIsOpen() then Pause("Open the Auction House and refresh to continue."); return end
    if phase == "paused" then Search(); return end
    if queue.deadline and GetTime() >= queue.deadline then
        QuoteExpired("The final quote expired. Click Get quote for a fresh price.")
        return
    end
    local item, offer = queue.items[queue.index], queue.offer
    if GetMoney() < offer.total then Pause("You do not have enough gold for this lot."); return end
    if phase == "offer" and offer.commodity then
        if not AH.IsThrottledMessageSystemReady() then
            State("offer", "The Auction House is busy. Click Get quote again in a moment.")
            return
        end
        queue.ownsQuote = true
        if not SendFromButton("quoting", "Waiting for the final price…", "StartCommoditiesPurchase", item.id, offer.quantity)
            and queue.phase == "quoting" then
            QuoteExpired("The Auction House could not quote this lot. Click Get quote to try again.")
        end
        return
    end
    if offer.auction then
        local latest = ItemOffer(item)
        if not latest or latest.auction ~= offer.auction or latest.total ~= offer.total or latest.quantity ~= offer.quantity then
            Pause("The listing changed. Refresh to review the latest price.")
            return
        end
    end
    queue.ownsQuote, queue.otherPurchase = false, false
    local status = "Waiting for the Auction House to confirm the purchase…"
    local ok
    if offer.commodity then
        ok = SendFromButton("buying", status, "ConfirmCommoditiesPurchase", item.id, offer.quantity)
    else
        ok = SendFromButton("buying", status, "PlaceBid", offer.auction, offer.total)
    end
    if not ok and queue.phase == "buying" then
        State("uncertain", "Could not confirm the result. Check your mail and gold before buying again.")
    end
end

if AH and AH.SendSearchQuery then
    local events = CreateFrame("Frame")
    local searchEvents = {
        COMMODITY_SEARCH_RESULTS_UPDATED = true, COMMODITY_SEARCH_RESULTS_ADDED = true,
        ITEM_SEARCH_RESULTS_UPDATED = false, ITEM_SEARCH_RESULTS_ADDED = false,
    }
    for event in pairs(searchEvents) do events:RegisterEvent(event) end
    for _, event in ipairs({"AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_DISABLED", "COMMODITY_PRICE_UPDATED",
        "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_FAILED", "COMMODITY_PURCHASE_SUCCEEDED",
        "COMMODITY_PURCHASED", "ITEM_PURCHASED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "ITEM_KEY_ITEM_INFO_RECEIVED",
        "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
        "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
        "AUCTION_HOUSE_PURCHASE_COMPLETED", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN"}) do events:RegisterEvent(event) end
    events:SetScript("OnEvent", function(_, event, value, extra)
        if not queue or queue.phase == "done" then return end
        local phase, offer = queue.phase, queue.offer
        if (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and value == addonName then
            if phase == "quoting" then
                QuoteExpired("WoW blocked the quote request. Click Get quote to try again.")
            elseif phase == "buying" then
                Pause("WoW blocked the purchase. Refresh the listings to try again.")
            end
        elseif event == "AUCTION_HOUSE_CLOSED" or event == "AUCTION_HOUSE_DISABLED" then
            if phase == "buying" or phase == "uncertain" then
                State("uncertain", "Auction House closed during purchase. Check your mail and gold.")
            else
                Pause("Open the Auction House and refresh to continue.")
            end
        elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" and (phase == "ready" or phase == "page" or phase == "findKey") then
            Wake()
        elseif phase == "ready" and event == "ITEM_KEY_ITEM_INFO_RECEIVED" and SameKey(queue.items[queue.index].key, value) then
            Wake()
        elseif phase == "searching" and event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
            RetrySearch("The Auction House dropped the search request. Refresh or skip this item.")
        elseif phase == "findingKey" and event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" and not queue.moreBrowse then
            BrowseKey(AH.GetBrowseResults())
        elseif phase == "findingKey" and event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and queue.moreBrowse then
            BrowseKey(value)
        elseif phase == "findingKey" and event == "AUCTION_HOUSE_BROWSE_FAILURE" then
            Pause("The Auction House could not look up the material by name. Refresh or skip it.")
        elseif phase == "searching" and searchEvents[event] ~= nil then
            Listings(searchEvents[event], value)
        elseif queue.ownsQuote and event == "COMMODITY_PRICE_UPDATED" and extra and extra > 0 then
            local higher = extra > offer.total
            offer.total = extra
            State("quoted", higher and "Price increased. Confirm the new total to buy this lot."
                or "Final price received. Confirm to buy this lot.", QUOTE_TIMEOUT)
        elseif queue.ownsQuote and (event == "COMMODITY_PRICE_UNAVAILABLE" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") then
            Pause("The Auction House could not quote this quantity. Refresh the listings.")
        elseif phase == "buying" or phase == "uncertain" then
            local item = queue.items[queue.index]
            if event == "COMMODITY_PURCHASED" and offer.commodity and not queue.otherPurchase and value == item.id then
                Purchased(extra)
            elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" and value and value == offer.auction then
                Purchased()
            elseif event == "COMMODITY_PURCHASE_FAILED" and offer.commodity and not queue.otherPurchase then
                Pause("The Auction House declined the purchase. Refresh the listings to try again.")
            elseif not queue.otherPurchase and (event == "COMMODITY_PURCHASE_SUCCEEDED" and offer.commodity
                or event == "ITEM_PURCHASED" and offer.auction and value == item.id) then
                local pending = queue
                C_Timer.After(0.25, function()
                    -- Prefer the result that also identifies the transaction or quantity.
                    if queue == pending and queue.phase == "buying" and queue.offer == offer
                        and not queue.otherPurchase then Purchased() end
                end)
            end
        end
    end)

    for _, method in ipairs({"SendSearchQuery", "SendBrowseQuery", "RequestMoreBrowseResults", "SendSellSearchQuery", "SearchForItemKeys",
        "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CancelCommoditiesPurchase", "PlaceBid"}) do
        if AH[method] then
            hooksecurefunc(AH, method, function()
                if not queue or queue.requesting or queue.phase == "done" then return end
                if queue.phase == "uncertain" or queue.phase == "buying" then
                    if method == "StartCommoditiesPurchase" or method == "ConfirmCommoditiesPurchase" or method == "PlaceBid" then
                        queue.otherPurchase = true
                    end
                    return
                end
                if method == "StartCommoditiesPurchase" or method == "CancelCommoditiesPurchase"
                    or method == "ConfirmCommoditiesPurchase" then queue.ownsQuote = false end
                Pause("Another Auction House action interrupted the queue. Refresh to continue.")
            end)
        end
    end
end
