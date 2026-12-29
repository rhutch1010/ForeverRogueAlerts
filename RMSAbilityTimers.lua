-- RogueSuiteLite Ability Timers (WoW Forever 1.60.1.71139):
-- User-selectable Rogue ability timers with buff-first + cooldown tracking,
-- optional show-ready-in-combat, Bar/Icon display modes, and secret-safe reads.
local _, playerClass = UnitClass('player')
if playerClass ~= 'ROGUE' then return end

local T = {}
_G.RogueMiniSuiteAbilityTimers = T

local WHITE = 'Interface\\Buttons\\WHITE8X8'
local PIX = _G.RMSPixelRender

local db, cfg, groupFrame, eventFrame
local previewMode = false
local previewStarted = 0
local cooldownEpoch = 0
local catalog = {}
local catalogByKey = {}
local knownSpellIDSet = {}
local itemFrames = {}
local activeEntries = {}
local onUpdateActive = false
local nextScanAt = 0
local layoutStamp = 1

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

-- Curated Rogue preset abilities (highest ranks listed first for clean fallback lookup).
local PRESETS = {
    { key = 'blade_flurry',    name = 'Blade Flurry',    ids = { 13877 },                         buffIds = { 13877 },                   icon = 132350, defaultTracked = true },
    { key = 'adrenaline_rush', name = 'Adrenaline Rush', ids = { 13750 },                         buffIds = { 13750 },                   icon = 136206, defaultTracked = true },
    { key = 'evasion',         name = 'Evasion',         ids = { 5277 },                          buffIds = { 5277 },                    icon = 136205, defaultTracked = true },
    { key = 'sprint',          name = 'Sprint',          ids = { 11305, 8696, 2983 },             buffIds = { 11305, 8696, 2983 },       icon = 132307, defaultTracked = true },
    { key = 'cold_blood',      name = 'Cold Blood',      ids = { 14177 },                         buffIds = { 14177 },                   icon = 135988, defaultTracked = false },
    { key = 'ghostly_strike',  name = 'Ghostly Strike',  ids = { 14278 },                         buffIds = { 14278 },                   icon = 136136, defaultTracked = false },
    { key = 'vanish',          name = 'Vanish',          ids = { 1857, 1856 },                    buffIds = { 11327, 1857, 1856 },       icon = 132331, defaultTracked = false },
    { key = 'preparation',     name = 'Preparation',     ids = { 14185 },                         buffIds = nil,                         icon = 136121, defaultTracked = false },
    { key = 'premeditation',   name = 'Premeditation',   ids = { 14183 },                         buffIds = nil,                         icon = 136183, defaultTracked = false },
    { key = 'kick',            name = 'Kick',            ids = { 1769, 1768, 1767, 1766 },        buffIds = nil,                         icon = 132219, defaultTracked = false },
    { key = 'gouge',           name = 'Gouge',           ids = { 11286, 11285, 8629, 1777, 1776 },buffIds = nil,                         icon = 132155, defaultTracked = false },
    { key = 'kidney_shot',     name = 'Kidney Shot',     ids = { 8643, 408 },                     buffIds = nil,                         icon = 132298, defaultTracked = false },
    { key = 'blind',           name = 'Blind',           ids = { 2094 },                          buffIds = nil,                         icon = 136175, defaultTracked = false },
    { key = 'feint',           name = 'Feint',           ids = { 25302, 11303, 8637, 6768, 1966 },buffIds = nil,                         icon = 132294, defaultTracked = false },
    { key = 'distract',        name = 'Distract',        ids = { 1725 },                          buffIds = nil,                         icon = 132289, defaultTracked = false },
    { key = 'stealth',         name = 'Stealth',         ids = { 1787, 1786, 1785, 1784 },        buffIds = { 1787, 1786, 1785, 1784 },  icon = 132320, defaultTracked = false },
}

local DEFAULTS = {
    enabled = true,
    style = 'bar',             -- 'bar' | 'icon'
    grow = 'down',             -- 'down' | 'up' | 'right' | 'left'
    showReadyInCombat = false,
    showUnlearned = false,
    barWidth = 170,
    barHeight = 20,
    iconSize = 38,
    spacing = 4,
    scale = 1,
    x = 235,
    y = -115,
    showIcon = true,
    barTextMode = 'both',      -- 'both' | 'time' | 'name' | 'none'
    iconShape = 'square',      -- 'square' | 'round'
    clockTimer = true,
    iconTimerText = true,
    iconTimerPosition = 'center', -- 'center' | 'below'
    iconFontSize = 13,
    border = true,
    buffColor = { .95, .74, .22 },
    cooldownColor = { .24, .68, .86 },
    readyColor = { .22, .56, .36 },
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

local function isInCombat()
    if InCombatLockdown and InCombatLockdown() then return true end
    local ok, combat = pcall(UnitAffectingCombat, 'player')
    if ok and readableBool(combat) == true then return true end
    return false
end

local function isPlayerAlive()
    local ok, dead = pcall(UnitIsDeadOrGhost, 'player')
    if ok and readableBool(dead) == true then return false end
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

-- Build the unified ability catalog: curated presets + discovered spellbook cooldowns + custom spells.
function T.ScanCatalog()
    if not cfg then return catalog end
    cfg.tracked = cfg.tracked or {}
    cfg.customSpells = cfg.customSpells or {}

    local list = {}
    local byKey = {}
    local bySpellID = {}
    local byLowerName = {}
    local knownSet = {}

    -- 1. Seed curated presets.
    for index, preset in ipairs(PRESETS) do
        local entry = {
            key = preset.key,
            name = preset.name,
            ids = {},
            buffIds = preset.buffIds and { unpack(preset.buffIds) } or nil,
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
        -- Resolve localized name, icon, and highest known rank.
        for _, id in ipairs(preset.ids) do
            if isSpellKnown(id) then
                entry.known = true
                entry.activeSpellID = id
                knownSet[id] = true
                break
            end
        end
        local locName, locIcon = getSpellInfoSafe(entry.activeSpellID)
        if locName then entry.name = locName end
        if locIcon then entry.icon = locIcon end
        byLowerName[string.lower(entry.name)] = entry
        byLowerName[string.lower(preset.name)] = entry

        if cfg.tracked[entry.key] == nil then
            cfg.tracked[entry.key] = entry.defaultTracked
        end

        list[#list + 1] = entry
        byKey[entry.key] = entry
    end

    -- 2. Scan live WoW Forever player spellbook for any additional Rogue or racial cooldown abilities.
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
                                    if resolvedName then existing.name = resolvedName end
                                    if resolvedIcon then existing.icon = resolvedIcon end
                                    knownSet[spellID] = true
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
                                    -- Include any discovered non-passive spell with a real cooldown (> 1.5s GCD).
                                    if baseCd > 1500 and resolvedName then
                                        local key = 'spell_' .. tostring(spellID)
                                        if not byKey[key] then
                                            local entry = {
                                                key = key,
                                                name = resolvedName,
                                                ids = { spellID },
                                                buffIds = { spellID },
                                                icon = resolvedIcon,
                                                known = true,
                                                activeSpellID = spellID,
                                                source = 'spellbook',
                                                order = 500 + #list,
                                                baseCooldown = baseCd / 1000,
                                            }
                                            if cfg.tracked[key] == nil then
                                                cfg.tracked[key] = false
                                            end
                                            list[#list + 1] = entry
                                            byKey[key] = entry
                                            bySpellID[spellID] = entry
                                            if lowerName then byLowerName[lowerName] = entry end
                                            knownSet[spellID] = true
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
                local entry = {
                    key = key,
                    name = locName or custom.name or ('Spell ' .. tostring(spellID)),
                    ids = { spellID },
                    buffIds = { spellID },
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
                if entry.known then knownSet[spellID] = true end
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
    knownSpellIDSet = knownSet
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
    T.Refresh()
end

function T.SetAllTracked(enabled, includeUnlearned)
    if not cfg then return end
    cfg.tracked = cfg.tracked or {}
    for _, entry in ipairs(T.GetCatalog()) do
        if includeUnlearned or entry.known then
            cfg.tracked[entry.key] = enabled == true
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
        -- Lookup by exact or case-insensitive name via C_Spell.GetSpellInfo or spellbook scan.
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
                if string.lower(entry.name or '') == lower then
                    cfg.tracked[entry.key] = true
                    T.Refresh()
                    return true, 'Enabled ' .. entry.name .. '.'
                end
            end
            return false, 'Could not find spell "' .. trimmed .. '". Try its numeric Spell ID.'
        end
    end

    -- If it already exists in catalog, just check it on.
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
    T.ScanCatalog()
    T.Refresh()
end

-- Secret-safe active self-buff query (priority 1).
local function extractBuffState(aura, now)
    local auraID = readableNumber(aura.auraInstanceID)
    local durObj
    if auraID and C_UnitAuras.GetAuraDuration then
        local okDur, d = pcall(C_UnitAuras.GetAuraDuration, 'player', auraID)
        if okDur and d ~= nil then durObj = d end
    end

    -- Prefer readable LuaDurationObject remaining/total.
    if durObj then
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
                return { kind = 'buff', remaining = rNum, total = tNum, durationObj = durObj }
            end
            return nil
        end
    end

    -- Fallback to readable AuraData timestamps.
    local exp = readableNumber(aura.expirationTime)
    local dur = readableNumber(aura.duration)
    if exp and dur and dur > 0 then
        local rem = exp - now
        if rem > 0.02 then
            return { kind = 'buff', remaining = rem, total = dur }
        end
        return nil
    end

    -- Secret buff duration: pass LuaDurationObject directly to WoW widgets.
    if durObj then
        return { kind = 'buff', remaining = nil, total = nil, durationObj = durObj, secret = true }
    end

    -- Aura exists without duration (e.g., Stealth / Cold Blood until consumed).
    return { kind = 'buff', remaining = nil, total = nil, timeless = true }
end

local function readActiveBuff(entry, now)
    if not C_UnitAuras then return nil end
    local ids = entry.buffIds
    if not ids then return nil end
    if C_UnitAuras.GetPlayerAuraBySpellID then
        for _, id in ipairs(ids) do
            local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
            if ok and type(aura) == 'table' then
                return extractBuffState(aura, now)
            end
        end
    end
    if entry.name and C_UnitAuras.GetAuraDataBySpellName then
        local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, 'player', entry.name, 'HELPFUL')
        if ok and type(aura) == 'table' then
            return extractBuffState(aura, now)
        end
    end
    return nil
end

-- Secret-safe cooldown query (priority 2).
local function readCooldown(entry, now)
    local spellID = entry.activeSpellID or (entry.ids and entry.ids[1])
    if not spellID or not C_Spell or not C_Spell.GetSpellCooldown then return nil end

    local okInfo, info = pcall(C_Spell.GetSpellCooldown, spellID)
    if not okInfo or type(info) ~= 'table' then return nil end

    -- Non-secret Forever guards: ignore GCD and inactive cooldowns.
    local onGCD = readableBool(info.isOnGCD)
    if onGCD == true then return nil end
    local isActive = readableBool(info.isActive)
    if isActive == false then return nil end

    local durObj
    if C_Spell.GetSpellCooldownDuration then
        local okDur, d = pcall(C_Spell.GetSpellCooldownDuration, spellID, true)
        if okDur and d ~= nil then durObj = d end
    end

    -- 1. Prefer readable LuaDurationObject (exact haste/CDR real-time timing).
    if durObj then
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
        if rNum and tNum and tNum > 1.51 then
            if rNum > 0.02 then
                return { kind = 'cooldown', remaining = rNum, total = tNum, durationObj = durObj }
            end
            return nil
        elseif rNum and tNum and tNum <= 1.51 then
            return nil
        end
    end

    -- 2. Fallback to readable SpellCooldownInfo timestamps (applying modRate).
    local startTime = readableNumber(info.startTime)
    local duration = readableNumber(info.duration)
    if startTime and duration then
        if startTime <= 0 or duration <= 1.51 then return nil end
        local modRate = readableNumber(info.modRate)
        local rem, tot
        if modRate and modRate > 0 then
            rem = (startTime + duration - now) / modRate
            tot = duration / modRate
        else
            rem = startTime + duration - now
            tot = duration
        end
        if rem > 0.02 and tot > 0 then
            return { kind = 'cooldown', remaining = rem, total = tot }
        end
        return nil
    end

    -- 3. Secret combat cooldown: hand LuaDurationObject to native widgets.
    if isActive == true and durObj then
        return { kind = 'cooldown', remaining = nil, total = nil, durationObj = durObj, secret = true }
    end

    return nil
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

    -- Allow dragging the whole group from any visible timer row while in Preview mode.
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
    if stateKind == 'buff' then
        return cfg.buffColor or { .95, .74, .22 }
    elseif stateKind == 'ready' then
        return cfg.readyColor or { .22, .56, .36 }
    end
    return cfg.cooldownColor or { .24, .68, .86 }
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
        if st.kind == 'cooldown' then
            slot.barIcon:SetDesaturated(false)
            slot.barIcon:SetVertexColor(.85, .88, .95)
        elseif st.kind == 'ready' then
            slot.barIcon:SetDesaturated(false)
            slot.barIcon:SetVertexColor(1, 1, 1)
        else
            slot.barIcon:SetDesaturated(false)
            slot.barIcon:SetVertexColor(1, .97, .85)
        end

        slot.bar:SetStatusBarColor(r, g, b, 1)
        if st.secret and st.durationObj then
            local sig = tostring(entry.key) .. ':' .. tostring(st.kind) .. ':' .. tostring(cooldownEpoch)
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
            if st.kind == 'ready' or st.timeless then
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

        -- Highlight border subtly when buff is active.
        if cfg.border ~= false and PIX and PIX.AlignBorder then
            local edgeColor = st.kind == 'buff' and col or (cfg.borderColor or { .43, .52, .63 })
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
            if st.kind == 'ready' then
                tStr = 'Ready'
            elseif st.timeless then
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
                if PIX and PIX.TimerLabel and tStr ~= '' and tStr ~= 'Ready' and tStr ~= 'Active' then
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
        if st.kind == 'cooldown' then
            slot.iconTex:SetDesaturated(true)
            slot.iconTex:SetVertexColor(.72, .75, .82)
        else
            slot.iconTex:SetDesaturated(false)
            slot.iconTex:SetVertexColor(1, 1, 1)
        end

        -- Border tint differentiates active buff (gold) vs cooldown/ready.
        if cfg.border ~= false and (cfg.iconShape or 'square') ~= 'round' and PIX and PIX.AlignBorder then
            local edgeColor = st.kind == 'buff' and col or (cfg.borderColor or { .43, .52, .63 })
            if slot.lastEdgeState ~= st.kind then
                PIX.AlignBorder(slot.iconRingEdges, slot.iconHolder, slot.iconHolder:GetWidth(), slot.iconHolder:GetHeight(), edgeColor)
                slot.lastEdgeState = st.kind
            end
        end

        local wantSwipe = cfg.clockTimer ~= false and (st.kind == 'buff' or st.kind == 'cooldown') and not st.timeless
        local hideNumbers = cfg.iconTimerText == false or (not st.secret)
        if slot.swipe.SetHideCountdownNumbers then
            pcall(slot.swipe.SetHideCountdownNumbers, slot.swipe, hideNumbers)
        end

        if wantSwipe and st.secret and st.durationObj and slot.swipe.SetCooldownFromDurationObject then
            local sig = tostring(entry.key) .. ':' .. tostring(st.kind) .. ':' .. tostring(cooldownEpoch)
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
    -- If nothing is checked yet, display 3 sample Rogue abilities so Move/Preview always shows something.
    if #items == 0 then
        for i = 1, math.min(3, #catalog) do
            items[#items + 1] = catalog[i]
        end
    end
    local result = {}
    for i, entry in ipairs(items) do
        local mod = (i - 1) % 3
        if mod == 0 then
            local dur = 15
            local rem = dur - ((elapsed + (i - 1) * 2.1) % dur)
            result[#result + 1] = { entry = entry, state = { kind = 'buff', remaining = rem, total = dur } }
        elseif mod == 1 then
            local dur = 90
            local rem = dur - ((elapsed + 14 + (i - 1) * 5.3) % dur)
            result[#result + 1] = { entry = entry, state = { kind = 'cooldown', remaining = rem, total = dur } }
        else
            if cfg.showReadyInCombat then
                result[#result + 1] = { entry = entry, state = { kind = 'ready' } }
            else
                local dur = 45
                local rem = dur - ((elapsed + 7 + (i - 1) * 3.7) % dur)
                result[#result + 1] = { entry = entry, state = { kind = 'cooldown', remaining = rem, total = dur } }
            end
        end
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

    -- Anchor groupFrame to slot 1's dimensions so growing/shrinking the active
    -- list never shifts the anchor bar or icon on screen.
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
        local inCombat = isInCombat() and isPlayerAlive()
        local showReady = cfg.showReadyInCombat == true and inCombat
        for _, entry in ipairs(T.GetCatalog()) do
            if cfg.tracked and cfg.tracked[entry.key] and (entry.known or entry.source == 'custom') then
                local st = readActiveBuff(entry, now)
                if not st then
                    st = readCooldown(entry, now)
                end
                if not st and showReady then
                    st = { kind = 'ready' }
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
        setOnUpdate(false)
        return
    end

    groupFrame:Show()
    updateGroupBounds()

    local needsTicker = previewMode == true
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
        local kind = items[i].state.kind
        if kind == 'buff' or kind == 'cooldown' then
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
    print(string.format('|cff57dec5RogueSuiteLite|r Ability Timers: enabled=%s style=%s grow=%s readyInCombat=%s catalog=%d (known=%d, checked=%d, visible=%d)',
        tostring(cfg.enabled), tostring(cfg.style), tostring(cfg.grow), tostring(cfg.showReadyInCombat),
        total, known, checked, #activeEntries))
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

    eventFrame = CreateFrame('Frame')
    eventFrame:RegisterEvent('PLAYER_ENTERING_WORLD')
    eventFrame:RegisterEvent('SPELLS_CHANGED')
    eventFrame:RegisterEvent('PLAYER_TALENT_UPDATE')
    eventFrame:RegisterEvent('SPELL_UPDATE_COOLDOWN')
    eventFrame:RegisterEvent('PLAYER_REGEN_DISABLED')
    eventFrame:RegisterEvent('PLAYER_REGEN_ENABLED')
    eventFrame:RegisterUnitEvent('UNIT_AURA', 'player')
    eventFrame:RegisterUnitEvent('UNIT_SPELLCAST_SUCCEEDED', 'player')
    eventFrame:SetScript('OnEvent', function(_, event, arg1)
        if event == 'SPELLS_CHANGED' or event == 'PLAYER_TALENT_UPDATE' or event == 'PLAYER_ENTERING_WORLD' then
            T.ScanCatalog()
            cooldownEpoch = cooldownEpoch + 1
            T.Refresh()
        elseif event == 'SPELL_UPDATE_COOLDOWN' then
            if arg1 == nil or not accessible(arg1) or knownSpellIDSet[arg1] then
                cooldownEpoch = cooldownEpoch + 1
                T.Refresh()
            end
        elseif event == 'UNIT_AURA' or event == 'UNIT_SPELLCAST_SUCCEEDED' or event == 'PLAYER_REGEN_DISABLED' or event == 'PLAYER_REGEN_ENABLED' then
            cooldownEpoch = cooldownEpoch + 1
            T.Refresh()
        end
    end)

    T.Layout()
end
