local _, addon = ...
local panel, plan, planOptions
local profession, professionName = 164, "Blacksmithing"
local tab, expanded, compareCash, allowGreen = "route", nil, false, true
local shoppingView, shoppingExpanded, specialtyExpanded = "all", nil, nil
local excluded, sharedStations = {}, {}
local Calculate, OpenPurchase
local message, scanMessage, calculating, calculateAgain = nil, nil, false, false
local overtimeRank, overtimePending

local WIDTH, HEIGHT = 960, 644
local MAIN_X, LIST_WIDTH = 202, 722
local TEXT_COLUMN, COUNT_OFFSET, PRICE_OFFSET, TOTAL_OFFSET = 104, -266, -139, -13
local COLORS = {
    background = {0.052, 0.062, 0.077},
    surface = {0.083, 0.099, 0.121},
    raised = {0.116, 0.137, 0.164},
    border = {0.20, 0.23, 0.27},
    gold = {0.93, 0.75, 0.46},
    goldShade = {0.25, 0.20, 0.13},
    ink = {0.12, 0.089, 0.048},
    text = {0.94, 0.95, 0.97},
    muted = {0.68, 0.73, 0.80},
    quiet = {0.53, 0.59, 0.68},
    teal = {0.51, 0.82, 0.75},
    stripe = {0.096, 0.113, 0.139},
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

local function Fill(parent, layer, color, inset)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetPoint("TOPLEFT", parent, "TOPLEFT", inset or 0, -(inset or 0))
    texture:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -(inset or 0), inset or 0)
    texture:SetColorTexture(unpack(color))
    return texture
end

local function UpdateButton(button)
    local background, border, text = COLORS.raised, COLORS.border, COLORS.text
    if not button:IsEnabled() then
        background, border, text = COLORS.surface, COLORS.border, COLORS.quiet
    elseif button.primary then
        background, border, text = COLORS.gold, COLORS.gold, COLORS.ink
    elseif button.selected then
        background, border, text = COLORS.goldShade, COLORS.gold, COLORS.gold
    end
    button.fill:SetColorTexture(unpack(background))
    button.edge:SetColorTexture(unpack(border))
    button.label:SetTextColor(unpack(text))
end

local function Button(parent, title, width, height, click, primary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    button.primary = primary
    button.edge = Fill(button, "BACKGROUND", COLORS.border)
    button.fill = Fill(button, "BORDER", COLORS.raised, 1)
    Fill(button, "HIGHLIGHT", {1, 1, 1, 0.11}, 1)
    button.label = Label(button, "GameFontHighlight", width - 12)
    button.label:SetPoint("CENTER")
    button.label:SetJustifyH("CENTER")
    button.label:SetWordWrap(false)
    button:SetFontString(button.label)
    button:SetText(title)
    button:SetScript("OnClick", click)
    button:SetScript("OnEnable", UpdateButton)
    button:SetScript("OnDisable", UpdateButton)
    UpdateButton(button)
    return button
end

local function SetSelected(button, selected)
    button.selected = selected
    UpdateButton(button)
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
        or "Open the Auction House and click Scan AH."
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
    card.accent:SetColorTexture(unpack(amount.color))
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
    columns.count:SetShown(not trainers)
    columns.price:SetShown(not trainers)
    columns.total:SetShown(not trainers)
    if trainers then
        columns.skill:Hide()
        columns.title:SetText("Rank and training location")
        columns.title:SetPoint("LEFT", 15, 0)
        return
    end
    columns.skill:SetShown(stages)
    columns.title:SetText(route and "Recipe" or (stages and "Step / item" or "Item"))
    columns.title:SetPoint("LEFT", stages and TEXT_COLUMN or 15, 0)
    columns.count:SetText(specialty and "Listed" or route and "Crafts" or "Qty")
    columns.price:SetText(specialty and "First craft" or route and "Cash" or "Avg. unit price")
    columns.total:SetText(specialty and "Est. AH net" or route and "Net" or "Subtotal")
    columns.price:SetTextColor(unpack(route and AMOUNTS.cash.color or COLORS.muted))
    columns.total:SetTextColor(unpack(route and AMOUNTS.net.color or COLORS.text))
end

local function UpdateHeader()
    if not panel then return end
    local snapshot = addon.GetPriceSnapshot()
    local usingAuctionator = addon.UsingAuctionatorPrices()
    if usingAuctionator then
        panel.scanInfo:SetText(snapshot and ("Auctionator · %d saved prices"):format(snapshot.count)
            or "Auctionator · no saved prices")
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
    panel.scanButton.primary = not snapshot or scanning
    panel.scanButton:SetText(scanning and "Cancel Scan" or usingAuctionator and "Refresh Prices" or "Scan AH")
    panel.scanButton:SetEnabled(not usingAuctionator or (not calculating and not shopping))
    UpdateButton(panel.scanButton)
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
    panel.sharedStations:SetChecked(sharedStations[profession] == true)
    local checking = addon.IsCheckingPrices()
    panel.calculate:SetText(checking and "Stop price check" or calculating and "Calculating…" or "Calculate route")
    panel.calculate:SetEnabled(checking or ((snapshot ~= nil or usingAuctionator) and not calculating and not scanning))
    local hasSkipped = excluded[profession] and next(excluded[profession]) ~= nil
    panel.reset:SetShown(tab == "route" and hasSkipped or false)
    panel.reset:SetEnabled(not calculating)
    for id, button in pairs(panel.professions) do
        SetSelected(button, id == profession)
    end
    SetSelected(panel.netMode, not compareCash)
    SetSelected(panel.cashMode, compareCash)
    panel.copy:SetShown(tab == "shopping" and plan ~= nil)
    panel.buyRange:SetShown(tab == "shopping" and plan ~= nil)
    panel.buyRange:SetEnabled(not calculating and plan ~= nil and plan.reached > plan.start)
    SetSelected(panel.routeTab, tab == "route")
    SetSelected(panel.shoppingTab, tab == "shopping")
    SetSelected(panel.specialtyTab, tab == "specialty")
    SetSelected(panel.trainersTab, tab == "trainers")
    panel.allItems:SetShown(tab == "shopping" and plan ~= nil)
    panel.byStep:SetShown(tab == "shopping" and plan ~= nil)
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
        SetCard(panel.vendorCard, includeDisenchant and "Estimated return" or "Vendor return",
            plan and plan.vendor + plan.disenchant, "resale")
        SetCard(panel.netCard, "Net result", plan and -plan.net, "net")
    end
    UpdateTableHeader()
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
        Fill(row, "HIGHLIGHT", {1, 1, 1, 0.08})
        row.marker = Label(row, "GameFontHighlight", 14, COLORS.gold)
        row.marker:SetPoint("LEFT", 14, 0)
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

    row.marker:SetText(data.open and "−" or "+")
    row.marker:SetShown(isStep)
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
    if step.preparation then return tostring(step.from) end
    return ("%d–%d"):format(step.from, step.to)
end

local function StepTitle(step)
    if step.preparation then return step.name end
    local estimate = step.chance == 1 and tostring(step.crafts) or "~" .. step.crafts
    return ("%s × %s"):format(step.name, estimate)
end

local function CraftCount(step)
    if step.preparation then return end
    return (step.chance == 1 and "" or "~") .. step.crafts
end

local function AddRecipePurchase(step)
    if not step.recipe then return end
    AddLine("Shop this recipe", "option", {
        indent = TEXT_COLUMN,
        action = function() OpenPurchase(step) end,
    })
end

local Render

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
            note = step.trainingRank and step.detail or requirement, warning = step.trainingRank or requirement ~= nil,
            action = function(row) ToggleStep(index, row) end,
        })
        if open then
            AddRecipePurchase(step)
            if step.detail and not step.trainingRank then
                AddLine(step.detail, "detail", {indent = TEXT_COLUMN, total = step.training, metric = "training"})
            end
            for id, count in pairs(step.components) do
                AddLine(("Make %d × %s as components"):format(count, addon.recipeByID[id].name),
                    "detail", {indent = TEXT_COLUMN})
            end
            ShowEssenceConversions(step, TEXT_COLUMN)
            for _, purchase in ipairs(SortedPurchases(step.buys)) do AddPurchaseLine(purchase, TEXT_COLUMN) end
            if not step.preparation then
                AddLine(step.recover == "disenchant" and "Estimated disenchant return" or "Vendor return", "detail", {
                    indent = TEXT_COLUMN, total = step.returned, metric = "resale",
                    note = ("End-of-step skill-up chance ~%d%%"):format(math.floor(step.chance * 100 + 0.5)),
                })
                if step.disenchantValue then
                    local useDisenchant = step.recover == "disenchant"
                    AddLine(useDisenchant and "Vendor alternative" or "Estimated disenchant alternative", "detail", {
                        indent = TEXT_COLUMN, total = useDisenchant and step.vendorValue or step.disenchantValue,
                        metric = "resale",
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
            note = requirement, warning = requirement ~= nil,
            action = function(row) ToggleStep(index, row) end,
        })
        if open then
            AddRecipePurchase(step)
            if step.training and step.training > 0 then
                AddLine("Training fee", "detail", {total = step.training, metric = "training", indent = TEXT_COLUMN})
            elseif not next(step.buys) then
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
        local rank = addon.GetTrainingRank(profession, index, faction)
        local status = skill > 0 and addon.TrainingStatus(rank, skill, cap, level)
        local title = ("%s  ·  %d–%d"):format(rank.name, math.max(1, rank.previous), rank.cap)
        if cap and cap >= rank.cap then title = title .. "  ·  Learned"
        elseif status == "required" then title = title .. "  ·  At cap — train now"
        elseif status == "level" then title = title .. ("  ·  At cap — reach level %d"):format(rank.level)
        elseif status == "available" then title = title .. "  ·  Available now" end
        local locations
        if rank.alliance then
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
    local previous = reset and 0 or panel.scroll:GetVerticalScroll()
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
    local function AddHeading(title, cost)
        lines[#lines + 1] = "  " .. title .. (cost and " · " .. Money(cost) or "")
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
        local stepRequirement = RequirementNote(step.requirements)
        if stepRequirement then lines[#lines + 1] = "  " .. stepRequirement end
        if step.training and step.training > 0 then AddHeading("Training fee", step.training) end
        WriteGroups(GroupPurchases(step.buys), AddHeading, AddPurchase)
    end
    panel.copyBox:Show()
    panel.copyText:SetHeight(math.max(283, (#lines + #plan.steps + 4) * 15))
    panel.copyText:SetText(table.concat(lines, "\n"))
    panel.copyText:SetFocus()
    panel.copyText:HighlightText()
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
    addon.PreparePlanOptions(selected, startSkill, target, compareCash, allowGreen, snapshot, function(options)
        options.excluded = excluded[selected]
        options.allowSharedStations = useSharedStations
        local function Complete(reason)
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
        if checkPrices and not calculateAgain and panel:IsShown() and snapshot == addon.GetPriceSnapshot() then
            local targets = addon.RoutePriceTargets(selected, startSkill, target, options)
            if addon.CheckPriceTiers(snapshot, targets, function(checked, total)
                message = ("Checking AH price tiers · %d/%d items"):format(checked, total)
                UpdateHeader()
            end, Complete) then return end
        end
        Complete()
    end, function(options)
        if calculating or not plan or planOptions ~= options or snapshot ~= addon.GetPriceSnapshot() then return end
        local priceCheckNote = plan.priceCheckNote
        addon.RefreshInventory(options)
        plan = addon.RepriceRoute(selected, plan, options)
        plan.priceCheckNote = priceCheckNote
        expanded, shoppingExpanded, specialtyExpanded = nil, nil, nil
        Render(false)
    end)
end

local function TogglePriceSource()
    TradeSkillCompassCharacterDB.priceSource = not addon.UsingAuctionatorPrices() and "auctionator" or nil
    plan, planOptions, message, scanMessage = nil, nil, nil, nil
    panel.copyBox:Hide()
    Render(true)
    Calculate()
end

local function Edit(parent, value, x, y)
    local input = CreateFrame("EditBox", nil, parent)
    input:SetSize(56, 30)
    input:SetPoint("TOPLEFT", x, y)
    Fill(input, "BACKGROUND", COLORS.border)
    Fill(input, "BORDER", COLORS.background, 1)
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
    if addon.GetPriceSnapshot() or addon.UsingAuctionatorPrices() then Calculate() end
end

local function CreateCopyBox()
    local popup = CreateFrame("Frame", "TradeSkillCompassCopyBox", panel)
    popup:SetSize(626, 362)
    popup:SetPoint("CENTER")
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:EnableMouse(true)
    Fill(popup, "BACKGROUND", COLORS.border)
    Fill(popup, "BORDER", COLORS.surface, 1)
    local title = Label(popup, "GameFontNormalLarge", 350, COLORS.gold)
    title:SetPoint("TOPLEFT", 18, -15)
    title:SetText("Copy shopping list")
    local hint = Label(popup, "GameFontHighlightSmall", 350, COLORS.muted)
    hint:SetPoint("TOPLEFT", 18, -39)
    hint:SetText("Press Ctrl+C to copy the selected text.")
    local close = Button(popup, "×", 30, 30, function() popup:Hide() end)
    close:SetPoint("TOPRIGHT", -13, -13)
    local scroll = CreateFrame("ScrollFrame", nil, popup, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 18, -63)
    scroll:SetPoint("BOTTOMRIGHT", -32, 16)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetSize(570, 283)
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

local function UpdatePurchaseWarning(box)
    if not box.selection then return end
    local from, to = PurchaseRange(box)
    box.requirement = from and to and from < to and RequirementNote(addon.GetRouteRequirements(box.selection.plan, from, to))
    SetPurchaseStatus(box, box.requirement and "Check these requirements before buying materials."
        or "Check your bags and bank, then find Auction House listings for the remaining items.")
end

local function CreatePurchaseBox()
    local cover = CreateFrame("Frame", nil, panel)
    cover:SetAllPoints()
    cover:SetFrameStrata("FULLSCREEN_DIALOG")
    cover:EnableMouse(true)
    Fill(cover, "BACKGROUND", {0, 0, 0, 0.65})

    local box = CreateFrame("Frame", nil, cover)
    box:SetSize(558, 266)
    box:SetPoint("CENTER")
    Fill(box, "BACKGROUND", COLORS.border)
    Fill(box, "BORDER", COLORS.surface, 1)
    local title = Label(box, "GameFontNormalLarge", 490, COLORS.gold)
    title:SetPoint("TOPLEFT", 18, -17)
    title:SetText("Buy from Auction House")
    box.scope = Label(box, "GameFontHighlight", 520, COLORS.text)
    box.scope:SetPoint("TOPLEFT", 18, -47)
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
        local selection = box.selection
        local from, to = PurchaseRange(box)
        addon.RefreshInventory(selection.options)
        local buys, errorText, requirements = addon.PlanPurchases(selection.profession, selection.plan, from, to, selection.options)
        if not buys then SetPurchaseStatus(box, errorText); return end
        box.requirement = RequirementNote(requirements)
        box.from:ClearFocus()
        box.to:ClearFocus()
        local scope = selection.step and selection.step.name or selection.label
        local ok, reason = addon.StartPurchaseQueue(SortedPurchases(buys), ("%s · Skill %d–%d"):format(scope, from, to),
            selection.options.prices)
        if not ok then SetPurchaseStatus(box, reason) end
    end
    box.from:SetScript("OnEnterPressed", SearchSelection)
    box.to:SetScript("OnEnterPressed", SearchSelection)
    box.from:SetScript("OnTextChanged", function() UpdatePurchaseWarning(box) end)
    box.to:SetScript("OnTextChanged", function() UpdatePurchaseWarning(box) end)
    box.close = Button(box, "×", 29, 29, function()
        if addon.ClosePurchaseQueue() then cover:Hide() end
    end)
    box.close:SetPoint("TOPRIGHT", -12, -12)
    box.search = Button(box, "Find listings", 156, 32, SearchSelection, true)
    box.search:SetPoint("BOTTOMRIGHT", -18, 16)
    box.action = Button(box, "Confirm purchase", 156, 32, addon.ActOnPurchase, true)
    box.action:SetPoint("BOTTOMRIGHT", -18, 16)
    box.skip = Button(box, "Skip item", 99, 32, addon.SkipPurchase)
    box.skip:SetPoint("BOTTOMLEFT", 18, 16)
    panel.purchaseCover, panel.purchaseBox = cover, box
    cover:SetScript("OnHide", function() box.from:ClearFocus(); box.to:ClearFocus() end)
    cover:Hide()
end

OpenPurchase = function(step)
    if not plan or not planOptions or calculating then return end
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
    UpdatePurchaseWarning(box)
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
        local priceLabel = (phase == "offer" or phase == "quoting") and offer.commodity and "Estimated total" or "Lot total"
        box.total:SetText(("%d × %s · %s %s"):format(offer.quantity, Name(item.id), priceLabel, Money(offer.total)))
    end
    box.total:SetShown(offer ~= nil)
    SetPurchaseStatus(box, queue.status)
    local canAct = phase == "offer" or phase == "quoted" or phase == "paused"
    box.skip:SetShown(canAct)
    box.action:SetShown(canAct)
    if canAct then
        local label = phase == "paused" and "Refresh listings" or phase == "quoted" and "Confirm purchase"
            or offer.commodity and "Get quote" or "Buy lot"
        box.action:SetText(label)
    end
end

local CARD_WIDTH = (LIST_WIDTH - 16) / 3
local function CostCard(column)
    local card = CreateFrame("Frame", nil, panel)
    card:SetSize(CARD_WIDTH, 60)
    card:SetPoint("TOPLEFT", MAIN_X + (column - 1) * (CARD_WIDTH + 8), -183)
    Fill(card, "BACKGROUND", COLORS.border)
    card.fill = Fill(card, "BORDER", COLORS.surface, 1)
    card.accent = card:CreateTexture(nil, "ARTWORK")
    card.accent:SetPoint("TOPLEFT", 1, -1)
    card.accent:SetPoint("BOTTOMLEFT", 1, 1)
    card.accent:SetWidth(3)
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

local function CreatePanel()
    panel = CreateFrame("Frame", "TradeSkillCompassPanel", UIParent)
    panel:SetSize(WIDTH, HEIGHT)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    table.insert(UISpecialFrames, panel:GetName())
    Fill(panel, "BACKGROUND", COLORS.border)
    Fill(panel, "BORDER", COLORS.background, 1)

    local header = CreateFrame("Frame", nil, panel)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(69)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() panel:StartMoving() end)
    header:SetScript("OnDragStop", function() panel:StopMovingOrSizing() end)
    Fill(header, "BACKGROUND", COLORS.surface)
    local accent = header:CreateTexture(nil, "ARTWORK")
    accent:SetPoint("TOPLEFT")
    accent:SetPoint("TOPRIGHT")
    accent:SetHeight(2)
    accent:SetColorTexture(unpack(COLORS.gold))

    local title = Label(header, "GameFontNormalLarge", 280, COLORS.gold)
    title:SetPoint("TOPLEFT", 21, -14)
    title:SetText("TradeSkill Compass")
    panel.scanInfo = Label(header, "GameFontHighlightSmall", 335, COLORS.muted)
    panel.scanInfo:SetPoint("TOPLEFT", 22, -43)
    panel.scanStatus = Label(header, "GameFontHighlightSmall", 252, COLORS.muted)
    panel.scanStatus:SetPoint("RIGHT", -341, 0)
    panel.scanStatus:SetJustifyH("RIGHT")
    panel.priceSource = Button(header, "Source: Compass", 148, 32, TogglePriceSource)
    panel.priceSource:SetPoint("RIGHT", -175, 0)
    AddHint(panel.priceSource, "Price source", "Switch between the Compass scan and saved prices from Auctionator when it is enabled.")
    panel.scanButton = Button(header, "Scan AH", 115, 32, function()
        if addon.UsingAuctionatorPrices() then Calculate() else addon.ToggleScan() end
    end, true)
    panel.scanButton:SetPoint("RIGHT", -50, 0)
    AddHint(panel.scanButton, "Refresh auction prices", "Scan at the Auction House in Compass mode. In Auctionator mode, read saved prices without starting a scan.")
    local close = Button(header, "×", 29, 32, function() panel:Hide() end)
    close:SetPoint("RIGHT", -13, 0)

    local sidebar = CreateFrame("Frame", nil, panel)
    sidebar:SetPoint("TOPLEFT", 16, -86)
    sidebar:SetPoint("BOTTOMLEFT", 16, 16)
    sidebar:SetWidth(174)
    Fill(sidebar, "BACKGROUND", COLORS.border)
    Fill(sidebar, "BORDER", COLORS.surface, 1)
    local professionsLabel = Label(sidebar, "GameFontNormal", 149, COLORS.muted)
    professionsLabel:SetPoint("TOPLEFT", 13, -14)
    professionsLabel:SetText("Professions")
    panel.professions = {}
    for index, entry in ipairs(addon.professions) do
        local id, name = unpack(entry)
        local button = Button(sidebar, name, 150, 33, function()
            if profession ~= id then SelectProfession(id, name) end
        end)
        button:SetPoint("TOPLEFT", 12, -42 - (index - 1) * 39)
        button.label:ClearAllPoints()
        button.label:SetPoint("LEFT", 36, 0)
        button.label:SetWidth(109)
        button.label:SetJustifyH("LEFT")
        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetSize(19, 19)
        icon:SetPoint("LEFT", 9, 0)
        local texture = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(addon.professionSpells[id])
        icon:SetTexture(texture or 134400)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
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

    local useStations = CreateFrame("CheckButton", nil, sidebar, "UICheckButtonTemplate")
    useStations:SetSize(26, 26)
    useStations:SetPoint("TOPLEFT", 12, -391)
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

    panel.professionName = Label(panel, "GameFontNormalLarge", 450, COLORS.text)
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
    AddHint(panel.netMode, "Net cost", "Find a route with low costs after vendor and enabled disenchant returns.")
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

    panel.routeTab = Button(panel, "Route", 64, 29, function()
        if tab ~= "route" then tab = "route"; Render(true) end
    end)
    panel.routeTab:SetPoint("TOPLEFT", MAIN_X, -258)
    panel.shoppingTab = Button(panel, "Shopping List", 94, 29, function()
        if tab ~= "shopping" then tab = "shopping"; Render(true) end
    end)
    panel.shoppingTab:SetPoint("LEFT", panel.routeTab, "RIGHT", 6, 0)
    panel.specialtyTab = Button(panel, "Specializations", 106, 29, function()
        if tab ~= "specialty" then tab = "specialty"; Render(true) end
    end)
    panel.specialtyTab:SetPoint("LEFT", panel.shoppingTab, "RIGHT", 6, 0)
    panel.trainersTab = Button(panel, "Trainers", 68, 29, function()
        if tab ~= "trainers" then tab = "trainers"; Render(true) end
    end)
    panel.trainersTab:SetPoint("LEFT", panel.specialtyTab, "RIGHT", 6, 0)
    panel.allItems = Button(panel, "All items", 64, 25, function()
        if shoppingView ~= "all" then shoppingView = "all"; Render(true) end
    end)
    panel.allItems:SetPoint("LEFT", panel.trainersTab, "RIGHT", 8, 0)
    panel.byStep = Button(panel, "By step", 60, 25, function()
        if shoppingView ~= "steps" then shoppingView = "steps"; Render(true) end
    end)
    panel.byStep:SetPoint("LEFT", panel.allItems, "RIGHT", 4, 0)
    panel.copy = Button(panel, "Copy list", 87, 29, CopyShopping)
    panel.copy:SetPoint("TOPRIGHT", -36, -258)
    panel.buyRange = Button(panel, "Shop skill range", 129, 29, function() OpenPurchase() end, true)
    panel.buyRange:SetPoint("RIGHT", panel.copy, "LEFT", -7, 0)
    panel.reset = Button(panel, "Restore skipped", 125, 29, function()
        excluded[profession] = nil
        Calculate()
    end)
    panel.reset:SetPoint("TOPRIGHT", -36, -258)

    local columns = CreateFrame("Frame", nil, panel)
    columns:SetSize(LIST_WIDTH, 27)
    columns:SetPoint("TOPLEFT", MAIN_X, -299)
    Fill(columns, "BACKGROUND", COLORS.border)
    Fill(columns, "BORDER", COLORS.surface, 1)
    panel.columns = {
        frame = columns,
        skill = Label(columns, "GameFontHighlightSmall", 64, COLORS.muted),
        title = Label(columns, "GameFontHighlightSmall", 220, COLORS.muted),
        count = NumberColumn(columns, 57, COUNT_OFFSET),
        price = NumberColumn(columns, 113, PRICE_OFFSET),
        total = NumberColumn(columns, 113, TOTAL_OFFSET),
    }
    panel.columns.skill:SetPoint("LEFT", 36, 0)
    panel.columns.skill:SetText("Skill")
    panel.scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("TOPLEFT", MAIN_X, -327)
    panel.scroll:SetPoint("BOTTOMRIGHT", -36, 49)
    Fill(panel.scroll, "BACKGROUND", COLORS.surface)
    panel.content = CreateFrame("Frame", nil, panel.scroll)
    panel.content:SetSize(LIST_WIDTH, 1)
    panel.content:SetPoint("TOPLEFT", panel.scroll, "TOPLEFT")
    panel.scroll:SetScrollChild(panel.content)
    panel.rows = {}

    panel.empty = CreateFrame("Frame", nil, panel)
    panel.empty:SetSize(490, 76)
    panel.empty:SetPoint("CENTER", panel.scroll)
    panel.emptyTitle = Label(panel.empty, "GameFontNormalLarge", 460, COLORS.text)
    panel.emptyTitle:SetPoint("TOP", 0, -6)
    panel.emptyTitle:SetJustifyH("CENTER")
    panel.emptyHint = Label(panel.empty, "GameFontHighlight", 460, COLORS.muted)
    panel.emptyHint:SetPoint("TOP", 0, -36)
    panel.emptyHint:SetJustifyH("CENTER")
    panel.status = Label(panel, "GameFontHighlightSmall", LIST_WIDTH, COLORS.muted)
    panel.status:SetPoint("TOPLEFT", panel.scroll, "BOTTOMLEFT", 0, -10)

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
        panel:SetScale(math.min(1, (UIParent:GetWidth() - 28) / WIDTH, (UIParent:GetHeight() - 28) / HEIGHT))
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
        addon.OnTrainingUpdated()
        if addon.UsingAuctionatorPrices() or plan and (planOptions.workingOvertimeRank or 0) ~= OvertimeRankForPlan() then
            Calculate()
        else
            UpdateHeader()
        end
    end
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
