local _, NS = ...

local Part = {}
NS.Register(Part)

local TILE_YARDS = 1600 / 3
local MAX_ZOOM, MAX_TILES = 3, 160
local UPDATE_INTERVAL = 0.05
local MINIMAP_PATH = "Textures\\Minimap\\"

local detail, map, driver, WM
local visible, pool, unavailable = {}, {}, {}
local view = {}

local function release(id, texture)
    texture:Hide()
    texture:SetTexture(nil)
    visible[id] = nil
    pool[#pool + 1] = texture
end

local function clear()
    for id, texture in pairs(visible) do release(id, texture) end
    view.zone = nil
end

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

local function visibleRect(width, height)
    local content = detail:GetParent()
    local clip = content and content:GetParent()
    -- At zoom, DragonUI puts the detail frame inside the scroll child of its map viewport.
    if not (clip and clip.GetScrollChild and clip:GetScrollChild() == content) then return end

    local mapLeft, mapTop = detail:GetLeft(), detail:GetTop()
    local clipLeft, clipTop = clip:GetLeft(), clip:GetTop()
    if not (mapLeft and mapTop and clipLeft and clipTop) then return end

    local scale = clip:GetEffectiveScale() / detail:GetEffectiveScale()
    local x = (clipLeft * scale - mapLeft) / width
    local y = (mapTop - clipTop * scale) / height
    return clamp(x, 0, 1), clamp(y, 0, 1),
        clamp(x + clip:GetWidth() * scale / width, 0, 1),
        clamp(y + clip:GetHeight() * scale / height, 0, 1)
end

local function acquire(hash)
    if unavailable[hash] then return end
    local texture = table.remove(pool)
    if not texture then
        texture = detail:CreateTexture(nil, "OVERLAY")
        texture:SetVertexColor(1, 0.96, 0.88)
    end
    if not texture:SetTexture(MINIMAP_PATH .. hash .. ".blp") and not texture:GetTexture() then
        unavailable[hash] = true
        pool[#pool + 1] = texture
        return
    end
    return texture
end

-- Crop tiles that cross the edges of the zone art. DragonUI's scroll frame clips the viewport.
local function place(texture, x, y, west, north, spanX, spanY, width, height)
    local left, top = (x - west) / spanX, (y - north) / spanY
    local right, bottom = (x + 1 - west) / spanX, (y + 1 - north) / spanY
    local x0, y0 = math.max(0, left), math.max(0, top)
    local x1, y1 = math.min(1, right), math.min(1, bottom)
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", detail, "TOPLEFT", x0 * width, -y0 * height)
    texture:SetSize((x1 - x0) * width, (y1 - y0) * height)
    texture:SetTexCoord(clamp(west - x, 0, 1), clamp(west + spanX - x, 0, 1),
        clamp(north - y, 0, 1), clamp(north + spanY - y, 0, 1))
end

local function draw()
    local zone = (GetCurrentMapZone() or 0) > 0 and WM.OnTerrainFloor() and NS.terrainZones[GetMapInfo()]
    local start = clamp(tonumber(NS.db.terrainStart) or 1.5, 1, 2.5)
    local opacity = clamp(tonumber(NS.db.terrainOpacity) or 0.85, 0, 1)
    local alpha = opacity * clamp((WM.zoom - start) / (MAX_ZOOM - start), 0, 1)
    local width, height = detail:GetSize()
    if not zone or alpha <= 0 or width <= 0 or height <= 0 then return clear() end

    local u0, v0, u1, v1 = visibleRect(width, height)
    if not u0 or u0 >= u1 or v0 >= v1 then return clear() end

    local west, north = 32 - zone[2] / TILE_YARDS, 32 - zone[3] / TILE_YARDS
    local spanX, spanY = zone[4] / TILE_YARDS, zone[5] / TILE_YARDS
    local x0 = math.max(0, math.floor(west + u0 * spanX))
    local y0 = math.max(0, math.floor(north + v0 * spanY))
    local x1 = math.min(63, math.ceil(west + u1 * spanX) - 1)
    local y1 = math.min(63, math.ceil(north + v1 * spanY) - 1)
    if x0 > x1 or y0 > y1 or (x1 - x0 + 1) * (y1 - y0 + 1) > MAX_TILES then return clear() end

    if view.zone ~= zone then clear() end
    local resize = view.width ~= width or view.height ~= height
    if view.zone == zone and not resize and view.alpha == alpha
        and view.x0 == x0 and view.x1 == x1 and view.y0 == y0 and view.y1 == y1 then return end

    for id, texture in pairs(visible) do
        local x, y = math.floor(id / 64), id % 64
        if x < x0 or x > x1 or y < y0 or y > y1 then release(id, texture) end
    end
    local tiles = NS.terrainTiles[zone[1]]
    for x = x0, x1 do
        for y = y0, y1 do
            local id = x * 64 + y
            local texture = visible[id]
            if texture and resize then place(texture, x, y, west, north, spanX, spanY, width, height) end
            if not texture and tiles[id] then
                texture = acquire(tiles[id])
                if texture then
                    place(texture, x, y, west, north, spanX, spanY, width, height)
                    visible[id] = texture
                    texture:Show()
                end
            end
            if texture then texture:SetAlpha(alpha) end
        end
    end
    view.zone, view.width, view.height, view.alpha = zone, width, height, alpha
    view.x0, view.x1, view.y0, view.y1 = x0, x1, y0, y1
end

function NS.RefreshTerrain()
    if not driver then return end
    if NS.db.mapTerrain ~= false and WM.IsApplied() and map:IsShown() and (WM.zoom or 1) > 1 then
        driver:Show()
        draw()
    else
        driver:Hide()
        clear()
    end
end

function Part.Init()
    WM, map, detail = NS.D.WorldMap, WorldMapFrame, WorldMapDetailFrame
    if not (WM and WM.Layout and WM.OnTerrainFloor and map and detail) then return end

    driver = CreateFrame("Frame", nil, map)
    local elapsed = 0
    driver:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= UPDATE_INTERVAL then
            elapsed = 0
            draw()
        end
    end)
    driver:RegisterEvent("WORLD_MAP_UPDATE")
    driver:SetScript("OnEvent", NS.RefreshTerrain)
    map:HookScript("OnShow", NS.RefreshTerrain)
    map:HookScript("OnHide", function()
        driver:Hide()
        clear()
    end)
    hooksecurefunc(WM, "Layout", NS.RefreshTerrain)
    NS.RefreshTerrain()
end
