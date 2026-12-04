-- Click through the real Alchemy route and purchase dialog with a small WoW UI stub.
local addonName = "TradeSkillCompass"
local addon, frames, methods = {}, {}, {}
local function noop() end
local function yes() return true end
local function no() return false end
local function frame(kind, name, parent, template)
    local f = setmetatable({name=name, parent=parent, shown=true, enabled=true, scripts={}}, {
        __index=function(_, k)
            if methods[k] then return methods[k] end
            if k:match("^Set") or k:match("^Enable") or k:match("^Register") or k:match("^Clear")
                or k:match("^Hook") or k:match("Highlight$") then return noop end
        end,
    })
    if template == "PortraitFrameTemplate" then
        f.TitleContainer, f.CloseButton = frame(), frame()
    elseif template == "ColumnDisplayButtonShortTemplate" then f.Text = frame() end
    if name then frames[name] = f end
    return f
end
CreateFrame = frame
function methods:SetScript(k, v) self.scripts[k] = v end
function methods:Click() assert(self.enabled and self.shown); self.scripts.OnClick(self) end
function methods:SetText(v)
    if self.text == v then return end
    self.text = v
    if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, false) end
end
function methods:SetShown(v) self.shown = v end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:IsShown() return self.shown end
function methods:SetEnabled(v) self.enabled = v end
function methods:Enable() self.enabled = true end
function methods:IsEnabled() return self.enabled end
function methods:GetText() return self.text end
function methods:GetName() return self.name end
methods.CreateTexture, methods.CreateFontString = frame, frame
methods.GetWidth, methods.GetHeight = function() return 960 end, function() return 666 end
methods.GetStringHeight = function() return 14 end
methods.GetVerticalScroll, methods.GetVerticalScrollRange = function() return 0 end, function() return 500 end
methods.UpdateScrollChildRect = noop
UIParent, UISpecialFrames, GameTooltip = frame(), {}, {IsOwned=no}
AuctionHouseFrame = frame()
PanelTemplates_TabResize, PanelTemplates_SelectTab, PanelTemplates_DeselectTab = noop, noop, noop
CraftPlannerCharacterDB, TradeSkillCompassCharacterDB = {}, {}
UnitFactionGroup, UnitLevel, date = function() return "Horde" end, function() return 60 end, os.date
C_Item = {GetItemNameByID=function() end}
C_AuctionHouse = {SendSearchQuery=noop, StartCommoditiesPurchase=noop, PlaceBid=noop, IsThrottledMessageSystemReady=no,
    MakeItemKey=function(id) return {itemID=id} end}
C_Timer = {After=function(_, callback) callback() end, NewTicker=function() return {Cancel=noop} end}
hooksecurefunc, GetTime = noop, function() return 100 end
geterrorhandler = function() return error end
local priceScan, checking, owned, deferred, waiting
local prices = {[765]={price=10}, [2447]={price=10}, [3371]={price=10}}
local snapshot = {prices=prices, count=3, at=100}
for _, module in ipairs({"Recipes","VendorData","Disenchant","Requirements","Catalog","TrainerData","Trainers","TrainerFees","Planner","Purchasing","Panel"}) do
    assert(loadfile(module .. ".lua"))(addonName, addon)
end
local potion = addon.recipeByID[7183]
addon.recipes[171] = {potion}
addon.IsScanning, addon.IsCheckingPrices = function() return priceScan end, function() return checking end
addon.HasAuctionatorPriceAPI, addon.UsingAuctionatorPrices = no, no
addon.GetPriceSnapshot = function() return snapshot end
addon.RefreshPriceSnapshot = addon.GetPriceSnapshot
addon.GetWorkingOvertimeRank = function() return 0 end
addon.GetSkill = function(id) if id == 171 then return 1, 75 end return 0 end
addon.CheckPriceTiers = function() return false end
addon.RefreshInventory = function(options)
    options.stock = function() return owned and 999 or 0, 0 end
end
addon.PreparePlanOptions = function(id, first, last, cash, green, data, done, reprice)
    local opts = {prices=data.prices, merchants={}, sellPrices={}, skill=1, cap=75, mining=0,
        level=60, known=yes, hasItem=yes, hasSpec=no, allowGreen=green, faction="Horde"}
    addon.RefreshInventory(opts)
    if deferred then waiting = function() done(opts) end else done(opts) end
    addon.testReprice = function() reprice(opts) end
end
addon.OpenPanel()
local panel = frames[addonName .. "Panel"]
panel.to:SetText("3")
panel.professions[171]:Click()
assert(panel.scanProfession:IsShown() and panel.scanProfession:GetText()=="Scan Alchemy")
local scanned, calls = nil, 0
addon.ToggleScan = function(id) scanned, calls = id, calls + 1 end
panel.scanProfession:Click()
assert(scanned==171 and calls==1)
panel.scanButton:Click()
assert(scanned==nil and calls==2)
local box = panel.purchaseBox
local function shop()
    for i=1,panel.lineCount do
        if panel.rows[i].left.text == "Shop this recipe" then panel.rows[i]:Click(); return end
    end
    error("Recipe action disappeared")
end
local function hasStatus(fragment)
    assert(box.status.text:find(fragment, 1, true), box.status.text)
end
panel.rows[1]:Click()
priceScan = true
shop()
assert(panel.purchaseCover.shown, "Shop this recipe ignored the click during the scan")
assert(not box.search.enabled); hasStatus("scan")
priceScan = false
addon.OnScanStatus("Scan canceled.", false)
assert(box.search.enabled)
box.close:Click()

deferred = true
panel.calculate:Click()
shop()
assert(panel.purchaseCover.shown and not box.search.enabled); hasStatus("calculat")
deferred = false
waiting()
assert(box.search.enabled and box.selection.step.recipe == potion)
box.close:Click()
panel.rows[1]:Click()
addon.testReprice()
shop()
assert(panel.purchaseCover.shown)
AuctionHouseFrame:Hide()
panel.purchaseCover.scripts.OnEvent(panel.purchaseCover, "AUCTION_HOUSE_CLOSED")
assert(not box.search.enabled); hasStatus("Open the Auction House")
AuctionHouseFrame:Show()
panel.purchaseCover.scripts.OnEvent(panel.purchaseCover, "AUCTION_HOUSE_SHOW")
assert(box.search.enabled)
owned = true
box.search:Click()
hasStatus("No Auction House purchases")
owned = false
box.search:Click()
assert(addon.IsPurchaseQueueActive() and not box.search.shown)
assert(box.scope.text:find(potion.name, 1, true))
box.close:Click()
assert(not addon.IsPurchaseQueueActive())
-- The selection must not silently switch if the pending calculation changes the range.
panel.to:SetText("4")
deferred = true
panel.calculate:Click()
shop()
waiting()
assert(not box.search.enabled)
hasStatus("select the step again")
box.close:Click()
panel.tabs.shopping:Click()
panel.byStep:Click()
panel.rows[1]:Click()
checking = true
shop()
hasStatus("price check")
checking = false
addon.OnScanStatus("", false)
assert(box.search.enabled and box.selection.step.recipe == potion)
print("PASS Alchemy recipe shopping during scans, calculation, repricing, AH changes, bag checks and route replacement")
