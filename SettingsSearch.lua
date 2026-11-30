local ADDON, ns = ...

-- Like bag filtering, all editing stays in an EBG buffer. Settings has no
-- native search API, so we search a snapshot of registered labels ourselves.
-- Never call native search/layout methods, visibility predicates, or getters
-- that can execute setting callbacks (e.g. the Social page's OAuth checks).
local Search = {}
ns.SettingsSearch = Search
local buffer, source, nativeText
local observed = setmetatable({}, { __mode = "k" })

local function Field(object, key)
    return type(object) == "table" and rawget(object, key) or nil
end
local function String(value) return type(value) == "string" and value or "" end

function Search.Available()
    return type(Field(_G.SettingsPanel, "categoryLayouts")) == "table"
        and C_SettingsUtil and type(C_SettingsUtil.OpenSettingsPanel) == "function"
end

function Search.Target(box)
    if not observed[box] then
        observed[box] = true
        box:HookScript("OnTextChanged", function(self)
            if source ~= self or not buffer or self:IsForbidden() then return end
            nativeText = self:GetText() or ""
            buffer:SetText(nativeText)
        end)
    end
    local text = box:GetText() or ""
    if not buffer or source ~= box then
        buffer = ns.Input.NewBuffer("Settings search", text)
        source, nativeText = box, text
    elseif text ~= nativeText then
        -- Physical typing and native clears supersede our cached query.
        buffer:SetText(text)
        nativeText = text
    end
    return buffer
end

local function CategoryName(category)
    local name = String(Field(category, "name"))
    local parent = Field(category, "parentCategory")
    local parentName = String(Field(parent, "name"))
    return parentName ~= "" and (parentName .. " / " .. name) or name
end

function Search.Find(text)
    local layouts = Field(_G.SettingsPanel, "categoryLayouts")
    local results, seen = {}, {}
    if type(layouts) ~= "table" then return results end
    local words = {}
    for word in String(text):lower():gmatch("[^%s,]+") do words[#words + 1] = word end
    local function Add(category, name, scrollName, tags)
        local destination = Field(category, "redirectCategory") or category
        local id = Field(destination, "ID")
        if type(id) ~= "number" or name == "" then return end
        local categoryName = CategoryName(destination)
        local parts = { name, categoryName }
        if type(tags) == "table" then
            for _, tag in pairs(tags) do
                if type(tag) == "string" then parts[#parts + 1] = tag end
            end
        end
        local haystack = table.concat(parts, " "):lower()
        for _, word in ipairs(words) do
            if not haystack:find(word, 1, true) then return end
        end
        local key = tostring(id) .. "\031" .. (scrollName or "")
        if seen[key] then return end
        seen[key] = true
        results[#results + 1] = { categoryID = id, name = name,
            category = categoryName, scrollName = scrollName }
    end
    for category, layout in pairs(layouts) do
        Add(category, CategoryName(category))
        local initializers = Field(layout, "initializers")
        if type(initializers) == "table" then
            for _, initializer in pairs(initializers) do
                local ignored = false
                local ignoredLayouts = Field(initializer, "searchIgnoredLayouts")
                if type(ignoredLayouts) == "table" then
                    for _, ignoredLayout in pairs(ignoredLayouts) do
                        if ignoredLayout == layout then ignored = true break end
                    end
                end
                local name = String(Field(Field(initializer, "data"), "name"))
                if not ignored then Add(category, name, name, Field(initializer, "searchTags")) end
            end
        end
    end
    table.sort(results, function(a, b)
        if a.category ~= b.category then return a.category < b.category end
        if a.name ~= b.name then return a.name < b.name end
        return a.categoryID < b.categoryID
    end)
    return results
end

function Search.Open(result)
    if InCombatLockdown() then ns.Print("Settings navigation is paused during combat.") return false end
    if not Search.Available() or not result or type(result.categoryID) ~= "number" then return false end
    local modified = Field(_G.SettingsPanel, "modified")
    if type(modified) == "table" and next(modified) ~= nil then
        ns.Print("Apply or discard pending Settings changes before opening a search result.")
        return false
    end
    -- Pass only scalar values through the engine API. Calling SettingsPanel's
    -- OpenToCategory/DisplayLayout from addon code would defeat the isolation.
    local ok, err = pcall(C_SettingsUtil.OpenSettingsPanel, result.categoryID, result.scrollName)
    if not ok then ns.Print("Could not open setting: " .. tostring(err)) return false end
    return true
end
