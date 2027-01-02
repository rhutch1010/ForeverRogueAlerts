local _, class = UnitClass("player")
SLASH_FOREVERROGUEALERTS1 = "/fra"
SLASH_FOREVERROGUEALERTS2 = "/rogueminisuite"
SLASH_FOREVERROGUEALERTS3 = "/roguesuite"
if class ~= "ROGUE" then
    SlashCmdList.FOREVERROGUEALERTS = function()
        print("|cff57dec5RogueSuiteLite|r Log in on a Rogue to use this addon.")
    end
    return
end

local spells = {
    { key = "riposte", ids = { 14251 }, style = "icon", color = { 1, .56, .18 }, y = -118 },
    { key = "shank", ids = { 1329549, 1329283 }, style = "bar", color = { .34, .87, .66 }, y = -160 },
}
local slice = {
    key = "snd", ids = { 6774, 5171 }, style = "icon", color = { .98, .80, .30 }, y = -201,
}
local alerts = { spells[1], spells[2], slice }
local alertByKey = { riposte = spells[1], shank = spells[2], snd = slice }
local styles = { icon = { 44, 44 }, bar = { 142, 22 }, text = { 142, 26 } }
local db, preview, settingsWindow
local previewKeys = {riposte=false, shank=false, snd=false}
local arcPreview = false
local RefreshSettingsWindow
-- Motion is separate from the 100 ms ability/state scan. These are deliberately
-- local to the three original trackers; no parallel prediction of secret values.
local PIX = _G.RMSPixelRender
local shankMotion = {}
local sliceMotion = {}
local shankCooldownEpoch = 0
local function isShankSpellID(spellID)
    if not spellID or (issecretvalue and issecretvalue(spellID)) then return false end
    if spells[2].id and spellID == spells[2].id then return true end
    for _, id in ipairs(spells[2].ids) do
        if spellID == id then return true end
    end
    return false
end
local function readableNumber(v)
    return type(v) == "number" and (not issecretvalue or not issecretvalue(v))
end
local function resetMotion(m)
    m.start, m.length, m.modRate, m.endAt, m.lastDuration, m.lastEpoch, m.durationObj = nil, nil, nil, nil, nil, nil, nil
    m.lastSwipeDuration, m.lastSwipeEpoch = nil, nil
end
local function drawProgress(frame, remaining, total)
    if not readableNumber(remaining) or not readableNumber(total) or total <= 0 then return end
    local bar=frame.cooldownBar
    local value=math.max(0, math.min(1, remaining / total))
    if PIX and PIX.DrawFraction then
        local c=frame.motionFillColor or {1,1,1,1}
        PIX.DrawFraction(bar,value,c,frame.motionEdgeEnabled)
    else
        bar:SetValue(value)
    end
end
local font = "GameFontNormalSmall"
local fillTexture = "Interface\\Buttons\\WHITE8X8"

local function Message(message)
    print("|cff57dec5RogueSuiteLite|r " .. message)
end

local barBackground = { .04, .05, .07, .92 }
local barFill = { .19, .30, .28, 1 }
local sliceFill = { .65, .42, .12, 1 }

local function GetBarColor(spell, layer)
    return db[spell.key][layer] or
        (layer == "backgroundColor" and barBackground or spell == slice and sliceFill or barFill)
end

local function ApplyBarColors(spell)
    local frame = spell.frame
    local background = GetBarColor(spell, "backgroundColor")
    local fill = GetBarColor(spell, "fillColor")
    frame.background:SetColorTexture(unpack(db[spell.key].style == "bar" and background or barBackground))
    frame.readyBackground:SetColorTexture(unpack(background))
    frame.readyFill:SetColorTexture(unpack(fill))
    frame.cooldownBar:SetStatusBarColor(unpack(fill))
end

local function StableBarText(label,value)
 if not label then return end
 if PIX and PIX.TimerLabel then PIX.TimerLabel(label,value) else label:SetText(value) end
end

local function SecretBarTimeText(label, durationObj)
 if not label or not durationObj or not durationObj.GetRemainingDuration then return false end
 local okRem, rem = pcall(durationObj.GetRemainingDuration, durationObj)
 if not okRem or rem == nil then return false end
 if label.rmsTimerCells then label.rmsTimerCells:Hide() end
 if label.rmsDecimalParts then
  for _, piece in ipairs(label.rmsDecimalParts) do piece:Hide() end
 end
 label:Show()
 local okFmt = pcall(label.SetFormattedText, label, "%.1f", rem)
 return okFmt == true
end

local function Place(spell)
    local frame, settings = spell.frame, db[spell.key]
    local size = styles[settings.style]
    local isBar = settings.style == "bar"
    local vertical = isBar and settings.vertical
    local textMode = settings.barTextMode or (settings.showBarText == false and "none" or "name")
    local showText = textMode ~= "none"
    local width, height = size[1], size[2]
    if isBar then
        width=math.max(40,math.min(500,settings.barLength or 142))
        height=math.max(6,math.min(80,settings.barHeight or 22))
    end
    local iconSize = settings.iconSize or math.max(8, size[2] - 4)
    local showBarIcon = isBar and settings.showIcon ~= false
    if vertical then width, height = height, width end
    -- Reserve a stable bar geometry: hiding the icon never moves the timer bar.
    -- The icon uses free space outside the bar frame, so the countdown stays anchored.
    frame:SetSize(width, height)
    frame:SetScale(settings.scale)
    frame:ClearAllPoints()
    local px,py=settings.x,settings.y
    if PIX and PIX.SnapCentered then
        px,py=PIX.SnapCentered(px,py,width,height,settings.scale)
    end
    frame:SetPoint("CENTER", UIParent, "CENTER",
        px / settings.scale, py / settings.scale)
    frame.icon:SetShown(settings.style == "icon")
    frame.readyLabel:SetShown(settings.style == "text" or (isBar and showText))
    if isBar and showText then
        frame.waitLabel:Show()
    elseif PIX and PIX.HideTimerLabel then
        PIX.HideTimerLabel(frame.waitLabel)
    else
        frame.waitLabel:Hide()
    end
    local tc=settings.textColor or {.85,.88,.90}
    frame.waitLabel:SetTextColor(tc[1],tc[2],tc[3],1)
    frame.readyLabel:SetTextColor(tc[1],tc[2],tc[3],1)
    frame.readyBorder:SetShown(settings.style == "text")
    frame.readyPanel:SetShown(settings.style == "text")
    frame.readyBackground:SetShown(isBar)
    frame.readyFill:SetShown(isBar)

    local atEnd = settings.iconSide == "right"
    local side = vertical and (atEnd and "TOP" or "BOTTOM") or (atEnd and "RIGHT" or "LEFT")
    local left, right, top, bottom = 0, 0, 0, 0
    for _, icon in ipairs({ frame.barIcon, frame.readyBarIcon }) do
        icon:ClearAllPoints()
        if side=='LEFT' then icon:SetPoint('RIGHT',frame,'LEFT',-3,0)
        elseif side=='RIGHT' then icon:SetPoint('LEFT',frame,'RIGHT',3,0)
        elseif side=='TOP' then icon:SetPoint('BOTTOM',frame,'TOP',0,3)
        else icon:SetPoint('TOP',frame,'BOTTOM',0,-3) end
        icon:SetSize(iconSize, iconSize)
    end
    -- One parent-owned icon for bar mode; the old ready-owned duplicate
    -- disappeared whenever ready alpha changed during preview.
    frame.readyBarIcon:Hide()
    frame.barIcon:SetShown(showBarIcon)
    if frame.barIconBorderEdges then
        local showIconBorder=isBar and showBarIcon and settings.barBorder~=false
        if showIconBorder and PIX and PIX.AlignBorder then
            PIX.AlignBorder(frame.barIconBorderEdges,frame.barIcon,frame.barIcon:GetWidth(),frame.barIcon:GetHeight(),(settings.barBorderColor or {.43,.52,.63}))
        end
        for _,edge in ipairs(frame.barIconBorderEdges) do edge:SetShown(showIconBorder) end
    end
    local bar = frame.cooldownBar
    if PIX and PIX.ReleaseFraction and not isBar then PIX.ReleaseFraction(bar) end
    bar:ClearAllPoints()
    -- Physical-pixel inset matches the Energy Bar when the border is enabled.
    local barInset=(isBar and settings.barBorder~=false and PIX and PIX.Pixel and PIX.Pixel(frame)) or 2
    bar:SetPoint("TOPLEFT", frame, "TOPLEFT", left + barInset, -top - barInset)
    bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -right - barInset, bottom + barInset)
    if frame.rmsBorderEdges then
        local enabled=isBar and settings.barBorder~=false
        if enabled and PIX and PIX.AlignBorder then
            PIX.AlignBorder(frame.rmsBorderEdges,frame,width,height,(settings.barBorderColor or {.43,.52,.63}))
        end
        for _,edge in ipairs(frame.rmsBorderEdges) do edge:SetShown(enabled) end
    end
    bar:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
    bar:SetReverseFill((vertical == true) ~= (settings.invertFill == true))

    local textPos=settings.barTextPosition or 'center'
    local point=textPos=='left' and 'LEFT' or textPos=='right' and 'RIGHT' or 'CENTER'
    local edgePixel=(PIX and PIX.Pixel and PIX.Pixel(bar)) or 1
    local margin=textPos=='left' and edgePixel or textPos=='right' and -edgePixel or 0
    frame.readyLabel:ClearAllPoints()
    frame.readyLabel:SetPoint(point,bar,point,margin,0)
    frame.readyLabel:SetJustifyH(point)
    frame.readyLabel:SetFontObject(vertical and "GameFontNormalSmall" or "GameFontNormal")
    local shortNames = { riposte = "Rip", shank = "Shk", snd = "SnD" }
    local name = spell.name or spell.key
    spell.barName = vertical and shortNames[spell.key] or name
    frame.readyLabel:SetText(textMode == "time" and "" or (vertical and spell.barName or name .. " ready"))
    frame.waitLabel:ClearAllPoints()
    frame.waitLabel:SetPoint(point,bar,point,margin,0)
    frame.waitLabel:SetJustifyH(point)
    frame.readyBarIcon:Hide()
    frame.background:SetShown(isBar or settings.style == "text")
    frame.icon:SetTexCoord(.08,.92,.08,.92)
    frame.dimIcon:SetTexCoord(.08,.92,.08,.92)
    -- Toggle masking rather than hiding the mask texture (hidden masks may still clip).
    local round = settings.style == 'icon' and settings.iconShape == 'round'
    if frame.roundMask and round ~= frame.roundMaskApplied then
        if round then
            frame.icon:AddMaskTexture(frame.roundMask)
            frame.dimIcon:AddMaskTexture(frame.roundMask)
        else
            frame.icon:RemoveMaskTexture(frame.roundMask)
            frame.dimIcon:RemoveMaskTexture(frame.roundMask)
        end
        frame.roundMaskApplied=round
    end
    ApplyBarColors(spell)
    frame.motionFillColor=GetBarColor(spell,'fillColor')
    frame.motionEdgeEnabled=settings.motionEdge==true
    frame.swipe:SetDrawSwipe(settings.style == 'icon' and settings.clockTimer ~= false)
    if frame.swipe.SetReverse then frame.swipe:SetReverse(true) end
    if frame.swipe.SetSwipeColor then frame.swipe:SetSwipeColor(0,0,0,.68) end
    if frame.swipe.SetSwipeTexture then
        frame.swipe:SetSwipeTexture(round and 'Interface\\AddOns\\ForeverRogueAlerts\\Art\\RMSRoundMask' or 'Interface\\Cooldown\\star4')
    end
    frame.swipe:SetHideCountdownNumbers(settings.style ~= 'icon' or settings.iconTimerText == false or settings.iconTimerPosition == 'below')
    if frame.roundRing then frame.roundRing:SetShown(round) end
    -- Square icons use the same thin, non-interactive chrome as circular icons.
    -- Align the four strokes to physical pixels instead of stretching a tooltip border.
    if frame.squareEdges then
        local showSquare=settings.style=='icon' and not round
        if showSquare and PIX and PIX.AlignBorder then
            PIX.AlignBorder(frame.squareEdges,frame,frame:GetWidth(),frame:GetHeight(),{.70,.77,.83})
        end
        for _,stroke in ipairs(frame.squareEdges) do stroke:SetShown(showSquare) end
    end
    frame.iconOutlineAligned=false
    if frame.iconOutline and settings.style~='icon' then
        frame.iconOutline:Hide()
    end
    local fontSize=math.max(8,math.min(24,settings.iconFontSize or 14))
    frame.iconTimerLabel:SetFont(STANDARD_TEXT_FONT or 'Fonts\\FRIZQT__.TTF',fontSize,'OUTLINE')
    frame.iconTimerLabel:ClearAllPoints()
    -- The label stays horizontally centered on the icon frame, not on the
    -- character width or the separate cooldown overlay. Give text a little air
    -- under the outline instead of sitting directly against it.
    frame.iconTimerLabel:SetJustifyH('CENTER')
    frame.iconTimerLabel:SetPoint(settings.iconTimerPosition=='below' and 'TOP' or 'CENTER',frame,
        settings.iconTimerPosition=='below' and 'BOTTOM' or 'CENTER',0,settings.iconTimerPosition=='below' and -2 or 0)
    frame.iconTimerLabel:SetTextColor(tc[1],tc[2],tc[3],1)
    frame.iconTimerLabel:SetShown(false)
    if PIX and PIX.HideTimerLabel then PIX.HideTimerLabel(frame.iconTimerLabel) end
    if spell == slice then
        frame.dimIcon:SetShown(settings.style == "icon")
        frame.swipe:SetDrawSwipe(settings.style == "icon" and settings.clockTimer ~= false)
        frame.swipe:Clear()
        frame.swipe:ClearAllPoints()
        if settings.style == "icon" then
            frame.swipe:SetAllPoints(frame)
        elseif vertical then
            frame.swipe:SetPoint("TOP", bar, "TOP", 0, -4)
            frame.swipe:SetSize(18, 22)
        else
            frame.swipe:SetPoint("RIGHT", bar, "RIGHT", -5, 0)
            frame.swipe:SetSize(32, 22)
        end
        -- In bar mode the addon draws its own centered time; Blizzard's swipe
        -- countdown must never overlay it at a different position.
        frame.swipe:SetHideCountdownNumbers(settings.style ~= 'icon' or settings.iconTimerText == false or settings.iconTimerPosition == 'below')
        frame.swipe:SetDrawSwipe(settings.style == 'icon' and settings.clockTimer ~= false)
        if frame.swipe.SetReverse then frame.swipe:SetReverse(true) end
    end
end

local function CreateAlert(spell)
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if preview or previewKeys[spell.key] then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local parentX, parentY = UIParent:GetCenter()
        local ratio = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local settings = db[spell.key]
        settings.x, settings.y = x * ratio - parentX, y * ratio - parentY
        Place(spell)
        if _G.RogueMiniSuiteCore and _G.RogueMiniSuiteCore.Refresh then
            _G.RogueMiniSuiteCore.Refresh()
        end
    end)

    local background = frame:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.04, .05, .07, .92)
    frame.background = background

    local dimIcon = frame:CreateTexture(nil, "ARTWORK")
    dimIcon:SetAllPoints()
    dimIcon:SetTexCoord(.08, .92, .08, .92)
    dimIcon:SetVertexColor(1, 1, 1)
    dimIcon:Hide()
    frame.dimIcon = dimIcon

    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetPoint("TOPLEFT", 2, -2)
    bar:SetPoint("BOTTOMRIGHT", -2, 2)
    bar:SetStatusBarTexture(fillTexture)
    bar:SetMinMaxValues(0, 1)
    bar:SetStatusBarColor(.19, .30, .28)
    frame.cooldownBar = bar
    -- Use a higher-level overlay so border lines remain visible above the fill.
    local chrome=CreateFrame('Frame',nil,frame)
    chrome:SetAllPoints(frame)
    chrome:SetFrameLevel(bar:GetFrameLevel()+6)
    chrome:EnableMouse(false)
    frame.rmsBorderEdges={}
    for i=1,4 do
        frame.rmsBorderEdges[i]=chrome:CreateTexture(nil,'OVERLAY')
        frame.rmsBorderEdges[i]:Hide()
    end
    frame.barIconBorderEdges={}
    for i=1,4 do
        frame.barIconBorderEdges[i]=chrome:CreateTexture(nil,'OVERLAY')
        frame.barIconBorderEdges[i]:Hide()
    end

    local swipe = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    swipe:SetAllPoints()
    swipe:SetDrawEdge(false)
    if swipe.SetReverse then swipe:SetReverse(true) end
    frame.swipe = swipe

    local ready = CreateFrame("Frame", nil, frame)
    ready:SetAllPoints()
    ready:SetFrameLevel(math.max(bar:GetFrameLevel(), swipe:GetFrameLevel()) + 1)
    frame.ready = ready

    local border = ready:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    border:SetColorTexture(unpack(spell.color))
    frame.readyBorder = border

    local panel = ready:CreateTexture(nil, "BORDER")
    panel:SetPoint("TOPLEFT", 2, -2)
    panel:SetPoint("BOTTOMRIGHT", -2, 2)
    panel:SetColorTexture(.06, .08, .10, 1)
    frame.readyPanel = panel
    frame.readyBackground = ready:CreateTexture(nil, "BACKGROUND")
    frame.readyBackground:SetAllPoints()
    frame.readyFill = ready:CreateTexture(nil, "BORDER")
    frame.readyFill:SetAllPoints(bar)

    local icon = ready:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(panel)
    icon:SetTexCoord(.08, .92, .08, .92)
    frame.icon = icon
    -- Some Forever builds may expose masking differently: square fallback is safe.
    if frame.CreateMaskTexture and icon.AddMaskTexture and icon.RemoveMaskTexture then
        local roundMask = frame:CreateMaskTexture(nil,'ARTWORK')
        roundMask:SetTexture('Interface\\AddOns\\ForeverRogueAlerts\\Art\\RMSRoundMask')
        roundMask:SetAllPoints(icon)
        frame.roundMask=roundMask
        frame.roundMaskApplied=false
    end
    local timerOverlay=CreateFrame('Frame',nil,frame)
    timerOverlay:SetAllPoints(frame)
    timerOverlay:SetFrameLevel(math.max(ready:GetFrameLevel(),swipe:GetFrameLevel())+3)
    timerOverlay:EnableMouse(false)
    local iconOutline=CreateFrame('Frame',nil,frame)
    iconOutline:SetAllPoints(frame)
    iconOutline:SetFrameLevel(timerOverlay:GetFrameLevel())
    iconOutline:EnableMouse(false)
    iconOutline:Hide()
    frame.iconOutline=iconOutline
    local ring=iconOutline:CreateTexture(nil,'OVERLAY')
    ring:SetTexture('Interface\\AddOns\\ForeverRogueAlerts\\Art\\RMSRoundRing')
    ring:SetAllPoints(frame)
    frame.roundRing=ring
    frame.squareEdges={}
    for i=1,4 do
        local stroke=iconOutline:CreateTexture(nil,'OVERLAY')
        stroke:SetTexture(fillTexture)
        stroke:SetVertexColor(.70,.77,.83,1)
        stroke:Hide()
        frame.squareEdges[i]=stroke
    end
    local iconTimer=timerOverlay:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
    iconTimer:SetPoint('CENTER',frame,'CENTER')
    frame.iconTimerLabel=iconTimer
    frame.iconTimerOverlay=timerOverlay

    frame.barIcon = frame:CreateTexture(nil, "ARTWORK")
    frame.readyBarIcon = ready:CreateTexture(nil, "ARTWORK")
    frame.barIcon:SetTexCoord(.08, .92, .08, .92)
    frame.readyBarIcon:SetTexCoord(.08, .92, .08, .92)

    local readyLabel = ready:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    readyLabel:SetPoint("CENTER")
    readyLabel:SetTextColor(unpack(spell.color))
    frame.readyLabel = readyLabel

    local waitLabel = bar:CreateFontString(nil, "OVERLAY", font)
    waitLabel:SetPoint("CENTER")
    waitLabel:SetTextColor(.85, .88, .9)
    frame.waitLabel = waitLabel
    if spell == slice then
        dimIcon:SetVertexColor(1, 1, 1)
        bar:SetStatusBarColor(.65, .42, .12)
        waitLabel:ClearAllPoints()
        waitLabel:SetPoint("LEFT", bar, "LEFT", 6, 0)
        swipe:SetReverse(true)
        swipe:SetDrawBling(false)
        swipe:SetHideCountdownNumbers(true)
        swipe:SetCountdownFont("GameFontHighlightSmall")
        if swipe.SetMinimumCountdownDuration then
            swipe:SetMinimumCountdownDuration(0)
        end
        if swipe.SetCountdownFormatter and C_StringUtil and C_StringUtil.CreateNumericRuleFormatter
            and Enum.NumericRuleFormatRounding then
            -- Countdown formatting is cosmetic and must not block addon startup.
            pcall(function()
                local formatter = C_StringUtil.CreateNumericRuleFormatter()
                formatter:AddBreakpoint({
                    threshold = 0, step = 1, rounding = Enum.NumericRuleFormatRounding.Down, format = "%.0f",
                })
                swipe:SetCountdownFormatter(formatter)
            end)
        end
        local estimate = swipe:CreateFontString(nil, "OVERLAY", font)
        estimate:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -2)
        estimate:SetText("~")
        estimate:Hide()
        frame.estimate = estimate
    end
    frame:Hide()
    spell.frame = frame
end

local function RefreshSpellbook()
    for _, spell in ipairs(alerts) do
        spell.id = nil
        for _, id in ipairs(spell.ids) do
            if C_SpellBook.IsSpellKnown(id) then
                spell.id = id
                break
            end
        end
        local displayID = spell.id or spell.ids[1]
        spell.name = C_Spell.GetSpellName(displayID) or spell.key
        local texture = C_Spell.GetSpellTexture(displayID) or 134400
        spell.frame.icon:SetTexture(texture)
        spell.frame.dimIcon:SetTexture(texture)
        spell.frame.barIcon:SetTexture(texture)
        spell.frame.readyBarIcon:SetTexture(texture)
        Place(spell)
    end
end

-- Borders are separate overlay textures and do not inherit StatusBar
-- visibility. Keep them synchronized with an actually displayed bar.
-- This also prevents invisible ability bars leaving empty rectangles behind.
local function SyncAbilityBorder(spell, showBar)
    local frame=spell.frame
    local cfg=db[spell.key]
    local visible=showBar==true and cfg.style=='bar' and cfg.barBorder~=false
    if frame.rmsBorderEdges then
        for _,edge in ipairs(frame.rmsBorderEdges) do edge:SetShown(visible) end
    end
    local showIcon=visible and cfg.showIcon~=false and frame.barIcon:IsShown()
    if frame.barIconBorderEdges then
        for _,edge in ipairs(frame.barIconBorderEdges) do edge:SetShown(showIcon) end
    end
end

local function SyncIconOutline(spell, visible, useSecretAlpha, secretBool)
    local frame=spell.frame
    if not frame or not frame.iconOutline then return end
    local cfg=db[spell.key]
    if not visible or not cfg or cfg.style~='icon' then
        frame.iconOutline:Hide()
        return
    end
    local round=cfg.iconShape=='round'
    if frame.roundRing then frame.roundRing:SetShown(round) end
    if frame.squareEdges then
        local showSquare=not round
        if showSquare and not frame.iconOutlineAligned and frame:IsShown() and frame:GetLeft() and PIX and PIX.AlignBorder then
            PIX.AlignBorder(frame.squareEdges,frame,frame:GetWidth(),frame:GetHeight(),{.70,.77,.83})
            frame.iconOutlineAligned=true
        end
        for _,stroke in ipairs(frame.squareEdges) do stroke:SetShown(showSquare) end
    end
    frame.iconOutline:Show()
    if useSecretAlpha then
        frame.iconOutline:SetAlphaFromBoolean(secretBool, 1, 0)
    else
        frame.iconOutline:SetAlpha(1)
    end
end

local function UpdateAlert(spell, hasTarget, inCombat)
    local frame, id = spell.frame, spell.id
    local isShank = spell.key == "shank"
    if preview or previewKeys[spell.key] then
        frame:Show()
        frame.ready:SetAlpha(1)
        if db[spell.key].style == 'bar' then
            frame.cooldownBar:Show()
            frame.barIcon:SetShown(db[spell.key].showIcon ~= false)
            frame.ready:SetAlpha(0)
            local cycle=(GetTime()%12)/12
            frame.cooldownBar:SetMinMaxValues(0,1)
            drawProgress(frame,1-cycle,1)
            local mode=db[spell.key].barTextMode or (db[spell.key].showBarText==false and 'none' or 'time')
            StableBarText(frame.waitLabel,mode=='none' and '' or mode=='name' and (spell.name or spell.key) or string.format('%.1f',12*(1-cycle)))
        else
            frame.cooldownBar:Hide()
            frame.barIcon:Hide()
        end
        frame.dimIcon:Hide()
        frame.swipe:Clear()
        if db[spell.key].style == 'icon' then
            frame.ready:SetAlpha(0)
            frame.dimIcon:Show()
            local now=GetTime()
            frame.swipe:SetCooldown(now-(now%12),12)
        end
        SyncAbilityBorder(spell, db[spell.key].style=='bar')
        SyncIconOutline(spell, db[spell.key].style=='icon')
        frame:EnableMouse(true)
        return
    end

    frame:EnableMouse(false)
    local shouldShow = id and (hasTarget or (isShank and inCombat))
    if not shouldShow then
        if isShank then
            resetMotion(shankMotion)
            if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(frame.cooldownBar) end
        end
        SyncAbilityBorder(spell, false)
        SyncIconOutline(spell, false)
        frame:Hide()
        return
    end

    local usable = C_Spell.IsSpellUsable(id)
    local cooldown = C_Spell.GetSpellCooldown(id)
    local onGCD = cooldown and cooldown.isOnGCD ~= nil
        and not (issecretvalue and issecretvalue(cooldown.isOnGCD))
        and cooldown.isOnGCD == true
    local coolingDown = cooldown and ((cooldown.isActive and not onGCD) or not cooldown.isEnabled) or false
    local inRange = hasTarget and C_Spell.IsSpellInRange(id, "target") or nil
    local outOfRange = not (isShank and inCombat) and not issecretvalue(inRange) and inRange == false
    local style = db[spell.key].style
    local showCooldown = isShank and coolingDown and style ~= "text"
    local shankCombatReady = isShank and inCombat and not coolingDown
    frame:Show()

    local showBar = showCooldown and style == "bar"
    local showReadyBar = shankCombatReady and style == "bar"
    if isShank and not showBar then
        resetMotion(shankMotion)
        if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(frame.cooldownBar) end
    end
    local showSwipe = showCooldown and style == "icon"
    frame.background:SetAlpha((showCooldown or shankCombatReady) and 1 or 0)
    frame.cooldownBar:SetShown(showBar)
    frame.barIcon:SetShown((showBar or showReadyBar) and db[spell.key].showIcon ~= false)
    SyncAbilityBorder(spell, showBar or showReadyBar)
    frame.dimIcon:SetShown(showSwipe)
    local duration
    if showCooldown then
        local ok, dur = pcall(C_Spell.GetSpellCooldownDuration, id, true)
        duration = ok and dur or nil
        if not duration then
            local okFallback, durFallback = pcall(C_Spell.GetSpellCooldownDuration, id)
            duration = okFallback and durFallback or nil
        end
    end
    if showBar then
        local mode=db[spell.key].barTextMode or (db[spell.key].showBarText==false and "none" or "name")
        if mode=="none" then
            if PIX and PIX.HideTimerLabel then PIX.HideTimerLabel(frame.waitLabel) else frame.waitLabel:Hide() end
            spell.motionText=nil
        elseif mode=="name" then
            frame.waitLabel:Show()
            StableBarText(frame.waitLabel,spell.barName)
            spell.motionText=nil
        else
            frame.waitLabel:Show()
        end
        -- Prefer Blizzard's LuaDurationObject when readable (GetRemainingDuration and
        -- GetTotalDuration default to RealTime, accounting for modRate natively).
        -- Otherwise apply cooldown.modRate on readable startTime/duration, or hand
        -- secret durations to SetTimerDuration and refresh on cooldown/aura updates.
        local usedReadableDuration = false
        if duration and (not duration.HasSecretValues or not duration:HasSecretValues()) then
            local okRem, rem
            if duration.GetRemainingDuration then
                okRem, rem = pcall(duration.GetRemainingDuration, duration)
            end
            local okTot, tot
            if duration.GetTotalDuration then
                okTot, tot = pcall(duration.GetTotalDuration, duration)
            end
            if okRem and okTot and readableNumber(rem) and readableNumber(tot) and tot > 0 then
                shankMotion.start, shankMotion.length, shankMotion.modRate, shankMotion.endAt = nil, nil, nil, nil
                shankMotion.lastDuration = nil
                shankMotion.lastEpoch = nil
                shankMotion.durationObj = duration
                if mode == "time" then
                    local t = string.format('%.1f', math.max(0, rem))
                    StableBarText(frame.waitLabel, t)
                    spell.motionText = t
                end
                drawProgress(frame, rem, tot)
                usedReadableDuration = true
            end
        end
        local start, length = cooldown and cooldown.startTime, cooldown and cooldown.duration
        local rate = (cooldown and readableNumber(cooldown.modRate) and cooldown.modRate > 0) and cooldown.modRate or 1
        if not usedReadableDuration and readableNumber(start) and readableNumber(length) and length > 0 then
            local realLength = length / rate
            local endAt = start + realLength
            local remaining = endAt - GetTime()
            if mode == "time" then
                local t = string.format('%.1f', math.max(0, remaining))
                StableBarText(frame.waitLabel, t)
                spell.motionText = t
            end
            if shankMotion.start ~= start or shankMotion.length ~= realLength or shankMotion.modRate ~= rate then
                shankMotion.start, shankMotion.length, shankMotion.modRate = start, realLength, rate
                shankMotion.endAt = endAt
                shankMotion.lastDuration = nil
                shankMotion.lastEpoch = nil
                shankMotion.durationObj = nil
            end
            drawProgress(frame, remaining, realLength)
        elseif not usedReadableDuration and duration then
            shankMotion.start, shankMotion.length, shankMotion.modRate, shankMotion.endAt = nil, nil, nil, nil
            shankMotion.durationObj = nil
            if mode == "time" then
                spell.motionText = nil
                if not SecretBarTimeText(frame.waitLabel, duration) then
                    StableBarText(frame.waitLabel, "")
                end
            end
            if not shankMotion.lastDuration or shankMotion.lastEpoch ~= shankCooldownEpoch then
                if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(frame.cooldownBar) end
                local barTex = frame.cooldownBar.GetStatusBarTexture and frame.cooldownBar:GetStatusBarTexture()
                if barTex then barTex:SetAlpha(1) end
                local interp = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
                local dir = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1
                frame.cooldownBar:SetTimerDuration(duration, interp, dir)
                shankMotion.lastDuration = duration
                shankMotion.lastEpoch = shankCooldownEpoch
            end
        elseif not usedReadableDuration and mode == "time" then
            StableBarText(frame.waitLabel, "")
            spell.motionText = nil
        end
    end
    if showSwipe and duration then
        frame.swipe:SetCooldownFromDurationObject(duration)
    else
        frame.swipe:Clear()
    end

    -- Pass potentially restricted usability straight to the UI.
    if coolingDown or outOfRange then
        frame.ready:SetAlpha(0)
        SyncIconOutline(spell, showSwipe)
    elseif shankCombatReady then
        frame.ready:SetAlpha(1)
        SyncIconOutline(spell, style == "icon")
    else
        frame.ready:SetAlphaFromBoolean(usable, 1, 0)
        SyncIconOutline(spell, style == "icon", true, usable)
    end
end

local arc
local function ResetArc()
    db.arc = { enabled = true, scale = 1, width = 150, height = 40, rotation = 180, visualStyle = "pips", spacing=4,
        x = 0, y = -72, color = { .68, .29, 1 } }
end

local function PlaceArc()
    local options = db.arc
    local angle = math.rad(options.rotation)
    local c, s = math.cos(angle), math.sin(angle)
    local width, height = options.width * options.scale, options.height * options.scale
    local halfW = (math.abs(c) * width + math.abs(s) * height) / 2
    local halfH = (math.abs(s) * width + math.abs(c) * height) / 2
    local function UV(x, y)
        return .5 + (c * x + s * y) / width, .5 + (-s * x + c * y) / height
    end
    local ulU, ulV = UV(-halfW, -halfH)
    local llU, llV = UV(-halfW, halfH)
    local urU, urV = UV(halfW, -halfH)
    local lrU, lrV = UV(halfW, halfH)
    arc:SetSize(halfW * 2, halfH * 2)
    arc:ClearAllPoints()
    arc:SetPoint("CENTER", UIParent, "CENTER", options.x, options.y)
    for _, pip in ipairs(arc.pips) do
        pip.empty:SetTexCoord(ulU, ulV, llU, llV, urU, urV, lrU, lrV)
        pip.lit:SetTexCoord(ulU, ulV, llU, llV, urU, urV, lrU, lrV)
        pip.lit:SetVertexColor(unpack(options.color))
    end
end

local function CreateArc()
    arc = CreateFrame("Frame", nil, UIParent)
    arc:SetFrameStrata("HIGH")
    arc:SetMovable(true)
    arc:SetClampedToScreen(true)
    arc:RegisterForDrag("LeftButton")
    arc:SetScript("OnDragStart", function(self)
        if preview or arcPreview then self:StartMoving() end
    end)
    arc:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, y = self:GetCenter()
        local parentX, parentY = UIParent:GetCenter()
        if x and y then
            db.arc.x, db.arc.y = x - parentX, y - parentY
            PlaceArc()
        end
    end)
    arc.pips = {}
    for i = 1, 5 do
        local empty = arc:CreateTexture(nil, "BACKGROUND")
        local lit = arc:CreateTexture(nil, "ARTWORK")
        empty:SetAllPoints()
        lit:SetAllPoints()
        empty:SetTexture([[Interface\AddOns\ForeverRogueAlerts\Arc\empty]] .. i, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        lit:SetTexture([[Interface\AddOns\ForeverRogueAlerts\Arc\lit]] .. i, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        local countCurve = C_CurveUtil.CreateCurve()
        countCurve:AddPoint(i - .75, 0)
        countCurve:AddPoint(i - .25, 1)
        local percentCurve = C_CurveUtil.CreateCurve()
        percentCurve:AddPoint((i - .75) / 5, 0)
        percentCurve:AddPoint((i - .25) / 5, 1)
        arc.pips[i] = { empty = empty, lit = lit, countCurve = countCurve, percentCurve = percentCurve }
    end
    PlaceArc()
end

local function UpdateArc(hasTarget)
    local customStyle = db.arc and db.arc.visualStyle and db.arc.visualStyle ~= "shadow"
    arc:SetShown(not customStyle and (preview == true or arcPreview or (db.arc.enabled and hasTarget == true)))
    if _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.UpdateCombo then
        _G.RogueMiniSuiteRevamp.UpdateCombo(preview == true or arcPreview, hasTarget == true, db.arc)
    end
    arc:EnableMouse(preview == true or arcPreview)
    if not arc:IsShown() then return end
    local points = (preview or arcPreview) and 3 or GetComboPoints("player", "target")
    local restricted = issecretvalue(points)
    for i, pip in ipairs(arc.pips) do
        local index = db.arc.reverseFill and (#arc.pips + 1 - i) or i
        local lit = arc.pips[index].lit
        if restricted then
            -- Let the client map protected counts directly to texture alpha.
            local ok, alpha = pcall(pip.countCurve.Evaluate, pip.countCurve, points)
            if not ok then
                alpha = UnitPowerPercent("player", Enum.PowerType.ComboPoints, false, pip.percentCurve)
            end
            lit:SetAlpha(alpha)
        else
            lit:SetAlpha((points or 0) >= i and 1 or 0)
        end
    end
end

local function Update()
    local alive = not UnitIsDeadOrGhost("player")
    local hasTarget = alive and UnitExists("target") and UnitCanAttack("player", "target")
        and not UnitIsDeadOrGhost("target")
    local inCombat = alive and (InCombatLockdown() or (UnitAffectingCombat and UnitAffectingCombat("player") == true) or false)
    for _, spell in ipairs(spells) do
        UpdateAlert(spell, hasTarget, inCombat)
    end
    UpdateArc(hasTarget)
end

-- Prefer the actual aura (direct non-secret lookup or secret-safe
-- GetUnitAuraInstanceIDs + GetAuraDuration binding). The cast estimate is
-- only a last-resort fallback if the client does not expose player aura IDs.
local estimatedEnd, estimatedDuration, estimatedLength, comboPoints, comboTime, sliceCastAt
local talentRank = 0
local sliceTimerKind
local sliceDisplayDuration
local previewEnd
local sliceKnownPlayerIDs = {}
local sliceRecentAdded = {}
local sliceRecentUpdated = {}
local sliceHasBaseline = false
local sliceIDsReadable = false
local sliceAuraInstanceID = nil
local sliceAuraDuration = nil
local sliceAuraEpoch = 0

local function accessibleVal(v)
    return v ~= nil and (not issecretvalue or not issecretvalue(v))
end

local function isSliceSpellID(spellID)
    if not accessibleVal(spellID) then return false end
    if slice.id and spellID == slice.id then return true end
    for _, id in ipairs(slice.ids) do
        if spellID == id then return true end
    end
    if slice.name and C_Spell and C_Spell.GetSpellName then
        local ok, n = pcall(C_Spell.GetSpellName, spellID)
        if ok and accessibleVal(n) and n == slice.name then return true end
    end
    return false
end

local function scanSlicePlayerAuraIDs(isInit, now)
    local ids = {}
    local readable = false
    if C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs then
        local ok, list = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, "player", "HELPFUL")
        if ok and accessibleVal(list) and (not canaccesstable or canaccesstable(list)) and type(list) == "table" then
            readable = true
            for _, id in ipairs(list) do
                if accessibleVal(id) then
                    ids[id] = true
                else
                    readable = false
                end
            end
        end
    end
    if not isInit and sliceHasBaseline and readable then
        for id in pairs(ids) do
            if not sliceKnownPlayerIDs[id] then
                sliceRecentAdded[id] = now
            end
        end
    end
    if readable then
        sliceKnownPlayerIDs = ids
        sliceHasBaseline = true
    end
    sliceIDsReadable = readable
    for id, ts in pairs(sliceRecentAdded) do
        if (now - ts) > 0.70 or (readable and not ids[id]) then
            sliceRecentAdded[id] = nil
        end
    end
    for id, ts in pairs(sliceRecentUpdated) do
        if (now - ts) > 0.70 or (readable and not ids[id]) then
            sliceRecentUpdated[id] = nil
        end
    end
    return ids, readable
end

local function collectNonSlicePlayerAuraIDs()
    local others = {}
    if not C_UnitAuras or not C_UnitAuras.GetAuraDataByIndex then return others end
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or aura == nil then break end
        if accessibleVal(aura) and (not canaccesstable or canaccesstable(aura)) and type(aura) == "table" then
            local aid = readableNumber(aura.auraInstanceID)
            local sid = readableNumber(aura.spellId)
            local name = accessibleVal(aura.name) and type(aura.name) == "string" and aura.name or nil
            local isSnd = (sid and isSliceSpellID(sid)) or (name and slice.name and name == slice.name)
            if aid and (sid or name) and not isSnd then
                others[aid] = true
            end
        end
    end
    return others
end

local function RefreshSliceTalent()
    local group = C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup
        and C_SpecializationInfo.GetActiveSpecGroup()
    local configID = group and GetCombatConfigIDForSpecGroup and GetCombatConfigIDForSpecGroup(group)
    if not configID and C_ClassTalents and C_ClassTalents.GetActiveConfigID then
        configID = C_ClassTalents.GetActiveConfigID()
    end
    local config = configID and C_Traits.GetConfigInfo(configID)
    talentRank = 0
    for _, treeID in ipairs(config and config.treeIDs or {}) do
        for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
            local node = C_Traits.GetNodeInfo(configID, nodeID)
            local entry = node and node.activeEntry
            local info = entry and C_Traits.GetEntryInfo(configID, entry.entryID)
            local definition = info and info.definitionID and C_Traits.GetDefinitionInfo(info.definitionID)
            if definition and definition.spellID == 14165 then
                talentRank = math.max(0, math.min(3, node.activeRank or entry.rank or node.currentRank or 0))
                return
            end
        end
    end
end

local function RememberComboPoints()
    local points = UnitPower("player", Enum.PowerType.ComboPoints)
    if not issecretvalue(points) and points and points >= 1 and points <= 5 then
        comboPoints, comboTime = points, GetTime()
    end
end

local function ReadSliceAura()
    local now = GetTime()
    local playerIDs, idsReadable = scanSlicePlayerAuraIDs(not sliceHasBaseline, now)
    local restricted = false

    -- 1. Direct non-secret player aura lookup (works out of combat / when unrestricted).
    for _, id in ipairs(slice.ids) do
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if not ok or issecretvalue(aura) then
            restricted = true
        elseif aura then
            local aid = readableNumber(aura.auraInstanceID)
            local durationOK, duration = pcall(C_UnitAuras.GetAuraDuration, "player", aura.auraInstanceID)
            if durationOK and duration then
                if aid and sliceAuraInstanceID ~= aid then
                    sliceAuraInstanceID = aid
                    sliceAuraEpoch = sliceAuraEpoch + 1
                end
                sliceAuraDuration = duration
                sliceCastAt = nil
                return duration, false
            end
            restricted = true
        elseif C_Secrets and C_Secrets.ShouldSpellAuraBeSecret(id) then
            restricted = true
        end
    end
    -- Also try scanning player HELPFUL by name when readable (in case Forever uses an alternate rank ID).
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and slice.name then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or aura == nil then break end
            if accessibleVal(aura) and (not canaccesstable or canaccesstable(aura)) and type(aura) == "table" then
                local sid = readableNumber(aura.spellId)
                local name = accessibleVal(aura.name) and type(aura.name) == "string" and aura.name or nil
                if (sid and isSliceSpellID(sid)) or (name and name == slice.name) then
                    local aid = readableNumber(aura.auraInstanceID)
                    local durationOK, duration = pcall(C_UnitAuras.GetAuraDuration, "player", aura.auraInstanceID)
                    if durationOK and duration then
                        if aid and sliceAuraInstanceID ~= aid then
                            sliceAuraInstanceID = aid
                            sliceAuraEpoch = sliceAuraEpoch + 1
                        end
                        sliceAuraDuration = duration
                        sliceCastAt = nil
                        return duration, false
                    end
                elseif not sid and not name then
                    restricted = true
                end
            else
                restricted = true
            end
        end
    end

    -- 2. Cast-correlated secret auraInstanceID binding -> real engine LuaDurationObject
    -- (automatically includes ALL talents, set bonuses, combo points, and refreshes).
    if sliceCastAt and (now - sliceCastAt) <= 0.55 and idsReadable then
        local others = collectNonSlicePlayerAuraIDs()
        local matchedID, bestDelta
        for id, addedAt in pairs(sliceRecentAdded) do
            if playerIDs[id] and not others[id] then
                local delta = math.abs(addedAt - sliceCastAt)
                if delta <= 0.50 and (not bestDelta or delta < bestDelta) then
                    matchedID, bestDelta = id, delta
                end
            end
        end
        if not matchedID and sliceAuraInstanceID and playerIDs[sliceAuraInstanceID] then
            local updAt = sliceRecentUpdated[sliceAuraInstanceID]
            if updAt and math.abs(updAt - sliceCastAt) <= 0.50 then
                matchedID = sliceAuraInstanceID
            end
        end
        if not matchedID then
            for id, updAt in pairs(sliceRecentUpdated) do
                if playerIDs[id] and not others[id] then
                    local delta = math.abs(updAt - sliceCastAt)
                    if delta <= 0.45 and (not bestDelta or delta < bestDelta) then
                        matchedID, bestDelta = id, delta
                    end
                end
            end
        end
        if matchedID then
            sliceRecentAdded[matchedID] = nil
            sliceRecentUpdated[matchedID] = nil
            local durOK, durObj = pcall(C_UnitAuras.GetAuraDuration, "player", matchedID)
            if durOK and durObj then
                sliceAuraInstanceID = matchedID
                sliceAuraDuration = durObj
                sliceAuraEpoch = sliceAuraEpoch + 1
                sliceCastAt = nil
                estimatedEnd, estimatedDuration, estimatedLength = nil, nil, nil
                return durObj, false
            end
        end
    end

    if sliceAuraInstanceID then
        if idsReadable and not playerIDs[sliceAuraInstanceID] then
            -- Buff dropped, expired, or was right-clicked off.
            sliceAuraInstanceID = nil
            sliceAuraDuration = nil
            estimatedEnd, estimatedDuration, estimatedLength = nil, nil, nil
        else
            if not sliceAuraDuration then
                local durOK, durObj = pcall(C_UnitAuras.GetAuraDuration, "player", sliceAuraInstanceID)
                if durOK and durObj then sliceAuraDuration = durObj end
            end
            if sliceAuraDuration then
                local expired = false
                if sliceAuraDuration.HasExpired then
                    local okExp, isExp = pcall(sliceAuraDuration.HasExpired, sliceAuraDuration)
                    if okExp and accessibleVal(isExp) and isExp == true then expired = true end
                end
                if not expired then
                    return sliceAuraDuration, false
                else
                    sliceAuraInstanceID = nil
                    sliceAuraDuration = nil
                end
            end
        end
    end

    return nil, restricted
end

local function UpdateSlice()
    local frame = slice.frame
    local style = db.snd.style
    frame:EnableMouse(preview == true or previewKeys.snd == true)
    local duration, kind
    if preview or previewKeys.snd then
        previewEnd = previewEnd or (GetTime() + 12)
        duration = C_DurationUtil.CreateDuration()
        duration:SetTimeFromEnd(previewEnd, 18)
        kind = "preview"
    elseif not UnitIsDeadOrGhost("player") then
        local restricted
        duration, restricted = ReadSliceAura()
        if duration then
            kind = "aura"
        elseif restricted and not sliceIDsReadable and InCombatLockdown() and estimatedEnd and estimatedEnd > GetTime() then
            duration, kind = estimatedDuration, "estimate"
        elseif not sliceCastAt or GetTime() - sliceCastAt > .55 then
            estimatedEnd, estimatedDuration, estimatedLength = nil, nil, nil
            sliceCastAt = nil
        end
    else
        sliceAuraInstanceID = nil
        sliceAuraDuration = nil
        estimatedEnd, estimatedDuration, estimatedLength = nil, nil, nil
        sliceCastAt = nil
    end

    sliceTimerKind = kind
    sliceDisplayDuration = duration
    frame:SetShown(duration ~= nil)
    if not duration then
        frame.dimIcon:Hide()
        SyncAbilityBorder(slice, false)
        SyncIconOutline(slice, false)
        resetMotion(sliceMotion)
        sliceMotion.lastKind = nil
        sliceMotion.lastEpoch = nil
        frame.swipe:Clear()
        return
    end
    frame.ready:Hide()
    frame.background:SetAlpha(1)
    frame.dimIcon:SetShown(style == "icon")
    frame.cooldownBar:SetShown(style == "bar")
    frame.barIcon:SetShown(style == "bar" and db.snd.showIcon ~= false)
    SyncAbilityBorder(slice, style == "bar")
    SyncIconOutline(slice, style == "icon")
    frame.estimate:SetShown(kind == "estimate")
    if style == "bar" then
        local mode=db.snd.barTextMode or (db.snd.showBarText==false and "none" or "name")
        if mode=="none" then
            if PIX and PIX.HideTimerLabel then PIX.HideTimerLabel(frame.waitLabel) else frame.waitLabel:Hide() end
        elseif mode=="name" then
            frame.waitLabel:Show()
            StableBarText(frame.waitLabel,(kind=="estimate" and "~ " or "")..slice.barName)
        else
            frame.waitLabel:Show()
        end
        frame.estimate:Hide()
        if sliceMotion.lastDuration ~= duration or sliceMotion.lastKind ~= kind or sliceMotion.lastEpoch ~= sliceAuraEpoch then
            if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(frame.cooldownBar) end
            local barTex = frame.cooldownBar.GetStatusBarTexture and frame.cooldownBar:GetStatusBarTexture()
            if barTex then barTex:SetAlpha(1) end
            frame.cooldownBar:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate,
                Enum.StatusBarTimerDirection.RemainingTime)
            sliceMotion.lastDuration, sliceMotion.lastKind, sliceMotion.lastEpoch = duration, kind, sliceAuraEpoch
        end
        if mode=="time" and duration.GetRemainingDuration then
            local ok,remaining=pcall(duration.GetRemainingDuration,duration)
            if ok and readableNumber(remaining) then
                StableBarText(frame.waitLabel,string.format("%.1f",math.max(0,remaining)))
            elseif not SecretBarTimeText(frame.waitLabel, duration) then
                StableBarText(frame.waitLabel, "")
            end
        end
    end
    if style == 'icon' then
        if sliceMotion.lastSwipeDuration ~= duration or sliceMotion.lastSwipeEpoch ~= sliceAuraEpoch then
            frame.swipe:SetCooldownFromDurationObject(duration)
            sliceMotion.lastSwipeDuration = duration
            sliceMotion.lastSwipeEpoch = sliceAuraEpoch
        end
    else
        sliceMotion.lastSwipeDuration = nil
        sliceMotion.lastSwipeEpoch = nil
        frame.swipe:Clear()
    end
end

-- Per-frame motion only: no spellbook queries, aura scans, layout rebuilds or
-- SavedVariables writes. Native duration widgets remain the fallback for secrets.
local function DrawOriginalMotion(now)
    -- Centered native cooldown numbers remain secret-safe. Below-icon text is
    -- generated only when the remaining time is accessible to addon Lua.
    for _,spell in ipairs(alerts) do
        local cfg=db[spell.key]
        local f=spell.frame
        if cfg and cfg.style=='icon' and cfg.iconTimerText~=false and f:IsShown() then
            local remaining
            if preview or previewKeys[spell.key] then remaining=12-(now%12)
            elseif spell==slice and sliceDisplayDuration and sliceDisplayDuration.GetRemainingDuration then
                local ok,r=pcall(sliceDisplayDuration.GetRemainingDuration,sliceDisplayDuration)
                if ok and readableNumber(r) then remaining=r end
            elseif spell.key=='shank' then
                if shankMotion.durationObj and shankMotion.durationObj.GetRemainingDuration then
                    local ok,r=pcall(shankMotion.durationObj.GetRemainingDuration,shankMotion.durationObj)
                    if ok and readableNumber(r) then remaining=r end
                elseif shankMotion.endAt then
                    remaining=shankMotion.endAt-now
                end
            end
            local custom=remaining and remaining>0
            if custom then
                f.iconTimerLabel:Show()
                if PIX and PIX.IconTimerLabel then
                    PIX.IconTimerLabel(f.iconTimerLabel,string.format('%.1f',remaining),f,cfg.iconTimerPosition=='below')
                else
                    if f.iconTimerLabel.rmsTimerCells then f.iconTimerLabel.rmsTimerCells:Hide() end
                    f.iconTimerLabel:SetText(string.format('%.1f',remaining))
                end
                f.swipe:SetHideCountdownNumbers(true)
            else
                if PIX and PIX.HideTimerLabel then PIX.HideTimerLabel(f.iconTimerLabel) else f.iconTimerLabel:Hide() end
                f.swipe:SetHideCountdownNumbers(cfg.iconTimerPosition=='below')
            end
        else
            if f.iconTimerLabel then
                if PIX and PIX.HideTimerLabel then PIX.HideTimerLabel(f.iconTimerLabel) else f.iconTimerLabel:Hide() end
            end
            if cfg and cfg.iconTimerText==false then f.swipe:SetHideCountdownNumbers(true) end
        end
    end
    for _, spell in ipairs(spells) do
        if db[spell.key] and db[spell.key].style == "bar" and (preview or previewKeys[spell.key]) then
            local remaining = 12 - (now % 12)
            drawProgress(spell.frame, remaining, 12)
            if (db[spell.key].barTextMode or "name") == "time" then
                local t=string.format("%.1f", remaining)
                if spell.motionText~=t then StableBarText(spell.frame.waitLabel,t);spell.motionText=t end
            end
        end
    end
    if not (preview or previewKeys.shank) and db.shank and db.shank.style == "bar" then
        local mode = db.shank.barTextMode or (db.shank.showBarText == false and "none" or "name")
        if shankMotion.durationObj then
            local okRem, rem
            if shankMotion.durationObj.GetRemainingDuration then
                okRem, rem = pcall(shankMotion.durationObj.GetRemainingDuration, shankMotion.durationObj)
            end
            local okTot, tot
            if shankMotion.durationObj.GetTotalDuration then
                okTot, tot = pcall(shankMotion.durationObj.GetTotalDuration, shankMotion.durationObj)
            end
            if okRem and okTot and readableNumber(rem) and readableNumber(tot) and tot > 0 then
                drawProgress(spells[2].frame, rem, tot)
                if mode == "time" then
                    local t = string.format("%.1f", math.max(0, rem))
                    if spells[2].motionText ~= t then StableBarText(spells[2].frame.waitLabel, t); spells[2].motionText = t end
                end
            end
        elseif shankMotion.endAt and shankMotion.length and shankMotion.length > 0 then
            local remaining = shankMotion.endAt - now
            drawProgress(spells[2].frame, remaining, shankMotion.length)
            if mode == "time" then
                local t = string.format("%.1f", math.max(0, remaining))
                if spells[2].motionText ~= t then StableBarText(spells[2].frame.waitLabel, t); spells[2].motionText = t end
            end
        elseif shankMotion.lastDuration and mode == "time" then
            SecretBarTimeText(spells[2].frame.waitLabel, shankMotion.lastDuration)
        end
    end
    if db.snd and db.snd.style == "bar" and sliceDisplayDuration then
        local remaining, total
        if (preview or previewKeys.snd) and previewEnd then
            remaining, total = previewEnd - now, 18
        elseif sliceDisplayDuration.GetRemainingDuration then
            local ok, value = pcall(sliceDisplayDuration.GetRemainingDuration, sliceDisplayDuration)
            if ok and readableNumber(value) then remaining = value end
            if sliceDisplayDuration.GetTotalDuration then
                local okTotal, vTotal = pcall(sliceDisplayDuration.GetTotalDuration, sliceDisplayDuration)
                if okTotal and readableNumber(vTotal) then total = vTotal end
            end
        end
        if not total and sliceTimerKind == "estimate" and estimatedEnd and estimatedDuration then
            -- Cast-derived estimates already have a known expiry, but using the
            -- duration object's own total is preferred when available.
            total = estimatedLength
        end
        if remaining and total then drawProgress(slice.frame, remaining, total) end
        if db.snd.barTextMode == "time" then
            if remaining then
                local t=string.format("%.1f", math.max(0, remaining))
                if slice.motionText~=t then StableBarText(slice.frame.waitLabel,t);slice.motionText=t end
            else
                SecretBarTimeText(slice.frame.waitLabel, sliceDisplayDuration)
            end
        end
    end
end

local function RecordSliceCast()
    local now = GetTime()
    sliceCastAt = now
    local recentPoints = comboTime and now - comboTime < 2 and comboPoints
    local points = recentPoints or db.snd.fallbackPoints or 5
    comboPoints, comboTime = nil, nil
    local length = (6 + 3 * points) * (1 + .15 * talentRank)
    estimatedEnd = now + length
    estimatedLength = length
    estimatedDuration = C_DurationUtil.CreateDuration()
    estimatedDuration:SetTimeFromStart(now, length)
    UpdateSlice()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.05, UpdateSlice)
        C_Timer.After(0.20, UpdateSlice)
    end
end

local function ResetSettings(spell)
    db[spell.key] = { style = "bar", scale = 1, x = 0, y = spell.y,
        vertical=false,iconSide="left",invertFill=false,barTextMode="time",barTextPosition="center",
        showIcon=true,barLength=140,barHeight=20,motionEdge=false,barBorder=true,
        iconShape="square",clockTimer=true,iconTimerText=true,iconTimerPosition="center",iconFontSize=14 }
end

local ToggleSettings
local initialized

local function Command(input)
    if not initialized then
        Message("Startup is incomplete. If it persists after /reload, enable Lua errors with /console scriptErrors 1 and reload again.")
        return
    end
    local action, name, value = input:lower():match("^%s*(%S*)%s*(%S*)%s*(%S*)%s*$")
    if action == "" or action == "settings" then
        ToggleSettings()
        return
    elseif action == "move" or action == "test" then
        preview = true
        previewEnd = nil
        if settingsWindow then settingsWindow:Hide() end
        if _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.HideSettings then _G.RogueMiniSuiteRevamp.HideSettings() end
        Message("Drag any alert to move it. /fra lock when done, or /fra to reopen settings.")
    elseif action == "lock" then
        preview = false
    elseif action == "reset" then
        for _, spell in ipairs(alerts) do
            ResetSettings(spell)
            Place(spell)
        end
        ResetArc()
        PlaceArc()
        if _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.Refresh then _G.RogueMiniSuiteRevamp.Refresh() end
        Message("Positions, styles and scales reset.")
    elseif action == "legacy" then
        ToggleSettings()
        Message("Original controls have been migrated into the tracker pages. Select Riposte, Shank, Slice and Dice, or Combo Points.")
    elseif action == "diag" and _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.Report then
        _G.RogueMiniSuiteRevamp.Report()
    elseif action == "minimap" then
        db.minimap = db.minimap or { minimapPos = 220 }
        local show = (name == "show") or (name ~= "hide" and db.minimap.hide == true)
        if _G.RogueMiniSuiteCore and _G.RogueMiniSuiteCore.SetMinimapVisible then
            _G.RogueMiniSuiteCore.SetMinimapVisible(show)
        end
        Message("Minimap button " .. (show and "shown." or "hidden."))
    elseif action == "points" and tonumber(name) and name:match("^[1-5]$") then
        db.snd.fallbackPoints = tonumber(name)
        Message("Slice and Dice now assumes " .. name .. " combo points when the client hides them.")
    elseif action == "style" or action == "scale" or action == "baricon" then
        local spell = alertByKey[name]
        local scale = tonumber(value)
        if spell and action == "style" and styles[value] and (spell ~= slice or value ~= "text") then
            db[name].style = value
            Place(spell)
        elseif spell and action == "baricon" and (value == "left" or value == "right") then
            db[name].iconSide = value
            Place(spell)
        elseif spell and action == "scale" and scale and scale >= .5 and scale <= 2.5 then
            db[name].scale = scale
            Place(spell)
        else
            Message("Use /fra for available styles and scales.")
        end
    else
        Message("/fra move  •  /fra lock  •  /fra reset  •  /fra minimap  •  /fra diag")
        Message("/fra style riposte|shank icon|bar|text")
        Message("/fra style snd icon|bar  •  /fra points 1–5")
        Message("/fra scale riposte|shank|snd 0.5–2.5")
        Message("/fra baricon riposte|shank|snd left|right")
    end
    Update()
    UpdateSlice()
    if settingsWindow then RefreshSettingsWindow() end
    if _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.Refresh then _G.RogueMiniSuiteRevamp.Refresh() end
end

local function CreateSettingsWindow()
    local window = CreateFrame("Frame", "ForeverRogueAlertsSettings", UIParent, "BackdropTemplate")
    window:SetSize(466, 430)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetBackdrop({
        bgFile = fillTexture,
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    window:SetBackdropColor(.07, .08, .10, .98)
    window:SetBackdropBorderColor(.55, .49, .33)
    table.insert(UISpecialFrames, window:GetName())

    local function Label(value, x, y, title)
        local label = window:CreateFontString(nil, "OVERLAY", title and "GameFontNormalLarge" or font)
        label:SetPoint("TOPLEFT", x, y)
        label:SetText(value)
        return label
    end

    local function Button(value, width, x, y, onClick)
        local button = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
        button:SetSize(width, 24)
        button:SetPoint("TOPLEFT", x, y)
        button:SetText(value)
        button:SetScript("OnClick", onClick)
        return button
    end

    Label("RogueSuiteLite", 16, -15, true)
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() window:Hide() end)
    Label("Style", 152, -53)
    Label("Size", 247, -53)
    Label("Bar icon", 339, -53)

    Label("Bar setup", 407, -53)
    local controls = {}
    local selected = slice
    local scales = { .5, .75, 1, 1.25, 1.5, 2, 2.5 }
    for index, spell in ipairs(alerts) do
        local key = spell.key
        local y = -64 - index * 29
        local row = {}
        controls[key] = row
        row.name = Label(spell.name, 16, y + 22)
        row.style = Button("", 76, 137, y + 28, function()
            local style = db[key].style
            local nextStyle = style == "icon" and "bar" or style == "bar" and key ~= "snd" and "text" or "icon"
            Command("style " .. key .. " " .. nextStyle)
        end)
        row.scale = Button("", 95, 218, y + 28, function(_, mouseButton)
            local current = db[key].scale
            local nextScale
            if mouseButton == "RightButton" then
                nextScale = scales[#scales]
                for i = #scales, 1, -1 do
                    if scales[i] < current then nextScale = scales[i]; break end
                end
            else
                nextScale = scales[1]
                for _, scale in ipairs(scales) do
                    if scale > current then nextScale = scale; break end
                end
            end
            Command("scale " .. key .. " " .. nextScale)
        end)
        row.scale:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.side = Button("", 83, 318, y + 28, function()
            local side = db[key].iconSide == "right" and "left" or "right"
            Command("baricon " .. key .. " " .. side)
        end)
        row.setup = Button("Edit", 48, 405, y + 28, function()
            selected = spell
            RefreshSettingsWindow()
        end)
    end

    local function ApplyAppearance()
        Place(selected)
        Update()
        UpdateSlice()
        RefreshSettingsWindow()
    end

    local function PickColor(layer)
        local spell = selected
        local original = GetBarColor(spell, layer)
        local picker = ColorPickerFrame
        local function Apply()
            local r, g, b = picker:GetColorRGB()
            db[spell.key][layer] = { r, g, b, picker:GetColorAlpha() }
            ApplyBarColors(spell)
            RefreshSettingsWindow()
        end
        picker:SetupColorPickerAndShow({
            r = original[1], g = original[2], b = original[3], opacity = original[4],
            hasOpacity = true, swatchFunc = Apply, opacityFunc = Apply,
            cancelFunc = function()
                db[spell.key][layer] = original
                ApplyBarColors(spell)
                RefreshSettingsWindow()
            end,
        })
    end

    local appearanceTitle = Label("", 16, -163)
    local direction = Button("", 110, 16, -182, function()
        local settings = db[selected.key]
        settings.vertical = not settings.vertical
        ApplyAppearance()
    end)
    local barText = Button("", 104, 130, -182, function()
        local settings = db[selected.key]
        settings.showBarText = settings.showBarText == false
        ApplyAppearance()
    end)
    local invertFill = Button("", 120, 238, -182, function()
        local settings = db[selected.key]
        settings.invertFill = not settings.invertFill
        ApplyAppearance()
    end)
    local background = Button("", 132, 16, -210, function() PickColor("backgroundColor") end)
    local fill = Button("", 108, 152, -210, function() PickColor("fillColor") end)

    local points = Button("", 184, 16, -247, function()
        Command("points " .. ((db.snd.fallbackPoints or 5) % 5 + 1))
    end)
    local move = Button("", 137, 16, -391, function() Command(preview and "lock" or "move") end)
    Button("Reset all", 90, 361, -391, function() Command("reset") end)
    local talent = Label("", 213, -253)
    Label("Shadow Arc combo points", 16, -282)
    local arcToggle = Button("", 94, 16, -305, function()
        db.arc.enabled = not db.arc.enabled
        Update()
        RefreshSettingsWindow()
    end)
    local arcColor = Button("Color", 90, 114, -305, function()
        local original = db.arc.color
        local picker = ColorPickerFrame
        picker:SetupColorPickerAndShow({
            r = original[1], g = original[2], b = original[3], hasOpacity = false,
            swatchFunc = function()
                db.arc.color = { picker:GetColorRGB() }
                PlaceArc()
                RefreshSettingsWindow()
            end,
            cancelFunc = function()
                db.arc.color = original
                PlaceArc()
                RefreshSettingsWindow()
            end,
        })
    end)
    local swatch = arcColor:CreateTexture(nil, "OVERLAY")
    swatch:SetSize(9, 9)
    swatch:SetPoint("RIGHT", -8, 0)
    local arcFill = Button("", 132, 210, -305, function()
        db.arc.reverseFill = not db.arc.reverseFill
        Update()
        RefreshSettingsWindow()
    end)
    local arcFields = {}
    local function ArcField(label, key, x, min, max)
        Label(label, x, -340)
        local field = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
        field:SetSize(72, 23)
        field:SetPoint("TOPLEFT", x, -355)
        field:SetAutoFocus(false)
        field:SetMaxLetters(10)
        field:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        field:SetScript("OnEscapePressed", function(self)
            self:SetText(tostring(db.arc[key]))
            self:ClearFocus()
        end)
        field:SetScript("OnEditFocusLost", function(self)
            local value = tonumber(self:GetText())
            if value and value >= min and value <= max then
                db.arc[key] = value
                PlaceArc()
            end
            self:SetText(tostring(db.arc[key]))
        end)
        arcFields[key] = field
    end
    ArcField("Scale", "scale", 16, .25, 4)
    ArcField("Width", "width", 105, 20, 500)
    ArcField("Height", "height", 194, 8, 300)
    ArcField("Rotation (0–360°)", "rotation", 283, 0, 360)

    RefreshSettingsWindow = function()
        arcToggle:SetText(db.arc.enabled and "Enabled" or "Disabled")
        arcFill:SetText(db.arc.reverseFill and "Fill: Reversed" or "Fill: Normal")
        swatch:SetColorTexture(unpack(db.arc.color))
        for key, field in pairs(arcFields) do
            if not field:HasFocus() then field:SetText(tostring(db.arc[key])) end
        end
        for _, spell in ipairs(alerts) do
            local row, options = controls[spell.key], db[spell.key]
            row.name:SetText(spell.name)
            row.style:SetText((options.style:gsub("^%l", string.upper)))
            row.scale:SetText(("%g%%"):format(options.scale * 100))
            if options.vertical and options.style == "bar" then
                row.side:SetText(options.iconSide == "right" and "Top" or "Bottom")
            else
                row.side:SetText(options.iconSide == "right" and "Right" or "Left")
            end
            row.side:SetEnabled(options.style == "bar")
        end
        local barOptions = db[selected.key]
        appearanceTitle:SetText(selected.name .. " bar appearance")
        direction:SetText(barOptions.vertical and "Vertical" or "Horizontal")
        invertFill:SetText(barOptions.invertFill and "Fill: Reversed" or "Fill: Normal")
        barText:SetText(barOptions.showBarText == false and "Text hidden" or "Text visible")
        background:SetText(("Background %.0f%%"):format(GetBarColor(selected, "backgroundColor")[4] * 100))
        fill:SetText(("Fill %.0f%%"):format(GetBarColor(selected, "fillColor")[4] * 100))
        points:SetText("Fallback combo points  " .. (db.snd.fallbackPoints or 5))
        talent:SetText(("Improved Slice and Dice  %d/3"):format(talentRank))
        move:SetText(preview and "Lock alerts" or "Move / preview")
    end
    window:Hide()
    return window
end

ToggleSettings = function()
    if _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.ToggleSettings then
        _G.RogueMiniSuiteRevamp.ToggleSettings()
        return
    end
    settingsWindow = settingsWindow or CreateSettingsWindow()
    RefreshSettingsWindow()
    settingsWindow:SetShown(not settingsWindow:IsShown())
end

local minimapButton
local function ComputeMinimapAngle(dy, dx)
    if math.atan2 then
        return math.deg(math.atan2(dy, dx))
    end
    if atan2 then
        return atan2(dy, dx)
    end
    return 220
end

local function UpdateMinimapButtonPosition(button)
    local btn = button or minimapButton or _G.ForeverRogueAlertsMinimapButton
    if not (btn and Minimap and db) then return end
    db.minimap = db.minimap or { minimapPos = 220 }
    local angle = tonumber(db.minimap.minimapPos) or 220
    local rad = math.rad(angle)
    local width = Minimap.GetWidth and Minimap:GetWidth()
    local radius = (type(width) == "number" and width > 40) and ((width / 2) + 5) or 80
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

local function CreateMinimapButton()
    if minimapButton or not Minimap then return end
    db.minimap = db.minimap or { minimapPos = 220 }
    if db.minimap.minimapPos == nil then db.minimap.minimapPos = 220 end
    local okTex, tex = pcall(C_Spell.GetSpellTexture, 5171)
    local texture = (okTex and tex) or 132306

    -- Named, rim-mounted, draggable button directly on Minimap so it is always
    -- visible and never buried behind the top-left minimap frame or hidden in a broker.
    local button = CreateFrame("Button", "ForeverRogueAlertsMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(math.max(8, (Minimap:GetFrameLevel() or 0) + 8))
    button:SetMovable(true)
    button:EnableMouse(true)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetPoint("CENTER", button, "CENTER", 0, 0)
    background:SetSize(20, 20)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER", button, "CENTER", 0, 0)
    icon:SetSize(18, 18)
    icon:SetTexture(texture)
    icon:SetTexCoord(.08, .92, .08, .92)
    if button.CreateMaskTexture and icon.AddMaskTexture then
        local mask = button:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(icon)
        icon:AddMaskTexture(mask)
    end
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("RogueSuiteLite", 1, 0.82, 0)
        GameTooltip:AddLine("Left-click: Open settings", 1, 1, 1)
        GameTooltip:AddLine("Right-click: Toggle Move / Preview", 1, 1, 1)
        GameTooltip:AddLine("Drag: Move around minimap", 0.75, 0.75, 0.75)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    button:SetScript("OnClick", function(_, mouseButton)
        if GameTooltip then GameTooltip:Hide() end
        if mouseButton == "RightButton" then
            if _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.PreviewAll then
                _G.RogueMiniSuiteRevamp.PreviewAll()
            else
                Command(preview and "lock" or "move")
            end
        else
            ToggleSettings()
        end
    end)
    button:SetScript("OnDragStart", function(selfBtn)
        selfBtn:LockHighlight()
        selfBtn:SetScript("OnUpdate", function()
            if not (Minimap and db) then return end
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            if not (mx and my and scale and scale > 0 and cx and cy) then return end
            local dx = (cx / scale) - mx
            local dy = (cy / scale) - my
            db.minimap = db.minimap or {}
            db.minimap.minimapPos = math.floor(ComputeMinimapAngle(dy, dx) + 0.5)
            UpdateMinimapButtonPosition(selfBtn)
        end)
    end)
    button:SetScript("OnDragStop", function(selfBtn)
        selfBtn:SetScript("OnUpdate", nil)
        selfBtn:UnlockHighlight()
    end)
    button:SetScript("OnHide", function(selfBtn)
        selfBtn:SetScript("OnUpdate", nil)
    end)

    minimapButton = button
    UpdateMinimapButtonPosition(button)
    button:SetShown(not (db.minimap and db.minimap.hide))
end

function ForeverRogueAlerts_OnAddonCompartmentClick()
    if initialized and ToggleSettings then
        ToggleSettings()
    end
end

SlashCmdList.FOREVERROGUEALERTS = Command

_G.RogueMiniSuiteCore = {
    Place = function(key) local alert = alertByKey[key]; if alert then Place(alert); Update(); UpdateSlice() end end,
    NudgePixel = function(key,dx,dy)
        local alert=alertByKey[key]
        if not alert or not alert.frame or not db or not db[key] then return false end
        if InCombatLockdown() then return false end
        local cfg=db[key]
        if PIX and PIX.NudgeCentered then
            cfg.x,cfg.y=PIX.NudgeCentered(cfg.x or 0,cfg.y or 0,
                alert.frame:GetWidth(),alert.frame:GetHeight(),cfg.scale or 1,dx,dy)
        else
            local physical=(PIX and PIX.Pixel and PIX.Pixel(UIParent)) or 1
            cfg.x=(cfg.x or 0)+(dx or 0)*physical
            cfg.y=(cfg.y or 0)+(dy or 0)*physical
        end
        Place(alert)
        Update()
        UpdateSlice()
        return true
    end,
    PlaceArc = function() PlaceArc(); Update() end,
    SetMinimapVisible = function(visible)
        db.minimap = db.minimap or { minimapPos = 220 }
        db.minimap.hide = not visible
        local b = minimapButton or _G.ForeverRogueAlertsMinimapButton
        if not b and visible then
            CreateMinimapButton()
            b = minimapButton or _G.ForeverRogueAlertsMinimapButton
        end
        if b then
            if visible then UpdateMinimapButtonPosition(b) end
            b:SetShown(visible)
        end
    end,
    Refresh = function() Update(); UpdateSlice() end,
    Report = function()
        local id = spells[2].id
        local cd = id and C_Spell.GetSpellCooldown(id)
        local st = cd and readableNumber(cd.startTime) and string.format("%.2f", cd.startTime) or (cd and "secret" or "nil")
        local dur = cd and readableNumber(cd.duration) and string.format("%.2f", cd.duration) or (cd and "secret" or "nil")
        local rate = cd and readableNumber(cd.modRate) and string.format("%.3f", cd.modRate) or (cd and "secret" or "nil")
        local mode = shankMotion.durationObj and "durationObj" or (shankMotion.endAt and "cooldown" or (shankMotion.lastDuration and "secretTimer" or "idle"))
        print(string.format("|cff57dec5RogueSuiteLite shank|r id=%s mode=%s start=%s dur=%s modRate=%s epoch=%d",
            tostring(id), mode, st, dur, rate, shankCooldownEpoch))
        print(string.format("|cff57dec5RogueSuiteLite snd|r kind=%s auraID=%s idsReadable=%s epoch=%d",
            tostring(sliceTimerKind), tostring(sliceAuraInstanceID), tostring(sliceIDsReadable), sliceAuraEpoch))
    end,
    ShowLegacy = function() ToggleSettings() end,
    ResetAll = function()
        for _,spell in ipairs(alerts) do ResetSettings(spell);Place(spell) end
        ResetArc();PlaceArc();Update();UpdateSlice()
    end,
    ResetModule = function(key)
        local alert = alertByKey[key]
        if alert then ResetSettings(alert); Place(alert); Update(); UpdateSlice() end
    end,
    SetTrackerPreview = function(key,value)
        if previewKeys[key] == nil then return end
        previewKeys[key]=value == true
        if key == "snd" and value then previewEnd=nil end
        local alert=alertByKey[key]
        if alert then Place(alert) end
        Update(); UpdateSlice()
    end,
    HideLegacy = function() if settingsWindow then settingsWindow:Hide() end end,
    SetArcPreview = function(value) arcPreview=value==true; PlaceArc(); Update() end,
    SetPreview = function(value)
        preview = value == true
        if preview then previewEnd = nil end
        for _, spell in ipairs(alerts) do Place(spell) end
        PlaceArc(); Update(); UpdateSlice()
    end,
}

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1, arg2, spellID)
    if event == "PLAYER_LOGIN" then
        ForeverRogueAlertsDB = ForeverRogueAlertsDB or {}
        db = ForeverRogueAlertsDB
        if not db.arc then ResetArc() end
        CreateArc()
        for _, spell in ipairs(alerts) do
            if not db[spell.key] then ResetSettings(spell) end
            CreateAlert(spell)
            Place(spell)
        end
        self:RegisterEvent("SPELLS_CHANGED")
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        -- Polling and PLAYER_TARGET_CHANGED cover clients without this event.
        pcall(self.RegisterEvent, self, "COMBO_TARGET_CHANGED")
        self:RegisterEvent("SPELL_UPDATE_USABLE")
        self:RegisterEvent("SPELL_UPDATE_COOLDOWN")
        self:RegisterUnitEvent("UNIT_AURA", "player")
        self:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
        self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_TALENT_UPDATE")
        self:RegisterEvent("TRAIT_CONFIG_UPDATED")
        local elapsedSinceUpdate = 0
        self:SetScript("OnUpdate", function(_, elapsed)
            -- Smooth drawing is independent of slow state updates.
            DrawOriginalMotion(GetTime())
            elapsedSinceUpdate = elapsedSinceUpdate + elapsed
            if elapsedSinceUpdate >= .1 then
                elapsedSinceUpdate = 0
                Update()
                if sliceTimerKind == "estimate" and GetTime() >= estimatedEnd then
                    UpdateSlice()
                elseif (preview or previewKeys.snd) and previewEnd and GetTime() >= previewEnd then
                    previewEnd = nil
                    UpdateSlice()
                elseif sliceDisplayDuration and not (preview or previewKeys.snd) then
                    UpdateSlice()
                end
            end
        end)
    end
    if event == "UNIT_POWER_UPDATE" then
        RememberComboPoints()
        Update()
        return
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if isSliceSpellID(spellID) then
            RecordSliceCast()
        elseif isShankSpellID(spellID) then
            shankCooldownEpoch = shankCooldownEpoch + 1
            Update()
        end
        return
    elseif event == "SPELL_UPDATE_COOLDOWN" then
        if arg1 == nil or isShankSpellID(arg1) or isShankSpellID(arg2) then
            shankCooldownEpoch = shankCooldownEpoch + 1
        end
    elseif event == "UNIT_AURA" then
        if arg1 == "player" and accessibleVal(arg2) and (not canaccesstable or canaccesstable(arg2)) and type(arg2) == "table" then
            local ts = GetTime()
            if accessibleVal(arg2.addedAuras) and (not canaccesstable or canaccesstable(arg2.addedAuras)) and type(arg2.addedAuras) == "table" then
                for _, aura in ipairs(arg2.addedAuras) do
                    if type(aura) == "table" and accessibleVal(aura) and (not canaccesstable or canaccesstable(aura)) and accessibleVal(aura.auraInstanceID) then
                        sliceRecentAdded[aura.auraInstanceID] = ts
                    end
                end
            end
            if accessibleVal(arg2.updatedAuraInstanceIDs) and (not canaccesstable or canaccesstable(arg2.updatedAuraInstanceIDs)) and type(arg2.updatedAuraInstanceIDs) == "table" then
                for _, id in ipairs(arg2.updatedAuraInstanceIDs) do
                    if accessibleVal(id) then
                        sliceRecentUpdated[id] = ts
                        if sliceAuraInstanceID and id == sliceAuraInstanceID then
                            local durOK, freshDur = pcall(C_UnitAuras.GetAuraDuration, "player", id)
                            if durOK and freshDur then
                                sliceAuraDuration = freshDur
                                sliceAuraEpoch = sliceAuraEpoch + 1
                            end
                        end
                    end
                end
            end
        end
        if shankMotion.lastDuration then
            shankCooldownEpoch = shankCooldownEpoch + 1
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        shankCooldownEpoch = shankCooldownEpoch + 1
    elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_REGEN_DISABLED" then
        comboPoints, comboTime = nil, nil
        if event == "PLAYER_REGEN_DISABLED" then
            shankCooldownEpoch = shankCooldownEpoch + 1
        end
    end

    if event == "PLAYER_LOGIN" or event == "SPELLS_CHANGED" then
        RefreshSpellbook()
    end
    if event == "PLAYER_LOGIN" then
        initialized = true
        scanSlicePlayerAuraIDs(true, GetTime())
        CreateMinimapButton()
        if _G.RogueMiniSuiteRevamp and _G.RogueMiniSuiteRevamp.Initialize then _G.RogueMiniSuiteRevamp.Initialize(db) end
    end
    if event == "PLAYER_LOGIN" or event == "PLAYER_TALENT_UPDATE" or event == "TRAIT_CONFIG_UPDATED" then
        RefreshSliceTalent()
        if settingsWindow then RefreshSettingsWindow() end
    end
    if event == "PLAYER_LOGIN" or event == "UNIT_AURA" or event == "SPELLS_CHANGED"
        or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" then
        UpdateSlice()
    end
    Update()
end)
