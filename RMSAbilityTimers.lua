-- RogueSuiteLite Ability Timers (WoW Forever 1.60.1.71139):
-- User-selectable Rogue active-duration timers (self-buffs & target debuffs)
-- showing remaining time once used, with Bar/Icon modes and secret-safe reads.
-- On WoW Forever, combat auras are often secret (GetPlayerAuraBySpellID and
-- GetAuraDataBySpellName have RequiresNonSecretAura = true), so we combine:
--   1. Direct non-secret aura scans (player HELPFUL & target HARMFUL|PLAYER)
--   2. Non-secret GetUnitAuraInstanceIDs + UNIT_SPELLCAST_SUCCEEDED correlation
--      to bind each cast to its real engine LuaDurationObject (GetAuraDuration)
--      and clear it immediately when that auraInstanceID disappears.
local _, playerClass = UnitClass('player')
if playerClass ~= 'ROGUE' then return end

local T = {}
_G.RogueMiniSuiteAbilityTimers = T

local WHITE = 'Interface\\Buttons\\WHITE8X8'
local PIX = _G.RMSPixelRender

local db, cfg, groupFrame, eventFrame
local previewMode = false
local previewStarted = 0
local auraEpoch = 0
local targetEpoch = 0
local catalog = {}
local catalogByKey = {}
local catalogBySpellID = {}
local catalogByLowerName = {}
local itemFrames = {}
local activeEntries = {}
local onUpdateActive = false
local nextScanAt = 0
local layoutStamp = 1

-- Aura instance ID tracking (non-secret on Forever) for secret combat binding.
local unitTrack = {
    player = { known = {}, recentAdded = {}, recentUpdated = {}, hasBaseline = false, readable = false, count = 0 },
    target = { known = {}, recentAdded = {}, recentUpdated = {}, hasBaseline = false, readable = false, count = 0 },
}
local pendingCasts = {}   -- key -> { key, unit, castAt, targetEpoch, baseDuration }
local activeBindings = {} -- key -> { key, unit, kind, auraInstanceID, durationObj, targetEpoch, boundAt, expires, duration, timeless, source }
local lastTargetImmuneAt = nil
local lastCastLog = 'none'

-- Spells already covered by RogueSuiteLite's dedicated trackers or non-timer basics.
local EXCLUDED_SPELL_IDS = {
    [14251] = true,   -- Riposte
    [1329549] = true, -- Shank (Forever)
    [1329283] = true, -- Shank (Forever alt)
    [5171] = true,    -- Slice and Dice R1
    [6774] = true,    -- Slice and Dice R2
    [1943] = true, [8639] = true, [8640] = true, [11273] = true, [11274] = true, [11275] = true, -- Rupture
    [703] = true, [8631] = true, [8632] = true, [8633] = true, [11289] = true, [11290] = true,   -- Garrote
    [6603] = true,    -- Auto Attack
    [88163] = true,   -- Attack
    [3018] = true,    -- Shoot
    [2764] = true,    -- Throw
    [5019] = true,    -- Shoot Wand
    [8690] = true,    -- Hearthstone
}

-- Curated Rogue preset abilities with active durations (highest ranks first).
-- track = 'buff' (player self-buff) | 'debuff' (player's debuff on target) | 'both'
local PRESETS = {
    { key = 'blade_flurry',    name = 'Blade Flurry',    track = 'buff',   baseDuration = 15, ids = { 13877 },                         auraIds = { 13877 },                         icon = 132350, defaultTracked = true },
    { key = 'adrenaline_rush', name = 'Adrenaline Rush', track = 'buff',   baseDuration = 15, ids = { 13750 },                         auraIds = { 13750 },                         icon = 136206, defaultTracked = true },
    { key = 'evasion',         name = 'Evasion',         track = 'buff',   baseDuration = 15, ids = { 5277 },                          auraIds = { 5277 },                          icon = 136205, defaultTracked = true },
    { key = 'sprint',          name = 'Sprint',          track = 'buff',   baseDuration = 15, ids = { 11305, 8696, 2983 },             auraIds = { 11305, 8696, 2983 },             icon = 132307, defaultTracked = true },
    { key = 'cold_blood',      name = 'Cold Blood',      track = 'buff',   baseDuration = 0,  ids = { 14177 },                         auraIds = { 14177 },                         icon = 135988, defaultTracked = false },
    { key = 'ghostly_strike',  name = 'Ghostly Strike',  track = 'buff',   baseDuration = 7,  ids = { 14278 },                         auraIds = { 14278 },                         icon = 136136, defaultTracked = false },
    { key = 'vanish',          name = 'Vanish',          track = 'buff',   baseDuration = 10, ids = { 1857, 1856 },                    auraIds = { 11327, 1857, 1856 },             icon = 132331, defaultTracked = false },
    { key = 'stealth',         name = 'Stealth',         track = 'buff',   baseDuration = 0,  ids = { 1787, 1786, 1785, 1784 },        auraIds = { 1787, 1786, 1785, 1784 },        icon = 132320, defaultTracked = false },
    { key = 'gouge',           name = 'Gouge',           track = 'debuff', baseDuration = 4,  ids = { 11286, 11285, 8629, 1777, 1776 },auraIds = { 11286, 11285, 8629, 1777, 1776 },icon = 132155, defaultTracked = false },
    { key = 'kidney_shot',     name = 'Kidney Shot',     track = 'debuff', baseDuration = 6,  ids = { 8643, 408 },                     auraIds = { 8643, 408 },                     icon = 132298, defaultTracked = false },
    { key = 'cheap_shot',      name = 'Cheap Shot',      track = 'debuff', baseDuration = 4,  ids = { 1833 },                          auraIds = { 1833 },                          icon = 132092, defaultTracked = false },
    { key = 'blind',           name = 'Blind',           track = 'debuff', baseDuration = 10, ids = { 2094 },                          auraIds = { 2094 },                          icon = 136175, defaultTracked = false },
    { key = 'sap',             name = 'Sap',             track = 'debuff', baseDuration = 45, ids = { 11297, 2070, 6770 },             auraIds = { 11297, 2070, 6770 },             icon = 132310, defaultTracked = false },
    { key = 'expose_armor',    name = 'Expose Armor',    track = 'debuff', baseDuration = 30, ids = { 11198, 11197, 8650, 8649, 8647 },auraIds = { 11198, 11197, 8650, 8649, 8647 },icon = 132354, defaultTracked = false },
    { key = 'hemorrhage',      name = 'Hemorrhage',      track = 'debuff', baseDuration = 15, ids = { 17348, 17347, 16511 },           auraIds = { 17348, 17347, 16511 },           icon = 136168, defaultTracked = false },
    { key = 'kick',            name = 'Kick (Silence)',  track = 'debuff', baseDuration = 2,  ids = { 1769, 1768, 1767, 1766 },        auraIds = { 18425, 1769, 1768, 1767, 1766 }, icon = 132219, defaultTracked = false },
}

local DEFAULTS = {
    enabled = true,
    style = 'bar',                -- 'bar' | 'icon'
    grow = 'down',                -- 'down' | 'up' | 'right' | 'left'
    showUnlearned = false,
    barWidth = 170,
    barHeight = 20,
    iconSize = 38,
    spacing = 4,
    scale = 1,
    x = 235,
    y = -115,
    showIcon = true,
    barTextMode = 'both',         -- 'both' | 'time' | 'name' | 'none'
    iconShape = 'square',         -- 'square' | 'round'
    clockTimer = true,
    iconTimerText = true,
    iconTimerPosition = 'center', -- 'center' | 'below'
    iconFontSize = 13,
    border = true,
    buffColor = { .95, .74, .22 },
    debuffColor = { .84, .32, .56 },
    borderColor = { .43, .52, .63 },
    textColor = { .95, .95, .95 },
}

local function accessible(v)
    return v ~= nil and (not issecretvalue or not issecretvalue(v))
end

local function readableNumber(v)
    return accessible(v) and type(v) == 'number' and v == v and v or nil
end

local function readableBool(v)
    if accessible(v) and type(v) == 'boolean' then return v end
    return nil
end

local function copyDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then
            if type(v) == 'table' then
                dst[k] = { unpack(v) }
            else
                dst[k] = v
            end
        end
    end
end

local function targetAlive()
    local okEx, exists = pcall(UnitExists, 'target')
    if not okEx or readableBool(exists) ~= true then return false end
    local okDead, dead = pcall(UnitIsDeadOrGhost, 'target')
    if okDead and readableBool(dead) == true then return false end
    return true
end

local function isSpellKnown(spellID)
    if not spellID then return false end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and readableBool(known) == true then return true end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnownOrInSpellBook then
        local ok, known = pcall(C_SpellBook.IsSpellKnownOrInSpellBook, spellID)
        if ok and readableBool(known) == true then return true end
    end
    if IsPlayerSpell then
        local ok, known = pcall(IsPlayerSpell, spellID)
        if ok and readableBool(known) == true then return true end
    end
    if IsSpellKnown then
        local ok, known = pcall(IsSpellKnown, spellID)
        if ok and readableBool(known) == true then return true end
    end
    return false
end

local function getSpellInfoSafe(spellID)
    if not spellID then return nil, nil end
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and type(info) == 'table' then
            local name = accessible(info.name) and type(info.name) == 'string' and info.name ~= '' and info.name or nil
            local icon = readableNumber(info.iconID) or readableNumber(info.originalIconID)
            return name, icon
        end
    end
    if C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, spellID)
        local okI, icon
        if C_Spell.GetSpellTexture then
            okI, icon = pcall(C_Spell.GetSpellTexture, spellID)
        end
        return (ok and accessible(name) and name or nil), (okI and readableNumber(icon) or nil)
    end
    if GetSpellInfo then
        local ok, name, _, icon = pcall(GetSpellInfo, spellID)
        if ok then
            return (accessible(name) and name or nil), readableNumber(icon)
        end
    end
    return nil, nil
end

local function getBaseCooldownMs(spellID)
    if not spellID then return 0 end
    if GetSpellBaseCooldown then
        local ok, cdMs = pcall(GetSpellBaseCooldown, spellID)
        if ok then
            local n = readableNumber(cdMs)
            if n and n > 0 then return n end
        end
    end
    return 0
end

local function formatTime(seconds)
    if not seconds or seconds < 0 then return '' end
    if seconds >= 3600 then
        return string.format('%dh', math.floor(seconds / 3600 + 0.5))
    elseif seconds >= 60 then
        return string.format('%d:%02d', math.floor(seconds / 60), math.floor(seconds % 60))
    elseif seconds >= 10 then
        return string.format('%.0f', seconds)
    else
        return string.format('%.1f', seconds)
    end
end

-- Build the unified ability catalog: curated presets + discovered spellbook timed abilities + custom spells.
function T.ScanCatalog()
    if not cfg then return catalog end
    cfg.tracked = cfg.tracked or {}
    cfg.customSpells = cfg.customSpells or {}

    local list = {}
    local byKey = {}
    local bySpellID = {}
    local byLowerName = {}

    -- 1. Seed curated presets.
    for index, preset in ipairs(PRESETS) do
        local entry = {
            key = preset.key,
            name = preset.name,
            track = preset.track or 'buff',
            baseDuration = preset.baseDuration,
            ids = {},
            auraIds = {},
            auraIdSet = {},
            icon = preset.icon,
            known = false,
            activeSpellID = preset.ids[1],
            source = 'preset',
            order = index,
            defaultTracked = preset.defaultTracked == true,
        }
        for _, id in ipairs(preset.ids) do
            entry.ids[#entry.ids + 1] = id
            bySpellID[id] = entry
        end
        for _, id in ipairs(preset.auraIds or preset.ids) do
            entry.auraIds[#entry.auraIds + 1] = id
            entry.auraIdSet[id] = true
            if not bySpellID[id] then bySpellID[id] = entry end
        end
        for _, id in ipairs(preset.ids) do
            if isSpellKnown(id) then
                entry.known = true
                entry.activeSpellID = id
                break
            end
        end
        local locName, locIcon = getSpellInfoSafe(entry.activeSpellID)
        if locName and preset.key ~= 'kick' then entry.name = locName end
        if locIcon then entry.icon = locIcon end
        entry.matchName = locName or preset.name
        byLowerName[string.lower(entry.matchName)] = entry
        byLowerName[string.lower(preset.name)] = entry

        if cfg.tracked[entry.key] == nil then
            cfg.tracked[entry.key] = entry.defaultTracked
        end

        list[#list + 1] = entry
        byKey[entry.key] = entry
    end

    -- 2. Scan live WoW Forever player spellbook for additional Rogue / Forever / racial timed abilities.
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookSkillLineInfo and C_SpellBook.GetSpellBookItemInfo then
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        local spellItemType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell or 1
        local okLines, numLines = pcall(C_SpellBook.GetNumSpellBookSkillLines)
        if okLines and readableNumber(numLines) then
            for lineIdx = 1, numLines do
                local okLine, lineInfo = pcall(C_SpellBook.GetSpellBookSkillLineInfo, lineIdx)
                if okLine and type(lineInfo) == 'table' and not lineInfo.shouldHide and not lineInfo.isGuild and not lineInfo.offSpecID then
                    local offset = readableNumber(lineInfo.itemIndexOffset) or 0
                    local count = readableNumber(lineInfo.numSpellBookItems) or 0
                    for slot = offset + 1, offset + count do
                        local okItem, item = pcall(C_SpellBook.GetSpellBookItemInfo, slot, bank)
                        if okItem and type(item) == 'table' then
                            local spellID = readableNumber(item.spellID) or readableNumber(item.actionID)
                            local isSpell = (item.itemType == spellItemType) or (item.itemType == 'SPELL')
                            local isPassive = item.isPassive == true
                            local isOffSpec = item.isOffSpec == true
                            local isLowRank = false
                            if C_SpellBook.IsSpellBookItemLowRank then
                                local okLow, low = pcall(C_SpellBook.IsSpellBookItemLowRank, slot, bank)
                                if okLow and readableBool(low) == true then isLowRank = true end
                            end
                            if spellID and isSpell and not isPassive and not isOffSpec and not isLowRank and not EXCLUDED_SPELL_IDS[spellID] then
                                local itemName = (accessible(item.name) and type(item.name) == 'string' and item.name ~= '') and item.name or nil
                                local itemIcon = readableNumber(item.iconID)
                                local locName, locIcon = getSpellInfoSafe(spellID)
                                local resolvedName = locName or itemName
                                local resolvedIcon = locIcon or itemIcon or 134400
                                local lowerName = resolvedName and string.lower(resolvedName) or nil

                                local existing = bySpellID[spellID] or (lowerName and byLowerName[lowerName])
                                if existing then
                                    existing.known = true
                                    existing.activeSpellID = spellID
                                    if resolvedName and existing.key ~= 'kick' then existing.name = resolvedName end
                                    if resolvedName then existing.matchName = resolvedName end
                                    if resolvedIcon then existing.icon = resolvedIcon end
                                    if not existing.auraIdSet[spellID] then
                                        table.insert(existing.auraIds, 1, spellID)
                                        existing.auraIdSet[spellID] = true
                                    end
                                    local alreadyListed = false
                                    for _, id in ipairs(existing.ids) do
                                        if id == spellID then alreadyListed = true; break end
                                    end
                                    if not alreadyListed then
                                        table.insert(existing.ids, 1, spellID)
                                    end
                                    bySpellID[spellID] = existing
                                else
                                    local baseCd = getBaseCooldownMs(spellID)
                                    if baseCd > 1500 and resolvedName then
                                        local key = 'spell_' .. tostring(spellID)
                                        if not byKey[key] then
                                            local entry = {
                                                key = key,
                                                name = resolvedName,
                                                matchName = resolvedName,
                                                track = 'both',
                                                ids = { spellID },
                                                auraIds = { spellID },
                                                auraIdSet = { [spellID] = true },
                                                icon = resolvedIcon,
                                                known = true,
                                                activeSpellID = spellID,
                                                source = 'spellbook',
                                                order = 500 + #list,
                                            }
                                            if cfg.tracked[key] == nil then
                                                cfg.tracked[key] = false
                                            end
                                            list[#list + 1] = entry
                                            byKey[key] = entry
                                            bySpellID[spellID] = entry
                                            if lowerName then byLowerName[lowerName] = entry end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3. Add user-added custom spells.
    for _, custom in ipairs(cfg.customSpells) do
        local spellID = readableNumber(custom.spellID)
        if spellID then
            local key = custom.key or ('custom_' .. tostring(spellID))
            if not byKey[key] then
                local locName, locIcon = getSpellInfoSafe(spellID)
                local name = locName or custom.name or ('Spell ' .. tostring(spellID))
                local entry = {
                    key = key,
                    name = name,
                    matchName = name,
                    track = 'both',
                    ids = { spellID },
                    auraIds = { spellID },
                    auraIdSet = { [spellID] = true },
                    icon = locIcon or custom.icon or 134400,
                    known = isSpellKnown(spellID),
                    activeSpellID = spellID,
                    source = 'custom',
                    order = 900 + #list,
                }
                if cfg.tracked[key] == nil then
                    cfg.tracked[key] = true
                end
                list[#list + 1] = entry
                byKey[key] = entry
                bySpellID[spellID] = entry
                byLowerName[string.lower(name)] = entry
            end
        end
    end

    -- Sort: known abilities first (presets in curated order, then spellbook/custom alphabetically), then unlearned presets.
    table.sort(list, function(a, b)
        if a.known ~= b.known then return a.known end
        if a.source == 'preset' and b.source == 'preset' then
            return a.order < b.order
        end
        if a.source == 'preset' then return true end
        if b.source == 'preset' then return false end
        return string.lower(a.name or '') < string.lower(b.name or '')
    end)

    catalog = list
    catalogByKey = byKey
    catalogBySpellID = bySpellID
    catalogByLowerName = byLowerName
    return catalog
end

function T.GetCatalog()
    if #catalog == 0 then T.ScanCatalog() end
    return catalog
end

function T.IsTracked(key)
    return cfg and cfg.tracked and cfg.tracked[key] == true
end

function T.SetTracked(key, enabled)
    if not cfg then return end
    cfg.tracked = cfg.tracked or {}
    cfg.tracked[key] = enabled == true
    if not enabled then
        activeBindings[key] = nil
        pendingCasts[key] = nil
    end
    T.Refresh()
end

function T.SetAllTracked(enabled, includeUnlearned)
    if not cfg then return end
    cfg.tracked = cfg.tracked or {}
    for _, entry in ipairs(T.GetCatalog()) do
        if includeUnlearned or entry.known then
            cfg.tracked[entry.key] = enabled == true
            if not enabled then
                activeBindings[entry.key] = nil
                pendingCasts[entry.key] = nil
            end
        end
    end
    T.Refresh()
end

function T.AddCustomSpell(input)
    if not cfg then return false, 'Not initialized.' end
    if type(input) ~= 'string' then return false, 'Enter a spell ID or spell name.' end
    local trimmed = input:match('^%s*(.-)%s*$')
    if not trimmed or trimmed == '' then return false, 'Enter a spell ID or spell name.' end

    local spellID = tonumber(trimmed)
    local resolvedName, resolvedIcon
    if spellID then
        spellID = math.floor(spellID)
        resolvedName, resolvedIcon = getSpellInfoSafe(spellID)
        if not resolvedName then
            return false, 'Spell ID ' .. tostring(spellID) .. ' was not found.'
        end
    else
        if C_Spell and C_Spell.GetSpellInfo then
            local ok, info = pcall(C_Spell.GetSpellInfo, trimmed)
            if ok and type(info) == 'table' and readableNumber(info.spellID) then
                spellID = info.spellID
                resolvedName = accessible(info.name) and info.name or trimmed
                resolvedIcon = readableNumber(info.iconID)
            end
        end
        if not spellID then
            local lower = string.lower(trimmed)
            for _, entry in ipairs(T.GetCatalog()) do
                if string.lower(entry.name or '') == lower or string.lower(entry.matchName or '') == lower then
                    cfg.tracked[entry.key] = true
                    T.Refresh()
                    return true, 'Enabled ' .. entry.name .. '.'
                end
            end
            return false, 'Could not find spell "' .. trimmed .. '". Try its numeric Spell ID.'
        end
    end

    for _, entry in ipairs(T.GetCatalog()) do
        for _, id in ipairs(entry.ids) do
            if id == spellID then
                cfg.tracked[entry.key] = true
                T.Refresh()
                return true, 'Enabled ' .. entry.name .. '.'
            end
        end
    end

    cfg.customSpells = cfg.customSpells or {}
    local key = 'custom_' .. tostring(spellID)
    cfg.customSpells[#cfg.customSpells + 1] = {
        key = key,
        spellID = spellID,
        name = resolvedName or ('Spell ' .. tostring(spellID)),
        icon = resolvedIcon or 134400,
    }
    cfg.tracked = cfg.tracked or {}
    cfg.tracked[key] = true
    T.ScanCatalog()
    T.Refresh()
    return true, 'Added ' .. (resolvedName or tostring(spellID)) .. '.'
end

function T.RemoveCustomSpell(key)
    if not cfg or not cfg.customSpells then return end
    for i = #cfg.customSpells, 1, -1 do
        local c = cfg.customSpells[i]
        local ckey = c.key or ('custom_' .. tostring(c.spellID))
        if ckey == key then
            table.remove(cfg.customSpells, i)
        end
    end
    if cfg.tracked then cfg.tracked[key] = nil end
    activeBindings[key] = nil
    pendingCasts[key] = nil
    T.ScanCatalog()
    T.Refresh()
end

-- Helper: safely fetch a LuaDurationObject for a unit + auraInstanceID.
local function fetchAuraDuration(unit, auraInstanceID)
    if auraInstanceID == nil or not C_UnitAuras or not C_UnitAuras.GetAuraDuration then return nil end
    local ok, durObj = pcall(C_UnitAuras.GetAuraDuration, unit, auraInstanceID)
    if ok and durObj ~= nil then return durObj end
    return nil
end

local function auraHasExpiration(unit, auraInstanceID)
    if auraInstanceID == nil or not C_UnitAuras or not C_UnitAuras.DoesAuraHaveExpirationTime then return nil end
    local ok, hasExp = pcall(C_UnitAuras.DoesAuraHaveExpirationTime, unit, auraInstanceID)
    if ok then return readableBool(hasExp) end
    return nil
end

-- Scan non-secret auraInstanceIDs on a unit (works in Forever combat even when aura fields are secret).
local function scanUnitAuraIDs(unit, filter)
    local ids = {}
    local count = 0
    if unit == 'target' and not targetAlive() then
        return ids, 0, true
    end
    if C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs then
        local ok, list = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, unit, filter)
        if ok and list ~= nil and accessible(list) and (not canaccesstable or canaccesstable(list)) and type(list) == 'table' then
            local readable = true
            for _, id in ipairs(list) do
                if accessible(id) then
                    ids[id] = true
                    count = count + 1
                else
                    readable = false
                end
            end
            if readable then return ids, count, true end
        end
    end
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        local readable = true
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
            if not ok then readable = false; break end
            if aura == nil then break end
            if accessible(aura) and (not canaccesstable or canaccesstable(aura)) and type(aura) == 'table' and accessible(aura.auraInstanceID) then
                ids[aura.auraInstanceID] = true
                count = count + 1
            else
                readable = false
            end
        end
        return ids, count, readable
    end
    return ids, 0, false
end

local function updateUnitBaseline(unit, filter, isInit, now)
    local tr = unitTrack[unit]
    local ids, count, readable = scanUnitAuraIDs(unit, filter)
    if not isInit and tr.hasBaseline and readable then
        for id in pairs(ids) do
            if not tr.known[id] then
                tr.recentAdded[id] = now
            end
        end
    end
    if readable then
        tr.known = ids
        tr.hasBaseline = true
    end
    tr.readable = readable
    tr.count = count
    for id, ts in pairs(tr.recentAdded) do
        if (now - ts) > 0.70 or (readable and not ids[id]) then
            tr.recentAdded[id] = nil
        end
    end
    for id, ts in pairs(tr.recentUpdated) do
        if (now - ts) > 0.70 or (readable and not ids[id]) then
            tr.recentUpdated[id] = nil
        end
    end
    return ids, readable
end

local function resetTargetTracking()
    targetEpoch = targetEpoch + 1
    local tr = unitTrack.target
    tr.known = {}
    tr.recentAdded = {}
    tr.recentUpdated = {}
    tr.hasBaseline = false
    tr.readable = false
    tr.count = 0
    lastTargetImmuneAt = nil
    for k, b in pairs(activeBindings) do
        if b.unit == 'target' then activeBindings[k] = nil end
    end
    for k, pc in pairs(pendingCasts) do
        if pc.unit == 'target' then pendingCasts[k] = nil end
    end
end

-- Extract display state from a LuaDurationObject (readable or secret).
local function stateFromDurationObj(kind, durObj, auraInstanceID)
    if not durObj then return nil end
    if durObj.HasExpired then
        local okExp, expired = pcall(durObj.HasExpired, durObj)
        if okExp and readableBool(expired) == true then
            return nil
        end
    end
    local okRem, rem
    if durObj.GetRemainingDuration then
        okRem, rem = pcall(durObj.GetRemainingDuration, durObj)
    end
    local okTot, tot
    if durObj.GetTotalDuration then
        okTot, tot = pcall(durObj.GetTotalDuration, durObj)
    end
    local rNum = okRem and readableNumber(rem) or nil
    local tNum = okTot and readableNumber(tot) or nil
    if rNum and tNum and tNum > 0 then
        if rNum > 0.02 then
            return { kind = kind, remaining = rNum, total = tNum, durationObj = durObj, auraInstanceID = auraInstanceID }
        end
        return nil
    end
    -- Secret LuaDurationObject: pass straight to StatusBar:SetTimerDuration / SetFormattedText.
    return { kind = kind, remaining = nil, total = nil, durationObj = durObj, secret = true, auraInstanceID = auraInstanceID }
end

-- Extract state from a directly matched AuraData table.
local function extractAuraState(unit, kind, aura, now)
    local rawID = aura.auraInstanceID
    local readableID = readableNumber(rawID)
    local durObj = fetchAuraDuration(unit, rawID)
    if durObj then
        local st = stateFromDurationObj(kind, durObj, readableID)
        if st then return st end
    end

    local exp = readableNumber(aura.expirationTime)
    local dur = readableNumber(aura.duration)
    if exp and dur and dur > 0 then
        local rem = exp - now
        if rem > 0.02 then
            return { kind = kind, remaining = rem, total = dur, auraInstanceID = readableID }
        end
        return nil
    end

    if kind == 'buff' then
        local hasExp = auraHasExpiration(unit, rawID)
        if hasExp == false or (dur ~= nil and dur == 0) then
            return { kind = 'buff', remaining = nil, total = nil, timeless = true, auraInstanceID = readableID }
        end
    end
    return nil
end

-- Collect non-secret auras on a unit by spellId and lowercase name, plus IDs of known other spells.
local function collectVisibleAuras(unit, filter)
    local bySpellID = {}
    local byLowerName = {}
    local otherNonTrackedIDs = {}
    if unit == 'target' and not targetAlive() then
        return bySpellID, byLowerName, otherNonTrackedIDs
    end
    if not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then
        return bySpellID, byLowerName, otherNonTrackedIDs
    end
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
        if not ok or aura == nil then break end
        if accessible(aura) and (not canaccesstable or canaccesstable(aura)) and type(aura) == 'table' then
            local sid = readableNumber(aura.spellId)
            local name = (accessible(aura.name) and type(aura.name) == 'string' and aura.name ~= '') and aura.name or nil
            local aid = readableNumber(aura.auraInstanceID)
            local matched = (sid and catalogBySpellID[sid]) or (name and catalogByLowerName[string.lower(name)])
            if sid and not bySpellID[sid] then
                bySpellID[sid] = aura
            end
            if name then
                local low = string.lower(name)
                if not byLowerName[low] then
                    byLowerName[low] = aura
                end
            end
            if aid and (sid or name) and not matched then
                otherNonTrackedIDs[aid] = true
            end
        end
    end
    return bySpellID, byLowerName, otherNonTrackedIDs
end

local function findDirectAura(entry, unit, visibleByID, visibleByName)
    if unit == 'player' and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        for _, id in ipairs(entry.auraIds or entry.ids) do
            local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
            if ok and accessible(aura) and (not canaccesstable or canaccesstable(aura)) and type(aura) == 'table' then
                return aura
            end
        end
    end
    for _, id in ipairs(entry.auraIds or entry.ids) do
        if visibleByID[id] then return visibleByID[id] end
    end
    local matchName = entry.matchName or entry.name
    if matchName then
        local found = visibleByName[string.lower(matchName)]
        if found then return found end
    end
    return nil
end

-- Correlate pending casts with newly added/updated auraInstanceIDs on player or target.
local function resolvePendingCasts(now, playerOtherIDs, targetOtherIDs)
    local claimedPlayer = {}
    local claimedTarget = {}
    for _, b in pairs(activeBindings) do
        if b.auraInstanceID then
            if b.unit == 'player' then claimedPlayer[b.auraInstanceID] = true
            elseif b.unit == 'target' then claimedTarget[b.auraInstanceID] = true end
        end
    end

    for key, pc in pairs(pendingCasts) do
        local entry = catalogByKey[key]
        if not entry or (now - pc.castAt) > 0.55 then
            pendingCasts[key] = nil
        elseif pc.unit == 'target' and (pc.targetEpoch ~= targetEpoch or not targetAlive()) then
            pendingCasts[key] = nil
        elseif pc.unit == 'target' and lastTargetImmuneAt and math.abs(lastTargetImmuneAt - pc.castAt) <= 0.25 then
            pendingCasts[key] = nil
        else
            -- Decide which unit(s) to check for a newly appeared auraInstanceID.
            local unitsToCheck
            if pc.track == 'buff' then
                unitsToCheck = { 'player' }
            elseif pc.track == 'debuff' then
                unitsToCheck = { 'target' }
            else
                unitsToCheck = targetAlive() and { 'player', 'target' } or { 'player' }
            end

            local bound = false
            for _, unit in ipairs(unitsToCheck) do
                local tr = unitTrack[unit]
                local claimed = (unit == 'player') and claimedPlayer or claimedTarget
                local otherIDs = (unit == 'player') and playerOtherIDs or targetOtherIDs
                local matchedID, bestDelta

                if tr.readable then
                    -- Prefer newly added auraInstanceID closest to castAt.
                    for id, addedAt in pairs(tr.recentAdded) do
                        if tr.known[id] and not claimed[id] and not otherIDs[id] then
                            local delta = math.abs(addedAt - pc.castAt)
                            if delta <= 0.50 and (not bestDelta or delta < bestDelta) then
                                matchedID, bestDelta = id, delta
                            end
                        end
                    end
                    -- Otherwise check refreshed/updated auraInstanceID (e.g., re-applying a buff/debuff).
                    if not matchedID then
                        local existing = activeBindings[key]
                        if existing and existing.unit == unit and existing.auraInstanceID and tr.known[existing.auraInstanceID] then
                            local updAt = tr.recentUpdated[existing.auraInstanceID]
                            if updAt and math.abs(updAt - pc.castAt) <= 0.50 then
                                matchedID = existing.auraInstanceID
                            end
                        end
                    end
                    if not matchedID then
                        for id, updAt in pairs(tr.recentUpdated) do
                            if tr.known[id] and not claimed[id] and not otherIDs[id] then
                                local delta = math.abs(updAt - pc.castAt)
                                if delta <= 0.45 and (not bestDelta or delta < bestDelta) then
                                    matchedID, bestDelta = id, delta
                                end
                            end
                        end
                    end
                end

                if matchedID then
                    tr.recentAdded[matchedID] = nil
                    tr.recentUpdated[matchedID] = nil
                    claimed[matchedID] = true
                    local kind = (unit == 'player') and 'buff' or 'debuff'
                    local durObj = fetchAuraDuration(unit, matchedID)
                    local hasExp = auraHasExpiration(unit, matchedID)
                    local timeless = (kind == 'buff' and hasExp == false)
                    local dur, exp
                    if not durObj and not timeless and pc.baseDuration and pc.baseDuration > 0 then
                        dur = pc.baseDuration
                        exp = pc.castAt + dur
                    end
                    activeBindings[key] = {
                        key = key,
                        unit = unit,
                        kind = kind,
                        auraInstanceID = matchedID,
                        durationObj = durObj,
                        targetEpoch = targetEpoch,
                        boundAt = now,
                        duration = dur,
                        expires = exp,
                        timeless = timeless,
                        source = durObj and 'instance+durObj' or (timeless and 'instance+timeless' or 'instance+base'),
                    }
                    pendingCasts[key] = nil
                    bound = true
                    break
                end
            end

            -- Fallback ONLY if GetUnitAuraInstanceIDs is completely unreadable on player self-buffs.
            if not bound and pc.track == 'buff' and not unitTrack.player.readable
               and pc.baseDuration and pc.baseDuration > 0 and (now - pc.castAt) >= 0.08 then
                activeBindings[key] = {
                    key = key,
                    unit = 'player',
                    kind = 'buff',
                    auraInstanceID = nil,
                    durationObj = nil,
                    targetEpoch = targetEpoch,
                    boundAt = now,
                    duration = pc.baseDuration,
                    expires = pc.castAt + pc.baseDuration,
                    timeless = false,
                    source = 'cast-fallback',
                }
                pendingCasts[key] = nil
            end
        end
    end
end

local function recordPlayerCast(spellID)
    if not cfg or not cfg.enabled then return end
    local sid = readableNumber(spellID)
    if not sid then return end

    local entry = catalogBySpellID[sid]
    if not entry then
        local name = getSpellInfoSafe(sid)
        if name then
            entry = catalogByLowerName[string.lower(name)]
        end
    end
    if not entry then return end

    lastCastLog = string.format('%s(%d) tracked=%s', tostring(entry.name), sid, tostring(cfg.tracked and cfg.tracked[entry.key]))
    if not (cfg.tracked and cfg.tracked[entry.key]) then return end

    local now = GetTime()
    local unit = (entry.track == 'debuff') and 'target' or 'player'
    pendingCasts[entry.key] = {
        key = entry.key,
        unit = unit,
        track = entry.track or 'both',
        castAt = now,
        targetEpoch = targetEpoch,
        baseDuration = entry.baseDuration,
    }
    T.Refresh()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.06, function() T.Refresh() end)
        C_Timer.After(0.22, function() T.Refresh() end)
    end
end

local function createItemFrame(index)
    local f = CreateFrame('Frame', nil, groupFrame)
    f:EnableMouse(false)

    -- Bar mode elements
    local barBack = f:CreateTexture(nil, 'BACKGROUND')
    barBack:SetColorTexture(.04, .05, .07, .92)

    local bar = CreateFrame('StatusBar', nil, f)
    bar:SetStatusBarTexture(WHITE)
    bar:SetMinMaxValues(0, 1)

    local barIcon = f:CreateTexture(nil, 'ARTWORK')
    barIcon:SetTexCoord(.08, .92, .08, .92)

    local barOverlay = CreateFrame('Frame', nil, f)
    barOverlay:SetFrameLevel(bar:GetFrameLevel() + 5)

    local nameText = barOverlay:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
    nameText:SetJustifyH('LEFT')
    nameText:SetWordWrap(false)

    local timeText = barOverlay:CreateFontString(nil, 'OVERLAY', 'GameFontHighlightSmall')
    timeText:SetJustifyH('RIGHT')

    local barEdges = {}
    local barIconEdges = {}
    for i = 1, 4 do
        barEdges[i] = barOverlay:CreateTexture(nil, 'OVERLAY')
        barIconEdges[i] = barOverlay:CreateTexture(nil, 'OVERLAY')
    end

    -- Icon mode elements
    local iconHolder = CreateFrame('Frame', nil, f)
    local iconBg = iconHolder:CreateTexture(nil, 'BACKGROUND')
    iconBg:SetColorTexture(.04, .05, .07, .92)
    iconBg:SetAllPoints(iconHolder)

    local iconTex = iconHolder:CreateTexture(nil, 'ARTWORK')
    iconTex:SetTexCoord(.08, .92, .08, .92)
    iconTex:SetAllPoints(iconHolder)

    local roundMask
    if iconHolder.CreateMaskTexture and iconTex.AddMaskTexture then
        local ok, mask = pcall(iconHolder.CreateMaskTexture, iconHolder, nil, 'ARTWORK')
        if ok and mask then
            local applied = pcall(function()
                mask:SetTexture('Interface\\CharacterFrame\\TempPortraitAlphaMask', 'CLAMPTOBLACKADDITIVE', 'CLAMPTOBLACKADDITIVE')
                mask:SetAllPoints(iconTex)
            end)
            if applied then roundMask = mask end
        end
    end

    local swipe = CreateFrame('Cooldown', nil, iconHolder, 'CooldownFrameTemplate')
    swipe:SetAllPoints(iconHolder)
    swipe:EnableMouse(false)
    if swipe.SetDrawEdge then swipe:SetDrawEdge(false) end
    if swipe.SetDrawBling then swipe:SetDrawBling(false) end
    if swipe.SetReverse then swipe:SetReverse(true) end
    if swipe.SetSwipeColor then swipe:SetSwipeColor(0, 0, 0, .68) end

    local iconOverlay = CreateFrame('Frame', nil, iconHolder)
    iconOverlay:SetAllPoints(iconHolder)
    iconOverlay:SetFrameLevel(swipe:GetFrameLevel() + 5)

    local iconTimer = iconOverlay:CreateFontString(nil, 'OVERLAY', 'GameFontHighlight')
    iconTimer:SetPoint('CENTER', iconOverlay, 'CENTER', 0, 0)

    local iconRingEdges = {}
    for i = 1, 4 do
        iconRingEdges[i] = iconOverlay:CreateTexture(nil, 'OVERLAY')
    end

    f:RegisterForDrag('LeftButton')
    f:SetScript('OnDragStart', function()
        if previewMode and not InCombatLockdown() then groupFrame:StartMoving() end
    end)
    f:SetScript('OnDragStop', function()
        if previewMode and not InCombatLockdown() then
            groupFrame:StopMovingOrSizing()
            local x, y = groupFrame:GetCenter()
            local cx, cy = UIParent:GetCenter()
            if readableNumber(x) and readableNumber(y) and readableNumber(cx) and readableNumber(cy) then
                cfg.x = x - cx
                cfg.y = y - cy
                T.Layout()
            end
        end
    end)

    f:Hide()
    return {
        index = index,
        frame = f,
        barBack = barBack,
        bar = bar,
        barIcon = barIcon,
        barOverlay = barOverlay,
        nameText = nameText,
        timeText = timeText,
        barEdges = barEdges,
        barIconEdges = barIconEdges,
        iconHolder = iconHolder,
        iconBg = iconBg,
        iconTex = iconTex,
        roundMask = roundMask,
        roundMaskApplied = false,
        swipe = swipe,
        iconOverlay = iconOverlay,
        iconTimer = iconTimer,
        iconRingEdges = iconRingEdges,
    }
end

local function ensureItemFrame(index)
    if not itemFrames[index] then
        itemFrames[index] = createItemFrame(index)
    end
    return itemFrames[index]
end

local function styleItemFrame(slot)
    local f = slot.frame
    local isBar = (cfg.style or 'bar') == 'bar'
    local tc = cfg.textColor or { .95, .95, .95 }
    local bc = cfg.borderColor or { .43, .52, .63 }
    local borderOn = cfg.border ~= false
    local px = (PIX and PIX.Pixel and PIX.Pixel(f)) or 1

    f:EnableMouse(previewMode == true)

    if isBar then
        local w = math.max(50, math.min(400, cfg.barWidth or 170))
        local h = math.max(10, math.min(50, cfg.barHeight or 20))
        local showIcon = cfg.showIcon ~= false
        local iconDim = h
        local gap = showIcon and 3 or 0
        local totalW = w + (showIcon and (iconDim + gap) or 0)
        f:SetSize(totalW, h)

        slot.iconHolder:Hide()
        slot.barBack:Show()
        slot.bar:Show()
        slot.barOverlay:Show()

        slot.barIcon:ClearAllPoints()
        slot.barIcon:SetPoint('LEFT', f, 'LEFT', 0, 0)
        slot.barIcon:SetSize(iconDim, iconDim)
        slot.barIcon:SetShown(showIcon)

        local inset = borderOn and px or 0
        slot.barBack:ClearAllPoints()
        slot.barBack:SetPoint('TOPLEFT', f, 'TOPLEFT', showIcon and (iconDim + gap) or 0, 0)
        slot.barBack:SetSize(w, h)

        slot.bar:ClearAllPoints()
        slot.bar:SetPoint('TOPLEFT', slot.barBack, 'TOPLEFT', inset, -inset)
        slot.bar:SetPoint('BOTTOMRIGHT', slot.barBack, 'BOTTOMRIGHT', -inset, inset)
        slot.bar:SetOrientation('HORIZONTAL')
        slot.bar:SetReverseFill(false)

        slot.barOverlay:ClearAllPoints()
        slot.barOverlay:SetAllPoints(slot.barBack)

        slot.nameText:ClearAllPoints()
        slot.nameText:SetPoint('LEFT', slot.bar, 'LEFT', 4, 0)
        slot.nameText:SetPoint('RIGHT', slot.bar, 'RIGHT', (cfg.barTextMode == 'name') and -4 or -42, 0)
        slot.nameText:SetTextColor(tc[1], tc[2], tc[3], 1)

        slot.timeText:ClearAllPoints()
        local timePoint = (cfg.barTextMode == 'time') and 'CENTER' or 'RIGHT'
        slot.timeText:SetPoint(timePoint, slot.bar, timePoint, (timePoint == 'RIGHT') and -4 or 0, 0)
        slot.timeText:SetJustifyH(timePoint)
        slot.timeText:SetTextColor(tc[1], tc[2], tc[3], 1)

        if borderOn and PIX and PIX.AlignBorder then
            PIX.AlignBorder(slot.barEdges, slot.barBack, w, h, bc)
            if showIcon then
                PIX.AlignBorder(slot.barIconEdges, slot.barIcon, iconDim, iconDim, bc)
            end
        end
        for _, edge in ipairs(slot.barEdges) do edge:SetShown(borderOn) end
        for _, edge in ipairs(slot.barIconEdges) do edge:SetShown(borderOn and showIcon) end
    else
        local size = math.max(20, math.min(80, cfg.iconSize or 38))
        f:SetSize(size, size)

        slot.barBack:Hide()
        slot.bar:Hide()
        slot.barIcon:Hide()
        slot.barOverlay:Hide()
        for _, edge in ipairs(slot.barEdges) do edge:Hide() end
        for _, edge in ipairs(slot.barIconEdges) do edge:Hide() end
        if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(slot.bar) end

        slot.iconHolder:ClearAllPoints()
        slot.iconHolder:SetAllPoints(f)
        slot.iconHolder:Show()

        local round = (cfg.iconShape or 'square') == 'round'
        slot.iconBg:SetShown(not round)
        if slot.roundMask and round ~= slot.roundMaskApplied then
            if round then
                slot.iconTex:AddMaskTexture(slot.roundMask)
            else
                slot.iconTex:RemoveMaskTexture(slot.roundMask)
            end
            slot.roundMaskApplied = round
        end

        slot.swipe:SetDrawSwipe(cfg.clockTimer ~= false)
        if slot.swipe.SetSwipeTexture then
            pcall(slot.swipe.SetSwipeTexture, slot.swipe, round and 'Interface\\CharacterFrame\\TempPortraitAlphaMask' or '')
        end

        local fontSize = math.max(8, math.min(24, cfg.iconFontSize or 13))
        local fontFile, _, fontFlags = slot.iconTimer:GetFont()
        if fontFile then
            slot.iconTimer:SetFont(fontFile, fontSize, fontFlags or 'OUTLINE')
        end
        slot.iconTimer:SetTextColor(tc[1], tc[2], tc[3], 1)

        if borderOn and not round and PIX and PIX.AlignBorder then
            PIX.AlignBorder(slot.iconRingEdges, slot.iconHolder, size, size, bc)
        end
        for _, edge in ipairs(slot.iconRingEdges) do edge:SetShown(borderOn and not round) end
    end
end

local function positionSlot(slot, idx)
    local f = slot.frame
    local isBar = (cfg.style or 'bar') == 'bar'
    local spacing = math.max(0, math.min(30, cfg.spacing or 4))
    local grow = cfg.grow or 'down'

    local itemW, itemH
    if isBar then
        local w = math.max(50, math.min(400, cfg.barWidth or 170))
        local h = math.max(10, math.min(50, cfg.barHeight or 20))
        local showIcon = cfg.showIcon ~= false
        itemW = w + (showIcon and (h + 3) or 0)
        itemH = h
    else
        local size = math.max(20, math.min(80, cfg.iconSize or 38))
        itemW, itemH = size, size
    end

    f:ClearAllPoints()
    local stepIndex = idx - 1
    if grow == 'up' then
        f:SetPoint('BOTTOMLEFT', groupFrame, 'BOTTOMLEFT', 0, stepIndex * (itemH + spacing))
    elseif grow == 'right' then
        f:SetPoint('TOPLEFT', groupFrame, 'TOPLEFT', stepIndex * (itemW + spacing), 0)
    elseif grow == 'left' then
        f:SetPoint('TOPRIGHT', groupFrame, 'TOPRIGHT', -stepIndex * (itemW + spacing), 0)
    else
        f:SetPoint('TOPLEFT', groupFrame, 'TOPLEFT', 0, -stepIndex * (itemH + spacing))
    end
end

local function colorForState(stateKind)
    if stateKind == 'debuff' then
        return cfg.debuffColor or { .84, .32, .56 }
    end
    return cfg.buffColor or { .95, .74, .22 }
end

local function applySlotVisual(slot, item, now)
    local entry = item.entry
    local st = item.state
    if slot.lastEntryKey ~= entry.key then
        slot.lastEntryKey = entry.key
        slot.lastSecretSig = nil
        slot.lastDurObj = nil
        slot.lastSwipeSig = nil
        slot.lastSwipeDurObj = nil
        slot.lastSwipeStart = nil
        slot.lastSwipeTotal = nil
        slot.lastEdgeState = nil
        slot.lastTimeText = nil
    end
    local isBar = (cfg.style or 'bar') == 'bar'
    local col = colorForState(st.kind)
    local r, g, b = col[1] or 1, col[2] or 1, col[3] or 1
    local iconID = entry.icon or 134400

    if isBar then
        slot.barIcon:SetTexture(iconID)
        slot.barIcon:SetDesaturated(false)
        slot.barIcon:SetVertexColor(1, 1, 1)

        slot.bar:SetStatusBarColor(r, g, b, 1)
        if st.secret and st.durationObj then
            local sig = tostring(entry.key) .. ':' .. tostring(st.kind) .. ':' .. tostring(st.auraInstanceID or auraEpoch)
            if slot.lastSecretSig ~= sig or slot.lastDurObj ~= st.durationObj then
                if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(slot.bar) end
                local tex = slot.bar.GetStatusBarTexture and slot.bar:GetStatusBarTexture()
                if tex then tex:SetAlpha(1) end
                local interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
                local dir = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1
                pcall(slot.bar.SetTimerDuration, slot.bar, st.durationObj, interp, dir)
                slot.lastSecretSig = sig
                slot.lastDurObj = st.durationObj
            end
        else
            slot.lastSecretSig = nil
            slot.lastDurObj = nil
            local frac = 1
            if st.timeless then
                frac = 1
            elseif st.remaining and st.total and st.total > 0 then
                frac = math.max(0, math.min(1, st.remaining / st.total))
            else
                frac = 0
            end
            if PIX and PIX.DrawFraction and frac > 0 and frac < 1 then
                PIX.DrawFraction(slot.bar, frac, { r, g, b, 1 }, false)
            else
                if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(slot.bar) end
                slot.bar:SetMinMaxValues(0, 1)
                slot.bar:SetValue(frac)
            end
        end

        if cfg.border ~= false and PIX and PIX.AlignBorder then
            local edgeColor = cfg.borderColor or { .43, .52, .63 }
            if slot.lastEdgeState ~= st.kind then
                PIX.AlignBorder(slot.barEdges, slot.barBack, slot.barBack:GetWidth(), slot.barBack:GetHeight(), edgeColor)
                if cfg.showIcon ~= false then
                    PIX.AlignBorder(slot.barIconEdges, slot.barIcon, slot.barIcon:GetWidth(), slot.barIcon:GetHeight(), edgeColor)
                end
                slot.lastEdgeState = st.kind
            end
        end

        local mode = cfg.barTextMode or 'both'
        local showName = (mode == 'both' or mode == 'name')
        local showTime = (mode == 'both' or mode == 'time')
        slot.nameText:SetText(showName and (entry.name or '') or '')
        slot.nameText:SetShown(showName)

        local usedSecretText = false
        local tStr = ''
        if showTime then
            if st.timeless then
                tStr = 'Active'
            elseif st.secret and st.durationObj and st.durationObj.GetRemainingDuration then
                local okRem, rem = pcall(st.durationObj.GetRemainingDuration, st.durationObj)
                if okRem and rem ~= nil then
                    if slot.timeText.rmsTimerCells then slot.timeText.rmsTimerCells:Hide() end
                    slot.timeText:Show()
                    local okFmt = pcall(slot.timeText.SetFormattedText, slot.timeText, '%.1f', rem)
                    if okFmt then
                        usedSecretText = true
                        slot.lastTimeText = nil
                    end
                end
            elseif st.remaining then
                tStr = formatTime(st.remaining)
            end
        end
        if not usedSecretText then
            if tStr ~= slot.lastTimeText then
                if PIX and PIX.TimerLabel and tStr ~= '' and tStr ~= 'Active' then
                    PIX.TimerLabel(slot.timeText, tStr)
                else
                    if slot.timeText.rmsTimerCells then slot.timeText.rmsTimerCells:Hide() end
                    slot.timeText:SetText(tStr)
                end
                slot.lastTimeText = tStr
            end
            slot.timeText:SetShown(showTime and tStr ~= '')
        end
    else
        slot.iconTex:SetTexture(iconID)
        slot.iconTex:SetDesaturated(false)
        slot.iconTex:SetVertexColor(1, 1, 1)

        if cfg.border ~= false and (cfg.iconShape or 'square') ~= 'round' and PIX and PIX.AlignBorder then
            if slot.lastEdgeState ~= st.kind then
                PIX.AlignBorder(slot.iconRingEdges, slot.iconHolder, slot.iconHolder:GetWidth(), slot.iconHolder:GetHeight(), col)
                slot.lastEdgeState = st.kind
            end
        end

        local wantSwipe = cfg.clockTimer ~= false and not st.timeless
        local hideNumbers = cfg.iconTimerText == false or (not st.secret)
        if slot.swipe.SetHideCountdownNumbers then
            pcall(slot.swipe.SetHideCountdownNumbers, slot.swipe, hideNumbers)
        end

        if wantSwipe and st.secret and st.durationObj and slot.swipe.SetCooldownFromDurationObject then
            local sig = tostring(entry.key) .. ':' .. tostring(st.kind) .. ':' .. tostring(st.auraInstanceID or auraEpoch)
            if slot.lastSwipeSig ~= sig or slot.lastSwipeDurObj ~= st.durationObj then
                pcall(slot.swipe.SetCooldownFromDurationObject, slot.swipe, st.durationObj)
                slot.lastSwipeSig = sig
                slot.lastSwipeDurObj = st.durationObj
            end
            slot.swipe:Show()
        elseif wantSwipe and st.remaining and st.total and st.total > 0 then
            local startAt = now + st.remaining - st.total
            if not slot.lastSwipeStart or math.abs(slot.lastSwipeStart - startAt) > 0.15 or math.abs((slot.lastSwipeTotal or 0) - st.total) > 0.05 then
                slot.swipe:SetCooldown(startAt, st.total)
                slot.lastSwipeStart = startAt
                slot.lastSwipeTotal = st.total
            end
            slot.swipe:Show()
        else
            slot.swipe:Hide()
            slot.lastSwipeSig = nil
            slot.lastSwipeDurObj = nil
            slot.lastSwipeStart = nil
            slot.lastSwipeTotal = nil
        end

        local showText = cfg.iconTimerText ~= false and not st.secret and st.remaining and st.remaining > 0
        if showText then
            local tStr = formatTime(st.remaining)
            local below = (cfg.iconTimerPosition or 'center') == 'below'
            if PIX and PIX.IconTimerLabel then
                PIX.IconTimerLabel(slot.iconTimer, tStr, slot.iconHolder, below)
            else
                slot.iconTimer:SetText(tStr)
                slot.iconTimer:Show()
            end
        else
            if PIX and PIX.HideTimerLabel then
                PIX.HideTimerLabel(slot.iconTimer)
            else
                slot.iconTimer:Hide()
            end
        end
    end
end

local function buildPreviewItems(now)
    local items = {}
    local elapsed = math.max(0, now - (previewStarted or now))
    for _, entry in ipairs(T.GetCatalog()) do
        if cfg.tracked and cfg.tracked[entry.key] then
            items[#items + 1] = entry
        end
    end
    if #items == 0 then
        for i = 1, math.min(3, #catalog) do
            items[#items + 1] = catalog[i]
        end
    end
    local result = {}
    for i, entry in ipairs(items) do
        local isDebuff = (entry.track == 'debuff')
        local dur = isDebuff and 6 or 15
        local rem = dur - ((elapsed + (i - 1) * 2.3) % dur)
        result[#result + 1] = {
            entry = entry,
            state = { kind = isDebuff and 'debuff' or 'buff', remaining = rem, total = dur },
        }
    end
    return result
end

local function updateGroupBounds()
    if not groupFrame or not cfg then return end
    local isBar = (cfg.style or 'bar') == 'bar'

    local itemW, itemH
    if isBar then
        local w = math.max(50, math.min(400, cfg.barWidth or 170))
        local h = math.max(10, math.min(50, cfg.barHeight or 20))
        local showIcon = cfg.showIcon ~= false
        itemW = w + (showIcon and (h + 3) or 0)
        itemH = h
    else
        local size = math.max(20, math.min(80, cfg.iconSize or 38))
        itemW, itemH = size, size
    end

    groupFrame:SetSize(itemW, itemH)
    groupFrame:SetScale(cfg.scale or 1)
    groupFrame:ClearAllPoints()
    local px, py = cfg.x or 235, cfg.y or -115
    if PIX and PIX.SnapCentered then
        px, py = PIX.SnapCentered(px, py, itemW, itemH, cfg.scale or 1)
    end
    groupFrame:SetPoint('CENTER', UIParent, 'CENTER', px / (cfg.scale or 1), py / (cfg.scale or 1))
    groupFrame:EnableMouse(previewMode == true)
    if groupFrame.previewTag then
        groupFrame.previewTag:SetShown(previewMode == true)
    end
end

local function setOnUpdate(active)
    if not groupFrame then return end
    if active and not onUpdateActive then
        onUpdateActive = true
        groupFrame:SetScript('OnUpdate', function(_, elapsed)
            nextScanAt = nextScanAt - elapsed
            if nextScanAt <= 0 then
                nextScanAt = 0.033
                T.Refresh()
            end
        end)
    elseif not active and onUpdateActive then
        onUpdateActive = false
        groupFrame:SetScript('OnUpdate', nil)
    end
end

function T.Refresh()
    if not cfg or not groupFrame then return end
    if not cfg.enabled and not previewMode then
        groupFrame:Hide()
        for _, slot in ipairs(itemFrames) do slot.frame:Hide() end
        setOnUpdate(false)
        return
    end

    local now = GetTime()
    local items
    if previewMode then
        items = buildPreviewItems(now)
    else
        items = {}
        -- Update non-secret auraInstanceID baselines for player & target.
        local playerIDs, playerReadable = updateUnitBaseline('player', 'HELPFUL', not unitTrack.player.hasBaseline, now)
        local targetIDs, targetReadable = updateUnitBaseline('target', 'HARMFUL|PLAYER', not unitTrack.target.hasBaseline, now)

        local playerVisID, playerVisName, playerOtherIDs = collectVisibleAuras('player', 'HELPFUL')
        local targetVisID, targetVisName, targetOtherIDs = collectVisibleAuras('target', 'HARMFUL|PLAYER')

        -- Resolve any pending casts against newly appeared auraInstanceIDs.
        resolvePendingCasts(now, playerOtherIDs, targetOtherIDs)

        -- Validate existing bindings and drop any whose auraInstanceID has disappeared or expired.
        for key, b in pairs(activeBindings) do
            if b.unit == 'target' and (b.targetEpoch ~= targetEpoch or not targetAlive()) then
                activeBindings[key] = nil
            elseif b.auraInstanceID then
                local ids = (b.unit == 'player') and playerIDs or targetIDs
                local readable = (b.unit == 'player') and playerReadable or targetReadable
                if readable and not ids[b.auraInstanceID] then
                    activeBindings[key] = nil
                end
            elseif b.expires and now >= b.expires then
                activeBindings[key] = nil
            end
        end

        for _, entry in ipairs(T.GetCatalog()) do
            if cfg.tracked and cfg.tracked[entry.key] then
                local st
                -- 1. Direct non-secret aura lookup (player self-buff, then target debuff).
                if entry.track == 'buff' or entry.track == 'both' then
                    local aura = findDirectAura(entry, 'player', playerVisID, playerVisName)
                    if aura then
                        st = extractAuraState('player', 'buff', aura, now)
                        if st and st.auraInstanceID then
                            activeBindings[entry.key] = {
                                key = entry.key, unit = 'player', kind = 'buff',
                                auraInstanceID = st.auraInstanceID, durationObj = st.durationObj,
                                targetEpoch = targetEpoch, boundAt = now,
                                timeless = st.timeless == true, source = 'direct',
                            }
                            pendingCasts[entry.key] = nil
                        end
                    end
                end
                if not st and (entry.track == 'debuff' or entry.track == 'both') and targetAlive() then
                    local aura = findDirectAura(entry, 'target', targetVisID, targetVisName)
                    if aura then
                        st = extractAuraState('target', 'debuff', aura, now)
                        if st and st.auraInstanceID then
                            activeBindings[entry.key] = {
                                key = entry.key, unit = 'target', kind = 'debuff',
                                auraInstanceID = st.auraInstanceID, durationObj = st.durationObj,
                                targetEpoch = targetEpoch, boundAt = now,
                                timeless = false, source = 'direct',
                            }
                            pendingCasts[entry.key] = nil
                        end
                    end
                end

                -- 2. Cast-correlated secret auraInstanceID binding (real engine LuaDurationObject).
                if not st then
                    local b = activeBindings[entry.key]
                    if b then
                        if b.auraInstanceID and not b.durationObj and not b.timeless then
                            b.durationObj = fetchAuraDuration(b.unit, b.auraInstanceID)
                        end
                        if b.durationObj then
                            st = stateFromDurationObj(b.kind, b.durationObj, b.auraInstanceID)
                            if not st then activeBindings[entry.key] = nil end
                        elseif b.timeless then
                            st = { kind = b.kind, timeless = true, auraInstanceID = b.auraInstanceID }
                        elseif b.expires and b.duration and b.duration > 0 then
                            local rem = b.expires - now
                            if rem > 0.02 then
                                st = { kind = b.kind, remaining = rem, total = b.duration, auraInstanceID = b.auraInstanceID }
                            else
                                activeBindings[entry.key] = nil
                            end
                        end
                    end
                end

                if st then
                    items[#items + 1] = { entry = entry, state = st }
                end
            end
        end
    end

    activeEntries = items
    local count = #items
    if count == 0 then
        groupFrame:Hide()
        for _, slot in ipairs(itemFrames) do slot.frame:Hide() end
        setOnUpdate(next(pendingCasts) ~= nil)
        return
    end

    groupFrame:Show()
    updateGroupBounds()

    local needsTicker = (previewMode == true) or (next(pendingCasts) ~= nil)
    for i = 1, count do
        local slot = ensureItemFrame(i)
        if slot.layoutStamp ~= layoutStamp then
            styleItemFrame(slot)
            slot.layoutStamp = layoutStamp
            slot.lastEdgeState = nil
        end
        positionSlot(slot, i)
        slot.frame:Show()
        applySlotVisual(slot, items[i], now)
        if not items[i].state.timeless then
            needsTicker = true
        end
    end

    for i = count + 1, #itemFrames do
        local slot = itemFrames[i]
        slot.frame:Hide()
        slot.lastEntryKey = nil
        slot.lastSecretSig = nil
        slot.lastDurObj = nil
        slot.lastSwipeSig = nil
        slot.lastSwipeDurObj = nil
    end

    setOnUpdate(needsTicker)
end

function T.Layout()
    if not cfg or not groupFrame then return end
    layoutStamp = layoutStamp + 1
    for _, slot in ipairs(itemFrames) do
        styleItemFrame(slot)
        slot.layoutStamp = layoutStamp
        slot.lastEdgeState = nil
    end
    T.Refresh()
end

function T.Configure(key, value)
    if not cfg then return end
    cfg[key] = value
    T.Layout()
end

function T.Preview(enabled)
    previewMode = enabled == true
    if previewMode then
        previewStarted = GetTime()
    end
    T.Layout()
end

function T.Nudge(dx, dy)
    if not cfg or not groupFrame then return end
    local gw, gh = groupFrame:GetWidth() or 170, groupFrame:GetHeight() or 20
    if PIX and PIX.NudgeCentered then
        cfg.x, cfg.y = PIX.NudgeCentered(cfg.x or 235, cfg.y or -115, gw, gh, cfg.scale or 1, dx, dy)
    else
        local px = (PIX and PIX.Pixel and PIX.Pixel(UIParent)) or 1
        cfg.x = (cfg.x or 235) + (dx or 0) * px
        cfg.y = (cfg.y or -115) + (dy or 0) * px
    end
    T.Layout()
end

function T.Reset()
    if not db then return end
    local keptTracked = cfg and cfg.tracked or {}
    local keptCustom = cfg and cfg.customSpells or {}
    db.abilityTimers = {}
    cfg = db.abilityTimers
    copyDefaults(cfg, DEFAULTS)
    cfg.tracked = keptTracked
    cfg.customSpells = keptCustom
    T.Layout()
end

function T.Report()
    if not cfg then return end
    local total, known, checked = #catalog, 0, 0
    for _, entry in ipairs(catalog) do
        if entry.known then known = known + 1 end
        if cfg.tracked and cfg.tracked[entry.key] then checked = checked + 1 end
    end
    local boundList = {}
    for k, b in pairs(activeBindings) do
        boundList[#boundList + 1] = string.format('%s(%s:%s)', k, tostring(b.source), tostring(b.auraInstanceID))
    end
    print(string.format('|cff57dec5RogueSuiteLite|r Ability Timers: enabled=%s style=%s catalog=%d(known=%d,checked=%d) active=%d playerIDs=%s(%d) targetIDs=%s(%d) lastCast=%s bindings=[%s]',
        tostring(cfg.enabled), tostring(cfg.style), total, known, checked, #activeEntries,
        tostring(unitTrack.player.readable), unitTrack.player.count,
        tostring(unitTrack.target.readable), unitTrack.target.count,
        lastCastLog, table.concat(boundList, ',')))
end

function T.Initialize(coredb)
    if db then return end
    db = coredb
    db.abilityTimers = db.abilityTimers or {}
    cfg = db.abilityTimers
    copyDefaults(cfg, DEFAULTS)
    cfg.tracked = cfg.tracked or {}
    cfg.customSpells = cfg.customSpells or {}
    cfg._layoutStamp = nil
    layoutStamp = layoutStamp + 1

    groupFrame = CreateFrame('Frame', 'RMSAbilityTimersGroup', UIParent)
    groupFrame:SetFrameStrata('MEDIUM')
    groupFrame:SetMovable(true)
    groupFrame:SetClampedToScreen(true)
    groupFrame:EnableMouse(false)
    groupFrame:RegisterForDrag('LeftButton')
    groupFrame:SetScript('OnDragStart', function(self)
        if previewMode and not InCombatLockdown() then self:StartMoving() end
    end)
    groupFrame:SetScript('OnDragStop', function(self)
        self:StopMovingOrSizing()
        if not previewMode or InCombatLockdown() then return end
        local x, y = self:GetCenter()
        local cx, cy = UIParent:GetCenter()
        if readableNumber(x) and readableNumber(y) and readableNumber(cx) and readableNumber(cy) then
            cfg.x = x - cx
            cfg.y = y - cy
            T.Layout()
        end
    end)

    local tag = groupFrame:CreateFontString(nil, 'OVERLAY', 'GameFontNormalSmall')
    tag:SetPoint('BOTTOMLEFT', groupFrame, 'TOPLEFT', 0, 4)
    tag:SetText('|cff57dec5Ability Timers|r (drag)')
    tag:Hide()
    groupFrame.previewTag = tag

    T.ScanCatalog()

    -- Seed initial baselines so pre-existing buffs don't look newly added on first cast.
    local now = GetTime()
    updateUnitBaseline('player', 'HELPFUL', true, now)
    updateUnitBaseline('target', 'HARMFUL|PLAYER', true, now)

    eventFrame = CreateFrame('Frame')
    eventFrame:RegisterEvent('PLAYER_ENTERING_WORLD')
    eventFrame:RegisterEvent('SPELLS_CHANGED')
    eventFrame:RegisterEvent('PLAYER_TALENT_UPDATE')
    eventFrame:RegisterEvent('PLAYER_TARGET_CHANGED')
    eventFrame:RegisterEvent('PLAYER_REGEN_DISABLED')
    eventFrame:RegisterEvent('PLAYER_REGEN_ENABLED')
    eventFrame:RegisterUnitEvent('UNIT_AURA', 'player', 'target')
    eventFrame:RegisterUnitEvent('UNIT_SPELLCAST_SUCCEEDED', 'player')
    eventFrame:RegisterUnitEvent('UNIT_COMBAT', 'target')
    eventFrame:SetScript('OnEvent', function(_, event, arg1, arg2, arg3)
        if event == 'SPELLS_CHANGED' or event == 'PLAYER_TALENT_UPDATE' or event == 'PLAYER_ENTERING_WORLD' then
            T.ScanCatalog()
            if event == 'PLAYER_ENTERING_WORLD' then
                local ts = GetTime()
                updateUnitBaseline('player', 'HELPFUL', true, ts)
                updateUnitBaseline('target', 'HARMFUL|PLAYER', true, ts)
            end
            auraEpoch = auraEpoch + 1
            T.Refresh()
        elseif event == 'PLAYER_TARGET_CHANGED' then
            resetTargetTracking()
            updateUnitBaseline('target', 'HARMFUL|PLAYER', true, GetTime())
            auraEpoch = auraEpoch + 1
            T.Refresh()
        elseif event == 'UNIT_COMBAT' then
            if arg1 == 'target' and accessible(arg2) and arg2 == 'IMMUNE' then
                lastTargetImmuneAt = GetTime()
            end
        elseif event == 'UNIT_SPELLCAST_SUCCEEDED' then
            if arg1 == 'player' then
                recordPlayerCast(arg3)
            end
        elseif event == 'UNIT_AURA' then
            local unit = (arg1 == 'player' or arg1 == 'target') and arg1 or nil
            if unit and type(arg2) == 'table' and accessible(arg2) and (not canaccesstable or canaccesstable(arg2)) then
                local tr = unitTrack[unit]
                local ts = GetTime()
                if type(arg2.addedAuras) == 'table' and accessible(arg2.addedAuras) and (not canaccesstable or canaccesstable(arg2.addedAuras)) then
                    for _, aura in ipairs(arg2.addedAuras) do
                        if type(aura) == 'table' and accessible(aura) and (not canaccesstable or canaccesstable(aura)) and accessible(aura.auraInstanceID) then
                            tr.recentAdded[aura.auraInstanceID] = ts
                        end
                    end
                end
                if type(arg2.updatedAuraInstanceIDs) == 'table' and accessible(arg2.updatedAuraInstanceIDs) and (not canaccesstable or canaccesstable(arg2.updatedAuraInstanceIDs)) then
                    for _, id in ipairs(arg2.updatedAuraInstanceIDs) do
                        if accessible(id) then
                            tr.recentUpdated[id] = ts
                            for _, b in pairs(activeBindings) do
                                if b.unit == unit and b.auraInstanceID == id then
                                    local freshDur = fetchAuraDuration(unit, id)
                                    if freshDur then b.durationObj = freshDur end
                                end
                            end
                        end
                    end
                end
            end
            auraEpoch = auraEpoch + 1
            T.Refresh()
        else
            auraEpoch = auraEpoch + 1
            T.Refresh()
        end
    end)

    T.Layout()
end
