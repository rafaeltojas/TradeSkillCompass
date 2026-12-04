local _, addon = ...
local AH = C_AuctionHouse
local RESPONSE_TIMEOUT = 25
local PROGRESS_INTERVAL = 0.25
local KEY_BATCH_SIZE = 100
local KEY_LOAD_TIMEOUT = 6
local running

local function SaveProfessionPrices(scan)
    local previous = addon.market.snapshot or {}
    local now = time()
    local result = {at = now, count = scan.count, prices = scan.prices, depth = {}, professionScans = {},
        fullAt = previous.fullAt or (not previous.professionScans and previous.at or nil)}
    for id, entry in pairs(previous.prices or {}) do
        if not scan.checked[id] then
            result.prices[id] = entry
            result.count = result.count + 1
        end
    end
    for id, entry in pairs(previous.depth or {}) do
        if not scan.checked[id] then result.depth[id] = entry end
    end
    for id, stamp in pairs(previous.professionScans or {}) do result.professionScans[id] = stamp end
    result.professionScans[scan.profession] = now
    return result
end

local function Finish(message, finished)
    local scan = running
    running = nil
    if scan and scan.ticker then scan.ticker:Cancel() end
    if finished and scan then
        addon.market.snapshot = scan.profession and SaveProfessionPrices(scan)
            or {at = time(), prices = scan.prices, count = scan.count}
    end
    addon.OnScanStatus(message, finished)
end

local function Collect(scan, rows, filter)
    for _, row in ipairs(rows) do
        local key = row.itemKey
        local id = key and key.itemID
        if id and (filter or addon.auctionItems)[id] and (key.itemSuffix or 0) == 0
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

local function ItemKey(id)
    local snapshot = addon.market.snapshot
    local entry = snapshot and snapshot.prices[id]
    if entry and entry.key then return entry.key end
    -- Forever browse keys include the item level even for cloth and recipe books.
    local _, _, _, level = C_Item.GetItemInfo(id)
    if level then return AH.MakeItemKey(id, level) end
end

local function PrepareKeys(scan, targets)
    scan.keys, scan.pending, scan.checked = {}, {}, {}
    scan.batches, scan.keyDeadline = 0, GetTime() + KEY_LOAD_TIMEOUT
    for id in pairs(targets) do
        local key = ItemKey(id)
        if key then
            scan.keys[#scan.keys + 1] = key
        else
            scan.pending[#scan.pending + 1] = id
            if C_Item.RequestLoadItemDataByID and (not C_Item.DoesItemExistByID or C_Item.DoesItemExistByID(id)) then
                C_Item.RequestLoadItemDataByID(id)
            end
        end
    end
end

local function NextKeyBatch(scan)
    if #scan.keys < KEY_BATCH_SIZE then
        for index = #scan.pending, 1, -1 do
            local key = ItemKey(scan.pending[index])
            if key then
                scan.keys[#scan.keys + 1] = key
                scan.pending[index] = scan.pending[#scan.pending]
                scan.pending[#scan.pending] = nil
            end
        end
    end
    if #scan.keys == 0 then
        if #scan.pending > 0 and GetTime() < scan.keyDeadline then return end
        if scan.batches == 0 then
            Finish("Item data unavailable. Try the profession scan again.")
        else
            local status = ("%s · %.1fs · %d batches · %d listed"):format(scan.label, GetTime() - scan.startedAt, scan.batches, scan.count)
            if #scan.pending > 0 then status = status .. (" · %d unchecked"):format(#scan.pending) end
            Finish(status, true)
        end
        return
    end
    scan.batch, scan.batchIDs = {}, {}
    for i = 1, math.min(KEY_BATCH_SIZE, #scan.keys) do
        local key = table.remove(scan.keys)
        scan.batch[i], scan.batchIDs[key.itemID] = key, true
    end
    scan.rowCount = 0
    return true
end

local function Advance()
    local scan = running
    if not scan then return end
    if GetTime() >= scan.deadline then
        Finish("The Auction House did not respond. The previous scan is still available.")
        return
    end
    if scan.sending or (scan.state ~= "start" and scan.state ~= "more") then return end
    if scan.profession and not scan.batch and not NextKeyBatch(scan) then return end
    if not AH.IsThrottledMessageSystemReady() then return end
    local ok
    scan.sending = true
    scan.deadline = GetTime() + RESPONSE_TIMEOUT
    if scan.state == "start" then
        scan.state = "firstPage"
        -- The Forever server can omit reagents from combined category queries.
        -- Filter the results locally so all recipe materials are covered.
        if scan.profession then
            ok = pcall(AH.SearchForItemKeys, scan.batch, {})
        else
            ok = pcall(AH.SendBrowseQuery, {searchString = "", sorts = {}, filters = {}, itemClassFilters = {}})
        end
    else
        scan.state = "nextPage"
        ok = pcall(AH.RequestMoreBrowseResults)
    end
    scan.sending = false
    if not ok and running == scan then
        Finish("The Auction House rejected the request. Try scanning again.")
    end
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
    if not scan or (scan.state ~= "firstPage" and scan.state ~= "nextPage") then return end
    local complete = AH.HasFullBrowseResults()
    if scan.profession then
        local rows = AH.GetBrowseResults()
        -- A delayed event can still refer to the preceding batch.
        for _, row in ipairs(rows) do
            if not row.itemKey or not scan.batchIDs[row.itemKey.itemID] then return end
        end
        if complete then
            Collect(scan, rows, scan.batchIDs)
            for id in pairs(scan.batchIDs) do scan.checked[id] = true end
            scan.batches = scan.batches + 1
            scan.batch, scan.batchIDs, scan.retried = nil, nil, nil
            scan.state = "start"
        elseif #rows > scan.rowCount then
            scan.state, scan.rowCount = "more", #rows
        else
            return
        end
        local now = GetTime()
        scan.deadline = now + RESPONSE_TIMEOUT
        if now >= scan.nextProgress then
            scan.nextProgress = now + PROGRESS_INTERVAL
            addon.OnScanStatus(("%s · %d batches · %d listed"):format(scan.label, scan.batches, scan.count))
        end
        ScheduleAdvance(scan)
        return
    end
    -- UPDATED and the final result are authoritative. ADDED carries just the new rows.
    -- Rebuilding on a full update avoids counting earlier pages twice.
    if complete or event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or scan.state == "firstPage" then
        local rows = AH.GetBrowseResults()
        if not complete and #rows <= scan.rowCount then return end
        scan.prices, scan.count, scan.rowCount = {}, 0, #rows
        Collect(scan, rows)
    else
        if not added or #added == 0 then return end
        Collect(scan, added)
        scan.rowCount = scan.rowCount + #added
    end
    scan.pages = scan.pages + 1
    local now = GetTime()
    if complete then
        if scan.count == 0 then
            Finish("No crafting prices returned. Try scanning again.")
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

function addon.ToggleScan(profession)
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
    if profession and (not AH.SearchForItemKeys or not AH.MakeItemKey or not C_Item or not C_Item.GetItemInfo) then
        addon.OnScanStatus("Profession scans are unavailable on this client. Use Scan All.")
        return
    end
    local now = GetTime()
    running = {
        prices = {}, count = 0, rowCount = 0, pages = 0, state = "start",
        startedAt = now, deadline = now + RESPONSE_TIMEOUT, nextProgress = now,
    }
    if profession then
        running.profession = profession
        for _, p in ipairs(addon.professions) do
            if p[1] == profession then running.label = p[2]; break end
        end
        local targets = addon.ProfessionScanItems(profession, addon.GetSkill(186) or 0,
            TradeSkillCompassCharacterDB.includeDisenchant == true and addon.GetSkill(333) > 0)
        PrepareKeys(running, targets)
    end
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
    events:RegisterEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    events:RegisterEvent("AUCTION_HOUSE_CLOSED")
    events:RegisterEvent("AUCTION_HOUSE_DISABLED")
    events:SetScript("OnEvent", function(_, event, payload)
        if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
            Receive(event, payload)
        elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED" then
            if running then ScheduleAdvance(running) end
        elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
            local scan = running
            if scan and (scan.state == "firstPage" or scan.state == "nextPage") then
                if scan.retried then
                    Finish("The Auction House dropped the scan request again. Try scanning again.")
                else
                    -- Restart from page one since the server may already have advanced the cursor.
                    scan.retried, scan.state, scan.rowCount, scan.pages = true, "start", 0, 0
                    scan.deadline = GetTime() + RESPONSE_TIMEOUT
                    addon.OnScanStatus("The Auction House dropped a request. Retrying the scan…")
                    ScheduleAdvance(scan)
                end
            end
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
