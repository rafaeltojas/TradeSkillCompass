local addonName, addon = ...
local panel, plan, planOptions
local trainerOrigin, trainerFaction
local profession, professionName = 164, "Blacksmithing"
local tab, expanded, compareCash, allowGreen = "route", nil, false, true
local shoppingView, shoppingExpanded, specialtyExpanded = "all", nil, nil
local excluded, sharedStations = {}, {}
local Calculate, OpenPurchase, UpdatePurchaseWarning
local message, scanMessage, calculating, calculateAgain = nil, nil, false, false
local overtimeRank, overtimePending

local WIDTH, HEIGHT = 960, 666
local MAIN_X, LIST_WIDTH = 202, 722
local AH_RESALE_NOTE = "Estimate only. Uses the lowest asking price recorded for each item. Prices can change, and items may go unsold."
local TEXT_COLUMN, COUNT_OFFSET, PRICE_OFFSET, TOTAL_OFFSET = 104, -266, -139, -13
local COLORS = {
    surface = {0.088, 0.074, 0.060},
    raised = {0.16, 0.125, 0.088},
    gold = {1, 0.82, 0.35},
    goldShade = {0.27, 0.20, 0.10},
    text = {0.97, 0.94, 0.87},
    muted = {0.80, 0.76, 0.67},
    quiet = {0.57, 0.54, 0.47},
    teal = {0.51, 0.82, 0.75},
    stripe = {0.12, 0.10, 0.078},
    alert = {0.95, 0.68, 0.44},
}
local AMOUNTS = {
    cash = {color = {1, 0.86, 0.42}, fill = {0.188, 0.155, 0.074}},
    resale = {color = COLORS.teal, fill = {0.086, 0.170, 0.170}},
    net = {color = COLORS.muted, fill = COLORS.surface},
    profit = {color = {0.55, 0.90, 0.57}, fill = {0.083, 0.172, 0.110}},
    loss = {color = {1, 0.52, 0.52}, fill = {0.196, 0.095, 0.103}},
    AH = {color = {0.78, 0.72, 1}, fill = {0.153, 0.121, 0.215}},
    Vendor = {color = {1, 0.72, 0.57}, fill = {0.200, 0.137, 0.116}},
    training = {color = COLORS.alert, fill = COLORS.raised},
    Unpriced = {color = COLORS.muted, fill = COLORS.surface},
}
local SHOPPING_SOURCES = {
    {"AH", "Auction House"},
    {"Vendor", "Vendors"},
    {"Bags", "In your bags"},
    {"Bank", "In your bank"},
    {"Unpriced", "Unpriced items"},
}

local function Money(copper, signed)
    if copper == nil then return "—" end
    local amount = math.floor(math.abs(copper) + 0.5)
    local sign = amount > 0 and (copper < 0 and "-" or signed and "+" or "") or ""
    if amount < 100 then return sign .. amount .. "c" end
    if amount < 10000 then return ("%s%ds %02dc"):format(sign, math.floor(amount / 100), amount % 100) end
    return ("%s%dg %02ds %02dc"):format(sign, math.floor(amount / 10000), math.floor(amount / 100) % 100, amount % 100)
end

local function AmountStyle(metric, value)
    if metric == "net" and value and math.abs(value) >= 0.5 then
        return value < 0 and AMOUNTS.loss or AMOUNTS.profit
    end
    return AMOUNTS[metric]
end

local function Name(item)
    return C_Item.GetItemNameByID(item) or addon.itemNames[item] or ("Item #%d"):format(item)
end

local function RequirementNote(requirements)
    local names = {}
    for _, requirement in pairs(requirements) do
        local name = requirement.name
        if requirement.skill then
            name = ("%s (%s %d to %s)"):format(name, requirement.profession, requirement.skill,
                requirement.item and "craft" or "place")
        end
        names[#names + 1] = name
    end
    if #names == 0 then return end
    table.sort(names)
    return "Requires " .. table.concat(names, " · ")
end

local function Label(parent, font, width, color)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetWidth(width)
    label:SetJustifyH("LEFT")
    label:SetTextColor(unpack(color or COLORS.text))
    return label
end

local function Fill(parent, layer, color, inset, sublevel)
    local texture = parent:CreateTexture(nil, layer, nil, sublevel or 0)
    texture:SetPoint("TOPLEFT", parent, "TOPLEFT", inset or 0, -(inset or 0))
    texture:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -(inset or 0), inset or 0)
    texture:SetColorTexture(color[1], color[2], color[3], 1)
    return texture
end

local function Atlas(parent, layer, name, inset)
    local art = parent:CreateTexture(nil, layer)
    art:SetAtlas(name, false)
    art:SetPoint("TOPLEFT", inset or 0, -(inset or 0))
    art:SetPoint("BOTTOMRIGHT", -(inset or 0), inset or 0)
    return art
end

local function AuctionWindow(parent, name, title)
    local frame = CreateFrame("Frame", name, parent, "PortraitFrameTemplate")
    -- Native rock and frame art can contain alpha. Back all of it with solid color.
    Fill(frame, "BACKGROUND", COLORS.surface, 0, -8)
    frame:SetTitle(title)
    frame:SetPortraitToAsset("Interface\\AddOns\\" .. addonName .. "\\CompassIcon")
    frame.CloseButton:SetScript("OnClick", function() frame:Hide() end)
    return frame
end

local function AuctionInset(parent, backgroundAtlas)
    local frame = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
    Fill(frame, "BACKGROUND", COLORS.surface, 0, -8)
    if backgroundAtlas then Atlas(frame, "BACKGROUND", backgroundAtlas, 3) end
    return frame
end

local function Button(parent, title, width, height, click, primary)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, height)
    button:SetNormalFontObject(primary and GameFontNormal or GameFontHighlight)
    button:SetText(title)
    button:SetScript("OnClick", click)
    return button
end

local function SetSelected(button, selected)
    if selected and button:IsEnabled() then button:LockHighlight() else button:UnlockHighlight() end
end

local function FramedIcon(parent, texture, size, x)
    local icon = parent:CreateTexture(nil, "OVERLAY")
    icon:SetSize(size, size)
    icon:SetPoint("LEFT", x, 0)
    icon:SetTexture(texture)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local rim = parent:CreateTexture(nil, "OVERLAY", nil, 1)
    rim:SetAtlas("auctionhouse-itemicon-small-border", false)
    rim:SetSize(size + 2, size + 2)
    rim:SetPoint("CENTER", icon, "CENTER")
    return icon
end

local function AddHint(frame, title, detail)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(detail, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
end

local function SortedPurchases(buys)
    local sorted = {}
    for _, purchase in pairs(buys) do sorted[#sorted + 1] = purchase end
    table.sort(sorted, function(a, b)
        if a.source ~= b.source then return a.source < b.source end
        return Name(a.id) < Name(b.id)
    end)
    return sorted
end

local function GroupPurchases(buys)
    local groups = {
        AH = {items = {}, cost = 0},
        Vendor = {items = {}, cost = 0},
        Bags = {items = {}},
        Bank = {items = {}},
        Unpriced = {items = {}},
    }
    for _, purchase in ipairs(SortedPurchases(buys)) do
        local group = purchase.price and groups[purchase.source] or groups.Unpriced
        group.items[#group.items + 1] = purchase
        if group.cost then group.cost = group.cost + purchase.total end
    end
    return groups
end

local function PurchaseNote(purchase)
    if purchase.source == "Unpriced" then return "Stock or price unavailable" end
    if purchase.limited then return "Limited stock · check availability" end
    if purchase.own then return "Includes your listings" end
    if purchase.estimated then return "Minimum price only" end
end

local function PriceScanHint()
    return addon.UsingAuctionatorPrices() and "Run a Full Scan in Auctionator, then click Refresh Prices."
        or "Open the Auction House and scan this profession or all professions."
end

local function PlanStatus()
    if tab == "trainers" then
        local skill, cap = addon.GetSkill(profession)
        if skill > 0 and cap then
            return ("%s · %d/%d on this character"):format(professionName, skill, cap), COLORS.gold
        end
        return "Training locations for both factions.", COLORS.muted
    end
    if message then return message, COLORS.muted end
    if plan then
        if plan.reached == plan.start then
            return PriceScanHint() .. " Check which recipes are available.", COLORS.alert
        end
        local notes = {}
        if plan.reached < plan.target then
            notes[#notes + 1] = ("Partial route · %d of %d skill"):format(plan.reached, plan.target)
        end
        if plan.unpriced then notes[#notes + 1] = "Totals exclude unavailable quantities" end
        if plan.estimated then
            notes[#notes + 1] = planOptions.priceSource == "Auctionator"
                and "Auctionator minimum prices · listing quantities unverified"
                or "Minimum-price estimate · Calculate at the AH for tiers"
        end
        if plan.priceCheckNote then notes[#notes + 1] = plan.priceCheckNote end
        if plan.unknownFees > 0 then
            notes[#notes + 1] = ("%d training costs unknown"):format(plan.unknownFees)
        end
        if planOptions and (planOptions.pendingValues or 0) > 0 then
            notes[#notes + 1] = ("Loading data for %d crafted items"):format(planOptions.pendingValues)
        end
        if planOptions and (planOptions.unavailableValues or 0) > 0 then
            notes[#notes + 1] = ("Missing data for %d crafted items · returns may be incomplete"):format(planOptions.unavailableValues)
        end
        if #notes > 0 then return table.concat(notes, "  ·  "), COLORS.alert end
        if tab == "specialty" then
            return "AH estimates use active listing prices and a 5% fee. Listed quantity is current supply.", COLORS.muted
        end
    end
    local hint = plan and plan.depthAt and ("AH tiers checked · %s"):format(date("%d %b %H:%M", plan.depthAt))
        or tab == "route" and "Click a step to see materials and alternative recipes."
        or "Unit prices are weighted averages."
    return hint, COLORS.muted
end

local function SetCard(card, title, cost, metric)
    local amount = AmountStyle(metric, cost)
    card.label:SetText(title)
    card.label:SetTextColor(unpack(amount.color))
    card.value:SetText(Money(cost, metric == "net"))
    card.value:SetTextColor(unpack(amount.color))
    card.fill:SetColorTexture(unpack(amount.fill))
end

local function OvertimeRankForPlan()
    return TradeSkillCompassCharacterDB.includeWorkingOvertime ~= false and overtimeRank or 0
end

local function UpdateOvertimeButton()
    local button = panel.overtime
    local rank = overtimeRank or 0
    local applied = OvertimeRankForPlan()
    local label
    if overtimeRank == nil then
        label = overtimePending and "Working Overtime · Apply pending" or "Working Overtime · Unavailable"
    elseif rank > 0 and applied == 0 then
        label = ("Working Overtime · %d/5 · Off"):format(rank)
    else
        label = ("Working Overtime · %d/5 · +%d%%"):format(rank, addon.WorkingOvertimePercent(rank))
    end
    button:SetText(label)
    button:SetEnabled(rank > 0)
    SetSelected(button, applied > 0)
end

local function UpdateTableHeader()
    local columns = panel.columns
    local specialty = tab == "specialty"
    local route = tab == "route" or specialty
    local stages = route or shoppingView == "steps"
    local trainers = tab == "trainers"
    columns.frame:SetShown(plan ~= nil or trainers)
    local start = stages and not trainers and TEXT_COLUMN - 8 or 0
    columns.title:SetPoint("LEFT", columns.frame, "LEFT", start, 0)
    columns.title:SetWidth((trainers and LIST_WIDTH or LIST_WIDTH + COUNT_OFFSET - 60) - start)
    columns.count:SetShown(not trainers)
    columns.price:SetShown(not trainers)
    columns.total:SetShown(not trainers)
    if trainers then
        columns.skill:Hide()
        columns.title:SetText("Rank and training location")
        return
    end
    columns.skill:SetShown(stages)
    columns.title:SetText(route and "Recipe" or (stages and "Step / item" or "Item"))
    columns.count:SetText(specialty and "Listed" or route and "Crafts" or "Qty")
    columns.price:SetText(specialty and "First craft" or route and "Cash" or "Avg. unit price")
    columns.total:SetText(specialty and "Est. AH net" or route and "Net" or "Subtotal")
    columns.price.Text:SetTextColor(unpack(route and AMOUNTS.cash.color or COLORS.muted))
    columns.total.Text:SetTextColor(unpack(route and AMOUNTS.net.color or COLORS.text))
end

local function UpdateHeader()
    if not panel then return end
    local snapshot = addon.GetPriceSnapshot()
    local usingAuctionator = addon.UsingAuctionatorPrices()
    if usingAuctionator then
        panel.scanInfo:SetText(snapshot and ("Auctionator · %d saved prices"):format(snapshot.count)
            or "Auctionator · no saved prices")
    elseif snapshot and snapshot.professionScans then
        local at = snapshot.professionScans[profession] or snapshot.fullAt
        panel.scanInfo:SetText(at and (professionName .. " · " .. date("%d %b %H:%M", at))
            or (professionName .. " · no scan yet"))
    elseif snapshot then
        panel.scanInfo:SetText(("Saved prices · %s · %d items"):format(date("%d %b %H:%M", snapshot.at), snapshot.count))
    else
        panel.scanInfo:SetText("No auction prices saved")
    end
    local scanning = addon.IsScanning()
    local shopping = addon.IsPurchaseQueueActive()
    panel.priceSource:SetText(usingAuctionator and "Source: Auctionator" or "Source: Compass")
    panel.priceSource:SetEnabled(addon.HasAuctionatorPriceAPI() and not scanning and not calculating and not shopping)
    SetSelected(panel.priceSource, usingAuctionator)
    panel.scanProfession:SetShown(not usingAuctionator)
    panel.scanProfession:SetText("Scan " .. professionName)
    panel.scanProfession:SetEnabled(not scanning and not calculating and not shopping)
    panel.scanButton:SetText(scanning and "Cancel Scan" or usingAuctionator and "Refresh Prices" or "Scan All")
    panel.scanButton:SetEnabled(scanning or (not calculating and not shopping))
    panel.scanStatus:SetText(scanMessage or "")
    local status, statusColor = PlanStatus()
    panel.status:SetText(status)
    panel.status:SetTextColor(unpack(statusColor))
    panel.professionName:SetText(professionName)
    UpdateOvertimeButton()
    local canDisenchant = addon.GetSkill(333) > 0
    panel.disenchant:SetEnabled(canDisenchant)
    panel.disenchant:SetChecked(canDisenchant and TradeSkillCompassCharacterDB.includeDisenchant == true)
    panel.disenchantLabel:SetTextColor(unpack(canDisenchant and COLORS.text or COLORS.quiet))
    local canAuction = addon.HasAuctionatorPriceAPI()
    panel.resale:SetEnabled(canAuction)
    panel.resale:SetChecked(canAuction and TradeSkillCompassCharacterDB.auctionResale == true)
    panel.resaleLabel:SetTextColor(unpack(canAuction and COLORS.text or COLORS.quiet))
    panel.sharedStations:SetChecked(sharedStations[profession] == true)
    local checking = addon.IsCheckingPrices()
    panel.calculate:SetText(checking and "Stop price check" or calculating and "Calculating…" or "Calculate route")
    panel.calculate:SetEnabled(checking or ((snapshot ~= nil or usingAuctionator) and not calculating and not scanning))
    panel.reset:SetEnabled(not calculating)
    for id, button in pairs(panel.professions) do
        button.mark:SetShown(id == profession)
        button.label:SetTextColor(unpack(id == profession and COLORS.text or COLORS.gold))
    end
    SetSelected(panel.netMode, not compareCash)
    SetSelected(panel.cashMode, compareCash)
    panel.buyRange:SetEnabled(not scanning and not calculating and plan ~= nil and plan.reached > plan.start)
    for key, button in pairs(panel.tabs) do
        if key == tab then PanelTemplates_SelectTab(button) else PanelTemplates_DeselectTab(button) end
    end
    SetSelected(panel.allItems, shoppingView == "all")
    SetSelected(panel.byStep, shoppingView == "steps")
    if tab == "shopping" then
        local groups = panel.shoppingGroups
        SetCard(panel.cashCard, "Auction House", groups and groups.AH.cost, "AH")
        SetCard(panel.vendorCard, "Vendors", groups and groups.Vendor.cost, "Vendor")
        SetCard(panel.netCard, "Total upfront", plan and plan.gross, "cash")
    else
        SetCard(panel.cashCard, "Cash needed", plan and plan.gross, "cash")
        local includeDisenchant = planOptions and planOptions.includeDisenchant
        if plan and planOptions.auctionResale then
            SetCard(panel.vendorCard, "Est. AH return", plan.auction, "resale")
        else
            SetCard(panel.vendorCard, includeDisenchant and "Estimated return" or "Vendor return",
                plan and plan.vendor + plan.disenchant, "resale")
        end
        SetCard(panel.netCard, "Net result", plan and -plan.net, "net")
    end
    UpdateTableHeader()
    if panel.purchaseCover and panel.purchaseCover:IsShown() and panel.purchaseBox.search:IsShown() then
        UpdatePurchaseWarning(panel.purchaseBox)
    end
end

local function NumberColumn(parent, width, edge)
    local label = Label(parent, "GameFontHighlightSmall", width, COLORS.muted)
    label:SetPoint("RIGHT", edge, 0)
    label:SetJustifyH("RIGHT")
    label:SetWordWrap(false)
    return label
end

local function AddLine(title, kind, data)
    local index = panel.lineCount + 1
    panel.lineCount = index
    local row = panel.rows[index]
    if not row then
        row = CreateFrame("Button", nil, panel.content)
        row:SetWidth(LIST_WIDTH)
        row.fill = Fill(row, "BACKGROUND", COLORS.surface)
        Atlas(row, "BORDER", index % 2 == 0 and "auctionhouse-rowstripe-2" or "auctionhouse-rowstripe-1")
        Atlas(row, "HIGHLIGHT", "auctionhouse-ui-row-highlight"):SetBlendMode("ADD")
        row.selection = Atlas(row, "ARTWORK", "auctionhouse-ui-row-select")
        row.selection:SetBlendMode("ADD")
        row.marker = row:CreateTexture(nil, "ARTWORK")
        row.marker:SetSize(16, 16)
        row.marker:SetPoint("LEFT", 12, 0)
        row.range = Label(row, "GameFontHighlightSmall", 64, COLORS.gold)
        row.range:SetPoint("LEFT", 36, 0)
        row.range:SetWordWrap(false)
        row.left = Label(row, "GameFontHighlight", 280)
        row.left:SetWordWrap(true)
        row.note = Label(row, "GameFontHighlightSmall", 280, COLORS.muted)
        row.note:SetWordWrap(true)
        row.quantity = NumberColumn(row, 57, COUNT_OFFSET)
        row.price = NumberColumn(row, 113, PRICE_OFFSET)
        row.total = NumberColumn(row, 113, TOTAL_OFFSET)
        row:SetScript("OnClick", function(self)
            if self.action then
                self.action(self)
            elseif self.item and IsModifiedClick("CHATLINK") then
                local link = select(2, C_Item.GetItemInfo(self.item))
                if link then ChatEdit_InsertLink(link) end
            end
        end)
        row:SetScript("OnEnter", function(self)
            if self.item then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetItemByID(self.item)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        end)
        panel.rows[index] = row
    end
    data = data or {}
    local isStep = kind == "step"
    local isPurchase = kind == "purchase"
    local width = (isStep or isPurchase) and (LIST_WIDTH + COUNT_OFFSET - 67)
        or (data.price ~= nil and LIST_WIDTH + PRICE_OFFSET - 125)
        or (data.total ~= nil and LIST_WIDTH + TOTAL_OFFSET - 125 or LIST_WIDTH - 20)
    local left = data.range and TEXT_COLUMN or data.indent or 15
    row.left:SetWidth(width - left)
    row.left:SetText(title)
    row.note:SetWidth(width - left)
    row.note:SetText(data.note or "")
    row.note:SetTextColor(unpack(data.warning and COLORS.alert or COLORS.muted))
    row.note:SetShown(data.note ~= nil)

    local textHeight = row.left:GetStringHeight()
    local height = math.max(isStep and 37 or 27, textHeight + (data.note and row.note:GetStringHeight() + 19 or 13))
    row.left:ClearAllPoints()
    if data.note then
        row.left:SetPoint("TOPLEFT", left, -8)
        row.note:SetPoint("TOPLEFT", left, -11 - textHeight)
    else
        row.left:SetPoint("LEFT", left, 0)
    end
    row:SetHeight(height)
    row:SetPoint("TOPLEFT", 0, -panel.contentHeight)
    row.offset = panel.contentHeight
    panel.contentHeight = panel.contentHeight + height + (isStep and 3 or 1)

    if isStep then
        row.marker:SetTexture(data.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    end
    row.marker:SetShown(isStep)
    row.selection:SetShown(data.open == true)
    row.range:SetText(data.range or "")
    row.range:SetShown(data.range ~= nil)
    row.quantity:SetText(data.quantity or "")
    row.price:SetText((data.price ~= nil or isPurchase) and Money(data.price) or "")
    row.total:SetText((data.total ~= nil or isPurchase) and Money(data.total, data.metric == "net") or "")
    row.price:SetTextColor(unpack((isStep or data.upfront) and AMOUNTS.cash.color or COLORS.muted))
    local amount = AmountStyle(data.metric, data.total)
    row.total:SetTextColor(unpack(amount and amount.color or COLORS.text))
    row.left:SetTextColor(unpack(kind == "option" and COLORS.teal or kind == "detail" and COLORS.muted
        or kind == "section" and amount and amount.color or COLORS.text))
    local background = (isStep or kind == "section") and COLORS.raised or (index % 2 == 0 and COLORS.stripe or COLORS.surface)
    if data.open then background = COLORS.goldShade end
    row.fill:SetColorTexture(unpack(background))
    if row.item ~= data.item and GameTooltip:IsOwned(row) then GameTooltip:Hide() end
    row.action, row.item = data.action, data.item
    row:EnableMouse(data.action ~= nil or data.item ~= nil)
    row:Show()
    return row
end

local function AddPurchaseLine(purchase, indent)
    local source = purchase.detail or (purchase.source ~= "AH" and purchase.source ~= "Unpriced" and purchase.source)
    local note = PurchaseNote(purchase)
    if source then note = note and source .. "  ·  " .. note or source end
    if tab == "route" then
        AddLine(("%d × %s"):format(purchase.quantity, Name(purchase.id)), "detail", {
            price = purchase.total, upfront = true,
            item = purchase.id, indent = indent, note = note,
        })
        return
    end
    AddLine(Name(purchase.id), "purchase", {
        quantity = tostring(purchase.quantity), price = purchase.price,
        total = purchase.total,
        item = purchase.id, metric = purchase.source, indent = indent,
        note = note,
    })
end

local function StepRange(step)
    if step.from == step.to then return tostring(step.from) end
    return ("%d–%d"):format(step.from, step.to)
end

local function StepTitle(step)
    if step.preparation then return step.name end
    local estimate = step.chance == 1 and not step.estimatedComponentGain and tostring(step.crafts) or "~" .. step.crafts
    return ("%s × %s"):format(step.name, estimate)
end

local function CraftCount(step)
    if step.preparation then return end
    return (step.chance == 1 and not step.estimatedComponentGain and "" or "~") .. step.crafts
end

local function ComponentNote(step, expandedStep)
    local lines = {}
    if step.keep then
        lines[#lines + 1] = ("Keep %d × %s for later steps."):format(step.keep, Name(step.recipe.output))
    end
    if step.laterCrafts then
        lines[#lines + 1] = ("%d crafts in total (%d here + %d later)."):format(
            step.crafts + step.laterCrafts, step.crafts, step.laterCrafts)
    end
    local uses, makes = {}, {}
    for item, quantity in pairs(step.fromEarlier or {}) do
        uses[#uses + 1] = ("%d × %s"):format(quantity, Name(item))
    end
    for _, id in ipairs(step.componentOrder or {}) do
        local casts = step.components[id]
        local recipe = addon.recipeByID[id]
        local text = ("%d × %s"):format(casts * recipe.yield, recipe.name)
        if recipe.yield > 1 then text = ("%s (%d crafts)"):format(text, casts) end
        makes[#makes + 1] = text
    end
    if not expandedStep and #uses + #makes > 2 then
        lines[#lines + 1] = "Expand to see which components to keep or make."
    else
        table.sort(uses)
        if #uses > 0 then lines[#lines + 1] = "Use from earlier steps · " .. table.concat(uses, ", ") end
        if #makes > 0 then lines[#lines + 1] = "Make first · " .. table.concat(makes, ", ") end
    end
    if step.componentSkill and math.floor(step.componentSkill) > step.from then
        lines[#lines + 1] = ("Estimated skill after making components: %d."):format(math.floor(step.componentSkill))
    end
    if #lines > 0 then return table.concat(lines, "\n") end
end

local function StepNote(step, requirement, open)
    local components = ComponentNote(step, open)
    if requirement and components then return requirement .. "\n" .. components end
    return requirement or components
end

local function AddRecipePurchase(step)
    if not step.recipe then return end
    AddLine("Shop this recipe", "option", {
        indent = TEXT_COLUMN,
        action = function() OpenPurchase(step) end,
    })
end

local Render

local function FindStep(steps, previous)
    if not previous then return end
    for index, step in ipairs(steps) do
        if step.from == previous.from and step.to == previous.to and step.name == previous.name
            and (not previous.recipe or step.recipe and step.recipe.id == previous.recipe.id) then
            return index
        end
    end
end

local function ToggleStep(index, row)
    local position = row.offset - panel.scroll:GetVerticalScroll()
    if tab == "route" then
        expanded = expanded ~= index and index or nil
    elseif tab == "specialty" then
        specialtyExpanded = specialtyExpanded ~= index and index or nil
    else
        shoppingExpanded = shoppingExpanded ~= index and index or nil
    end
    Render(false)
    local target = panel.stepOffsets[index] - position
    panel.scroll:SetVerticalScroll(math.max(0, math.min(target, panel.scroll:GetVerticalScrollRange())))
end

local function ShowEssenceConversions(scope, indent)
    for lesser, count in pairs(scope.splits or {}) do
        local greater = addon.greaterEssence[lesser]
        AddLine(("Split %d × %s into %d × %s"):format(count, Name(greater), 3 * count, Name(lesser)),
            "detail", {indent = indent, item = greater})
    end
    for lesser, count in pairs(scope.combines or {}) do
        local greater = addon.greaterEssence[lesser]
        AddLine(("Combine %d × %s into %d × %s"):format(3 * count, Name(lesser), count, Name(greater)),
            "detail", {indent = indent, item = lesser})
    end
end

local function RankHint(step)
    if not step.trainingRank then return end
    local rank = addon.GetTrainingRank(profession, step.trainingRank / 75, trainerFaction, trainerOrigin)
    return rank and rank.detail or step.detail
end

local function EachTrainingFee(step, show, skipSpell)
    if step.trainingRank and step.training then show("Rank training", step.training, RankHint(step)) end
    for _, lesson in ipairs(step.lessons or {}) do
        local label = lesson.fee == nil and "Trainer fee unavailable" or lesson.source
        local location, _, _, capital = addon.FindTrainer(lesson.spell, trainerFaction, trainerOrigin)
        local hint = location and ((capital and "Capital trainer · " or "Trainer · ") .. location)
            or "Trainer location not recorded for your faction."
        if lesson.spell ~= skipSpell then show(label .. " · " .. lesson.name, lesson.fee, hint) end
    end
end

local function ShowTrainingFees(step, skipSpell)
    EachTrainingFee(step, function(label, fee, hint)
        AddLine(label, "detail", {indent = TEXT_COLUMN, total = fee, metric = "training", note = hint})
    end, skipSpell)
end

local function ShowRecipeSources(recipe, skill, step)
    if not recipe then return end
    for _, source in ipairs(addon.RecipeLearningSources(recipe, skill, planOptions, trainerOrigin)) do
        local title = source.title
        if source.item then title = title .. " · " .. Name(source.item) end
        if source.skill then title = title .. (" · skill %d"):format(source.skill) end
        if source.selected and step then
            local planned = source.method == "trainer" and step.lessons or
                source.item and (step.buys["AH:" .. source.item] or step.buys["Vendor:" .. source.item])
            if planned then title = title .. " · planned" end
        end
        local fee
        if source.method == "trainer" and step then
            for _, lesson in ipairs(step.lessons or {}) do
                if lesson.spell == recipe.id then
                    fee = lesson.fee
                    if fee == nil then title = title .. " · fee unknown" end
                end
            end
        end
        AddLine(title, "detail", {indent = TEXT_COLUMN, item = source.item, note = source.note, total = fee, metric = "training"})
    end
end

local function ShowRoute()
    if #plan.steps == 0 then
        AddLine(("No eligible recipe with complete prices at skill %d."):format(plan.start), "detail")
    end
    for index, step in ipairs(plan.steps) do
        local open = expanded == index
        local requirement = RequirementNote(step.requirements)
        panel.stepOffsets[index] = panel.contentHeight
        AddLine(step.name, "step", {
            range = StepRange(step), quantity = CraftCount(step), price = step.gross,
            total = step.returned - step.gross, metric = "net", open = open,
            note = StepNote(step, RankHint(step) or requirement, open),
            warning = step.trainingRank or requirement ~= nil,
            action = function(row) ToggleStep(index, row) end,
        })
        if open then
            AddRecipePurchase(step)
            local recipe = step.recipe or step.toolRecipe
            ShowRecipeSources(recipe, step.from, step)
            if step.preparation and step.detail and not step.trainingRank then
                AddLine(step.detail, "detail", {indent = TEXT_COLUMN})
            end
            ShowTrainingFees(step, recipe and recipe.id)
            ShowEssenceConversions(step, TEXT_COLUMN)
            for _, purchase in ipairs(SortedPurchases(step.buys)) do AddPurchaseLine(purchase, TEXT_COLUMN) end
            if not step.preparation then
                local selling = step.recover == "auction"
                local returnLabel = selling and ("Est. AH return · %d to sell"):format(step.sellQuantity)
                    or step.recover == "disenchant" and "Estimated disenchant return" or "Vendor return"
                if step.sellQuantity == 0 then returnLabel = "Reserved for later crafts" end
                if planOptions.auctionResale and not step.recipe.output then returnLabel = "No item to auction" end
                AddLine(returnLabel, "detail", {
                    indent = TEXT_COLUMN, total = step.returned, metric = "resale",
                    note = (step.noAuctionPrice and "No Auctionator quote. " or "")
                        .. ("End-of-step skill-up chance ~%d%%"):format(math.floor(step.chance * 100 + 0.5)),
                })
                if step.sellQuantity and step.sellQuantity > 0 and step.recover ~= "vendor" then
                    AddLine("Vendor alternative", "detail", {
                        indent = TEXT_COLUMN, total = step.vendorValue, metric = "resale",
                    })
                end
                if step.disenchantValue and step.sellQuantity > 0 and step.recover ~= "disenchant" then
                    AddLine("Estimated disenchant alternative", "detail", {
                        indent = TEXT_COLUMN, total = step.disenchantValue, metric = "resale",
                    })
                end
                for _, alternative in ipairs(step.alternatives or {}) do
                    local alternativeRequirement = RequirementNote(addon.GetRecipeRequirements(alternative.recipe))
                    AddLine(("Use %s × ~%d instead"):format(alternative.recipe.name, alternative.crafts), "option", {
                        indent = TEXT_COLUMN, price = compareCash and alternative.cash or nil, upfront = compareCash,
                        total = not compareCash and alternative.balance or nil, metric = "net",
                        note = alternativeRequirement, warning = alternativeRequirement ~= nil,
                        action = function()
                            addon.RefreshInventory(planOptions)
                            plan = addon.ReplaceStep(profession, plan, step, alternative.recipe, planOptions)
                            Render(false)
                        end,
                    })
                end
                AddLine("Skip this recipe and recalculate", "option", {
                    indent = TEXT_COLUMN,
                    action = function()
                        excluded[profession] = excluded[profession] or {}
                        excluded[profession][step.recipe.id] = true
                        Calculate()
                    end,
                })
            end
        end
    end
end

local function ShowSpecialties()
    if #plan.specialties == 0 then
        if plan.target < 250 then
            AddLine("Set a skill target of 250 or higher to see specialized crafts.", "detail")
        else
            AddLine("No specialty offers with usable prices for this range.", "detail",
                {note = PriceScanHint()})
        end
    end
    for index, offer in ipairs(plan.specialties) do
        local open = specialtyExpanded == index
        local requirement = RequirementNote(addon.GetRecipeRequirements(offer.recipe))
        local note = (offer.available and "" or "Requires ") .. offer.specialty
        if requirement then note = note .. "\n" .. requirement end
        panel.stepOffsets[index] = panel.contentHeight
        AddLine(offer.recipe.name, "step", {
            range = ("%d–%d"):format(offer.from, offer.to),
            quantity = offer.listed and tostring(offer.listed), price = offer.cash, total = offer.net,
            metric = "net", open = open, item = offer.recipe.output,
            note = note, warning = requirement ~= nil,
            action = function(row) ToggleStep(index, row) end,
        })
        if open then
            ShowRecipeSources(offer.recipe, offer.from)
            AddLine("Estimated AH proceeds per craft", "detail", {
                indent = TEXT_COLUMN, total = offer.proceeds, metric = "AH",
                note = offer.estimated and "Some input costs use minimum prices from the saved scan." or nil,
            })
            if offer.unlock > 0 or offer.unknownFee then
                AddLine(offer.unknownFee and "Training fee unavailable" or "One-time recipe cost included",
                    "detail", {indent = TEXT_COLUMN, total = offer.unlock > 0 and offer.unlock or nil, metric = "training"})
            end
            local last = math.min(offer.to, plan.reached)
            if offer.available and offer.from < last then
                AddLine(("Use for skill %d–%d"):format(offer.from, last), "option", {
                    indent = TEXT_COLUMN,
                    action = function()
                        addon.RefreshInventory(planOptions)
                        plan = addon.ApplySpecialty(profession, plan, offer, planOptions)
                        expanded, shoppingExpanded, tab = nil, nil, "route"
                        Render(true)
                    end,
                })
            end
        end
    end
end

local function WriteGroups(groups, addHeading, addPurchase)
    for _, section in ipairs(SHOPPING_SOURCES) do
        local key, title = unpack(section)
        local group = groups[key]
        if #group.items > 0 then
            addHeading(title, group.cost, key)
            for _, purchase in ipairs(group.items) do addPurchase(purchase) end
        end
    end
end

local function TrainingTotal()
    local training = 0
    for _, step in ipairs(plan.steps) do training = training + (step.training or 0) end
    return training
end

local function ShowGroups(groups, indent)
    WriteGroups(groups, function(title, cost, metric)
        AddLine(title, "section", {total = cost, metric = metric, indent = indent})
    end, function(item) AddPurchaseLine(item, indent) end)
end

local function ShowShopping()
    panel.shoppingGroups = GroupPurchases(plan.shopping)
    if shoppingView == "all" then
        local requirement = RequirementNote(addon.GetRouteRequirements(plan))
        if requirement then
            AddLine("Crafting requirements", "detail", {note = requirement, warning = true})
        end
        local firstPurchase = panel.lineCount
        local training = TrainingTotal()
        if training > 0 then AddLine("Known training fees", "detail", {total = training, metric = "training"}) end
        ShowGroups(panel.shoppingGroups)
        ShowEssenceConversions(plan)
        if panel.lineCount == firstPurchase then AddLine("No purchases required for this route.", "detail") end
        return
    end

    for index, step in ipairs(plan.steps) do
        local open = shoppingExpanded == index
        local requirement = RequirementNote(step.requirements)
        panel.stepOffsets[index] = panel.contentHeight
        AddLine(StepTitle(step), "step", {
            range = StepRange(step), total = step.gross, metric = "cash", open = open,
            note = StepNote(step, RankHint(step) or requirement, open), warning = requirement ~= nil,
            action = function(row) ToggleStep(index, row) end,
        })
        if open then
            AddRecipePurchase(step)
            local recipe = step.recipe or step.toolRecipe
            ShowRecipeSources(recipe, step.from, step)
            ShowTrainingFees(step, recipe and recipe.id)
            if not step.lessons and not step.training and not next(step.buys) then
                AddLine("No purchases required for this step.", "detail", {indent = TEXT_COLUMN})
            end
            ShowGroups(GroupPurchases(step.buys), TEXT_COLUMN)
            ShowEssenceConversions(step, TEXT_COLUMN)
        end
    end
    if panel.lineCount == 0 then AddLine("No steps available for this range.", "detail") end
end

local function ShowTrainers()
    local faction = UnitFactionGroup("player")
    local skill, cap = addon.GetSkill(profession)
    local level = UnitLevel("player") or 0
    for index = 1, 4 do
        local rank = addon.GetTrainingRank(profession, index, faction, trainerOrigin)
        local status = skill > 0 and addon.TrainingStatus(rank, skill, cap, level)
        local title = ("%s  ·  %d–%d"):format(rank.name, math.max(1, rank.previous), rank.cap)
        if cap and cap >= rank.cap then title = title .. "  ·  Learned"
        elseif status == "required" then title = title .. "  ·  At cap — train now"
        elseif status == "level" then title = title .. ("  ·  At cap — reach level %d"):format(rank.level)
        elseif status == "available" then title = title .. "  ·  Available now" end
        local locations
        if rank.recommended then
            locations = "Train with " .. rank.recommended
        elseif rank.alliance then
            local horde, alliance = "Horde: " .. rank.horde, "Alliance: " .. rank.alliance
            locations = faction == "Alliance" and alliance .. "\n" .. horde or horde .. "\n" .. alliance
        else
            locations = "Both factions: " .. rank.horde
        end
        AddLine(title, "section", {note = rank.requirements .. "  ·  " .. rank.method .. "\n" .. locations, warning = status})
    end
end

Render = function(reset)
    if not panel then return end
    trainerOrigin, trainerFaction = addon.TrainerOrigin(), UnitFactionGroup("player")
    local previous = reset and 0 or panel.scroll:GetVerticalScroll()
    local showShopping = tab == "shopping" and plan ~= nil
    panel.shoppingActions:SetShown(showShopping)
    panel.reset:SetShown(tab == "route" and excluded[profession] ~= nil and next(excluded[profession]) ~= nil)
    local top = showShopping and -292 or -252
    panel.results:SetPoint("TOPLEFT", MAIN_X - 4, top)
    panel.lineCount, panel.contentHeight = 0, 0
    panel.shoppingGroups = nil
    panel.stepOffsets = {}
    panel.empty:SetShown(plan == nil and tab ~= "trainers")
    if tab == "trainers" then
        ShowTrainers()
    elseif plan then
        if tab == "route" then ShowRoute()
        elseif tab == "specialty" then ShowSpecialties()
        else ShowShopping() end
    elseif addon.GetPriceSnapshot() then
        panel.emptyTitle:SetText("Plan your leveling route")
        panel.emptyHint:SetText("Choose a profession and skill range, then click Calculate.")
    else
        panel.emptyTitle:SetText("Get auction prices")
        panel.emptyHint:SetText(PriceScanHint())
    end
    for index = panel.lineCount + 1, #panel.rows do panel.rows[index]:Hide() end
    panel.content:SetHeight(math.max(panel.scroll:GetHeight(), panel.contentHeight))
    panel.scroll:UpdateScrollChildRect()
    local range = panel.scroll:GetVerticalScrollRange()
    panel.scroll:SetVerticalScroll(math.min(previous, range))
    if panel.scroll.ScrollBar then panel.scroll.ScrollBar:SetShown(range > 0) end
    UpdateHeader()
end

function addon.OnTrainingUpdated()
    if panel and panel:IsShown() and tab == "trainers" then Render(false) end
end

local locationRefreshQueued
function addon.OnTrainerLocationChanged()
    if not panel or not panel:IsShown() or locationRefreshQueued then return end
    locationRefreshQueued = true
    C_Timer.After(0.2, function()
        locationRefreshQueued = false
        if panel:IsShown() then Render(false) end
    end)
end

local function CopyShopping()
    if not plan then return end
    local lines = {
        ("TradeSkill Compass · %s %d–%d"):format(professionName, plan.start, plan.reached),
        "Price source · " .. (planOptions.priceSource or "TradeSkill Compass"),
        ("Cash %s · Vendor return %s · Net %s"):format(Money(plan.gross), Money(plan.vendor), Money(-plan.net, true)),
    }
    if plan.disenchant > 0 then
        lines[#lines + 1] = "Estimated disenchant return · " .. Money(plan.disenchant)
    end
    if planOptions.auctionResale then
        lines[#lines + 1] = "Estimated AH return (Auctionator, after 5% fee) · " .. Money(plan.auction)
        lines[#lines + 1] = AH_RESALE_NOTE
    end
    if plan.unknownFees > 0 then
        lines[#lines + 1] = ("%d training cost(s) unavailable."):format(plan.unknownFees)
    end
    if plan.estimated then lines[#lines + 1] = "Some AH costs use minimum prices only." end
    if plan.unpriced then lines[#lines + 1] = "Totals exclude unavailable quantities." end
    local requirement = RequirementNote(addon.GetRouteRequirements(plan))
    if requirement then lines[#lines + 1] = requirement end
    local rank = planOptions.workingOvertimeRank or 0
    if rank > 0 then
        lines[#lines + 1] = ("Working Overtime · %d/5 · +%d%% estimated skill-up chance"):format(
            rank, addon.WorkingOvertimePercent(rank))
    end
    local function AddHeading(title, cost, hint)
        lines[#lines + 1] = "  " .. title .. (cost and " · " .. Money(cost) or "")
        if hint then lines[#lines + 1] = "    " .. hint end
    end
    local function AddPurchase(item)
        lines[#lines + 1] = ("    %d x %s (%s) · %s"):format(item.quantity, Name(item.id),
            item.detail or item.source, item.total and Money(item.total) or "unpriced")
    end
    local groups = panel.shoppingGroups
    lines[#lines + 1] = "\nPurchases for materials and plans · " .. Money(groups.AH.cost + groups.Vendor.cost)
    local training = TrainingTotal()
    if training > 0 then AddHeading("Known training fees", training) end
    WriteGroups(groups, AddHeading, AddPurchase)
    for _, step in ipairs(plan.steps) do
        lines[#lines + 1] = "\n" .. StepRange(step) .. " · " .. StepTitle(step) .. " · " .. Money(step.gross)
        local note = StepNote(step, RequirementNote(step.requirements), true)
        if note then lines[#lines + 1] = "  " .. note end
        EachTrainingFee(step, AddHeading)
        WriteGroups(GroupPurchases(step.buys), AddHeading, AddPurchase)
    end
    panel.copyBox:Show()
    panel.copyText:SetHeight(math.max(283, (#lines + #plan.steps + 4) * 15))
    panel.copyText:SetText(table.concat(lines, "\n"))
    panel.copyText:SetFocus()
    panel.copyText:HighlightText()
end

local function RunCalculation(work, ...)
    local ok, err = pcall(work, ...)
    if not ok then
        calculating, calculateAgain, plan, planOptions = false, nil, nil, nil
        message = "Could not calculate this route. Click Calculate route to retry."
        Render(true)
        geterrorhandler()(err)
    end
end

Calculate = function(checkPrices)
    if calculating then
        calculateAgain = checkPrices and "live" or "saved"
        if addon.IsCheckingPrices() then addon.CancelPriceCheck() end
        return
    end
    local snapshot = addon.RefreshPriceSnapshot()
    if not snapshot then
        plan, planOptions, message = nil, nil, nil
        Render(true)
        return
    end
    local startSkill, target = tonumber(panel.from:GetText()), tonumber(panel.to:GetText())
    if not startSkill or not target or startSkill < 1 or target > 300 or startSkill >= target then
        message = "Enter a start and target skill between 1 and 300."
        UpdateHeader()
        return
    end
    panel.from:ClearFocus()
    panel.to:ClearFocus()
    overtimeRank, overtimePending = addon.GetWorkingOvertimeRank()
    calculating = true
    message = snapshot.source == "Auctionator" and "Calculating with Auctionator prices…" or "Calculating with your saved scan…"
    UpdateHeader()
    local selected, useSharedStations = profession, sharedStations[profession]
    local function PricesReady(options)
        options.excluded = excluded[selected]
        options.allowSharedStations = useSharedStations
        local function BuildRoute(reason)
            calculating = false
            if calculateAgain or snapshot ~= addon.GetPriceSnapshot() then
                local nextCheck = calculateAgain
                calculateAgain = nil
                Calculate(nextCheck == "live")
                return
            end
            planOptions = options
            addon.RefreshInventory(options)
            plan = addon.PlanRoute(selected, startSkill, target, options)
            plan.priceCheckNote = reason
            expanded, shoppingExpanded, specialtyExpanded, message = nil, nil, nil, nil
            Render(true)
        end
        local function Complete(reason) RunCalculation(BuildRoute, reason) end
        if checkPrices and not calculateAgain and panel:IsShown() and snapshot == addon.GetPriceSnapshot() then
            local targets = addon.RoutePriceTargets(selected, startSkill, target, options)
            if addon.CheckPriceTiers(snapshot, targets, function(checked, total)
                message = ("Checking AH price tiers · %d/%d items"):format(checked, total)
                UpdateHeader()
            end, Complete) then return end
        end
        Complete()
    end
    local function Reprice(options)
        if calculating or not plan or planOptions ~= options or snapshot ~= addon.GetPriceSnapshot() then return end
        local priceCheckNote = plan.priceCheckNote
        addon.RefreshInventory(options)
        local oldSteps = plan.steps
        plan = addon.RepriceRoute(selected, plan, options)
        plan.priceCheckNote = priceCheckNote
        expanded = FindStep(plan.steps, oldSteps[expanded])
        shoppingExpanded = FindStep(plan.steps, oldSteps[shoppingExpanded])
        specialtyExpanded = nil
        Render(false)
    end
    RunCalculation(addon.PreparePlanOptions, selected, startSkill, target, compareCash, allowGreen, snapshot,
        function(options) RunCalculation(PricesReady, options) end,
        function(options) RunCalculation(Reprice, options) end)
end

local function TogglePriceSource()
    TradeSkillCompassCharacterDB.priceSource = not addon.UsingAuctionatorPrices() and "auctionator" or nil
    plan, planOptions, message, scanMessage = nil, nil, nil, nil
    panel.copyBox:Hide()
    Render(true)
    Calculate()
end

local function Edit(parent, value, x, y)
    local input = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    input:SetSize(56, 30)
    input:SetPoint("TOPLEFT", x, y)
    input:SetTextInsets(5, 5, 0, 0)
    input:SetFontObject(GameFontHighlight)
    input:SetJustifyH("CENTER")
    input:SetAutoFocus(false)
    input:SetNumeric(true)
    input:SetMaxLetters(3)
    input:SetText(value)
    input:SetScript("OnEscapePressed", input.ClearFocus)
    input:SetScript("OnEnterPressed", function() Calculate(true) end)
    return input
end

local function SelectProfession(id, label)
    profession, professionName = id, label
    local skill = addon.GetSkill(id)
    local startSkill = skill > 0 and skill < 300 and skill or 1
    panel.from:SetText(tostring(startSkill))
    if (tonumber(panel.to:GetText()) or 0) <= startSkill then
        panel.to:SetText("300")
    end
    panel.copyBox:Hide()
    plan, expanded, shoppingExpanded, message = nil, nil, nil, nil
    Render(true)
    if not addon.IsScanning() and (addon.GetPriceSnapshot() or addon.UsingAuctionatorPrices()) then Calculate() end
end

local function CreateCopyBox()
    local popup = AuctionWindow(panel, addonName .. "CopyBox", "Copy shopping list")
    popup:SetSize(626, 362)
    popup:SetPoint("CENTER")
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:EnableMouse(true)
    local hint = Label(popup, "GameFontHighlightSmall", 350, COLORS.muted)
    hint:SetPoint("TOPLEFT", 65, -39)
    hint:SetText("Press Ctrl+C to copy the selected text.")
    local inset = AuctionInset(popup, "auctionhouse-background-index")
    inset:SetPoint("TOPLEFT", 16, -64)
    inset:SetPoint("BOTTOMRIGHT", -16, 14)
    local scroll = CreateFrame("ScrollFrame", nil, inset, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -6)
    scroll:SetPoint("BOTTOMRIGHT", -25, 6)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetSize(560, 265)
    edit:SetPoint("TOPLEFT", scroll, "TOPLEFT")
    edit:SetMultiLine(true)
    edit:SetFontObject(GameFontHighlightSmall)
    edit:SetAutoFocus(false)
    edit:SetScript("OnEscapePressed", function() popup:Hide() end)
    popup:SetScript("OnHide", function() edit:ClearFocus() end)
    scroll:SetScrollChild(edit)
    panel.copyBox, panel.copyText = popup, edit
    popup:Hide()
end

local function PurchaseRange(box)
    local step = box.selection.step
    if step then return step.from, step.to end
    return tonumber(box.from:GetText()), tonumber(box.to:GetText())
end

local function SetPurchaseStatus(box, status)
    local requirement = box.requirement
    box.status:SetText(requirement and requirement .. "\n" .. status or status)
    box.status:SetTextColor(unpack(requirement and COLORS.alert or COLORS.muted))
    box:SetHeight(math.max(266, 218 + box.status:GetStringHeight()))
end

UpdatePurchaseWarning = function(box, refresh)
    local selection = box.selection
    if not selection then return end
    local reason
    if addon.IsScanning() then
        reason = "Waiting for the Auction House scan to finish."
    elseif addon.IsCheckingPrices() then
        reason = "Waiting for the current price check to finish."
    elseif calculating then
        reason = "Waiting for the route calculation to finish."
    elseif not plan or profession ~= selection.profession then
        reason = "The route changed. Close this window and select the recipe or range again."
    elseif plan ~= selection.plan then
        local index = FindStep(plan.steps, selection.step)
        if selection.step and not index then
            reason = "This recipe or its skill range changed. Close this window and select the step again."
        else
            selection.plan, selection.options, selection.step = plan, planOptions, plan.steps[index]
            refresh = true
        end
    end
    if not reason and not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
        reason = "Open the Auction House to find listings for these materials."
    end
    if not refresh and reason == box.blockReason then return reason end
    box.blockReason = reason
    box.search:SetEnabled(not reason)
    local from, to = PurchaseRange(box)
    local step = selection.step
    box.requirement = from and to and from < to and RequirementNote(
        step and step.requirements or addon.GetRouteRequirements(selection.plan, from, to))
    SetPurchaseStatus(box, reason or (box.requirement and "Check these requirements before buying materials."
        or "Find listings checks your bags and bank for materials you still need."))
    return reason
end

local function CreatePurchaseBox()
    local cover = CreateFrame("Frame", nil, panel)
    cover:SetAllPoints()
    cover:SetFrameStrata("FULLSCREEN_DIALOG")
    cover:EnableMouse(true)
    local box = AuctionWindow(cover, addonName .. "PurchaseBox", "Buy from Auction House")
    box:SetSize(558, 266)
    box:SetPoint("CENTER")
    box.scope = Label(box, "GameFontHighlight", 472, COLORS.text)
    box.scope:SetPoint("TOPLEFT", 65, -43)
    box.progress = Label(box, "GameFontHighlightSmall", 520, COLORS.muted)
    box.progress:SetPoint("TOPLEFT", 18, -71)
    box.item = Label(box, "GameFontNormalLarge", 520, COLORS.text)
    box.item:SetPoint("TOPLEFT", 18, -103)
    box.total = Label(box, "GameFontHighlight", 520, AMOUNTS.AH.color)
    box.total:SetPoint("TOPLEFT", 18, -129)
    box.status = Label(box, "GameFontHighlight", 520, COLORS.muted)
    box.status:SetPoint("TOPLEFT", 18, -157)
    box.status:SetWordWrap(true)

    box.fromLabel = Label(box, "GameFontHighlightSmall", 90, COLORS.muted)
    box.fromLabel:SetPoint("TOPLEFT", 18, -87)
    box.fromLabel:SetText("From skill")
    box.toLabel = Label(box, "GameFontHighlightSmall", 90, COLORS.muted)
    box.toLabel:SetPoint("TOPLEFT", 109, -87)
    box.toLabel:SetText("To skill")
    box.from, box.to = Edit(box, "1", 18, -103), Edit(box, "300", 109, -103)
    box.from:SetScript("OnTabPressed", function() box.to:SetFocus(); box.to:HighlightText() end)
    box.to:SetScript("OnTabPressed", function() box.from:SetFocus(); box.from:HighlightText() end)

    local function SearchSelection()
        if UpdatePurchaseWarning(box, true) then return end
        local selection = box.selection
        local from, to = PurchaseRange(box)
        addon.RefreshInventory(selection.options)
        local buys, errorText, requirements, buyFrom = addon.PlanPurchases(selection.profession, selection.plan,
            from, to, selection.options, selection.step, addon.GetSkill(selection.profession))
        if not buys then SetPurchaseStatus(box, errorText); return end
        box.requirement = RequirementNote(requirements)
        box.from:ClearFocus()
        box.to:ClearFocus()
        local scope = selection.step and selection.step.name or selection.label
        local ok, reason = addon.StartPurchaseQueue(SortedPurchases(buys), ("%s · Skill %d–%d"):format(scope, buyFrom, to),
            selection.options.prices)
        if not ok then SetPurchaseStatus(box, reason) end
    end
    box.from:SetScript("OnEnterPressed", SearchSelection)
    box.to:SetScript("OnEnterPressed", SearchSelection)
    box.from:SetScript("OnTextChanged", function() UpdatePurchaseWarning(box, true) end)
    box.to:SetScript("OnTextChanged", function() UpdatePurchaseWarning(box, true) end)
    box.close = box.CloseButton
    box.close:SetScript("OnClick", function()
        if addon.ClosePurchaseQueue() then cover:Hide() end
    end)
    box.search = Button(box, "Find listings", 156, 32, SearchSelection, true)
    box.search:SetPoint("BOTTOMRIGHT", -18, 16)
    box.action = Button(box, "Confirm purchase", 156, 32, addon.ActOnPurchase, true)
    box.action:SetPoint("BOTTOMRIGHT", -18, 16)
    box.skip = Button(box, "Skip item", 99, 32, addon.SkipPurchase)
    box.skip:SetPoint("BOTTOMLEFT", 18, 16)
    panel.purchaseCover, panel.purchaseBox = cover, box
    cover:RegisterEvent("AUCTION_HOUSE_SHOW")
    cover:RegisterEvent("AUCTION_HOUSE_CLOSED")
    cover:SetScript("OnEvent", function()
        C_Timer.After(0, function()
            if cover:IsShown() and box.search:IsShown() then UpdatePurchaseWarning(box) end
        end)
    end)
    cover:SetScript("OnHide", function() box.from:ClearFocus(); box.to:ClearFocus() end)
    cover:Hide()
end

OpenPurchase = function(step)
    if not plan or not planOptions then return end
    local box = panel.purchaseBox
    box.selection = {step = step, plan = plan, options = planOptions, profession = profession, label = professionName}
    box.from:SetText(tostring(plan.start))
    box.to:SetText(tostring(plan.reached))
    local range = not step
    box.fromLabel:SetShown(range)
    box.toLabel:SetShown(range)
    box.from:SetShown(range)
    box.to:SetShown(range)
    box.scope:SetText(step and (step.name .. " · Skill " .. StepRange(step)) or professionName)
    box.progress:Hide()
    box.item:Hide()
    box.total:Hide()
    box.action:Hide()
    box.skip:Hide()
    box.search:Show()
    box.close:Enable()
    UpdatePurchaseWarning(box, true)
    box:Show()
    panel.purchaseCover:Show()
end

function addon.OnPurchaseQueueChanged(queue)
    local box = panel.purchaseBox
    local item, offer, phase = queue.items[queue.index], queue.offer, queue.phase
    box.scope:SetText(queue.label)
    box.fromLabel:Hide()
    box.toLabel:Hide()
    box.from:Hide()
    box.to:Hide()
    box.search:Hide()
    box.close:SetEnabled(phase ~= "buying")
    box.progress:SetText(("%d of %d materials · %d skipped · %s spent"):format(
        math.min(queue.index, #queue.items), #queue.items, queue.skipped, Money(queue.spent)))
    box.progress:Show()
    box.item:SetText(item and ("%s · %d remaining"):format(Name(item.id), item.quantity) or "Shopping complete")
    box.item:Show()
    if offer then
        local priceLabel = not offer.commodity and "Buyout" or (phase == "offer" or phase == "quoting") and "Estimated total" or "Lot total"
        box.total:SetText(("%d × %s · %s %s"):format(offer.quantity, Name(item.id), priceLabel, Money(offer.total)))
    end
    box.total:SetShown(offer ~= nil)
    SetPurchaseStatus(box, queue.status)
    local canAct = phase == "offer" or phase == "quoted" or phase == "paused"
    box.skip:SetShown(canAct)
    box.action:SetShown(canAct)
    if canAct then
        local label = phase == "paused" and "Refresh listings" or phase == "quoted" and "Confirm purchase"
            or offer.commodity and "Get quote" or "Buy 1"
        box.action:SetText(label)
    end
end

local CARD_WIDTH = (LIST_WIDTH - 16) / 3
local function CostCard(column)
    local card = AuctionInset(panel)
    card:SetSize(CARD_WIDTH, 60)
    card:SetPoint("TOPLEFT", MAIN_X + (column - 1) * (CARD_WIDTH + 8), -183)
    card.fill = Fill(card, "ARTWORK", COLORS.surface, 5)
    card.label = Label(card, "GameFontHighlightSmall", CARD_WIDTH - 27, COLORS.muted)
    card.label:SetPoint("TOPLEFT", 15, -10)
    card.value = Label(card, "GameFontNormalLarge", CARD_WIDTH - 27, COLORS.text)
    card.value:SetPoint("TOPLEFT", 15, -29)
    return card
end

local function FieldLabel(title, x)
    local label = Label(panel, "GameFontHighlightSmall", 120, COLORS.muted)
    label:SetPoint("TOPLEFT", x, -119)
    label:SetText(title)
end

local function ColumnHeader(parent, left, right, align, inset)
    local cell = CreateFrame("Button", nil, parent, "ColumnDisplayButtonShortTemplate")
    cell:SetWidth(right - left)
    cell:SetPoint("LEFT", parent, "LEFT", left, 0)
    cell:EnableMouse(false)
    cell.Text:ClearAllPoints()
    cell.Text:SetPoint("LEFT", inset or 8, 0)
    cell.Text:SetPoint("RIGHT", -13, 0)
    cell.Text:SetJustifyH(align)
    return cell
end

local function CreatePanel()
    panel = AuctionWindow(UIParent, addonName .. "Panel", "TradeSkill Compass")
    panel:SetSize(WIDTH, HEIGHT)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:SetClampRectInsets(-6, 5, 9, -32)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    table.insert(UISpecialFrames, panel:GetName())
    local header = CreateFrame("Frame", nil, panel)
    header:SetPoint("TOPLEFT", 65, -24)
    header:SetPoint("TOPRIGHT", -16, -24)
    header:SetHeight(48)
    for _, handle in ipairs({header, panel.TitleContainer}) do
        handle:EnableMouse(true)
        handle:RegisterForDrag("LeftButton")
        handle:SetScript("OnDragStart", function() panel:StartMoving() end)
        handle:SetScript("OnDragStop", function() panel:StopMovingOrSizing() end)
    end
    panel.scanInfo = Label(header, "GameFontHighlightSmall", 214, COLORS.muted)
    panel.scanInfo:SetPoint("LEFT", 2, 0)
    panel.scanStatus = Label(header, "GameFontHighlightSmall", 223, COLORS.muted)
    panel.scanStatus:SetPoint("RIGHT", -437, 0)
    panel.scanStatus:SetJustifyH("RIGHT")
    panel.priceSource = Button(header, "Source: Compass", 148, 32, TogglePriceSource)
    panel.priceSource:SetPoint("RIGHT", -126, 0)
    AddHint(panel.priceSource, "Price source", "Switch between the Compass scan and saved prices from Auctionator when it is enabled.")
    panel.scanProfession = Button(header, "Scan profession", 148, 32, function() addon.ToggleScan(profession) end, true)
    panel.scanProfession:SetPoint("RIGHT", -281, 0)
    AddHint(panel.scanProfession, "Scan selected profession", "Look up materials, recipe books and specialty items for the selected profession. Shared materials update wherever they are used.")
    panel.scanButton = Button(header, "Scan All", 115, 32, function()
        if addon.UsingAuctionatorPrices() then Calculate() else addon.ToggleScan() end
    end, true)
    panel.scanButton:SetPoint("RIGHT", -4, 0)
    AddHint(panel.scanButton, "Refresh auction prices", "Scan all professions in Compass mode. In Auctionator mode, read saved prices without starting a scan.")
    local sidebar = AuctionInset(panel, "auctionhouse-background-categories")
    sidebar:SetPoint("TOPLEFT", 16, -86)
    sidebar:SetPoint("BOTTOMLEFT", 16, 16)
    sidebar:SetWidth(174)
    local professionsLabel = Label(sidebar, "GameFontNormal", 149, COLORS.gold)
    professionsLabel:SetPoint("TOPLEFT", 13, -14)
    professionsLabel:SetText("Professions")
    panel.professions = {}
    for index, entry in ipairs(addon.professions) do
        local id, name = unpack(entry)
        local button = CreateFrame("Button", nil, sidebar)
        local width, height = 154, 30
        button:SetSize(width, height)
        button:SetPoint("TOPLEFT", 10, -37 - (index - 1) * 39)
        -- The AH draws its 136x32 background around a 132x21 face. Only the
        -- normal atlas includes that extra padding below and along the sides.
        local normal = button:CreateTexture(nil, "BACKGROUND")
        normal:SetAtlas("auctionhouse-nav-button", false)
        normal:SetSize(width * 136 / 132, height * 32 / 21)
        normal:SetPoint("TOPLEFT", -width * 2 / 132, 0)
        local hover = Atlas(button, "BORDER", "auctionhouse-nav-button-highlight")
        hover:Hide()
        button:SetScript("OnEnter", function() hover:Show() end)
        button:SetScript("OnLeave", function() hover:Hide() end)
        button:SetScript("OnHide", function() hover:Hide() end)
        button.mark = Atlas(button, "ARTWORK", "auctionhouse-nav-button-select")
        button.mark:SetBlendMode("ADD")
        local texture = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(addon.professionSpells[id])
        local icon = FramedIcon(button, texture or 134400, 22, 9)
        button.label = Label(button, "GameFontHighlight", 0)
        button.label:SetPoint("LEFT", icon, "RIGHT", 8, 0)
        button.label:SetPoint("RIGHT", button, "RIGHT", -8, 0)
        button.label:SetJustifyV("MIDDLE")
        button.label:SetWordWrap(false)
        button.label:SetText(name)
        button:SetScript("OnClick", function()
            if profession ~= id then SelectProfession(id, name) end
        end)
        panel.professions[id] = button
    end
    local disenchant = CreateFrame("CheckButton", nil, sidebar, "UICheckButtonTemplate")
    disenchant:SetSize(26, 26)
    disenchant:SetPoint("TOPLEFT", 12, -362)
    disenchant:SetHitRectInsets(0, -125, 0, 0)
    disenchant:SetScript("OnClick", function(self)
        TradeSkillCompassCharacterDB.includeDisenchant = self:GetChecked() and true or false
        if plan or calculating then Calculate() end
    end)
    panel.disenchant = disenchant
    panel.disenchantLabel = Label(disenchant, "GameFontHighlightSmall", 125)
    panel.disenchantLabel:SetPoint("LEFT", disenchant, "RIGHT", 2, 0)
    panel.disenchantLabel:SetText("Disenchant return")
    AddHint(disenchant, "Disenchant return", "Requires Enchanting on this character. Uses estimated material sale value after the 5% fee when it exceeds vendor value.")

    local resale = CreateFrame("CheckButton", nil, sidebar, "UICheckButtonTemplate")
    resale:SetSize(26, 26)
    resale:SetPoint("TOPLEFT", 12, -391)
    resale:SetHitRectInsets(0, -125, 0, 0)
    resale:SetScript("OnClick", function(self)
        TradeSkillCompassCharacterDB.auctionResale = self:GetChecked() and true or false
        if plan or calculating then Calculate() end
    end)
    panel.resale = resale
    panel.resaleLabel = Label(resale, "GameFontHighlightSmall", 125)
    panel.resaleLabel:SetPoint("LEFT", resale, "RIGHT", 2, 0)
    panel.resaleLabel:SetText("Sell crafts on AH")
    AddHint(resale, "Sell crafts on AH", "A 5g listing shows what a seller is asking. Only a completed sale shows what a buyer paid. The estimate assumes all surplus tradable crafts sell at Auctionator's recorded price, minus the 5% AH fee. Other items use vendor or enabled disenchant returns. Requires Auctionator.")
    local resaleNote = Label(sidebar, "GameFontHighlightSmall", 148, COLORS.alert)
    resaleNote:SetPoint("TOPLEFT", resale, "BOTTOMLEFT", 2, -1)
    resaleNote:SetWordWrap(true)
    resaleNote:SetText(AH_RESALE_NOTE)

    local useStations = CreateFrame("CheckButton", nil, sidebar, "UICheckButtonTemplate")
    useStations:SetSize(26, 26)
    useStations:SetPoint("TOPLEFT", resaleNote, "BOTTOMLEFT", -2, -5)
    useStations:SetHitRectInsets(0, -125, 0, 0)
    useStations:SetScript("OnClick", function(self)
        sharedStations[profession] = self:GetChecked() and true or nil
        if plan or calculating then Calculate() end
    end)
    panel.sharedStations = useStations
    local stationLabel = Label(useStations, "GameFontHighlightSmall", 125)
    stationLabel:SetPoint("LEFT", useStations, "RIGHT", 2, 0)
    stationLabel:SetText("Use shared stations")
    AddHint(useStations, "Use shared stations", "Include recipes that need a station another player can place before you reach its skill requirement. Check station access before buying materials.")

    panel.professionName = Label(panel, "GameFontNormalLarge", 450, COLORS.gold)
    panel.professionName:SetPoint("TOPLEFT", MAIN_X, -86)
    panel.overtime = Button(panel, "Working Overtime", 241, 27, function()
        TradeSkillCompassCharacterDB.includeWorkingOvertime = TradeSkillCompassCharacterDB.includeWorkingOvertime == false
        if plan or calculating then Calculate() else UpdateHeader() end
    end)
    panel.overtime:SetPoint("TOPRIGHT", -36, -83)
    AddHint(panel.overtime, "Working Overtime", "Uses applied Legacy ranks. At 5/5, a 50% base chance becomes an estimated 60%. Click to include or exclude the bonus.")
    FieldLabel("Start", MAIN_X)
    FieldLabel("Target", MAIN_X + 73)
    FieldLabel("Optimize for", MAIN_X + 150)
    panel.from = Edit(panel, "1", MAIN_X, -137)
    panel.to = Edit(panel, "300", MAIN_X + 73, -137)
    panel.from:SetScript("OnTabPressed", function() panel.to:SetFocus(); panel.to:HighlightText() end)
    panel.to:SetScript("OnTabPressed", function() panel.from:SetFocus(); panel.from:HighlightText() end)
    local function SetCostMode(useCash)
        if compareCash == useCash then return end
        compareCash = useCash
        if plan then Calculate() end
        UpdateHeader()
    end
    panel.netMode = Button(panel, "Net cost", 81, 30, function() SetCostMode(false) end)
    panel.netMode:SetPoint("TOPLEFT", MAIN_X + 150, -137)
    panel.cashMode = Button(panel, "Upfront", 79, 30, function() SetCostMode(true) end)
    panel.cashMode:SetPoint("LEFT", panel.netMode, "RIGHT", 3, 0)
    AddHint(panel.netMode, "Net cost", "Find a route with low costs after the selected sale or disenchant returns.")
    AddHint(panel.cashMode, "Upfront cost", "Find the route that requires the least gold to start.")

    local green = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    green:SetSize(26, 26)
    green:SetPoint("TOPLEFT", MAIN_X + 330, -139)
    green:SetHitRectInsets(0, -126, 0, 0)
    green:SetChecked(allowGreen)
    green:SetScript("OnClick", function(self)
        allowGreen = self:GetChecked() and true or false
        if plan then Calculate() end
    end)
    local greenLabel = Label(green, "GameFontHighlightSmall", 126)
    greenLabel:SetPoint("LEFT", green, "RIGHT", 2, 0)
    greenLabel:SetText("Allow green recipes")
    AddHint(green, "Allow green recipes", "Include recipes with a low chance of a skill-up if their estimated cost is lower.")
    panel.calculate = Button(panel, "Calculate route", 129, 30, function()
        if addon.IsCheckingPrices() then addon.CancelPriceCheck() else Calculate(true) end
    end, true)
    panel.calculate:SetPoint("TOPRIGHT", -36, -137)

    panel.cashCard, panel.vendorCard, panel.netCard = CostCard(1), CostCard(2), CostCard(3)
    panel.vendorCard:EnableMouse(true)
    panel.vendorCard:SetScript("OnEnter", function(self)
        if tab == "shopping" or not plan or not planOptions.auctionResale then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Estimated returns")
        GameTooltip:AddDoubleLine("Auction House (after 5% fee)", Money(plan.auction))
        GameTooltip:AddDoubleLine("Vendor", Money(plan.vendor))
        GameTooltip:AddDoubleLine("Disenchant", Money(plan.disenchant))
        GameTooltip:AddDoubleLine("Total estimated return", Money(plan.auction + plan.vendor + plan.disenchant))
        GameTooltip:AddLine(planOptions.resaleScanAt and ("Auctionator scan · " .. date("%d %b %H:%M", planOptions.resaleScanAt))
            or "Auctionator's last known price per item. A full scan records exact listings.", 1, 1, 1, true)
        GameTooltip:AddLine(AH_RESALE_NOTE, 1, 1, 1, true)
        GameTooltip:AddLine("Assumes every unit sells. Excludes deposits lost on expired auctions.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    panel.vendorCard:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)

    local actions = CreateFrame("Frame", nil, panel)
    actions:SetPoint("TOPLEFT", MAIN_X, -256)
    actions:SetSize(LIST_WIDTH, 29)
    actions:Hide()
    panel.shoppingActions = actions

    panel.allItems = Button(actions, "All items", 88, 26, function()
        if shoppingView ~= "all" then shoppingView = "all"; Render(true) end
    end)
    panel.allItems:SetPoint("LEFT")
    panel.byStep = Button(actions, "By step", 82, 26, function()
        if shoppingView ~= "steps" then shoppingView = "steps"; Render(true) end
    end)
    panel.byStep:SetPoint("LEFT", panel.allItems, "RIGHT", 4, 0)
    panel.copy = Button(actions, "Copy list", 87, 29, CopyShopping)
    panel.copy:SetPoint("RIGHT")
    panel.buyRange = Button(actions, "Shop skill range", 129, 29, function() OpenPurchase() end, true)
    panel.buyRange:SetPoint("RIGHT", panel.copy, "LEFT", -7, 0)
    panel.reset = Button(sidebar, "Restore skipped", 150, 29, function()
        excluded[profession] = nil
        Calculate()
    end)
    panel.reset:SetPoint("BOTTOMLEFT", 12, 15)
    panel.reset:Hide()

    panel.results = AuctionInset(panel, "auctionhouse-background-index")
    panel.results:SetPoint("BOTTOMRIGHT", -11, 35)
    local columns = CreateFrame("Frame", nil, panel.results)
    columns:SetSize(LIST_WIDTH, 19)
    columns:SetPoint("TOPLEFT", 4, -4)
    local skillEnd = TEXT_COLUMN - 8
    local recipeEnd = LIST_WIDTH + COUNT_OFFSET - 60
    local countEnd = LIST_WIDTH + COUNT_OFFSET + 13
    local priceEnd = LIST_WIDTH + PRICE_OFFSET + 13
    panel.columns = {
        frame = columns,
        skill = ColumnHeader(columns, 0, skillEnd, "LEFT", 36),
        title = ColumnHeader(columns, skillEnd, recipeEnd, "LEFT"),
        count = ColumnHeader(columns, recipeEnd, countEnd, "RIGHT"),
        price = ColumnHeader(columns, countEnd, priceEnd, "RIGHT"),
        total = ColumnHeader(columns, priceEnd, LIST_WIDTH, "RIGHT"),
    }
    panel.columns.skill:SetText("Skill")
    panel.scroll = CreateFrame("ScrollFrame", nil, panel.results, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("TOPLEFT", columns, "BOTTOMLEFT", 0, -2)
    panel.scroll:SetPoint("BOTTOMRIGHT", panel.results, "BOTTOMRIGHT", -25, 5)
    panel.content = CreateFrame("Frame", nil, panel.scroll)
    panel.content:SetSize(LIST_WIDTH, 1)
    panel.content:SetPoint("TOPLEFT", panel.scroll, "TOPLEFT")
    panel.scroll:SetScrollChild(panel.content)
    panel.rows = {}

    local previousTab
    panel.tabs = {}
    for index, entry in ipairs({
        {"route", "Route", 98}, {"shopping", "Shopping List", 130},
        {"specialty", "Specializations", 143}, {"trainers", "Trainers", 105},
    }) do
        local key, caption, width = unpack(entry)
        local button = CreateFrame("Button", addonName .. "PageTab" .. index, panel, "PanelTabButtonTemplate")
        button:SetID(index)
        button:SetText(caption)
        PanelTemplates_TabResize(button, 0, width)
        if previousTab then button:SetPoint("LEFT", previousTab, "RIGHT", 12, 0)
        else button:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 24, -28) end
        button:SetScript("OnClick", function()
            if tab ~= key then tab = key; Render(true) end
        end)
        panel.tabs[key], previousTab = button, button
    end

    panel.empty = CreateFrame("Frame", nil, panel.scroll)
    panel.empty:SetSize(490, 76)
    panel.empty:SetPoint("CENTER", panel.scroll)
    panel.emptyTitle = Label(panel.empty, "GameFontNormalLarge", 460, COLORS.text)
    panel.emptyTitle:SetPoint("TOP", 0, -6)
    panel.emptyTitle:SetJustifyH("CENTER")
    panel.emptyHint = Label(panel.empty, "GameFontHighlight", 460, COLORS.muted)
    panel.emptyHint:SetPoint("TOP", 0, -36)
    panel.emptyHint:SetJustifyH("CENTER")
    panel.status = Label(panel, "GameFontHighlightSmall", LIST_WIDTH, COLORS.muted)
    panel.status:SetPoint("BOTTOMLEFT", MAIN_X, 13)

    CreateCopyBox()
    CreatePurchaseBox()
    panel:SetScript("OnHide", function()
        addon.CancelPriceCheck()
        panel.from:ClearFocus()
        panel.to:ClearFocus()
        panel.copyBox:Hide()
        if addon.ClosePurchaseQueue() then panel.purchaseCover:Hide() end
    end)
    local function FitToScreen()
        panel:SetScale(math.min(1, (UIParent:GetWidth() - 28) / WIDTH, (UIParent:GetHeight() - 74) / HEIGHT))
    end
    panel:HookScript("OnShow", FitToScreen)
    FitToScreen()
    SelectProfession(164, "Blacksmithing")
end

function addon.OpenPanel()
    overtimeRank, overtimePending = addon.GetWorkingOvertimeRank()
    if not panel then
        CreatePanel()
    else
        panel:Show()
        Render(false)
        if addon.UsingAuctionatorPrices() or plan and (planOptions.auctionResale
            or (planOptions.workingOvertimeRank or 0) ~= OvertimeRankForPlan()) then
            Calculate()
        else
            UpdateHeader()
        end
    end
end

function addon.OnResaleScan()
    if panel and panel:IsShown() and TradeSkillCompassCharacterDB.auctionResale and (plan or calculating) then Calculate() end
end

function addon.OnWorkingOvertimeChanged(rank, pending)
    local previous = OvertimeRankForPlan()
    overtimeRank, overtimePending = rank, pending
    if not panel or not panel:IsShown() then return end
    if OvertimeRankForPlan() ~= previous and (plan or calculating) then
        Calculate()
    else
        UpdateHeader()
    end
end

function addon.OnScanStatus(status, finished)
    scanMessage = status
    if panel then
        UpdateHeader()
        if finished and panel:IsShown() then Calculate() end
    end
end
