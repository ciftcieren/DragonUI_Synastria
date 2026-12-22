local _, NS = ...

-- Keep optional addon controls clear of DragonUI's fixed map chrome.
local Part = {}
NS.Register(Part)

local WM, questButton, originalPoint, legendBox, insetScale

local function layout()
    local windowed = WM.IsWindowed()
    local button, filter = _G.Questie_WorldMapButton, _G.DragonUIWorldMapFilterButton
    if windowed and button and filter and not questButton and button:GetPoint(1) then
        -- Questie-335 normally attaches to the zoomable map.
        questButton, originalPoint = button, { button:GetPoint(1) }
        button:ClearAllPoints()
        button:SetPoint("RIGHT", filter, "LEFT", -6, 0)
    elseif not windowed and questButton then
        questButton:ClearAllPoints()
        questButton:SetPoint(unpack(originalPoint))
        questButton, originalPoint = nil, nil
    end

    local overlay = _NPCScan and _NPCScan.Overlay
    local list = overlay and overlay.Modules and overlay.Modules.List
    local canvas = list and list.WorldMap
    local legend = canvas and canvas.Loaded and canvas.KeyParent
    local box = windowed and legend and legend.Container
    if legendBox and legendBox ~= box then
        legendBox:ClearAllPoints()
        legendBox:SetAllPoints(legendBox:GetParent())
        legendBox, insetScale = nil, nil
    end
    if box then
        -- Inset the parent so all three native hover positions respect the same margins.
        local scale = WorldMapFrame:GetEffectiveScale() / box:GetEffectiveScale()
        if box == legendBox and scale == insetScale then return end
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", legend, "TOPLEFT", 6 * scale, -44 * scale)
        box:SetPoint("BOTTOMRIGHT", legend, "BOTTOMRIGHT", -6 * scale, 44 * scale)
        legendBox, insetScale = box, scale
    end
end

function Part.Check()
    -- Both addons are optional dependencies and have loaded by PLAYER_LOGIN if enabled.
    if not (Questie or (_NPCScan and _NPCScan.Overlay)) then
        Part.Check = nil
        return
    end
    WM = NS.D and NS.D.WorldMap
    if not (WM and WM.IsApplied and WM.IsApplied() and WM.OnModeChanged) then return end
    Part.Check = nil
    hooksecurefunc(WM, "Layout", layout)
    hooksecurefunc(WM, "OnModeChanged", layout)
    WorldMapFrame:HookScript("OnShow", layout)
    layout()
end
