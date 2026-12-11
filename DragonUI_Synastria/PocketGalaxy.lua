local _, NS = ...

local Part = {}
NS.Register(Part)

local STEMS = {
    Character = "Character", Spellbook = "Spellbook", Talents = "Talent",
    Achievement = "Achievement", Quest = "QuestLog", Socials = "Socials",
    PVP = "PVP", LFG = "LFD", MainMenu = "MainMenu", Help = "Help",
    Collections = "Collections", Profession = "Profession",
}

local PROFESSION_COLUMNS = { up = 0, down = 0.25, mouseover = 0.5, disabled = 0.75 }
local COLLECTIONS_COLOR = {
    up = { 0.129883, 0.192383, 0.166016, 0.326172 },
    down = { 0.0654297, 0.12793, 0.822266, 0.982422 },
    mouseover = { 0.129883, 0.192383, 0.00195312, 0.162109 },
    disabled = { 0.0654297, 0.12793, 0.658203, 0.818359 },
}

local function visible(frame)
    return frame and frame:IsVisible() and true or false
end

local function addAction(galaxy, extension)
    local actions, bar = galaxy.Actions, galaxy.Bar
    local category = actions.byId.CHARACTER.cat
    if actions.byId[extension.id] or bar.MICRO[extension.art] then return end

    local blank = bar.MICRO.Blank
    bar.MICRO[extension.art] = { label = extension.name, up = blank.up, down = blank.down }
    table.insert(bar.MICRO_ORDER, #bar.MICRO_ORDER, extension.art)
    extension.cat = category
    actions.byId[extension.id] = extension
    actions.list[#actions.list + 1] = extension
    for _, group in ipairs(actions.cats) do
        if group.name == category then
            group.items[#group.items + 1] = extension
            break
        end
    end
end

local function copyArt(target, source)
    target:SetTexture(source:GetTexture())
    target:SetTexCoord(source:GetTexCoord())
end

local function paint(texture, stem, state, source, gray)
    local path = source and source:GetTexture()
    if type(path) == "string" and path:lower():find("interface\\addons\\dragonui\\", 1, true) then
        copyArt(texture, source)
    elseif not gray and stem == "Profession" then
        local left = PROFESSION_COLUMNS[state]
        texture:SetTexture(NS.D._dir .. "Professions\\MicroButton")
        texture:SetTexCoord(left, left + 0.25, 0, 0.3203125)
    elseif not gray and stem == "Collections" then
        texture:SetTexture(NS.D._dir .. "Micromenu\\uimicromenu2x")
        texture:SetTexCoord(unpack(COLLECTIONS_COLOR[state]))
    else
        texture:SetAtlasTexture("ui-hud-micromenu-" .. stem:lower() .. "-" .. state .. "-2x")
    end
end

-- Fit the art to the clickable part of either the Blizzard-size or DragonUI-size buttons.
local function fit(texture, button)
    local left, right, top, bottom = button:GetHitRectInsets()
    texture:ClearAllPoints()
    texture:SetPoint("TOPLEFT", button, "TOPLEFT", left, -top)
    texture:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -right, bottom)
end

-- Pocket Galaxy subtracts the stock button's transparent top from every row.
-- DragonUI's compact buttons occupy their entire frame.
local function layoutCompactBar(bar, galaxy)
    local first = bar.buttons[1]
    local _, _, top, bottom = first:GetHitRectInsets()
    if top ~= 0 or bottom ~= 0 then return end

    local config = galaxy.p.bar
    local count = bar:NumButtons()
    local columns = math.min(config.columns or count, count)
    local rows = math.ceil(count / columns)
    local width, height = first:GetSize()
    local spacing, padW, padH = config.spacing or 0, config.padW or 0, config.padH or 0
    local stepX = math.max(1, width + spacing - 2)
    local stepY = math.max(1, height + spacing)
    for i = 1, count do
        local column, row = (i - 1) % columns, math.floor((i - 1) / columns)
        local button = bar.buttons[i]
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", bar.frame, "TOPLEFT", padW + column * stepX, -padH - row * stepY)
    end
    bar.frame:SetSize(math.max(8, width + (columns - 1) * stepX + 2 * padW),
        math.max(8, height + (rows - 1) * stepY + 2 * padH))
end

local function paintNormal(button, skin)
    local texture = button:GetNormalTexture()
    if skin.hasFace then
        local state = button.normalPath == button.art.down and "down"
            or (button.art.disabled and button.normalPath == button.art.disabled and "disabled" or "up")
        copyArt(texture, skin[state] or skin.up)
    else
        texture:SetTexture(nil)
    end
    fit(texture, button)
    skin.normalPath = button.normalPath
end

local function updateBackground(button)
    local skin = button._dsynGalaxy
    if not (skin and skin.hasBackground) then return end
    local pushed = button.open or button.down
    copyArt(skin.background, pushed and skin.backgroundDown or skin.backgroundUp)
end

local function snapshot(button, name)
    local skin = button._dsynGalaxy
    if not skin[name] then
        skin[name] = button:CreateTexture(nil, "BACKGROUND")
        skin[name]:Hide()
    end
    return skin[name]
end

local function skinArt(bar, galaxy, button)
    local cfg = galaxy:ButtonConfig(button.index)
    local key = bar:ResolveArt(cfg)
    local stem = STEMS[key]
    local source = stem and _G[stem .. "MicroButton"]
    if source and source.SetPoint ~= NS.D._noop then source = nil end
    local character = _G.CharacterMicroButton
    local profile = NS.D.db and NS.D.db.profile and NS.D.db.profile.micromenu
    local gray = profile and profile.grayscale_icons
    local colorPVP = key == "PVP" and not gray and source and source.DragonUIPVPIcon
    local overlay = button.iconKind == "portrait" or button.iconKind == "icon" or colorPVP
    local pushed, highlight = button:GetPushedTexture(), button:GetHighlightTexture()

    local skin = button._dsynGalaxy
    if not skin then
        skin = { background = button:CreateTexture(nil, "BACKGROUND") }
        button._dsynGalaxy = skin
        fit(skin.background, button)
        if NS.D.RegisterDarkModeChrome then
            local chrome = { skin.background }
            NS.D.RegisterDarkModeChrome(function() return chrome end)
        end
        button.perf:SetTexture("Interface\\Buttons\\WHITE8X8")
        button.perf:ClearAllPoints()
        button.perf:SetPoint("BOTTOM", skin.background, "BOTTOM", 0, 2)
        button.perf:SetSize(button:GetWidth() * 0.5, 2)
        button:HookScript("OnMouseDown", updateBackground)
        button:HookScript("OnMouseUp", updateBackground)
        button:HookScript("OnHide", function(self)
            self.down = false
            updateBackground(self)
        end)
    end
    skin.hasBackground = not stem or overlay or (not gray and
        (stem == "Profession" or stem == "Collections" or (source and source.DragonUIBackground)))
    if skin.hasBackground then
        local up, down = snapshot(button, "backgroundUp"), snapshot(button, "backgroundDown")
        local ref = source or character
        if ref and ref.DragonUIBackground and ref.DragonUIBackgroundPushed then
            copyArt(up, ref.DragonUIBackground)
            copyArt(down, ref.DragonUIBackgroundPushed)
        else
            local path = NS.D._dir .. "Micromenu\\uimicromenu2x"
            up:SetTexture(path)
            down:SetTexture(path)
            up:SetTexCoord(0.0654297, 0.12793, 0.330078, 0.490234)
            down:SetTexCoord(0.0654297, 0.12793, 0.494141, 0.654297)
        end
        updateBackground(button)
        skin.background:Show()
    else
        skin.background:Hide()
    end

    skin.hasFace = stem and (not overlay or colorPVP)
    if skin.hasFace then
        local up, down, disabled = snapshot(button, "up"), snapshot(button, "down"), snapshot(button, "disabled")
        if colorPVP then
            copyArt(up, colorPVP)
            copyArt(down, colorPVP)
            paint(disabled, stem, "disabled")
        else
            paint(up, stem, "up", source and source:GetNormalTexture(), gray)
            paint(down, stem, "down", source and source:GetPushedTexture(), gray)
            paint(disabled, stem, "disabled", source and source:GetDisabledTexture(), gray)
        end
        copyArt(pushed, down)
        paint(highlight, stem, "mouseover", source and source:GetHighlightTexture(), gray)
    else
        pushed:SetTexture(nil)
        highlight:SetTexture(nil)
    end
    fit(pushed, button)
    fit(highlight, button)
    if button.iconKind == "faction" then
        button.icon:Hide()
    elseif button.iconKind then
        local _, _, top, bottom = button:GetHitRectInsets()
        local height = button:GetHeight() - top - bottom
        button.icon:ClearAllPoints()
        button.icon:SetPoint("CENTER", button, "CENTER", 0, (bottom - top) / 2)
        button.icon:SetSize(height * 0.46, height * 0.62)
    end
    paintNormal(button, skin)
end

local function skinSettings(config)
    local frame, ui = config.frame, NS.D.ForeverUI
    if not (frame and ui and not frame._foreverChrome) then return end
    local function skinControls(parent)
        for _, child in ipairs({ parent:GetChildren() }) do
            local kind = child:GetObjectType()
            local normal = kind == "Button" and child:GetNormalTexture()
            local path = normal and normal:GetTexture()
            if type(path) == "string" and path:lower():find("ui-panel-minimizebutton-up", 1, true) then
                NS.SetRedIcon(child, "close")
            elseif kind == "CheckButton" and ui.SkinCheckButton then
                ui.SkinCheckButton(child)
            elseif kind == "Button" and child:GetFontString() then
                ui.SkinButton(child)
            elseif kind == "Frame" or kind == "ScrollFrame" then
                skinControls(child)
            end
        end
    end
    skinControls(frame)
    frame:SetBackdrop(nil)
    ui.SkinDialog(frame, { movable = false, closable = false, solid = true })
end

-- In replacement mode, keep each original shortcut until Pocket Galaxy has an action for it.
local hidden = {}
local EXTRA_SHORTCUTS = { Collections = "DRAGONUI_COLLECTIONS", Profession = "DRAGONUI_PROFESSIONS" }

local function syncShortcuts(galaxy)
    if InCombatLockdown() or not galaxy.Bar.frame then return end
    local assigned = {}
    if galaxy.p.bar.hideBlizzard then
        for i = 1, galaxy.Bar:NumButtons() do
            local cfg = galaxy:ButtonConfig(i)
            for _, spec in pairs(cfg.binds) do
                if spec.id then assigned[spec.id] = true end
            end
            if cfg.cycle.enabled then
                for _, spec in ipairs(cfg.cycle.list) do
                    if spec.id then assigned[spec.id] = true end
                end
            end
        end
    end
    for art, id in pairs(EXTRA_SHORTCUTS) do
        local button = _G[STEMS[art] .. "MicroButton"]
        if button and assigned[id] then
            hidden[button] = hidden[button] or { button:GetAlpha(), button:IsMouseEnabled() }
            if button:GetAlpha() ~= 0 then button:SetAlpha(0) end
            if button:IsMouseEnabled() then button:EnableMouse(false) end
        elseif button and hidden[button] then
            button:SetAlpha(hidden[button][1])
            button:EnableMouse(hidden[button][2])
            hidden[button] = nil
        end
    end
end

function Part.Init()
    local galaxy, dragon = _G.LullehPocketGalaxy, NS.D
    if not (NS.db.pocketGalaxy and galaxy and galaxy.Bar and galaxy.Actions and galaxy.Config) then return end

    if dragon.ToggleCollections then
        addAction(galaxy, {
            id = "DRAGONUI_COLLECTIONS", art = "Collections", name = "Pets & Mounts",
            binding = "DRAGONUI_TOGGLE_COLLECTIONS", run = function() dragon.ToggleCollections() end,
            isOpen = function() return dragon.Collections and dragon.Collections.IsShown() end,
        })
    end
    if dragon.ToggleProfessionsBook then
        addAction(galaxy, {
            id = "DRAGONUI_PROFESSIONS", art = "Profession", name = "Professions",
            binding = "DRAGONUI_TOGGLE_PROFESSIONS", run = function() dragon.ToggleProfessionsBook() end,
            isOpen = function()
                local frame = dragon.Professions and dragon.Professions.Frame
                return frame and frame.page == "overview" and visible(_G.TradeSkillFrame)
            end,
        })
    end

    hooksecurefunc(galaxy.Bar, "Layout", function(bar) layoutCompactBar(bar, galaxy) end)
    hooksecurefunc(galaxy.Bar, "ApplyArt", function(bar, button) skinArt(bar, galaxy, button) end)
    hooksecurefunc(galaxy.Bar, "UpdateStates", function(bar)
        if not bar.frame then return end
        for i = 1, bar:NumButtons() do
            local button = bar.buttons[i]
            local skin = button._dsynGalaxy
            if skin and skin.normalPath ~= button.normalPath then
                paintNormal(button, skin)
                updateBackground(button)
            end
        end
    end)
    hooksecurefunc(galaxy.Config, "Create", skinSettings)
    hooksecurefunc(galaxy.Bar, "FullRefresh", function() syncShortcuts(galaxy) end)
    if dragon.RefreshMicromenu then
        hooksecurefunc(dragon, "RefreshMicromenu", function()
            if galaxy.Bar.frame then galaxy.Bar:UpdateArt() end
            syncShortcuts(galaxy)
        end)
    end
    NS.After(0, function()
        if galaxy.Bar.frame then galaxy.Bar:FullRefresh() end
        skinSettings(galaxy.Config)
    end)
end
