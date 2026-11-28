local _, addon = ...
local AH = C_AuctionHouse
local RESPONSE_TIMEOUT = 25
local PROGRESS_INTERVAL = 0.25
local running

local function Finish(message, finished)
    local scan = running
    running = nil
    if scan and scan.ticker then scan.ticker:Cancel() end
    if finished and scan then
        addon.market.snapshot = {at = time(), prices = scan.prices, count = scan.count}
    end
    addon.OnScanStatus(message, finished)
end

local function Collect(scan, rows)
    for _, row in ipairs(rows) do
        local key = row.itemKey
        local id = key and key.itemID
        if id and addon.auctionItems[id] and (key.itemSuffix or 0) == 0
            and (key.battlePetSpeciesID or 0) == 0 and row.minPrice > 0 and row.totalQuantity > 0 then
            local entry = scan.prices[id]
            if not entry then
                entry = {price = row.minPrice, quantity = 0, own = row.containsOwnerItem or nil, key = key}
                scan.count = scan.count + 1
                scan.prices[id] = entry
            elseif row.minPrice < entry.price then
                entry.price, entry.own, entry.key = row.minPrice, row.containsOwnerItem or nil, key
            elseif row.minPrice == entry.price and not row.containsOwnerItem then
                if entry.own then entry.key = key end
                entry.own = nil
            end
            entry.quantity = entry.quantity + row.totalQuantity
        end
    end
end
addon.CollectBrowsePrices = Collect

local function Advance()
    local scan = running
    if not scan then return end
    if GetTime() >= scan.deadline then
        Finish("The Auction House did not respond. The previous scan is still available.")
        return
    end
    if scan.sending or (scan.state ~= "start" and scan.state ~= "more")
        or not AH.IsThrottledMessageSystemReady() then
        return
    end
    scan.sending = true
    scan.deadline = GetTime() + RESPONSE_TIMEOUT
    if scan.state == "start" then
        scan.state = "firstPage"
        -- The Forever server can omit reagents from combined category queries.
        -- Filter the results locally so all recipe materials are covered.
        AH.SendBrowseQuery({searchString = "", sorts = {}, filters = {}, itemClassFilters = {}})
    else
        scan.state = "nextPage"
        AH.RequestMoreBrowseResults()
    end
    scan.sending = false
end

local function ScheduleAdvance(scan)
    if scan.advanceScheduled or (scan.state ~= "start" and scan.state ~= "more") then return end
    scan.advanceScheduled = true
    -- Let the current browse event and hooks finish before sending a new query.
    C_Timer.After(0, function()
        if running ~= scan then return end
        scan.advanceScheduled = false
        Advance()
    end)
end

local function Receive(event, added)
    local scan = running
    if not scan then return end
    local rows
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" and scan.state == "firstPage" then
        rows = AH.GetBrowseResults()
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" and scan.state == "nextPage" then
        rows = added
    end
    if not rows then return end
    local complete = AH.HasFullBrowseResults()
    if not complete and #rows == 0 then
        Finish("The Auction House returned an empty page. Try again.")
        return
    end
    Collect(scan, rows)
    scan.pages = scan.pages + 1
    local now = GetTime()
    if complete then
        if scan.count == 0 then
            Finish("No crafting prices returned. Try Scan AH again.")
        else
            Finish(("Full scan complete · %.1fs · %d pages · %d items"):format(now - scan.startedAt, scan.pages, scan.count), true)
        end
    else
        scan.state, scan.deadline = "more", now + RESPONSE_TIMEOUT
        if now >= scan.nextProgress then
            scan.nextProgress = now + PROGRESS_INTERVAL
            addon.OnScanStatus(("Scanning · %.0fs · %d pages · %d items"):format(now - scan.startedAt, scan.pages, scan.count))
        end
        ScheduleAdvance(scan)
    end
end

function addon.IsScanning()
    return running ~= nil
end

function addon.ToggleScan()
    if running then
        Finish("Scan canceled. The previous scan is still available.")
        return
    end
    if addon.IsPurchaseQueueActive() then
        addon.OnScanStatus("Close the purchase queue before running a scan.")
        return
    end
    if addon.IsCheckingPrices() then addon.CancelPriceCheck() end
    if not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then
        addon.OnScanStatus("Open the Auction House to run a scan.")
        return
    end
    if not AH or not AH.SendBrowseQuery or not AH.IsThrottledMessageSystemReady then
        addon.OnScanStatus("This client does not provide the Forever Auction House API.")
        return
    end
    local now = GetTime()
    running = {
        prices = {}, count = 0, pages = 0, state = "start",
        startedAt = now, deadline = now + RESPONSE_TIMEOUT, nextProgress = now,
    }
    -- Watch for timeouts and pick up readiness if the client skips a notification.
    running.ticker = C_Timer.NewTicker(0.10, Advance)
    addon.OnScanStatus("Waiting for the Auction House…")
    Advance()
end

function addon.RegisterScanner()
    if not AH then return end
    local events = CreateFrame("Frame")
    events:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    events:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    events:RegisterEvent("AUCTION_HOUSE_BROWSE_FAILURE")
    events:RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    events:RegisterEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
    events:RegisterEvent("AUCTION_HOUSE_CLOSED")
    events:RegisterEvent("AUCTION_HOUSE_DISABLED")
    events:SetScript("OnEvent", function(_, event, payload)
        if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
            Receive(event, payload)
        elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED" then
            if running then ScheduleAdvance(running) end
        elseif running then
            Finish("Scan interrupted. The previous scan is still available.")
        end
    end)
    local function OtherSearch()
        if running and not running.sending then
            Finish("Another Auction House search interrupted the scan. Try again.")
        end
    end
    for _, method in ipairs({
        "SendBrowseQuery", "RequestMoreBrowseResults", "SearchForFavorites",
        "SearchForItemKeys", "SendSearchQuery", "SendSellSearchQuery", "ReplicateItems",
    }) do
        if AH[method] then hooksecurefunc(AH, method, OtherSearch) end
    end
end
