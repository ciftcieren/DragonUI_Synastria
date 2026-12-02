local _, NS = ...

-- The server's Finder ("Tracking") panel on the world map.
-- Server layout (from /dsyn dump): 224x512 at WorldMapFrame TOPRIGHT -24 -14; lists FindThingFrame-Scroll1
-- (16,-30, 129x128) and -Scroll2 (16,-170, 129x200), each with a "-Slider"; FindThingFrame-Search (28,-380, 128x20).
-- DragonUI draws its map border inside WorldMapFrame, so that anchor overlaps the map. Here the panel docks to the
-- right of DragonUI's border at the same height, with the search on top like the map's quest log, and the lists
-- filling the rest. Alt+drag still moves it freely. Each list sits in the Map & Quest Log list's well
-- (parchment and gold ring), with the quest log's scrollbar on the stone by the panel's right edge. The panel
-- is 72px wider than the server's, to the right.
local NAME = "FindThingFrame"
local DOCK_GAP = 0         -- both metal frames keep their visible edge on the frame line, so 0 makes them touch
local SNAP = 40            -- an Alt+drag dropped this close to the map's edge docks again
local SIDE = 16
local TOP = 30             -- below the 21px title band
local SEARCH_H, LIST_GAP = 20, 16
local LIST1_H = 128
local RING_OUTSET = 4      -- the well's gold ring sits this far outside its well, as the quest log's does
local WELL_PAD = 8         -- the list inside its well, so rows clear the ring's rounded corners
local PANEL_W = 296        -- 72 wider than the server's 224, all of it to the right: lists fit ~35 characters
local BAR_W, BAR_RIGHT, BAR_GAP = 8, 10, 6 -- the quest log's bar: its width, off the panel's edge, off the well

local Part = {}
NS.Register(Part)
NS.parts = NS.parts or {}
NS.parts.finder = Part

local finder

local function mapBorder()
    return _G.DragonUIWorldMapBorder
end

-- Collapsing hides the whole panel and moves "-Close" out of it, so that one button stays up to reopen it.
local function collapsed()
    return finder ~= nil and not finder:IsShown()
end

-- Expanded: the map's ↙ in our title band. Collapsed: a red ↗ beside the map's top-right corner.
local function syncCollapseButton()
    local button = _G[NAME .. "-Close"]
    if not (button and finder and finder._dsynSkinned) then return end
    if collapsed() then
        local border = mapBorder()
        button:SetFrameStrata("HIGH")
        button:SetFrameLevel(30)
        NS.SetRedIcon(button, "expand")
        if border then NS.Pin(button, { { "TOPLEFT", border, "TOPRIGHT", 1, 0 } }) end
    else
        button:SetFrameStrata(finder:GetFrameStrata())
        button:SetFrameLevel(finder:GetFrameLevel() + 10)
        NS.SetRedIcon(button, "condense")
        NS.Pin(button, { { "TOPRIGHT", finder, "TOPRIGHT", 1, 0 } })
    end
end

local function place()
    if not finder or finder._dsynMoving then return end
    syncCollapseButton()
    local pos, parent = NS.db.finder, finder:GetParent() or WorldMapFrame
    if pos.x ~= nil then
        NS.Pin(finder, { { "TOPLEFT", parent, "TOPLEFT", pos.x, pos.y } })
    elseif mapBorder() and mapBorder():IsShown() then
        local border = mapBorder()
        NS.Pin(finder, {
            { "TOPLEFT", border, "TOPRIGHT", DOCK_GAP, 0 },
            { "BOTTOMLEFT", border, "BOTTOMRIGHT", DOCK_GAP, 0 },
        })
    end
end

-- Screen-space distance from the finder's left edge to the map border's right edge.
local function distanceToMap()
    local border = mapBorder()
    if not (border and border:IsVisible() and border:GetRight() and finder:GetLeft()) then return nil end
    return math.abs(finder:GetLeft() * finder:GetEffectiveScale() - border:GetRight() * border:GetEffectiveScale())
        / UIParent:GetEffectiveScale()
end

local function save()
    local near = distanceToMap()
    if near and near <= SNAP then
        NS.db.finder.x, NS.db.finder.y = nil, nil
        return place()
    end
    local parent = finder:GetParent() or WorldMapFrame
    local left, top, pLeft, pTop = finder:GetLeft(), finder:GetTop(), parent:GetLeft(), parent:GetTop()
    if not (left and pLeft) then return end
    local r = parent:GetEffectiveScale() / finder:GetEffectiveScale()
    NS.db.finder.x, NS.db.finder.y = left - pLeft * r, top - pTop * r
    place()
end

function Part.Reset()
    NS.db.finder.x, NS.db.finder.y = nil, nil
    place()
end

-- The server sizes each scroll range for its own list heights (rows are 20px; bars from 120 / 190px), so after
-- each of its updates the range is redone for the height the list really has here.
local ROW_H, WHEEL_STEP = 20, 40

-- The row's label: the server keeps it as row.lbl; any FontString on the row will do otherwise.
local function labelOf(row)
    if row.lbl then return row.lbl end
    for _, region in ipairs({ row:GetRegions() }) do
        if region:GetObjectType() == "FontString" then return region end
    end
end

-- Rows are 130px with a 24-character cut; here they span the list and show the whole name (the colour code
-- the server puts in front of a tracked name is kept). Still too long: "...", and the server's tooltip has it.
local function widenLabel(label)
    local row = label:GetParent()
    local content = row and row:GetParent()
    local width = content and content:GetWidth()
    if not width or width <= 0 then return end
    row:SetWidth(width)
    label:SetWidth(width)
    local name = row.name and row.name[1]
    if type(name) == "string" and name ~= "" then
        local prefix = (label:GetText() or ""):match("^|c%x%x%x%x%x%x%x%x") or ""
        if label:GetText() ~= prefix .. name then
            label._dsynSetting = true
            label:SetText(prefix .. name)
            label._dsynSetting = nil
        end
    end
end

-- Hooked on the label itself, so it holds whichever server function fills the row, whenever it does.
local function holdLabel(row)
    local label = labelOf(row)
    if not label then return end
    if not label._dsynFull then
        label._dsynFull = true
        hooksecurefunc(label, "SetText", function(self)
            if not self._dsynSetting then widenLabel(self) end
        end)
    end
    widenLabel(label)
end

local function fixRange(scroll)
    local slider = _G[scroll:GetName() .. "-Slider"]
    local content = _G[scroll:GetName() .. "-Content"]
    if not (slider and content) then return end
    local rows = 0
    for _, row in ipairs({ content:GetChildren() }) do
        if row:IsShown() then
            rows = rows + 1
            holdLabel(row)
        end
    end
    local overflow = math.ceil(rows * ROW_H - scroll:GetHeight())
    -- Only when it differs from what the slider has (the server sets its own), so the checks stay quiet.
    local _, high = slider:GetMinMaxValues()
    if overflow > 0 then
        if high ~= overflow then slider:SetMinMaxValues(0, overflow) end
        if slider:GetValue() > overflow then slider:SetValue(overflow) end
        if not slider:IsShown() then slider:Show() end
    elseif slider:IsShown() then
        slider:SetValue(0)
        slider:Hide()
    end
end

local function fixRanges()
    for id = 1, 2 do
        local scroll = _G[NAME .. "-Scroll" .. id]
        if scroll then fixRange(scroll) end
    end
end

-- The server's list functions may live outside _G (its UI runs as its own code), so a hook on them is not
-- enough: while the panel shows, the lists are checked a few times a second (new rows, scroll range).
local hookedUpdate
local watcher
local function hookUpdates()
    local fn = _G.UpdateWorldmapFilter
    if type(fn) == "function" and fn ~= hookedUpdate then
        hooksecurefunc("UpdateWorldmapFilter", fixRanges)
        hookedUpdate = _G.UpdateWorldmapFilter
    end
    if not watcher then
        watcher = CreateFrame("Frame")
        local elapsed = 0
        watcher:SetScript("OnUpdate", function(_, dt)
            elapsed = elapsed + dt
            if elapsed < 0.25 then return end
            elapsed = 0
            local frame = _G[NAME]
            if frame and frame:IsVisible() and frame._dsynSkinned then
                local ok, err = pcall(fixRanges)
                if not ok then NS.Report(err) end
            end
        end)
    end
end

local function enableWheel(scroll)
    if scroll._dsynWheel then return end
    scroll._dsynWheel = true
    local slider = _G[scroll:GetName() .. "-Slider"]
    scroll:EnableMouseWheel(true)
    scroll:HookScript("OnMouseWheel", function(_, delta)
        if not (slider and slider:IsShown()) then return end
        local low, high = slider:GetMinMaxValues()
        slider:SetValue(math.max(low, math.min(high, slider:GetValue() - delta * WHEEL_STEP)))
    end)
    scroll:HookScript("OnSizeChanged", function(self) fixRange(self) end)
end

-- The Map & Quest Log's own bar (DragonUI's minimal scrollbar, CP.ReskinScrollBar). It looks a bar up by
-- Blizzard's names (<scroll>ScrollBar, its thumb and arrows), so the server's slider is registered under them.
local function questLogBar(scroll, slider)
    if slider._dsynBar then return end
    local CP = NS.D and NS.D.CharacterPanel
    if not (CP and CP.ReskinScrollBar) then return end
    slider._dsynBar = true
    local name, sliderName = scroll:GetName(), slider:GetName()
    _G[name .. "ScrollBar"] = slider
    _G[name .. "ScrollBarThumbTexture"] = slider:GetThumbTexture()
    _G[name .. "ScrollBarScrollUpButton"] = _G[sliderName .. "ScrollUpButton"]
    _G[name .. "ScrollBarScrollDownButton"] = _G[sliderName .. "ScrollDownButton"]
    local ok = pcall(CP.ReskinScrollBar, scroll, scroll, 0, 0, 0, true)
    -- The server scrolls by moving its content, not the scroll frame, so the grip follows the value too.
    if ok and slider._duiSync then slider:HookScript("OnValueChanged", slider._duiSync) end
end

-- A list's bar rides between its well and the panel's right edge, spanning the well.
local function layoutList(scroll, points)
    enableWheel(scroll)
    NS.Pin(scroll, points)
    local slider = _G[scroll:GetName() .. "-Slider"]
    if slider then
        questLogBar(scroll, slider)
        local x = WELL_PAD + RING_OUTSET + BAR_GAP
        NS.Pin(slider, {
            { "TOPLEFT", scroll, "TOPRIGHT", x, WELL_PAD },
            { "BOTTOMLEFT", scroll, "BOTTOMRIGHT", x, -WELL_PAD },
        })
    end
    local content = _G[scroll:GetName() .. "-Content"]
    if content and not content._dsynWidth then
        content._dsynWidth = true
        content:SetWidth(scroll:GetWidth())
        scroll:HookScript("OnSizeChanged", function(self) content:SetWidth(self:GetWidth()) end)
    end
end

-- The well's own rect: the list plus its padding, so the parchment and ring frame the rows with room.
local function well(frame, list)
    local holder = CreateFrame("Frame", nil, frame)
    holder:EnableMouse(false)
    holder:SetPoint("TOPLEFT", list, "TOPLEFT", -WELL_PAD, WELL_PAD)
    holder:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", WELL_PAD, -WELL_PAD)
    NS.Kit.QuestWell(frame._dsynBack, frame._dsynRing, holder, RING_OUTSET)
    return holder
end

local function layout(frame)
    -- Docked by its left edge, so the extra width all goes to the right.
    frame:SetWidth(PANEL_W)
    local right = -(BAR_RIGHT + BAR_W + BAR_GAP + RING_OUTSET + WELL_PAD)
    local left = SIDE + WELL_PAD
    local search = _G[NAME .. "-Search"]
    local listBottom = SIDE
    if search then
        search:SetHeight(SEARCH_H)
        -- Bottom of the panel, as the server had it; the input border's left cap hangs 5px out of the box.
        NS.Pin(search, {
            { "BOTTOMLEFT", frame, "BOTTOMLEFT", SIDE + 5, SIDE - 2 },
            { "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -SIDE, SIDE - 2 },
        })
        listBottom = SIDE + SEARCH_H + LIST_GAP
    end
    local listTop = TOP
    local list1, list2 = _G[NAME .. "-Scroll1"], _G[NAME .. "-Scroll2"]
    if list1 then
        list1:SetHeight(LIST1_H - 2 * WELL_PAD)
        layoutList(list1, {
            { "TOPLEFT", frame, "TOPLEFT", left, -(listTop + WELL_PAD) },
            { "TOPRIGHT", frame, "TOPRIGHT", right, -(listTop + WELL_PAD) },
        })
    end
    if list2 then
        local top2 = list1 and (listTop + LIST1_H + LIST_GAP) or listTop
        layoutList(list2, {
            { "TOPLEFT", frame, "TOPLEFT", left, -(top2 + WELL_PAD) },
            { "BOTTOMRIGHT", frame, "BOTTOMRIGHT", right, listBottom + WELL_PAD },
        })
    end
    -- Made once: the wells follow their lists' anchors, so later layouts move them too.
    if not frame._dsynWells and frame._dsynBack and frame._dsynRing then
        frame._dsynWells = true
        local well1 = list1 and well(frame, list1)
        local well2 = list2 and well(frame, list2)
        -- The quest list's filigree on the top well's crown.
        local top = well1 or well2
        if top then
            local filigree = frame._dsynRing:CreateTexture(nil, "OVERLAY")
            filigree:SetAtlasTexture("questlog-frame-filigree", true)
            filigree:SetPoint("TOP", top, "TOP", 0, RING_OUTSET)
        end
    end
    place()
    fixRanges()
end

local wasCollapsed

function Part.Check()
    if NS.db.finderSkin == false then return end
    hookUpdates()
    local frame = _G[NAME]
    if frame and frame == finder then
        -- Collapse can also come from the server's own code (its menu, a reload of its state).
        local now = collapsed()
        if now ~= wasCollapsed then
            wasCollapsed = now
            if frame:IsVisible() then NS.Skin(frame, { layout = layout }) end
            place()
        end
        return
    end
    if not frame then return end
    finder = frame

    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:HookScript("OnDragStart", function(self)
        if self == finder and IsAltKeyDown() then
            self._dsynMoving = true
            self._dsynPoints = nil -- let the drag move it
            self:StartMoving()
        end
    end)
    frame:HookScript("OnDragStop", function(self)
        if self._dsynMoving then
            self._dsynMoving = nil
            self:StopMovingOrSizing()
            save()
        end
    end)
    frame:HookScript("OnShow", place)
    frame:HookScript("OnHide", function(self)
        if self == finder then NS.After(0, syncCollapseButton) end
    end)
    -- Collapse/expand shows or hides the lists (and may redraw the server's art): redo ours a frame later,
    -- once the server's click handler has finished.
    local collapse = _G[NAME .. "-Close"]
    if collapse then
        collapse:HookScript("OnClick", function()
            NS.After(0, function()
                if frame ~= finder then return end
                NS.Skin(frame, { layout = layout })
                place()
            end)
        end)
    end
    -- DragonUI's map can switch windowed/maximized, which moves its border.
    local border = mapBorder()
    if border and not border._dsynHooked then
        border._dsynHooked = true
        border:HookScript("OnSizeChanged", place)
        border:HookScript("OnShow", place)
    end

    if not NS.Skin(frame, { layout = layout }) then place() end
end
