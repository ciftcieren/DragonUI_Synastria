local _, NS = ...

-- The same item ID can exist at several forge tiers. Always read the slot's full link.
local Part = {}
NS.Register(Part)

local D, A = NS.D, NS.Attune
local letters = { "T", "W", "L" }
local corners = {
    TOPRIGHT = { -2, -2 }, TOPLEFT = { 2, -2 },
    BOTTOMRIGHT = { -2, 2 }, BOTTOMLEFT = { 2, 2 },
}
local slots = {}

local function paint(button, slot)
    local db, text = NS.db, slot.text
    local tier = db.forgeIndicators ~= false and db[slot.option] ~= false and A.Forge(slot.link)
    if not letters[tier] then
        if text then text:Hide() end
        return
    end

    if not text then
        text = button:CreateFontString(nil, "OVERLAY")
        text:SetDrawLayer("OVERLAY", 7)
        slot.text = text
    end
    local level = button.__DragonUI_ILvl
    local font = level and level:GetFont() or (D.Fonts and D.Fonts.ACTIONBAR)
    local size = db.forgeSize or 12
    text:SetFont(font or NumberFontNormalSmall:GetFont(), size, "THICKOUTLINE")
    if not text:GetFont() then text:SetFont(NumberFontNormalSmall:GetFont(), size, "THICKOUTLINE") end

    local corner = corners[db.forgeCorner] and db.forgeCorner or "TOPRIGHT"
    local x, y = unpack(corners[corner])
    -- Move inward when the chosen edge already carries a number.
    local edge = y < 0 and "TOP" or "BOTTOM"
    local occupied = level and level:IsShown() and level:GetPoint(1) == edge
    if corner == "BOTTOMRIGHT" then
        local name = button:GetName()
        local count = (name and _G[name .. "Count"]) or button.Count
        if count and type(count) ~= "number" and count.IsShown and count:IsShown() and (tonumber(count:GetText()) or 0) > 1 then occupied = true end
    end
    if slot.player and D.GetModuleConfig and D.IsModuleEnabled and D:IsModuleEnabled("itemlevel") then
        local cfg = D:GetModuleConfig("itemlevel")
        if cfg and cfg.show_durability and GetInventoryItemDurability(button:GetID()) then
            occupied = occupied or edge == (cfg.position == "TOP" and "BOTTOM" or "TOP")
        end
    end
    if occupied then
        corner = x < 0 and "RIGHT" or "LEFT"
        y = 0
    end
    if x > 0 and button._dsynAttune and button._dsynAttune:IsShown() then
        x = x + button._dsynAttune:GetWidth()
    end
    text:ClearAllPoints()
    text:SetPoint(corner, slot.anchor or button, corner, x, y)
    text:SetText(letters[tier])
    text:SetTextColor(unpack(A.ForgeColors[tier]))
    text:Show()
end

-- Keep the current link even with the option off so open windows can repaint immediately.
local function update(button, link, option, anchor, player)
    if not button then return end
    local slot = slots[button]
    if not slot then
        if not link then return end
        slot = {}
        slots[button] = slot
    end
    slot.link = type(link) == "string" and link or nil
    slot.option, slot.anchor, slot.player = option or "forgeOther", anchor, player
    paint(button, slot)
end

function NS.RefreshForgeIndicators()
    for button, slot in pairs(slots) do paint(button, slot) end
end

local function container(frame)
    local bag, name = frame:GetID(), frame:GetName()
    if not name or not bag then return end
    for i = 1, frame.size or GetContainerNumSlots(bag) do
        local b = _G[name .. "Item" .. i]
        if b then update(b, GetContainerItemLink(bag, b:GetID()), "forgeBags") end
    end
end

local function bank(b)
    if b and not b.isBag then update(b, GetContainerItemLink(-1, b:GetID()), "forgeBags") end
end

local function guild()
    if not GuildBankFrame or not GuildBankFrame:IsShown() then return end
    local tab = GetCurrentGuildBankTab()
    for i = 1, MAX_GUILDBANK_SLOTS_PER_TAB or 98 do
        local b = _G["GuildBankColumn" .. math.ceil(i / 14) .. "Button" .. ((i - 1) % 14 + 1)]
        if b then update(b, GetGuildBankItemLink(tab, i), "forgeBags") end
    end
end

local function bagster(b, link, anchor, context)
    if context == "bags" or context == "bank" or context == "guildbank" then
        update(b, link, "forgeBags", anchor)
    end
end

local function equipment(b)
    if b then update(b, GetInventoryItemLink("player", b:GetID()), "forgeGear", nil, true) end
end

local function inspect(b)
    local unit = InspectFrame and InspectFrame.unit
    local ready = unit and D.IsInspectDataFor and D:IsInspectDataFor(unit)
    if b then update(b, ready and GetInventoryItemLink(unit, b:GetID()) or nil, "forgeGear") end
end

local gear = { "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet", "Wrist",
    "Hands", "Finger0", "Finger1", "Trinket0", "Trinket1", "Back", "MainHand", "SecondaryHand", "Ranged", "Tabard" }

local function refreshGear()
    for _, name in ipairs(gear) do equipment(_G["Character" .. name .. "Slot"]) end
end

local function refreshInspect()
    for _, name in ipairs(gear) do inspect(_G["Inspect" .. name .. "Slot"]) end
end

-- Vendor stock reuses the buyback buttons. Clear their letters when returning to stock.
local function merchantStock()
    for i = 1, MERCHANT_ITEMS_PER_PAGE or 10 do
        update(_G["MerchantItem" .. i .. "ItemButton"], nil)
    end
    local n = GetNumBuybackItems()
    update(MerchantBuyBackItemItemButton, n > 0 and GetBuybackItemLink(n) or nil)
end

local function buyback()
    local n = GetNumBuybackItems()
    for i = 1, BUYBACK_ITEMS_PER_PAGE or 12 do
        update(_G["MerchantItem" .. i .. "ItemButton"], i <= n and GetBuybackItemLink(i) or nil)
    end
end

local function loot(index)
    local name = "LootButton" .. index
    local b = _G[name]
    if b then update(b, b.slot and GetLootSlotLink(b.slot), nil, _G[name .. "IconTexture"]) end
end

local function roll(frame)
    local icon = _G["GroupLootFrame" .. frame:GetID() .. "IconFrame"]
    update(icon, frame.rollID and GetLootRollItemLink(frame.rollID))
end

local function readMail()
    local id = InboxFrame and InboxFrame.openMailID
    for i = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        update(_G["OpenMailAttachmentButton" .. i], id and GetInboxItemLink(id, i))
    end
end

local function sendMail()
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do
        update(_G["SendMailAttachment" .. i], GetSendMailItemLink and GetSendMailItemLink(i))
    end
end

local function auction(prefix, kind, count)
    local scroll = _G[prefix .. "ScrollFrame"]
    if not scroll then return end
    local offset = FauxScrollFrame_GetOffset(scroll) or 0
    for i = 1, count or 8 do
        local b = _G[prefix .. "Button" .. i .. "Item"]
        if b then update(b, b:GetParent():IsShown() and GetAuctionItemLink(kind, offset + i) or nil) end
    end
end

local hooks = {
    ContainerFrame_Update = container,
    BankFrameItemButton_Update = bank,
    GuildBankFrame_Update = guild,
    PaperDollItemSlotButton_Update = equipment,
    InspectPaperDollItemSlotButton_Update = inspect,
    MerchantFrame_UpdateMerchantInfo = merchantStock,
    MerchantFrame_UpdateBuybackInfo = buyback,
    LootFrame_UpdateButton = loot,
    GroupLootFrame_OnShow = roll,
    OpenMail_Update = readMail,
    SendMailFrame_Update = sendMail,
    TradeFrame_UpdatePlayerItem = function(i) update(_G["TradePlayerItem" .. i .. "ItemButton"], GetTradePlayerItemLink(i)) end,
    TradeFrame_UpdateTargetItem = function(i) update(_G["TradeRecipientItem" .. i .. "ItemButton"], GetTradeTargetItemLink(i)) end,
    AuctionFrameBrowse_Update = function() auction("Browse", "list", NUM_BROWSE_TO_DISPLAY) end,
    AuctionFrameBid_Update = function() auction("Bid", "bidder", NUM_BIDS_TO_DISPLAY) end,
    AuctionFrameAuctions_Update = function() auction("Auctions", "owner", NUM_AUCTIONS_TO_DISPLAY) end,
}

local function install()
    for name, fn in pairs(hooks) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, fn)
            hooks[name] = nil
        end
    end
end

function Part.Init()
    install()
    if D.UpdateItemLevelSlot then hooksecurefunc(D, "UpdateItemLevelSlot", bagster) end
    -- DragonUI can move its numbers on already visible items without updating their links.
    for _, name in ipairs({ "RefreshItemLevel", "RefreshItemLevelPosition", "RestoreItemLevelSystem" }) do
        if D[name] then hooksecurefunc(D, name, NS.RefreshForgeIndicators) end
    end
    if D.RegisterInspectDataCallback then D:RegisterInspectDataCallback(refreshInspect) end
    local events = CreateFrame("Frame")
    events:RegisterEvent("ADDON_LOADED")
    events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:SetScript("OnEvent", function(_, event)
        if event == "ADDON_LOADED" then install() else refreshGear() end
    end)
    refreshGear()
    -- DragonUI installs its item-level hooks after login.
    NS.After(2, NS.RefreshForgeIndicators)
end

-- Synastria can publish its item API after login.
function Part.Check()
    if GetItemLinkTitanforge then
        Part.Check = nil
        NS.RefreshForgeIndicators()
    end
end
