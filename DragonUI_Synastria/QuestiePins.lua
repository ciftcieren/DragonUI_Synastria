local _, NS = ...

-- Questie's quest data, drawn by DragonUI. Questie keeps doing all the work (which quests are available,
-- where objectives spawn, clustering) and keeps its minimap icons; its world-map icons are switched off
-- (Questie's own "map icons" setting) and this part draws the same icons as DragonUI map pins instead:
-- on DragonUI's canvas, so they zoom and pan with it, with DragonUI's nudge, glow and tooltip. Zone maps
-- show their own pins; continent maps show every zone's, placed through Questie's map data.
-- Townsfolk Questie tracks (trainers, vendors, mailboxes...) are drawn too, except the kinds DragonUI's map
-- already has its own pins for (flight masters, innkeepers, spirit healers), so those never show twice.
-- Opening a quest in the Map & Quest Log takes the map to where Questie places that quest and lights its pins;
-- hovering a quest in the list lights its pins, and hovering a pin lights its quest's row.
local Part = {}
NS.Register(Part)

local WM
local QMap, QLib, QQuest, QDB, QRoute
local updatedPins, shiftClickThrough, clickThrough
local pool, items = {}, {}
local dirty, lastRefresh = true, 0
local focus, flashUntil = nil, 0
local hoverSet, hoverPin, hoverRow
local litRows = {}      -- list rows a pin hover lit
local hookedRows = {}

local REFRESH_GAP = 0.25
local FLASH_SECONDS, FLASH_PULSES, FLASH_GROW = 2.5, 3, 0.6
local GLOW = "Interface\\WorldMap\\UI-QuestPoi-IconGlow"
local SIZE_FACTOR = 1.6
local NUDGE_GAP, NUDGE_PASSES = 0.9, 8
local DIM = 0.4
-- Questie townsfolk kinds the DragonUI map draws itself, and the DragonUI filter that draws them.
local DRAGONUI_HAS = { ["Flight Master"] = "flightPoints", ["Innkeeper"] = "inns", ["Spirit Healer"] = "graveyards" }
local OBJECTIVE = { monster = true, object = true, event = true, item = true }
local MONO_IDLE, MONO_HOVER = { 0.62, 0.62, 0.62 }, { 0.6, 1, 1 }

local function on(key)
    return NS.db and NS.db[key] ~= false
end

local function questieReady()
    return Questie and Questie.db and Questie.db.profile and QuestieLoader and QuestieCompat
        and QuestieCompat.UiMapData and QuestieCompat.GetCurrentUiMapID
end

local function active()
    return on("questiePins") and WM and WM.IsApplied and WM.IsApplied() and questieReady() and QMap ~= nil
end

local function modules()
    if QMap or not questieReady() then return end
    local ok, map = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieMap")
    if ok and map and map.questIdFrames then
        QMap = map
        QLib = select(2, pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieLib"))
        QQuest = select(2, pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieQuest"))
        -- The Synastria fork added objective-only removal along with the updated pin rules.
        updatedPins = type(QMap.UnloadObjectiveFrames) == "function"
        if updatedPins then QDB = QuestieLoader:ImportModule("QuestieDB") end
        local framePool = QuestieLoader:ImportModule("QuestieFramePool")
        shiftClickThrough = type(framePool.SetWorldMapShiftClickThrough) == "function"
        local route = QuestieLoader:ImportModule("QuestieRoute")
        if type(route.IsRouteEligible) == "function" then QRoute = route end
    end
end

local function markDirty()
    dirty = true
end

local function markRoutesDirty()
    if QRoute and QRoute.MarkCoordsDirty then QRoute:MarkCoordsDirty() end
end

local function markQuestPinsDirty()
    markDirty()
    markRoutesDirty()
end

-- Hooked into DragonUI's own map code: an error here is reported once and never breaks the map.
local function safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then NS.Report(err) end
    end
end

-- ---------------------------------------------------------------------------
-- Questie's world-map icons: off while this part draws them.
-- ---------------------------------------------------------------------------

local function eachQuestieFrame(fn)
    for _, frames in pairs(QMap.questIdFrames) do
        for _, name in pairs(frames) do
            local icon = _G[name]
            if icon and icon.data then fn(icon, nil) end
        end
    end
    for typ, byId in pairs(QMap.manualFrames or {}) do
        for _, frames in pairs(byId) do
            for _, name in pairs(frames) do
                local icon = _G[name]
                if icon and icon.data then fn(icon, typ) end
            end
        end
    end
end

local function takeOver()
    local profile = Questie.db.profile
    if profile.enableMapIcons == false then return end
    profile.enableMapIcons = false
    NS.db.questieMapTaken = true
    markRoutesDirty()
    eachQuestieFrame(function(icon)
        if not icon.miniMapIcon and not icon.hidden and icon.FakeHide then
            icon:FakeHide()
            for _, line in pairs(icon.data.lineFrames or {}) do
                if line.FakeHide then line:FakeHide() end
            end
        end
    end)
end

local function giveBack()
    if not (NS.db.questieMapTaken and questieReady()) then return end
    NS.db.questieMapTaken = nil
    Questie.db.profile.enableMapIcons = true
    if QQuest and QQuest.ToggleNotes then pcall(QQuest.ToggleNotes, QQuest, true) end
    markRoutesDirty()
end

-- Questie's own visibility rules (dailies, untracked, unexplored, its type filters...) minus the
-- world-map switch, which is off only because this part draws in Questie's place.
local function questieHides(icon)
    local profile = Questie.db.profile
    local saved = profile.enableMapIcons
    profile.enableMapIcons = true
    local ok, hidden = pcall(icon.ShouldBeHidden, icon)
    profile.enableMapIcons = saved
    return not ok or hidden
end

local function trackerHidden(data)
    local char = Questie.db.char
    if not char then return false end
    if char.TrackerHiddenQuests and char.TrackerHiddenQuests[data.Id] then return true end
    local objectives = char.TrackerHiddenObjectives
    return objectives and objectives[tostring(data.Id) .. " " .. tostring(data.ObjectiveIndex)] and true or false
end

local function showQuestPin(icon)
    local data = icon.data
    if not data or icon._needsUnload then return false end
    local kind = data.Type
    if kind == "available" and not on("questieAvailable") then return false end
    if kind == "complete" and not on("questieTurnins") then return false end
    if OBJECTIVE[kind] and not on("questieObjectives") then return false end
    return not trackerHidden(data) and not questieHides(icon)
end

local function routePinHidden() return false end

local function hookRoutes()
    if not QRoute then return end
    local original = QRoute.IsRouteEligible
    QRoute.IsRouteEligible = function(route, icon)
        if not active() or Questie.db.profile.enableMapIcons then return original(route, icon) end
        if icon.miniMapIcon or not showQuestPin(icon) then return false end
        -- Questie's route classifier also checks native frame visibility. Supply the visible
        -- pin data so its objective, tracking and route-option checks still run.
        return original(route, { data = icon.data, shouldBeShowing = true, ShouldBeHidden = routePinHidden })
    end
    markRoutesDirty()
end

-- ---------------------------------------------------------------------------
-- Pins
-- ---------------------------------------------------------------------------

-- questID -> quest log index, for the quests in the log.
local function logIndexes()
    local byID = {}
    for index = 1, GetNumQuestLogEntries() do
        local _, _, _, _, isHeader, _, _, _, id = GetQuestLogTitle(index)
        if not isHeader and id then byID[id] = index end
    end
    return byID
end

local function questName(questID)
    if QLib and QLib.GetColoredQuestName then
        local ok, name = pcall(QLib.GetColoredQuestName, QLib, questID, true, false, true)
        if ok and name then return name end
    end
    return "Quest " .. tostring(questID)
end

local function objectiveLine(objective)
    if not objective then return end
    pcall(function() if objective.Update then objective:Update() end end)
    local text = objective.Description or ""
    if objective.Needed then
        text = tostring(objective.Collected or 0) .. "/" .. tostring(objective.Needed) .. " " .. text
    end
    return text
end

local function objectiveHeader(data)
    local target = data.ObjectiveTargetId
    local name, level, kind = data.Name or UNKNOWN, UNKNOWN, "Unit"
    if data.Type == "event" then
        kind = "Event"
    elseif data.Type == "object" then
        kind = "Object"
        if target and target ~= 0 and QDB.QueryObjectSingle then
            name = QDB.QueryObjectSingle(target, "name") or name
        end
    elseif target and target ~= 0 and QDB.QueryNPCSingle then
        local query = QDB.QueryNPCSingle
        name = query(target, "name") or name
        local low, high = query(target, "minLevel"), query(target, "maxLevel")
        if low and high then
            level = low == high and tostring(low) or (low .. "–" .. high)
            if query(target, "rank") == 1 then level = level .. "+" end
        end
    end
    if target and target ~= 0 and Questie.db.profile.enableTooltipsNPCID then
        name = name .. " |cffcccccc(" .. target .. ")|r"
    end
    GameTooltip:SetText(name, 0.3, 1, 0.8)
    GameTooltip:AddDoubleLine(LEVEL or "Level", level, 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Type", kind, 0.8, 0.8, 0.8, 1, 1, 1)
end

local function objectiveColor(objective)
    local needed = objective and tonumber(objective.Needed)
    if not needed or needed <= 0 then return 0.8, 0.8, 0.8 end
    local progress = math.max(0, math.min(1, (tonumber(objective.Collected) or 0) / needed))
    return math.min(1, 2 * (1 - progress)), math.min(1, 2 * progress), 0
end

local setHover, hookRows

-- Everything drawn under the cursor, the way Questie lists a cluster: givers, then quests with objectives.
-- The quests in it light up, on the map and in the list.

local function showTooltip(pin)
    local here = pin.item
    if clickThrough or not here then return end
    local lit = {}
    GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
    local givers, quests, order, manual = {}, {}, {}, {}
    for _, item in ipairs(items) do
        local reach = (item.size + here.size) * 0.5
        if math.abs(item.px - here.px) <= reach and math.abs(item.py - here.py) <= reach then
            local data = item.data
            if item.questIndex then lit[item.questID] = true end
            if item.kind == "manual" then
                manual[#manual + 1] = data
            elseif data.Type == "available" or data.Type == "complete" then
                local giver = data.Name or "?"
                if not givers[giver] then
                    givers[giver] = {}
                    order[#order + 1] = giver
                end
                givers[giver][data.Id] = data.Type
            elseif data.Id then
                local lines = quests[data.Id]
                if not lines then
                    lines = { seen = {} }
                    quests[data.Id] = lines
                end
                local text = objectiveLine(data.ObjectiveData)
                if text and not lines.seen[text] then
                    lines.seen[text] = true
                    lines[#lines + 1] = { text = text, name = data.Name, objective = data.ObjectiveData }
                end
            end
        end
    end
    local first = true
    local rich = QDB and here.kind == "objective" and here.data.ObjectiveData
    if rich then
        objectiveHeader(here.data)
        first = false
    end
    local function head(text)
        if first then GameTooltip:SetText(text, 1, 1, 1) else GameTooltip:AddLine(text, 1, 1, 1) end
        first = false
    end
    for _, giver in ipairs(order) do
        head(giver)
        for questID, kind in pairs(givers[giver]) do
            local tag = kind == "complete" and "(Complete)" or "(Available)"
            GameTooltip:AddDoubleLine("  " .. questName(questID), tag, 1, 1, 1, 0.6, 0.6, 0.6)
        end
    end
    for questID, lines in pairs(quests) do
        head(questName(questID))
        for _, line in ipairs(lines) do
            local r, g, b = 0.8, 0.8, 0.8
            if rich then r, g, b = objectiveColor(line.objective) end
            GameTooltip:AddLine("  " .. line.text, r, g, b)
            if line.name and line.name ~= "" then GameTooltip:AddLine("    " .. line.name, 0.6, 0.6, 0.6) end
        end
    end
    for _, data in ipairs(manual) do
        local tip = data.ManualTooltipData or {}
        head(tip.Title or data.Name or "?")
        for _, row in ipairs(tip.Body or {}) do
            if type(row) == "table" then GameTooltip:AddDoubleLine(tostring(row[1] or ""), tostring(row[2] or ""), 0.8, 0.8, 0.8, 1, 1, 1) end
        end
    end
    if here.questIndex then GameTooltip:AddLine("Click to open the quest", 0.1, 1, 0.1) end
    GameTooltip:Show()
    if here.questID then lit[here.questID] = true end
    setHover(lit, pin)
end

local function stopFlash(pin)
    pin:SetScript("OnUpdate", nil)
    pin.icon:ClearAllPoints()
    pin.icon:SetAllPoints(pin)
end

local function flashUpdate(pin)
    local left = flashUntil - GetTime()
    if left <= 0 then
        stopFlash(pin)
        pin.glow:SetAlpha(0.6)
        pin.glow:SetSize(pin:GetWidth() * 2, pin:GetWidth() * 2)
        return
    end
    local time = FLASH_SECONDS - left
    local beat = math.sin(time / FLASH_SECONDS * FLASH_PULSES * math.pi * 2) * 0.5 + 0.5
    local fade = left / FLASH_SECONDS
    local size = pin:GetWidth() * (1 + FLASH_GROW * beat * fade)
    pin.icon:ClearAllPoints()
    pin.icon:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin.icon:SetSize(size, size)
    pin.glow:SetSize(size * 2, size * 2)
    pin.glow:SetAlpha(0.6 + 0.4 * beat * fade)
end

local function acquire(index)
    local pin = pool[index]
    if pin then return pin end
    pin = CreateFrame("Button", nil, WorldMapButton)
    pin.poolIndex = index
    if shiftClickThrough then pin:EnableMouse(not clickThrough) end
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints(pin)
    pin.glow = pin:CreateTexture(nil, "BACKGROUND")
    pin.glow:SetTexture(GLOW)
    pin.glow:SetBlendMode("ADD")
    pin.glow:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin.glow:Hide()
    pin:RegisterForClicks("LeftButtonUp")
    pin:SetScript("OnEnter", showTooltip)
    pin:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        if hoverPin == self then setHover(nil) end
    end)
    pin:SetScript("OnClick", function(self)
        local index = self.item and self.item.questIndex
        if not index then return end
        if WM.PanelShown and not WM.PanelShown() and WM.SetPanelShown then pcall(WM.SetPanelShown, true) end
        if WM.ShowQuestDetail then WM.ShowQuestDetail(index) end
    end)
    pool[index] = pin
    return pin
end

local function updateClickThrough()
    if not shiftClickThrough then return end
    local enabled = WorldMapFrame:IsShown() and IsShiftKeyDown() and true or false
    if clickThrough == enabled then return end
    clickThrough = enabled
    local ownedTooltip
    for _, pin in ipairs(pool) do
        if enabled and GameTooltip:IsOwned(pin) then ownedTooltip = true end
        pin:EnableMouse(not enabled)
    end
    if ownedTooltip then GameTooltip:Hide() end
    if enabled and hoverPin then setHover(nil) end
end

-- Overlapping givers slide apart (DragonUI's map pins do the same); objectives keep their spot.
local function spread(list, width, height)
    for _ = 1, NUDGE_PASSES do
        local moved = false
        for i = 1, #list - 1 do
            local a = list[i]
            for j = i + 1, #list do
                local b = list[j]
                local minDist = (a.size + b.size) * 0.5 * NUDGE_GAP
                local dx, dy = b.px - a.px, b.py - a.py
                local dist = math.sqrt(dx * dx + dy * dy)
                if dist < minDist then
                    if dist < 0.5 then
                        local angle = (i + j) * 2.399
                        dx, dy, dist = math.cos(angle), math.sin(angle), 1
                    end
                    local push = (minDist - dist) / dist * 0.5
                    a.px, a.py = a.px - dx * push, a.py - dy * push
                    b.px, b.py = b.px + dx * push, b.py + dy * push
                    moved = true
                end
            end
        end
        if not moved then break end
    end
    for _, item in ipairs(list) do
        local half = item.size * 0.5
        item.px = math.max(half, math.min(width - half, item.px))
        item.py = math.max(half, math.min(height - half, item.py))
    end
end

local function iconSize(data)
    local scale = 1
    if data.GetIconScale then
        local ok, value = pcall(data.GetIconScale, data)
        if ok and type(value) == "number" then scale = value end
    end
    return math.max(10, 16 * scale * (Questie.db.profile.globalScale or 0.7) * SIZE_FACTOR)
end

local function hideAll(from)
    for index = from, #pool do
        stopFlash(pool[index])
        pool[index]:Hide()
    end
end

-- Related objectives can tint together. A map hover only rings the pin that owns the tooltip.
local function paintPin(pin)
    local item = pin.item
    local questID = item and item.questID
    local related
    if hoverPin then
        related = questID and hoverPin.item and hoverPin.item.questID == questID
    else
        related = hoverSet and questID and hoverSet[questID]
    end
    local ring = (hoverPin == pin and questID ~= nil) or (hoverRow and related)
    if item and item.data.isSingleSpawnMono then
        local color = MONO_IDLE
        if related then
            color = Questie.db.profile.questObjectiveColors and item.data.IconColor or MONO_HOVER
        end
        pin.icon:SetVertexColor(unpack(color))
    end
    if ring or (related and item.kind == "objective") then
        pin:SetAlpha(1)
    else
        pin:SetAlpha(pin.baseAlpha or 1)
    end
    pin.glow:SetAlpha(ring and 0.9 or 0.6)
    if ring or pin.baseGlow then pin.glow:Show() else pin.glow:Hide() end
end

-- DragonUI's quest list rows (its own pool, so found by walking the list): row-shaped children with a quest.
local function questRows()
    local scroll = _G.DragonUIWorldMapQuestList
    local child = scroll and scroll:GetScrollChild()
    if not child then return {}, scroll end
    local rows = {}
    for _, row in ipairs({ child:GetChildren() }) do
        if row.title and row.badge and row:IsShown() and row._questID then rows[#rows + 1] = row end
    end
    return rows, scroll, child
end

local function unlightRows()
    for row in pairs(litRows) do
        row:UnlockHighlight()
        if not row._focused and row._color then row.title:SetTextColor(row._color.r, row._color.g, row._color.b) end
    end
    wipe(litRows)
end

-- Scrolls the list only when the row is out of sight, so a hover never shuffles a visible list.
local function scrollTo(row, scroll, child)
    if not (scroll:IsVisible() and row:GetTop() and child:GetTop()) then return end
    local offset = child:GetTop() - row:GetTop()
    local view, height = scroll:GetVerticalScroll(), scroll:GetHeight()
    if offset >= view and offset + row:GetHeight() <= view + height then return end
    local target = math.max(0, math.min(offset - height / 3, scroll:GetVerticalScrollRange()))
    scroll:SetVerticalScroll(target)
end

local function lightRows(set)
    unlightRows()
    if not set then return end
    local rows, scroll, child = questRows()
    local first
    for _, row in ipairs(rows) do
        if set[row._questID] then
            row:LockHighlight()
            row.title:SetTextColor(1, 1, 1)
            litRows[row] = true
            first = first or row
        end
    end
    if first then scrollTo(first, scroll, child) end
end

function setHover(set, pin, row)
    if set and not next(set) then set = nil end
    hoverSet, hoverPin, hoverRow = set, pin, row
    for _, pin in ipairs(pool) do
        if pin:IsShown() then paintPin(pin) end
    end
    lightRows(pin and set or nil)
end

-- Rows are made as the list grows; each gets the hover once, and reads its quest when it fires.
function hookRows()
    for _, row in ipairs((questRows())) do
        if not hookedRows[row] then
            hookedRows[row] = true
            row:HookScript("OnEnter", function(self)
                if active() and self._questID then setHover({ [self._questID] = true }, nil, self) end
            end)
            row:HookScript("OnLeave", function(self)
                if hoverRow == self then setHover(nil) end
            end)
        end
    end
end

local CONTINENT, AZEROTH = 2, 947
local CONTINENT_SIZE = 0.7

local function overviewMap(uiMapID)
    local info = QuestieCompat.UiMapData[uiMapID]
    if not info or not QuestieCompat.HBD then return false end
    if updatedPins then return info.mapType == CONTINENT or uiMapID == AZEROTH end
    return info.mapType == CONTINENT and not Questie.db.profile.hideIconsOnContinents
end

-- Where an icon sits on the shown map (0-1), or nil when it isn't on it.
local function place(icon, uiMapID, overview)
    if icon.UiMapID == uiMapID then return icon.x / 100, icon.y / 100 end
    if not overview then return end
    local HBD = QuestieCompat.HBD
    local pins = QuestieCompat.HBDPins
    local nativePin = updatedPins and pins and pins.worldmapPins and pins.worldmapPins[icon]
    if nativePin and nativePin.worldMapShowFlag == HBD_PINS_WORLDMAP_SHOW_CURRENT then return end
    local wx, wy, instance = HBD:GetWorldCoordinatesFromZone(icon.x / 100, icon.y / 100, icon.UiMapID)
    if not wx then return end
    if uiMapID == AZEROTH then
        if nativePin and nativePin.worldMapShowFlag == HBD_PINS_WORLDMAP_SHOW_WORLD then
            return HBD:GetAzerothWorldMapCoordinatesFromWorld(wx, wy, instance)
        end
    elseif instance == QuestieCompat.UiMapData[uiMapID].instance then
        return HBD:GetZoneCoordinatesFromWorld(wx, wy, uiMapID)
    end
end

local function collect(uiMapID, width, height)
    wipe(items)
    local overview = overviewMap(uiMapID)
    local onlyTurnins = updatedPins and overview and Questie.db.profile.hideIconsOnContinents
    local mapConfig = WM:Config()
    local showTownsfolk = on("questieTownsfolk")
    local seen = {}
    eachQuestieFrame(function(icon, typ)
        local data = icon.data
        if icon.miniMapIcon or icon._needsUnload or not icon.x or not icon.y or not icon.UiMapID then return end
        if onlyTurnins and (typ or data.Type ~= "complete") then return end
        local x, y = place(icon, uiMapID, overview)
        if not x or not y then return end
        local item, key
        if typ then
            if not showTownsfolk or not Questie.db.profile.enabled then return end
            local own = DRAGONUI_HAS[typ]
            if own and mapConfig[own] ~= false then return end
            key = typ .. ":" .. tostring(data.id) .. ":" .. icon.x .. ":" .. icon.y
            if seen[key] then return end
            seen[key] = true
            item = { kind = "manual", texture = data.Icon, r = 1, g = 1, b = 1 }
        else
            local kind = data.Type
            if not showQuestPin(icon) then return end
            key = tostring(data.Id) .. ":" .. tostring(kind) .. ":" .. tostring(data.ObjectiveIndex) .. ":" .. icon.x .. ":" .. icon.y
            if seen[key] then return end
            seen[key] = true
            local tex = icon.texture
            local color = Questie.db.profile.questObjectiveColors and data.IconColor
            item = {
                kind = OBJECTIVE[kind] and "objective" or kind,
                texture = tex and tex:GetTexture(),
                r = color and color[1] or 1, g = color and color[2] or 1, b = color and color[3] or 1,
                faded = (data.QuestData and data.QuestData.FadeIcons or (data.ObjectiveData and data.ObjectiveData.FadeIcons))
                    and kind ~= "complete",
                questID = data.Id,
            }
        end
        if not item.texture then return end
        item.data = data
        item.key, item.mapID = key, icon.UiMapID
        item.size = iconSize(data) * (overview and CONTINENT_SIZE or 1)
        item.px, item.py = x * width, y * height
        items[#items + 1] = item
    end)
end

local function refresh()
    dirty = false
    lastRefresh = GetTime()
    local scale = WM and WM.canvasScale
    if not (active() and scale and WorldMapFrame:IsShown()) then
        hideAll(1)
        return
    end
    local ok, uiMapID = pcall(QuestieCompat.GetCurrentUiMapID)
    if not ok or not uiMapID then
        hideAll(1)
        return
    end
    local width, height = WorldMapButton:GetWidth() * scale, WorldMapButton:GetHeight() * scale
    collect(uiMapID, width, height)
    local overview = overviewMap(uiMapID)

    local givers, inLog = {}, logIndexes()
    for _, item in ipairs(items) do
        if item.kind ~= "objective" then givers[#givers + 1] = item end
        if item.questID then item.questIndex = inLog[item.questID] end
    end
    -- A continent holds hundreds of givers: nudging them all apart would cost more than it shows.
    if not overview then spread(givers, width, height) end

    -- Objectives first, so givers and turn-ins draw over the area they sit in.
    table.sort(items, function(a, b)
        local ra, rb = a.kind == "objective" and 1 or 2, b.kind == "objective" and 1 or 2
        if ra ~= rb then return ra < rb end
        return a.py < b.py
    end)

    local pinScale = 1 / scale
    local base = WorldMapButton:GetFrameLevel()
    local flashing = GetTime() < flashUntil
    if hoverPin then
        local previous, current = hoverPin.item, items[hoverPin.poolIndex]
        -- A redraw can recycle the hovered button for a different marker without an OnLeave.
        if not current or previous.key ~= current.key or previous.mapID ~= current.mapID then
            if GameTooltip:IsOwned(hoverPin) then GameTooltip:Hide() end
            setHover(nil)
        end
    end
    for index, item in ipairs(items) do
        local pin = acquire(index)
        pin.item = item
        pin:SetScale(pinScale)
        pin:SetSize(item.size, item.size)
        pin.icon:SetTexture(item.texture)
        pin.icon:SetVertexColor(item.r, item.g, item.b)
        local focused = focus ~= nil and item.questID == focus
        local alpha = item.faded and 0.5 or 1
        if focus and not focused and item.kind == "objective" then alpha = alpha * DIM end
        pin.baseAlpha, pin.baseGlow = alpha, focused
        pin:SetFrameLevel(base + (item.kind == "objective" and 3 or 4))
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", WorldMapButton, "TOPLEFT", item.px, -item.py)
        pin.glow:SetSize(item.size * 2, item.size * 2)
        if focused and flashing then pin:SetScript("OnUpdate", flashUpdate) else stopFlash(pin) end
        paintPin(pin)
        pin:Show()
    end
    hideAll(#items + 1)
    hookRows()
end

function NS.RefreshQuestiePins()
    modules()
    if active() then takeOver() else giveBack() end
    markRoutesDirty()
    refresh()
end

-- ---------------------------------------------------------------------------
-- Opening a quest takes the map to it
-- ---------------------------------------------------------------------------

-- The map Questie puts most of the quest's pins on: turn-ins once complete, objectives before.
local function bestMap(questID)
    local counts, best, bestCount = {}, nil, 0
    local wantComplete = false
    for _, name in pairs(QMap.questIdFrames[questID] or {}) do
        local icon = _G[name]
        if icon and icon.data and not icon.miniMapIcon and icon.data.Type == "complete" then wantComplete = true end
    end
    for _, name in pairs(QMap.questIdFrames[questID] or {}) do
        local icon = _G[name]
        local data = icon and icon.data
        if data and not icon.miniMapIcon and icon.UiMapID and (data.Type == "complete") == wantComplete
            and not questieHides(icon) then
            counts[icon.UiMapID] = (counts[icon.UiMapID] or 0) + 1
            if counts[icon.UiMapID] > bestCount then best, bestCount = icon.UiMapID, counts[icon.UiMapID] end
        end
    end
    return best
end

local function showMap(uiMapID)
    local info = QuestieCompat.UiMapData[uiMapID]
    if not (info and info.mapID and info.mapID > 0) then return false end
    local level = math.floor((info.mapID % 1) * 10 + 0.5)
    SetMapByID(math.floor(info.mapID) - 1)
    if level > 0 then SetDungeonMapLevel(level) end
    return true
end

local function focusQuest(questID)
    focus = questID
    flashUntil = questID and GetTime() + FLASH_SECONDS or 0
    if not (questID and active() and WorldMapFrame:IsShown()) then
        markDirty()
        return
    end
    local current = select(2, pcall(QuestieCompat.GetCurrentUiMapID))
    local here = false
    for _, name in pairs(QMap.questIdFrames[questID] or {}) do
        local icon = _G[name]
        if icon and icon.data and not icon.miniMapIcon and icon.UiMapID == current and not questieHides(icon) then
            here = true
            break
        end
    end
    if not here then
        local target = bestMap(questID)
        if not (target and showMap(target)) and WM.OpenToQuest then
            -- Questie has no place for it (a server-custom quest): ask the client like DragonUI does.
            WM.OpenToQuest(questID)
        end
    end
    refresh()
end

local function questAt(index)
    local title, _, _, _, isHeader, _, _, _, questID = GetQuestLogTitle(index or 0)
    if title and not isHeader then return questID end
end

-- ---------------------------------------------------------------------------
-- Map filter menu: the same switches as the settings tab
-- ---------------------------------------------------------------------------

local FILTERS = {
    { "questieAvailable", "Questie: Available quests" },
    { "questieTurnins", "Questie: Turn-ins" },
    { "questieObjectives", "Questie: Objectives" },
    { "questieTownsfolk", "Questie: Townsfolk" },
}

local function hookFilterMenu()
    local Menu = NS.D.Menu
    if not (Menu and Menu.Open) or Menu._dsynQuestie then return end
    Menu._dsynQuestie = true
    local open = Menu.Open
    Menu.Open = function(anchor, entries, ...)
        if anchor == _G.DragonUIWorldMapFilterButton and type(entries) == "table" and active() then
            entries[#entries + 1] = { isDivider = true }
            for _, filter in ipairs(FILTERS) do
                local key = filter[1]
                entries[#entries + 1] = {
                    text = filter[2],
                    checked = function() return on(key) end,
                    keepShown = true,
                    func = safe(function()
                        NS.db[key] = not on(key)
                        markRoutesDirty()
                        refresh()
                    end),
                }
            end
        end
        return open(anchor, entries, ...)
    end
end

-- ---------------------------------------------------------------------------

-- DragonUI applies its map at login too, in no set order with this file: the takeover waits for it.
-- Only once a session, so a user who turns Questie's map icons back on in Questie keeps them.
local settled


function Part.Check()
    if not QMap then return end
    if not settled and active() then
        settled = true
        takeOver()
        markDirty()
    end
    if active() and WorldMapFrame:IsShown() then hookRows() end
    -- DragonUI's map switched off: Questie draws its own map icons again.
    if NS.db.questieMapTaken and WM.Enabled and not WM:Enabled() then giveBack() end
end

function Part.Init()
    WM = NS.D and NS.D.WorldMap
    if not (WM and WorldMapButton and Questie) then return end
    modules()
    if not QMap then return end

    hookFilterMenu()
    hookRoutes()

    hooksecurefunc(QMap, "QueueDraw", markDirty)
    hooksecurefunc(QMap, "UnloadQuestFrames", markQuestPinsDirty)
    if updatedPins then
        hooksecurefunc(QMap, "UnloadObjectiveFrames", markQuestPinsDirty)
        local pins = QuestieCompat.HBDPins
        if pins and pins.AddWorldMapIconMap then
            -- World-map projection needs the display flags, which are set when the queue drains.
            hooksecurefunc(pins, "AddWorldMapIconMap", function(_, ref)
                if ref == Questie then markDirty() end
            end)
        end
    end
    hooksecurefunc(QMap, "UnloadManualFrames", markDirty)
    hooksecurefunc("WorldMapFrame_Update", markDirty)
    -- DragonUI re-lays its own pins on every resize and zoom step; ours follow in the same pass.
    if WM.RefreshMapPins then hooksecurefunc(WM, "RefreshMapPins", safe(function() if active() then refresh() end end)) end
    if WM.ShowQuestDetail then
        hooksecurefunc(WM, "ShowQuestDetail", safe(function(index)
            if active() then focusQuest(questAt(index)) end
        end))
    end
    if WM.HideQuestDetail then hooksecurefunc(WM, "HideQuestDetail", safe(function() focusQuest(nil) end)) end
    WorldMapFrame:HookScript("OnHide", function()
        focus, flashUntil, hoverSet, hoverPin, hoverRow = nil, 0, nil, nil, nil
        unlightRows()
        updateClickThrough()
    end)
    WorldMapFrame:HookScript("OnShow", function()
        updateClickThrough()
        markDirty()
    end)

    local driver = CreateFrame("Frame")
    driver:RegisterEvent("QUEST_LOG_UPDATE")
    if shiftClickThrough then
        driver:RegisterEvent("MODIFIER_STATE_CHANGED")
        updateClickThrough()
    end
    driver:SetScript("OnEvent", function(_, event, key)
        if event == "QUEST_LOG_UPDATE" then
            markDirty()
        elseif key == "LSHIFT" or key == "RSHIFT" then
            updateClickThrough()
        end
    end)
    driver:SetScript("OnUpdate", function()
        if dirty and WorldMapFrame:IsShown() and GetTime() - lastRefresh >= REFRESH_GAP then
            local ok, err = pcall(refresh)
            if not ok then NS.Report(err) end
        end
    end)
end
