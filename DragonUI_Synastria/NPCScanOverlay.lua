local _, NS = ...

local Part = {}
NS.Register(Part)

local WM, overlay, canvas, viewport, content
local legend, legendParent, legendScale, legendLevel
local nativeCanvasLevel, guardedLayer
local lastMap, lastFloor, lastWidth, lastHeight, lastScale, lastWindowed, lastShowAll

local function setLevel(frame, level)
    if frame:GetFrameLevel() ~= level then frame:SetFrameLevel(level) end
end

local function positionLegend(windowed)
    if windowed then
        local width, height = WM.canvasW, WM.canvasH
        if viewport:GetWidth() ~= width or viewport:GetHeight() ~= height then
            viewport:SetSize(width, height)
            content:SetSize(width, height)
        end
        if legend:GetParent() ~= content then
            legendParent, legendScale, legendLevel = legend:GetParent(), legend:GetScale(), legend:GetFrameLevel()
            legend:SetParent(content)
            legend:ClearAllPoints()
            legend:SetAllPoints(content)
        end
        -- Use the scale of the unzoomed map for the legend's own size limits.
        local scale = width / WM.DETAIL_W
        if legend:GetScale() ~= scale then
            legend:SetScale(scale)
            canvas.KeyParentOnSizeChanged(legend)
        end
        local level = math.max(canvas:GetFrameLevel(), WorldMapButton:GetFrameLevel()) + 5
        setLevel(viewport, level)
        setLevel(content, level + 1)
        setLevel(legend, level + 2)
        setLevel(legend.Container, level + 3)
        setLevel(legend.Key, level + 4)
        setLevel(legend.Key.Body, level + 5)
        viewport:Show()
    elseif legendParent then
        viewport:Hide()
        legend:SetParent(legendParent)
        legend:ClearAllPoints()
        legend:SetAllPoints(legendParent)
        legend:SetScale(legendScale)
        setLevel(legend, legendLevel)
        setLevel(legend.Container, legendLevel + 1)
        setLevel(legend.Key, legendLevel + 2)
        setLevel(legend.Key.Body, legendLevel + 3)
        canvas.KeyParentOnSizeChanged(legend)
        legendParent = nil
    end
end

local function positionCanvas(windowed)
    if windowed then
        nativeCanvasLevel = nativeCanvasLevel or canvas:GetFrameLevel()
        -- Detailed terrain draws on the detail frame, and the map button sits above its art.
        local base = math.max(WorldMapDetailFrame:GetFrameLevel(), WorldMapButton:GetFrameLevel())
        setLevel(canvas, math.max(nativeCanvasLevel, base + 1))
    elseif nativeCanvasLevel then
        setLevel(canvas, nativeCanvasLevel)
        nativeCanvasLevel = nil
    end
end

local function refresh()
    local windowed = WM.IsWindowed() and WM.canvasW ~= nil and WM.canvasH ~= nil
    positionCanvas(windowed)
    positionLegend(windowed)

    local area = GetCurrentMapAreaID()
    local floor = GetCurrentMapDungeonLevel()
    local width, height = WorldMapDetailFrame:GetSize()
    local scale = WorldMapDetailFrame:GetEffectiveScale()
    if area == lastMap and floor == lastFloor and width == lastWidth and height == lastHeight
        and scale == lastScale and windowed == lastWindowed then return end

    lastMap, lastFloor, lastWidth, lastHeight, lastScale, lastWindowed = area, floor, width, height, scale, windowed
    if canvas.Enabled then canvas:OnMapUpdate() end
end

local function guardPinHover()
    local layer = canvas.PinLayer
    if not layer or layer == guardedLayer then return end
    guardedLayer = layer
    local isVisible = layer.IsVisible
    -- The overlay hit-tests textures by position. Scroll clipping alone leaves them eligible.
    layer.IsVisible = function(self)
        if viewport:IsVisible() and not viewport:IsMouseOver() then return false end
        return isVisible(self)
    end
end

function Part.Check()
    WM = NS.D and NS.D.WorldMap
    if not (WM and WM.IsApplied and WM.IsApplied()) then return end

    overlay = _NPCScan and _NPCScan.Overlay
    local modules = overlay and overlay.Modules
    canvas = modules and modules.List and modules.List.WorldMap
    legend = canvas and canvas.KeyParent
    if not (canvas and canvas.Loaded and legend) then return end
    Part.Check = nil

    viewport = CreateFrame("ScrollFrame", nil, WorldMapFrame)
    viewport:SetPoint("TOPLEFT", WorldMapFrame, "TOPLEFT", WM.FRAME_X + WM.INSET_L, -(WM.FRAME_Y + WM.SPACER_H))
    viewport:EnableMouse(false)
    viewport:Hide()
    content = CreateFrame("Frame", nil, viewport)
    content:SetSize(1, 1)
    viewport:SetScrollChild(content)

    local paint = canvas.Paint
    canvas.Paint = function(self, area)
        -- NPCScan's area ID is the same across floors, but the path coordinates are for terrain.
        if WM.IsWindowed() and not WM.OnTerrainFloor() then area = nil end
        paint(self, area)
        guardPinHover()
    end
    guardPinHover()

    lastShowAll = overlay.Options.ShowAll
    hooksecurefunc(overlay, "SetShowAll", function()
        local showAll = overlay.Options.ShowAll
        if showAll == lastShowAll then return end
        lastShowAll = showAll
        -- The overlay's own Show All refresh only iterates zones with patrol paths.
        if WM.IsWindowed() and canvas.Enabled then canvas:OnMapUpdate() end
    end)
    hooksecurefunc(WM, "Layout", refresh)
    if WM.OnModeChanged then
        hooksecurefunc(WM, "OnModeChanged", refresh)
    else
        WM.OnModeChanged = refresh
    end
    WorldMapFrame:HookScript("OnShow", refresh)
    viewport:RegisterEvent("WORLD_MAP_UPDATE")
    viewport:SetScript("OnEvent", refresh)
    refresh()
end
