-- Rogue Mini Suite v1.5.0: poison tracker deferred pending client-side verification.
-- No protected attribute or secure button layout may be changed during combat.
local _, playerClass = UnitClass('player')
if playerClass ~= 'ROGUE' then return end
local R = {}
_G.RogueMiniSuiteRevamp = R
local WHITE = 'Interface\\Buttons\\WHITE8X8'
local db, window, section, comboFrame
local abilitySubTab, abilityFeedback = 'abilities', ''
local previews={poison=false,combo=false,swing=false,bleed=false,energy=false,core=false,riposte=false,shank=false,snd=false,abilities=false}
local UI = {}
local activeDropdown
local positioningGrid, gridLines
local slots = { {key='mh', name='MH', inventory=16, weapon=0}, {key='oh', name='OH', inventory=17, weapon=1} }
local types = {'Instant Poison','Deadly Poison','Crippling Poison','Wound Poison','Mind-numbing Poison','Anesthetic Poison'}
local colors = { {0.25,0.85,0.23}, {0.65,0.31,0.85}, {0.96,0.78,0.21}, {0.95,0.28,0.31}, {0.28,0.70,0.94}, {0.68,0.73,0.81} }
local status = {}
local options = {style='A', scale=1, size=34, barWidth=116, barHeight=14, gap=10, vertical=false, reverse=false,
    iconSide='left', iconShape='square', warnAt=120, x=180, y=-115, enabled=true, showText=true,
    mh='Instant Poison', oh='Instant Poison', method='native', warn=true, debug=false,
    positions={}, showCharges=true, chargePlacement='end', timePlacement='center', iconTimer='radial', lowCharges=10, applyMethod='macro'}
local function safe(v) return v ~= nil and (not issecretvalue or not issecretvalue(v)) end
local function getAddonVersion()
    local v
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        v = C_AddOns.GetAddOnMetadata('ForeverRogueAlerts', 'Version')
    elseif GetAddOnMetadata then
        v = GetAddOnMetadata('ForeverRogueAlerts', 'Version')
    end
    if not v or v == '' or v:find('@project%-version@') then return 'dev' end
    if v:sub(1, 1):lower() == 'v' then return v end
    return 'v' .. v
end
local function announce(s) print('|cff57dec5RogueSuiteLite|r '..s) end
local function copyDefaults(t, defaults) for k,v in pairs(defaults) do if t[k]==nil then t[k]=v end end end
local function backdrop(f, bg, edge)
    f:SetBackdrop({bgFile=WHITE, edgeFile='Interface\\Tooltips\\UI-Tooltip-Border',edgeSize=11,
        insets={left=3,right=3,top=3,bottom=3}})
    f:SetBackdropColor(unpack(bg or {.065,.085,.115,.97}))
    f:SetBackdropBorderColor(unpack(edge or {.42,.47,.52,1}))
end
local function label(parent, text, x, y, size)
    local t=parent:CreateFontString(nil,'OVERLAY',size or 'GameFontNormal')
    t:SetPoint('TOPLEFT',parent,'TOPLEFT',x,y); t:SetText(text); return t
end
local function button(parent, text, x,y,w,h,cb,tip)
    -- Rogue steel-blue chrome with muted gold labels; no classic red button texture.
    local f=CreateFrame('Button',nil,parent,'BackdropTemplate')
    f:SetPoint('TOPLEFT',parent,'TOPLEFT',x,y)
    f:SetSize(w,h or 23)
    f:SetBackdrop({bgFile=WHITE,edgeFile='Interface\\Tooltips\\UI-Tooltip-Border',
        edgeSize=8,insets={left=2,right=2,top=2,bottom=2}})
    f:SetBackdropColor(.12,.16,.22,.95)
    f:SetBackdropBorderColor(.34,.42,.50,.90)
    f:SetNormalFontObject('GameFontNormalSmall')
    f:SetText(text)
    local fs=f:GetFontString();if fs then fs:SetTextColor(.94,.78,.39) end
    f:SetScript('OnEnter',function(self)
        self:SetBackdropColor(.18,.24,.32,.98)
        self:SetBackdropBorderColor(.68,.60,.37,1)
        if tip then GameTooltip:SetOwner(self,'ANCHOR_RIGHT');GameTooltip:SetText(text)
            GameTooltip:AddLine(tip,1,1,1,true);GameTooltip:Show() end
    end)
    f:SetScript('OnLeave',function(self)
        if self._selected then
            self:SetBackdropColor(.34,.40,.44,1)
            self:SetBackdropBorderColor(.86,.70,.31,1)
        else
            self:SetBackdropColor(.12,.16,.22,.95)
            self:SetBackdropBorderColor(.34,.42,.50,.90)
        end
        GameTooltip:Hide()
    end)
    if cb then f:SetScript('OnClick',cb) end
    return f
end
-- One-pixel muted separators: visual only, never capture the mouse.
local function sectionRule(parent,y)
    local line=parent:CreateTexture(nil,'BACKGROUND')
    line:SetColorTexture(.31,.39,.48,.65)
    line:SetPoint('TOPLEFT',parent,'TOPLEFT',18,y)
    line:SetSize(440,(_G.RMSPixelRender and _G.RMSPixelRender.Pixel and _G.RMSPixelRender.Pixel(parent)) or 1)
    return line
end
local function texture(parent,color,layer)
    local t=parent:CreateTexture(nil,layer or 'ARTWORK'); t:SetTexture(WHITE)
    if color then t:SetColorTexture(unpack(color)) end
    return t
end
local function valueText(t) if t>=3600 then return ('%dh %dm'):format(math.floor(t/3600),math.floor(t%3600/60)) end
    if t>=60 then return ('%d:%02d'):format(math.floor(t/60),math.floor(t%60)) end
    return ('%ds'):format(math.max(0,math.ceil(t))) end
local function hasWeapon(slot)
    local ok,id=pcall(GetInventoryItemID,'player',slot.inventory)
    return ok and safe(id) and id~=nil
end
local function readEnchantment(slot)
    if db.poison.method ~= 'legacy' and C_Item and C_Item.GetWeaponEnchantInfo then
        local ok, list=pcall(C_Item.GetWeaponEnchantInfo,slot.weapon)
        if ok and type(list)=='table' then
            local pick, other
            for _,e in ipairs(list) do
                if type(e)=='table' and safe(e.hasEnchant) and e.hasEnchant and safe(e.enchantType) then
                    if Enum and Enum.ItemEnchantType and e.enchantType==Enum.ItemEnchantType.Imbue then pick=e
                    elseif Enum and Enum.ItemEnchantType and e.enchantType==Enum.ItemEnchantType.Temporary then other=e end
                end
            end
            local e=pick or other
            if e then
                local left=safe(e.timeLeft) and tonumber(e.timeLeft) and math.max(0,e.timeLeft/1000) or nil
                local charges=safe(e.charges) and tonumber(e.charges) or nil
                local source='native'
                -- A readable native coating with no charge field can still have a
                -- readable legacy charge count. Use only charges from that path;
                -- never replace the native coating state or its duration.
                if charges==nil and GetWeaponEnchantInfo then
                    local oldOK,mh,_,mhc,_,oh,_,ohc=pcall(GetWeaponEnchantInfo)
                    local legacyActive=slot.key=='mh' and mh or oh
                    local legacyCharges=slot.key=='mh' and mhc or ohc
                    if oldOK and safe(legacyActive) and legacyActive==true and safe(legacyCharges) then
                        charges=tonumber(legacyCharges)
                        if charges then source='native+legacy-charges' end
                    end
                end
                return {active=true,remaining=left,charges=charges,
                    enchantID=safe(e.enchantID) and e.enchantID or nil,
                    icon=safe(e.enchantIconID) and e.enchantIconID or nil,source=source,kind=e.enchantType}
            end
            return {active=false,source='native'}
        end
    end
    if db.poison.method ~= 'native' and GetWeaponEnchantInfo then
        local ok,mh,mht,mhc,mhi,oh,oht,ohc,ohi=pcall(GetWeaponEnchantInfo)
        if ok and safe(mh) and safe(oh) then
            local present,left,charges,id
            if slot.key=='mh' then present,left,charges,id=mh,mht,mhc,mhi else present,left,charges,id=oh,oht,ohc,ohi end
            return {active=present==true,remaining=safe(left) and tonumber(left) and left/1000 or nil,
                charges=safe(charges) and charges or nil,enchantID=safe(id) and id or nil,source='legacy'}
        end
    end
    return {active=nil,source='unavailable'}
end
-- Bag enumeration intentionally runs on bag events / login, never on every 0.1s tracker tick.
local bagPoisons={}
local function scanBags()
    if not C_Container or not C_Container.GetContainerNumSlots or not C_Container.GetContainerItemInfo then return end
    local found={}
    for bag=0,4 do
        local ok,num=pcall(C_Container.GetContainerNumSlots,bag)
        if ok and type(num)=='number' then
            for index=1,num do
                local success,info=pcall(C_Container.GetContainerItemInfo,bag,index)
                if success and type(info)=='table' and safe(info.itemID) then
                    local name
                    if C_Item and C_Item.GetItemNameByID then local nOK,n=pcall(C_Item.GetItemNameByID,info.itemID); if nOK and safe(n) then name=n end end
                    if not name and C_Item and C_Item.GetItemInfo then local nOK,n=pcall(C_Item.GetItemInfo,info.itemID); if nOK and safe(n) then name=n end end
                    if type(name)=='string' then
                        for _,family in ipairs(types) do
                            if name==family or name:sub(1,#family+1)==family..' ' then
                                local set=found[family] or {}; found[family]=set
                                local rank=tonumber(name:match('(%d+)$')) or ({I=1,II=2,III=3,IV=4,V=5,VI=6,VII=7,VIII=8})[name:match('([IVX]+)$')] or 1
                                if not set.rank or rank>set.rank then
                                    set.id=info.itemID; set.name=name; set.rank=rank; set.icon=info.iconFileID; set.count=info.stackCount or 1; set.bag=bag; set.slot=index
                                elseif rank==set.rank then set.count=(set.count or 0)+(info.stackCount or 1) end
                            end
                        end
                    end
                end
            end
        end
    end
    bagPoisons=found
end
local function safeAssign(slot)
    if InCombatLockdown() then return false end
    local btn=slot.click
    if not btn then return false end
    local p=bagPoisons[db.poison[slot.key]]
    local location=p and p.bag and p.slot and (tostring(p.bag)..' '..tostring(p.slot)) or nil
    local method=db.poison.applyMethod or 'macro'
    -- Every secure action attribute is set out of combat. Both the base and
    -- explicit LeftButton variants are assigned: the Forever secure template
    -- may resolve a different spelling based on its click dispatch path.
    for _,key in ipairs({'type','type1','item','item1','macrotext','macrotext1','target-slot','target-slot1'}) do
        btn:SetAttribute(key,nil)
    end
    btn:SetAttribute('type2',nil)
    if location then
        if method=='macro' then
            -- A user-triggered secure macro: use poison from bag, then target the
            -- specific equipped weapon. Never run a macro from Lua OnClick.
            local macro='/use '..tostring(p.bag)..' '..tostring(p.slot)..'\n/use '..tostring(slot.inventory)
            btn:SetAttribute('type','macro')
            btn:SetAttribute('type1','macro')
            btn:SetAttribute('macrotext',macro)
            btn:SetAttribute('macrotext1',macro)
        else
            btn:SetAttribute('type','item')
            btn:SetAttribute('type1','item')
            btn:SetAttribute('item',location)
            btn:SetAttribute('item1',location)
            btn:SetAttribute('target-slot',slot.inventory)
            btn:SetAttribute('target-slot1',slot.inventory)
        end
    end
    return location~=nil
end
local function assignAll()
    if InCombatLockdown() then return end
    for _,s in ipairs(slots) do if s.click then safeAssign(s) end end
end
local function getIcon(slot, data)
    if data.active and data.icon then return data.icon end
    local item=bagPoisons[db.poison[slot.key]]
    return item and item.icon or 132273
end
-- Poison timer and charge indicators are independent: weapon charges are NOT enemy debuff stacks.
local function setPoisonVisual(slot, now)
    local f=slot.frame; if not f then return end
    local p=db.poison
    local data=status[slot.key] or {active=nil}
    local active=data.active
    local remaining=data.endAt and math.max(0,data.endAt-now) or data.remaining
    local charges=safe(data.charges) and tonumber(data.charges) or nil
    if previews.poison then
        -- Both hands show realistic, independent test values in preview.
        active=true
        remaining=(slot.key=='mh' and 120 or 260)-(GetTime()%(slot.key=='mh' and 120 or 260))
        charges=slot.key=='mh' and 42 or 16
    end
    local missing=active==false
    local lowTime=active and remaining and remaining<=p.warnAt
    local lowCharges=active and charges and charges>=0 and p.lowCharges>0 and charges<=p.lowCharges
    local color=missing and {1,.17,.17,1} or (lowTime or lowCharges) and {.95,.52,.12,1} or {.29,.85,.38,1}
    local present=hasWeapon(slot)
    f:SetShown(p.enabled and (present or previews.poison))
    if not f:IsShown() then return end
    f.icon:SetTexture(getIcon(slot,data))
    f.icon:SetVertexColor(missing and .52 or 1,missing and .45 or 1,missing and .45 or 1)
    f.iconBack:SetColorTexture(unpack(color))
    f.bar:SetStatusBarColor(unpack(color))
    f.warning:SetShown(p.warn and missing)
    local timeText=active==nil and '?' or missing and 'MISSING' or remaining and valueText(remaining) or 'ACTIVE'
    local chargeText=charges and charges>=0 and ('#'..math.floor(charges)) or '?'
    -- Never display speculative charges. '?' indicates API did not supply a readable count.
    f.timeText:SetText(p.showText and timeText or '')
    f.chargeText:SetText(p.showCharges and active and chargeText or '')
    if previews.poison then
        f.bar:SetMinMaxValues(0,1);f.bar:SetValue(math.max(0,remaining/(slot.key=='mh' and 120 or 260)))
    elseif active and data.total and remaining then
        f.bar:SetMinMaxValues(0,math.max(.01,data.total));f.bar:SetValue(remaining)
    elseif missing then f.bar:SetMinMaxValues(0,1);f.bar:SetValue(.08)
    else f.bar:SetMinMaxValues(0,1);f.bar:SetValue(active and 1 or .35) end
    -- Layout A uses only an icon: no separate progress bar. A standard Cooldown
    -- frame provides the optional radial timer without secure-action changes.
    if f.radial then
        local showRadial=p.style=='A' and p.iconTimer=='radial' and active and remaining and remaining>0
        if showRadial and data.total and data.total>0 and not previews.poison then
            local startAt=now+remaining-data.total
            if f.radial.lastStart~=startAt or f.radial.lastDuration~=data.total then
                f.radial:SetCooldown(startAt,data.total)
                f.radial.lastStart=startAt;f.radial.lastDuration=data.total
            end
            f.radial:Show()
        elseif showRadial and previews.poison then
            local duration=slot.key=='mh' and 120 or 260
            local startAt=now+remaining-duration
            if f.radial.lastStart~=startAt or f.radial.lastDuration~=duration then
                f.radial:SetCooldown(startAt,duration)
                f.radial.lastStart=startAt;f.radial.lastDuration=duration
            end
            f.radial:Show()
        else f.radial:Hide() end
    end
    if f.darken then
        local total=(previews.poison and (slot.key=='mh' and 120 or 260)) or data.total
        local fraction=total and remaining and total>0 and math.max(0,math.min(1,remaining/total)) or 1
        f.darken:SetAlpha((p.style=='A' and p.iconTimer=='darken' and active) and (1-fraction)*.85 or 0)
        f.darken:SetShown(p.style=='A' and p.iconTimer=='darken')
    end
end
local function refreshPoison()
    if not db then return end
    local now=GetTime()
    for _,s in ipairs(slots) do
        local data=readEnchantment(s)
        local prev=status[s.key]
        if data.active and data.remaining then
            if prev and prev.active and prev.enchantID==data.enchantID and prev.endAt and math.abs((prev.endAt-now)-data.remaining)<3 then
                data.endAt=prev.endAt; data.total=prev.total
            else data.endAt=now+data.remaining; data.total=data.remaining end
        end
        status[s.key]=data
        setPoisonVisual(s,now)
    end
end
local function layoutPoison()
    if not db or not slots[1].frame or InCombatLockdown() then return end
    local p=db.poison
    local icon=p.size
    local thinH=math.max(3,math.min(10,p.barHeight))
    local barH=p.style=='B' and math.max(18,p.barHeight) or thinH
    local w=math.max(40,p.barWidth)
    local vertical=p.vertical and p.style~='A'
    local side=p.iconSide=='right'
    for i,slot in ipairs(slots) do
        local f=slot.frame
        local onlyIcon=p.style=='A'
        local matched=p.style=='B'
        local iconH=matched and barH or icon
        -- Reserve external space for independent charges and time when requested.
        local reserveEnd=((p.showCharges and p.chargePlacement=='end') or (p.showText and p.timePlacement=='end')) and 60 or 0
        local reserveBottom=(p.showCharges and p.chargePlacement=='below') and 16 or 0
        if p.showText and p.timePlacement=='below' then reserveBottom=reserveBottom+16 end
        local contentW,contentH
        if onlyIcon then contentW=icon;contentH=icon
        elseif vertical then
            contentW=math.max(barH,matched and iconH or 0)
            contentH=w+(matched and iconH+2 or 0)
        else
            contentW=w+(matched and iconH+2 or 0)
            contentH=barH
        end
        local outerW=contentW+reserveEnd+8
        local outerH=contentH+reserveBottom+8
        f:SetSize(outerW,outerH);f:SetScale(p.scale)
        f:ClearAllPoints()
        local pos=p.positions and p.positions[slot.key]
        if not pos then
            local dx=(onlyIcon or vertical) and (i-1)*(icon+p.gap)*p.scale or 0
            local dy=(not onlyIcon and not vertical) and -(i-1)*(math.max(barH,icon)+p.gap)*p.scale or 0
            pos={x=p.x+dx,y=p.y+dy}
            p.positions=p.positions or {};p.positions[slot.key]=pos
        end
        -- v2 locations store the icon center (or the bar's upper-left anchor in C),
        -- NOT the center of a frame whose dimensions change with time/charge labels.
        -- Migrate saved beta.7 frame-center coordinates once using existing geometry.
        if not p.anchorVersion or p.anchorVersion<2 then
            local oldW=contentW+reserveEnd+8
            local oldH=contentH+reserveBottom+8
            local ix=4+iconH/2
            local iy=-4-iconH/2
            if matched and not vertical and side then ix=oldW-4-reserveEnd-iconH/2 end
            if matched and vertical and side then ix=oldW/2;iy=-4-iconH/2 end
            if not onlyIcon and not matched then ix=oldW/2;iy=-oldH/2 end
            pos.x=pos.x+(-oldW/2+ix)*p.scale
            pos.y=pos.y+(oldH/2+iy)*p.scale
        end
        -- Derive frame position from a stable per-hand anchor.
        local iconX=onlyIcon and 4+iconH/2 or matched and (vertical and 4+iconH/2 or (side and 4+w+2+iconH/2 or 4+iconH/2)) or (vertical and 4+barH/2 or 4+w/2)
        local iconY=onlyIcon and -4-iconH/2 or matched and (vertical and (side and -4-iconH/2 or -4-w-2-iconH/2) or -4-iconH/2) or (vertical and -4-w/2 or -4-barH/2)
        f:SetPoint('TOPLEFT',UIParent,'CENTER',pos.x/p.scale-iconX,pos.y/p.scale-iconY)
        f.iconBack:ClearAllPoints();f.iconBack:SetSize(onlyIcon and icon or iconH,onlyIcon and icon or iconH)
        f.bar:ClearAllPoints()
        f.bar:SetSize(vertical and barH or w,vertical and w or barH)
        f.bar:SetOrientation(vertical and 'VERTICAL' or 'HORIZONTAL')
        f.bar:SetReverseFill((vertical and not p.reverse) or (not vertical and p.reverse))
        if onlyIcon then
            f.iconBack:SetPoint('TOPLEFT',f,'TOPLEFT',4,-4)
            f.bar:SetPoint('CENTER',f.iconBack,'CENTER')
        elseif vertical then
            if matched then
                f.iconBack:SetPoint('TOPLEFT',f,'TOPLEFT',4,side and -4 or -(4+w+2))
                f.bar:SetPoint(side and 'TOP' or 'BOTTOM',f.iconBack,side and 'BOTTOM' or 'TOP',0,side and -2 or 2)
            else f.bar:SetPoint('TOPLEFT',f,'TOPLEFT',4,-4) end
        else
            if matched then
                -- Always position the icon independently of the extra label gutters.
                f.iconBack:SetPoint('TOPLEFT',f,'TOPLEFT',4+(side and w+2 or 0),-4)
                f.bar:SetPoint(side and 'RIGHT' or 'LEFT',f.iconBack,side and 'LEFT' or 'RIGHT',side and -2 or 2,0)
            else f.bar:SetPoint('TOPLEFT',f,'TOPLEFT',4,-4) end
        end
        f.icon:ClearAllPoints();f.icon:SetAllPoints(f.iconBack)
        f.warning:ClearAllPoints();f.warning:SetPoint('BOTTOMRIGHT',f.iconBack,'BOTTOMRIGHT',3,-3)
        f.radial:ClearAllPoints();f.radial:SetAllPoints(f.iconBack)
        f.darken:ClearAllPoints();f.darken:SetAllPoints(f.iconBack)
        f.timeText:ClearAllPoints();f.chargeText:ClearAllPoints();f.nameTag:ClearAllPoints()
        local main=onlyIcon and f.iconBack or f.bar
        local timePosition=p.timePlacement or 'center'
        if timePosition=='below' then f.timeText:SetPoint('TOP',main,'BOTTOM',0,-3)
        elseif timePosition=='end' then f.timeText:SetPoint('LEFT',main,'RIGHT',4,0)
        else f.timeText:SetPoint('CENTER',main,'CENTER') end
        if p.chargePlacement=='below' then
            f.chargeText:SetPoint('TOP',main,'BOTTOM',0,-3-(p.showText and timePosition=='below' and 15 or 0))
        elseif p.chargePlacement=='inside' then
            f.chargeText:SetPoint('BOTTOMRIGHT',main,'BOTTOMRIGHT',-2,2)
        else f.chargeText:SetPoint('LEFT',main,'RIGHT',4,0) end
        -- If both displays request the same space, avoid overlap by automatically
        -- placing time at the top and charges at the bottom of the icon/bar.
        if timePosition=='center' and p.chargePlacement=='inside' and p.showText and p.showCharges then
            f.timeText:ClearAllPoints();f.timeText:SetPoint('TOP',main,'TOP',0,-1)
            f.chargeText:ClearAllPoints();f.chargeText:SetPoint('BOTTOM',main,'BOTTOM',0,1)
        end
        if timePosition=='end' and p.chargePlacement=='end' and p.showText and p.showCharges then
            f.timeText:ClearAllPoints();f.timeText:SetPoint('BOTTOMLEFT',main,'BOTTOMRIGHT',4,1)
            f.chargeText:ClearAllPoints();f.chargeText:SetPoint('TOPLEFT',main,'TOPRIGHT',4,-1)
        end
        f.nameTag:SetPoint('TOPLEFT',f,'TOPLEFT',3,-2)
        f.iconBack:SetShown(onlyIcon or matched)
        f.icon:SetShown(onlyIcon or matched)
        f.iconBack:SetAlpha((onlyIcon and p.iconShape=='round') and 0 or 1)
        -- The icon's mask determines the silhouette; never draw a square frame behind it.
        f:SetBackdropColor(.035,.045,.06,onlyIcon and 0 or .14)
        f:SetBackdropBorderColor(.35,.4,.45,onlyIcon and 0 or .10)
        -- Round icon masking is optional; do not break clients lacking mask APIs.
        if f.roundMask then f.roundMask:SetShown(p.iconShape=='round' and onlyIcon)
            f.roundMask:SetAllPoints(f.icon)
        end
        f.bar:SetShown(not onlyIcon)
        f.barBackground:SetShown(not onlyIcon)
        f.nameTag:SetShown(p.style=='C')
        f.radial:SetShown(false)
        f:EnableMouse(true)
    end
    p.anchorVersion=2
    refreshPoison()
end
local function selectPoison(slot,family)
    if InCombatLockdown() then announce('Change poison assignments after combat.'); return end
    db.poison[slot.key]=family
    safeAssign(slot)
    if slot.popup then slot.popup:Hide() end
    R.Refresh()
end
local function showPicker(slot)
    if InCombatLockdown() then announce('Poison picker is unavailable in combat.'); return end
    local popup=slot.popup
    if not popup then
        popup=CreateFrame('Frame',nil,UIParent,'BackdropTemplate');slot.popup=popup
        popup:SetSize(210,245);popup:SetFrameStrata('DIALOG');popup:SetClampedToScreen(true)
        backdrop(popup)
        label(popup,'Select '..slot.name..' poison',13,-12)
        popup.choices={}
        for n,family in ipairs(types) do
            local choice=button(popup,family,10,-34-(n-1)*31,188,27,function() selectPoison(slot,family) end,
                'Select for '..slot.name..'. Left-click the weapon tracker to apply out of combat.')
            popup.choices[n]=choice
        end
        button(popup,'Close',68,-222,72,19,function() popup:Hide() end)
    end
    for n,family in ipairs(types) do
        local item=bagPoisons[family]
        popup.choices[n]:SetText(family..(item and (' ('..(item.count or 1)..')') or '  -'))
        popup.choices[n]:SetEnabled(item~=nil)
    end
    popup:ClearAllPoints();popup:SetPoint('TOPLEFT',slot.frame,'TOPRIGHT',6,0)
    popup:SetShown(not popup:IsShown())
end
local function createPoison()
    for _,slot in ipairs(slots) do
        local f=CreateFrame('Button','RMSPoison'..slot.name,UIParent,'SecureActionButtonTemplate,BackdropTemplate')
        slot.frame=f;slot.click=f
        f:RegisterForClicks('AnyUp')
        f:SetMovable(true); f:SetClampedToScreen(true); f:RegisterForDrag('LeftButton')
        f:SetScript('OnDragStart',function(self)
            if previews.poison and not InCombatLockdown() then self:StartMoving() end
        end)
        f:SetScript('OnDragStop',function(self)
            self:StopMovingOrSizing()
            if previews.poison and not InCombatLockdown() then
                local anchor=db.poison.style=='C' and self.bar or self.iconBack
                local x,y=anchor:GetCenter();local cx,cy=UIParent:GetCenter()
                if x and y and cx and cy then
                    db.poison.positions=db.poison.positions or {}
                    db.poison.positions[slot.key]={x=(x-cx)*self:GetEffectiveScale()/UIParent:GetEffectiveScale(),
                        y=(y-cy)*self:GetEffectiveScale()/UIParent:GetEffectiveScale()}
                    layoutPoison()
                end
            end
        end)
        f:SetFrameStrata('HIGH')
        backdrop(f,{.035,.045,.06,.14},{.35,.4,.45,.10})
        f.nameTag=f:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
        f.nameTag:SetText(slot.name)
        f.barBackground=f:CreateTexture(nil,'BACKGROUND')
        f.barBackground:SetColorTexture(.035,.045,.06,.86)
        f.iconBack=texture(f,{.2,.3,.2,1});f.iconBack:SetSize(32,32)
        f.icon=texture(f);f.icon:SetTexCoord(.08,.92,.08,.92)
        if f.CreateMaskTexture and f.icon.AddMaskTexture then
            local ok,mask=pcall(f.CreateMaskTexture,f,nil,'ARTWORK')
            if ok and mask then
                local applied=pcall(function()
                    mask:SetTexture('Interface\\CharacterFrame\\TempPortraitAlphaMask','CLAMPTOBLACKADDITIVE','CLAMPTOBLACKADDITIVE')
                    mask:SetAllPoints(f.icon)
                    f.icon:AddMaskTexture(mask)
                end)
                if applied then f.roundMask=mask;mask:Hide() end
            end
        end
        f.warning=f:CreateFontString(nil,'OVERLAY','GameFontNormalLarge');f.warning:SetText('|cffff2222!|r')
        f.bar=CreateFrame('StatusBar',nil,f);f.bar:SetStatusBarTexture(WHITE)
        f.bar:SetMinMaxValues(0,1)
        f.barBackground:SetAllPoints(f.bar)
        f.timeText=f:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
        f.chargeText=f:CreateFontString(nil,'OVERLAY','GameFontNormalSmall')
        f.chargeText:SetTextColor(1,.88,.43)
        f.radial=CreateFrame('Cooldown',nil,f,'CooldownFrameTemplate')
        if f.radial.SetDrawEdge then f.radial:SetDrawEdge(false) end
        f.radial:EnableMouse(false)
        if f.radial.SetDrawBling then f.radial:SetDrawBling(false) end
        if f.radial.SetSwipeTexture then
            -- The game's portrait alpha mask is circular where this API exists.
            pcall(f.radial.SetSwipeTexture,f.radial,'Interface\\CharacterFrame\\TempPortraitAlphaMask')
        end
        f.radial:Hide()
        f.darken=f:CreateTexture(nil,'OVERLAY')
        f.darken:SetColorTexture(0,0,0,1)
        f.darken:SetAlpha(0)
        f.darken:Hide()
        f:SetScript('OnMouseUp',function(_,which)
            if which=='RightButton' then showPicker(slot) end
        end)
        f:SetScript('OnEnter',function(self)
            GameTooltip:SetOwner(self,'ANCHOR_RIGHT')
            GameTooltip:SetText(slot.name..' poison')
            GameTooltip:AddLine('Left-click: apply '..(db.poison[slot.key] or 'poison')..' (out of combat)',1,1,1)
            GameTooltip:AddLine('Right-click: choose poison (out of combat)',.8,.8,.8)
            if status[slot.key] then GameTooltip:AddLine('Detection: '..status[slot.key].source,.5,.8,.8) end
            GameTooltip:Show()
        end)
        f:SetScript('OnLeave',function()GameTooltip:Hide()end)
        -- The secure action button itself stays clickable at all times; attribute changes are combat guarded.
    end
    layoutPoison();assignAll()
end
local comboStyles={'shadow','pips','daggers','gems','segments','runes'}
local function createCombo()
    comboFrame=CreateFrame('Frame','RMSComboVisual',UIParent)
    comboFrame:SetFrameStrata('HIGH');comboFrame:SetMovable(true);comboFrame:SetClampedToScreen(true)
    comboFrame:RegisterForDrag('LeftButton')
    comboFrame:SetScript('OnDragStart',function(self)if previews.combo then self:StartMoving()end end)
    comboFrame:SetScript('OnDragStop',function(self)
        self:StopMovingOrSizing();local x,y=self:GetCenter();local cx,cy=UIParent:GetCenter()
        if x and cx then db.arc.x=x-cx;db.arc.y=y-cy end; R.Refresh()
    end)
    comboFrame.pips={}
    for i=1,5 do
        local p=CreateFrame('Frame',nil,comboFrame)
        local back=texture(p,{.09,.10,.13,.8},'BACKGROUND');back:SetAllPoints()
        local lit=texture(p,{.7,.3,1,1});lit:SetAllPoints()
        local text=p:CreateFontString(nil,'OVERLAY','GameFontNormalSmall');text:SetPoint('CENTER');text:SetText('◆')
        comboFrame.pips[i]={frame=p,back=back,lit=lit,text=text}
    end
    comboFrame:Hide()
end
local function comboLayout()
    if not comboFrame or not db.arc then return end
    local a=db.arc
    local style=a.visualStyle or 'shadow'
    local size=math.max(8,math.min(80,(a.height or 40)*.65))
    local vertical=a.vertical==true
    comboFrame:SetScale(a.scale or 1)
    -- Static combo art is snapped to physical pixels; this is intentionally
    -- different from fractional timer animation. Use one pitch consistently
    -- so the final pip does not drift from the first at non-100% UI scales.
    local px=(RMSPixelRender and RMSPixelRender.Pixel and RMSPixelRender.Pixel(comboFrame)) or (1/math.max(.01,comboFrame:GetEffectiveScale()))
    local function snap(n) return math.floor(n/px+.5)*px end
    local pointW=math.max(px,snap(size*(style=='pips' and .85 or 1)))
    local pointH=math.max(px,snap(size*(style=='pips' and .85 or style=='segments' and .62 or 1)))
    local gap=math.max(0,snap(a.spacing or 4))
    local pitchW=pointW+gap
    local pitchH=pointH+gap
    local width=vertical and pointW or 5*pointW+4*gap
    local height=vertical and 5*pointH+4*gap or pointH
    comboFrame:SetSize(width,height)
    comboFrame:ClearAllPoints()
    comboFrame:SetPoint('CENTER',UIParent,'CENTER',(a.x or 0)/(a.scale or 1),(a.y or 0)/(a.scale or 1))
    comboFrame:EnableMouse(previews.combo==true)
    for i,p in ipairs(comboFrame.pips) do
        local f=p.frame
        f:SetSize(pointW,pointH)
        f:ClearAllPoints()
        f:SetPoint('TOPLEFT',comboFrame,'TOPLEFT',vertical and 0 or (i-1)*pitchW,vertical and -(i-1)*pitchH or 0)
        p.lit:SetVertexColor(unpack(a.color or {.68,.29,1}))
        p.text:Hide()
        local path='Interface\\AddOns\\ForeverRogueAlerts\\Combo\\'..style..'_'
        p.back:SetTexture(path..'empty')
        p.lit:SetTexture(path..'lit')
        -- Optional on newer clients. Avoid relying on this API in Forever.
        for _,tex in ipairs({p.back,p.lit}) do
            if tex.SetSnapToPixelGrid then pcall(tex.SetSnapToPixelGrid,tex,true) end
        end
        p.back:Show();p.lit:Show()
    end
end
function R.UpdateCombo(test,hasTarget,a)
    if not comboFrame or not a then return end
    local show=(a.visualStyle or 'shadow')~='shadow' and (test or previews.combo or (a.enabled and hasTarget))
    comboFrame:SetShown(show);comboFrame:EnableMouse(test)
    if not show then return end
    local count=(test or previews.combo) and 3 or GetComboPoints('player','target')
    local secret=not safe(count)
    for i,p in ipairs(comboFrame.pips) do
        local point=a.reverseFill and (6-i) or i
        local lit
        if secret then
            -- Restricted combo resource: let a native curve evaluate alpha; no branching on secret values.
            local curve=p.curve
            if not curve and C_CurveUtil and C_CurveUtil.CreateCurve then
                curve=C_CurveUtil.CreateCurve();curve:AddPoint((point-.75)/5,0);curve:AddPoint((point-.25)/5,1);p.curve=curve
            end
            if curve then
                local ok,alpha=pcall(UnitPowerPercent,'player',Enum.PowerType.ComboPoints,false,curve)
                lit=ok and safe(alpha) and alpha or 0
            else lit=0 end
        else lit=(count or 0)>=point and 1 or 0 end
        p.lit:SetAlpha(lit);p.text:SetAlpha(lit)
    end
end
-- Settings UI uses only mutable data outside protected combat paths.
local function writeValue(key,value,skipMenu)
    if section=='Energy Bar' then
        if _G.RogueMiniSuiteEnergy then _G.RogueMiniSuiteEnergy.Configure(key,value) end
    elseif section=='Ability Timers' then
        if _G.RogueMiniSuiteAbilityTimers then _G.RogueMiniSuiteAbilityTimers.Configure(key,value) end
    elseif section=='Swing Timers' or section=='Bleed Timers' then
        local keyname=section=='Swing Timers' and 'swing' or 'bleed'
        if _G.RogueMiniSuiteCombatTimers then _G.RogueMiniSuiteCombatTimers.Configure(keyname,key,value) end
    elseif section=='Combo Points' then db.arc[key]=value; comboLayout(); if _G.RogueMiniSuiteCore then _G.RogueMiniSuiteCore.PlaceArc() end
    elseif section=='Poison Tracker' then
        if InCombatLockdown() and (key=='scale' or key=='style' or key=='vertical' or key=='iconSide' or key=='size' or key=='barWidth' or key=='barHeight' or key=='timePlacement' or key=='chargePlacement') then
            announce('Layout changes are locked during combat.');return end
        db.poison[key]=value;layoutPoison()
    elseif section=='Riposte' or section=='Shank' or section=='Slice and Dice' then
        local k=section=='Riposte' and 'riposte' or section=='Shank' and 'shank' or 'snd'
        db[k][key]=value
        if _G.RogueMiniSuiteCore then _G.RogueMiniSuiteCore.Place(k) end
    end
    if not skipMenu then R.Refresh() end
end
local function fieldRow(panel,y,title,key,min,max,step,current,tip)
    label(panel,title,18,y)
    local edit=CreateFrame('EditBox',nil,panel,'InputBoxTemplate')
    edit:SetSize(58,22);edit:SetPoint('TOPLEFT',panel,'TOPLEFT',405,y+5)
    edit:SetAutoFocus(false);edit:SetText(('%g'):format(current))
    local slid=CreateFrame('Slider',nil,panel,'OptionsSliderTemplate')
    slid:SetPoint('TOPLEFT',panel,'TOPLEFT',185,y-1)
    slid:SetSize(155,18);slid:SetMinMaxValues(min,max)
    -- Do not rebuild the panel on drag: it would destroy the slider mid-interaction.
    slid:SetValueStep(step);slid:SetObeyStepOnDrag(false)
    slid:SetValue(current)
    if slid.Low then slid.Low:SetText('') end
    if slid.High then slid.High:SetText('') end
    if slid.Text then slid.Text:SetText('') end
    local changing=false
    local function update(v,fromSlider)
        if changing then return end
        changing=true
        v=math.max(min,math.min(max,min+math.floor((v-min)/step+.5)*step))
        current=v
        edit:SetText(('%g'):format(v))
        if not fromSlider then slid:SetValue(v) end
        writeValue(key,v,true)
        changing=false
    end
    edit:SetScript('OnEnterPressed',function(self)
        local n=tonumber(self:GetText());if n then update(n,false) end
        self:ClearFocus()
    end)
    edit:SetScript('OnEscapePressed',function(self) self:ClearFocus();self:SetText(('%g'):format(current)) end)
    button(panel,'-',349,y+4,23,22,function()update(current-step,false)end)
    button(panel,'+',375,y+4,23,22,function()update(current+step,false)end)
    slid:SetScript('OnValueChanged',function(self,v)
        if panel:IsShown() then update(v,true) end
    end)
    if tip then
        local q=label(panel,'(?)',148,y);q:SetTextColor(.65,.83,.9)
        local hit=CreateFrame('Frame',nil,panel);hit:SetSize(30,20);hit:SetPoint('TOPLEFT',panel,'TOPLEFT',140,y+4)
        hit:EnableMouse(true)
        hit:SetScript('OnEnter',function(self)
            GameTooltip:SetOwner(self,'ANCHOR_RIGHT');GameTooltip:SetText(title)
            GameTooltip:AddLine(tip,1,1,1,true);GameTooltip:Show()
        end)
        hit:SetScript('OnLeave',function()GameTooltip:Hide()end)
    end
end
local function cycleRow(parent,y,labelText,values,selected,cb,help)
    label(parent,labelText,18,y)
    local selectedButton=button(parent,tostring(selected or values[1])..'  v',190,y+4,274,23,nil,help)
    local popup=CreateFrame('Frame',nil,parent,'BackdropTemplate')
    popup:SetFrameStrata('FULLSCREEN_DIALOG');popup:SetFrameLevel(parent:GetFrameLevel()+20)
    if y < -280 then
        popup:SetPoint('BOTTOMLEFT',selectedButton,'TOPLEFT',0,2)
    else
        popup:SetPoint('TOPLEFT',selectedButton,'BOTTOMLEFT',0,-2)
    end
    popup:SetSize(274,#values*25+9)
    backdrop(popup,{.075,.09,.12,.99},{.56,.50,.34,1})
    for i,v in ipairs(values) do
        local entry=button(popup,tostring(v),6,-5-(i-1)*25,262,23,function()
            popup:Hide();if activeDropdown==popup then activeDropdown=nil end;cb(v)
        end)
        if v==selected then
            entry._selected=true
            entry:SetBackdropColor(.34,.40,.44,1)
            entry:SetBackdropBorderColor(.86,.70,.31,1)
            -- Selected row is indicated by its grey-blue highlight and gold border.
        end
    end
    popup:Hide()
    selectedButton:SetScript('OnClick',function()
        if activeDropdown and activeDropdown~=popup then activeDropdown:Hide() end
        if popup:IsShown() then popup:Hide();activeDropdown=nil
        else popup:Show();activeDropdown=popup end
    end)
    parent:HookScript('OnHide',function()popup:Hide();if activeDropdown==popup then activeDropdown=nil end end)
end
-- Non-interactive screen-positioning grid. Values are in physical screen pixels;
-- textures are reused as spacing changes and do not intercept mouse actions.
local positioningTargets={
 {label='Riposte',module='riposte',type='core',key='riposte'},
 {label='Shank',module='shank',type='core',key='shank'},
 {label='Slice and Dice',module='snd',type='core',key='snd'},
 {label='Ability Timers',module='abilities',type='abilities'},
 {label='Combo Points / Shadow Arc',module='combo',type='arc'},
 {label='Swing - Main Hand',module='swing',type='row',key='mh'},
 {label='Swing - Off Hand',module='swing',type='row',key='oh'},
 {label='Bleed - Rupture',module='bleed',type='row',key='rupture'},
 {label='Bleed - Garrote',module='bleed',type='row',key='garrote'},
 {label='Energy Bar',module='energy',type='energy'},
}
local targetLabels={}
for _,entry in ipairs(positioningTargets) do targetLabels[#targetLabels+1]=entry.label end
local function chosenTarget()
 local selected=db and db.positioning and db.positioning.selected
 for _,target in ipairs(positioningTargets) do
  if selected==target.label then return target end
 end
 return positioningTargets[1]
end
local function physicalPixel()
 local scale=UIParent:GetEffectiveScale()
 return scale and scale>0 and 1/scale or 1
end
local function updateGrid()
 if not db then return end
 if not positioningGrid then
  positioningGrid=CreateFrame('Frame','RMSPositioningGrid',UIParent)
  positioningGrid:SetAllPoints(UIParent)
  positioningGrid:SetFrameStrata('LOW')
  positioningGrid:SetFrameLevel(1)
  positioningGrid:EnableMouse(false)
  positioningGrid:SetScript('OnSizeChanged',function() if db then updateGrid() end end)
  gridLines={}
 end
 local cfg=db.positioning
 if not cfg.grid or InCombatLockdown() then positioningGrid:Hide();return end
 local pixel=physicalPixel();local step=math.max(8,math.min(200,cfg.spacing or 32))*pixel
 local w,h=UIParent:GetWidth(),UIParent:GetHeight()
 if not w or not h or w==0 or h==0 then return end
 local needed=0
 -- Center the grid on UIParent so the central axes remain useful at any size.
 local function addLine(vertical,dist)
  needed=needed+1
  if needed>1100 then return end
  local t=gridLines[needed]
  if not t then
   t=positioningGrid:CreateTexture(nil,'ARTWORK');t:SetTexture(WHITE)
   gridLines[needed]=t
  end
  t:ClearAllPoints()
  local axis=math.abs(dist)<pixel*.5
  if vertical then
   t:SetPoint('CENTER',UIParent,'CENTER',dist,0)
   t:SetSize(pixel,h)
  else
   t:SetPoint('CENTER',UIParent,'CENTER',0,dist)
   t:SetSize(w,pixel)
  end
  if axis then t:SetColorTexture(.94,.72,.26,.50)
  else t:SetColorTexture(.55,.67,.76,.20) end
  t:Show()
 end
 for i=-math.floor(w/(2*step)),math.floor(w/(2*step)) do addLine(true,i*step) end
 for i=-math.floor(h/(2*step)),math.floor(h/(2*step)) do addLine(false,i*step) end
 for i=needed+1,#gridLines do gridLines[i]:Hide() end
 positioningGrid:Show()
end
-- Move a specific tracker one physical screen pixel, preserving every other
-- tracker and all visual geometry. Never move or mutate protected UI in combat.
function R.NudgeSelected(dx,dy)
 if InCombatLockdown() then announce('Fine positioning is unavailable in combat.');return end
 local item=chosenTarget();local pixel=physicalPixel()
 dx=dx*pixel;dy=dy*pixel
 if item.type=='core' then
  local c=db[item.key];if not c then return end
  local core=_G.RogueMiniSuiteCore
  if core and core.NudgePixel then
   core.NudgePixel(item.key,dx/pixel,dy/pixel)
  else
   c.x=(c.x or 0)+dx;c.y=(c.y or 0)+dy
   if core then core.Place(item.key) end
  end
 elseif item.type=='arc' then
  local a=db.arc;a.x=(a.x or 0)+dx;a.y=(a.y or 0)+dy
  if _G.RogueMiniSuiteCore then _G.RogueMiniSuiteCore.PlaceArc() end
  comboLayout()
 elseif item.type=='poison' then
  local c=db.poison;c.positions=c.positions or {}
  local pos=c.positions[item.key]
  if not pos then
   -- Establish the same default anchor that layoutPoison uses.
   layoutPoison();pos=c.positions[item.key]
  end
  if not pos then return end
  pos.x=(pos.x or 0)+dx;pos.y=(pos.y or 0)+dy
  layoutPoison()
 elseif item.type=='row' then
  if _G.RogueMiniSuiteCombatTimers then
   _G.RogueMiniSuiteCombatTimers.NudgeRow(item.module,item.key,dx,dy)
  end
 elseif item.type=='energy' then
  local c=db.energy;if not c then return end
  c.x=(c.x or 0)+dx/(c.scale or 1)
  c.y=(c.y or 0)+dy/(c.scale or 1)
  if _G.RogueMiniSuiteEnergy then _G.RogueMiniSuiteEnergy.Configure('x',c.x) end
 elseif item.type=='abilities' then
  if _G.RogueMiniSuiteAbilityTimers then
   _G.RogueMiniSuiteAbilityTimers.Nudge(dx/pixel,dy/pixel)
  end
 end
end
function R.PreviewSelected()
 local target=chosenTarget()
 if not previews[target.module] then R.Preview(target.module) end
end

-- Forward declaration: dropdown callbacks are created before rebuild is defined.
local rebuild
local function numberEntry(panel,x,y,width,current,minValue,maxValue,step,onCommit,help)
    local edit=CreateFrame('EditBox',nil,panel,'InputBoxTemplate')
    edit:SetSize(width,22);edit:SetPoint('TOPLEFT',panel,'TOPLEFT',x,y)
    edit:SetAutoFocus(false);edit:SetText(tostring(current))
    edit:SetScript('OnEnterPressed',function(self)
        local raw=tonumber(self:GetText())
        if raw then
            local v=math.floor(math.max(minValue,math.min(maxValue,raw))/step+.5)*step
            v=math.max(minValue,math.min(maxValue,v))
            onCommit(v)
        end
        self:ClearFocus()
    end)
    edit:SetScript('OnEscapePressed',function(self)self:SetText(tostring(current));self:ClearFocus()end)
    if help then edit:SetScript('OnEnter',function(self)
        GameTooltip:SetOwner(self,'ANCHOR_RIGHT');GameTooltip:SetText(help);GameTooltip:Show()
    end);edit:SetScript('OnLeave',function()GameTooltip:Hide()end) end
    return edit
end
local function addPage(panel)
    local p=db.poison;local a=db.arc
    label(panel,section,17,-15,'GameFontNormalLarge')
    if section=='Poison Tracker' then
        cycleRow(panel,-53,'Tracker layout',{'A','B','C'},p.style,function(v)writeValue('style',v)end,
            'A: icon-only countdown. B: icon matches bar height. C: minimal MH/OH bars without icons.')
        if p.style=='A' then
            cycleRow(panel,-86,'Icon timer',{'radial','darken','none'},p.iconTimer,function(v)writeValue('iconTimer',v)end,
                'Radial: clockwise cooldown overlay. Darken: icon gradually darkens as coating expires. None: no graphic countdown.')
            cycleRow(panel,-119,'Icon shape',{'square','round'},p.iconShape,function(v)writeValue('iconShape',v)end)
        else
            cycleRow(panel,-86,'Bar orientation',{'Horizontal','Vertical'},p.vertical and 'Vertical' or 'Horizontal',function(v)writeValue('vertical',v=='Vertical')end)
            cycleRow(panel,-119,'Fill direction',{'Normal','Reversed'},p.reverse and 'Reversed' or 'Normal',function(v)writeValue('reverse',v=='Reversed')end)
            if p.style=='B' then
                cycleRow(panel,-152,'Icon placement',{'left','right'},p.iconSide,function(v)writeValue('iconSide',v)end,'Icon height automatically matches bar thickness.')
            end
        end
        fieldRow(panel,-187,'Tracker scale','scale',.5,2.5,.05,p.scale,'Change overall size, without changing saved MH/OH anchors.')
        if p.style=='A' then fieldRow(panel,-222,'Icon size','size',18,72,1,p.size,'Icon is the timer; there is no separate progress bar.')
        else
            fieldRow(panel,-222,'Bar length','barWidth',40,300,2,p.barWidth,'Length of the bar.')
            fieldRow(panel,-257,'Bar thickness','barHeight',5,40,1,p.barHeight,
                'In layout B icon height follows bar thickness. In C thin bars are capped at 10 pixels.')
        end
        local displayY=p.style=='A' and -261 or -295
        cycleRow(panel,displayY,'Time position',{'center','below','end'},p.timePlacement,function(v)writeValue('timePlacement',v)end,
            'Where remaining time appears. Independent of poison charges.')
        cycleRow(panel,displayY-34,'Charge position',{'end','inside','below'},p.chargePlacement,function(v)writeValue('chargePlacement',v)end,
            'End: outside at the far end. Inside: inside icon/bar. Below: separate line. Charges are the weapon-coating charges, not enemy debuff stacks.')
        local controlY=p.style=='A' and -335 or -365
        button(panel,p.showText and 'Time: ON' or 'Time: OFF',18,controlY,117,24,function()p.showText=not p.showText;R.Refresh()end)
        button(panel,p.showCharges and 'Charges: ON' or 'Charges: OFF',143,controlY,140,24,function()p.showCharges=not p.showCharges;R.Refresh()end)
        button(panel,p.enabled and 'Tracker: ON' or 'Tracker: OFF',291,controlY,166,24,function()p.enabled=not p.enabled;R.Refresh()end)
        button(panel,'Move MH / OH · Preview',18,controlY-34,242,24,function()R.Preview('poison')end,
            'Simulated MH/OH durations and charges. Drag each weapon independently to position them.')
        button(panel,'Low charges: +5',269,controlY-34,124,24,function()
            p.lowCharges=((p.lowCharges or 0)+5)%201;R.Refresh()
        end,'Click for five-charge steps, or type an exact number in the field to the right. 0 disables the warning.')
        numberEntry(panel,402,controlY-34,52,p.lowCharges or 0,0,999,1,function(v)p.lowCharges=v;R.Refresh()end,
            'Exact charge warning threshold (0-999). Enter to save.')
        button(panel,'Expiry: +30s',18,controlY-69,165,23,function()
            p.warnAt=((p.warnAt or 0)+30)%3601;R.Refresh()
        end,'Click for 30-second increments, or enter the exact seconds at right. 0 disables the warning.')
        numberEntry(panel,194,controlY-69,65,p.warnAt or 0,0,86400,1,function(v)p.warnAt=v;R.Refresh()end,
            'Exact expiry warning threshold in seconds (0-86400). Enter to save.')
    elseif section=='Energy Bar' then
        local e=db.energy
        button(panel,e.enabled and 'Energy bar: ON' or 'Energy bar: OFF',18,-62,215,26,function()writeValue('enabled',not e.enabled)end)
        button(panel,e.smooth and 'Smooth fill: ON' or 'Smooth fill: OFF',245,-62,215,26,function()writeValue('smooth',not e.smooth)end,
            'Native StatusBar interpolation, safe for restricted Energy values. No guessed regeneration.')
        fieldRow(panel,-109,'Bar width','width',40,400,1,e.width,'Width in UI pixels.')
        fieldRow(panel,-145,'Bar height','height',4,60,1,e.height,'Thickness in UI pixels.')
        fieldRow(panel,-181,'Scale','scale',.5,2.5,.05,e.scale,'Independent energy tracker scale.')
        cycleRow(panel,-220,'Fill direction',{'Normal','Reversed'},e.reverse and 'Reversed' or 'Normal',function(v)writeValue('reverse',v=='Reversed')end)
        cycleRow(panel,-256,'Energy text',{'value','percent','none'},e.showText and e.textMode or 'none',function(v)
            e.showText=v~='none';writeValue('textMode',v=='none' and 'value' or v)
        end,'Raw Energy values may be secret; text is passed directly to the WoW UI, not calculated by the addon.')
        button(panel,'Energy color',18,-310,210,26,function()
            local picker=ColorPickerFrame;local old={unpack(e.color)}
            picker:SetupColorPickerAndShow({r=old[1],g=old[2],b=old[3],hasOpacity=false,
                swatchFunc=function()writeValue('color',{picker:GetColorRGB()})end,
                cancelFunc=function()writeValue('color',old)end})
        end)
        button(panel,e.border and 'Border: ON' or 'Border: OFF',240,-310,216,26,function()writeValue('border',not e.border)end)
        button(panel,'Move / Preview energy bar',18,-359,290,27,function()R.Preview('energy')end,
            'Unlock and show animated example Energy values without reading combat information.')
    elseif section=='Swing Timers' or section=='Bleed Timers' then
        local module=section=='Swing Timers' and 'swing' or 'bleed'
        local t=db[module]
        if not t then label(panel,'Module still initializing',18,-70);return end
        cycleRow(panel,-52,'Visual layout',{'A','B','C'},t.style,function(v)writeValue('style',v)end,'A: classic independent bars. B: compact paired bars without outer panel. C: simple unlabelled filled bars with configurable 1-pixel edges.')
        cycleRow(panel,-82,'Orientation',{'Horizontal','Vertical'},t.vertical and 'Vertical' or 'Horizontal',function(v)writeValue('vertical',v=='Vertical')end,'Changes bar orientation and group arrangement.')
        cycleRow(panel,-112,'Fill direction',{'Normal','Reversed'},t.reverse and 'Reversed' or 'Normal',function(v)writeValue('reverse',v=='Reversed')end,'Reverse countdown fill direction.')
        if module=='bleed' then
            cycleRow(panel,-142,'Bar text',{'time','name','none'},t.bleedTextMode or 'time',function(v)
                t.bleedTextMode=v;writeValue('text',v=='none' and 'none' or 'remaining')
            end,'Time: remaining bleed duration; Name: Rupture or Garrote; None: hide text.')
        else
            cycleRow(panel,-142,'Timer numbers',{'remaining','elapsed','both','none'},t.text,function(v)writeValue('text',v)end,'Show remaining seconds, elapsed seconds, both, or hide numbers.')
        end
        fieldRow(panel,-181,'Overall scale','scale',.5,2.5,.05,t.scale,'Scales this module independently; +/- adjusts by five percent.')
        fieldRow(panel,-214,'Bar length','width',40,350,2,t.width,'Length of each swing or bleed bar.')
        fieldRow(panel,-247,'Bar thickness','height',4,45,1,t.height,'Thickness in UI units.')
        fieldRow(panel,-280,'Spacing','spacing',0,40,1,t.spacing,'Gap between two timer bars.')
        fieldRow(panel,-313,module=='swing' and 'Red warning (s)' or 'Warning threshold','warning',0,module=='swing' and 2 or 15,module=='swing' and .1 or .5,t.warning,module=='swing' and 'When less than this many seconds remain, the fill turns red. Set to zero to disable it. The white line follows the current fill boundary.' or 'Changes color near bleed expiry. Set to zero to disable.')
        button(panel,t.enabled and 'Enabled' or 'Disabled',18,-351,102,23,function()writeValue('enabled',not t.enabled)end,'Enable this module independently.')
        button(panel,t.icons and 'Icons ON' or 'Icons OFF',126,-351,100,23,function()writeValue('icons',not t.icons)end,'Show or hide spell/weapon icons.')
        button(panel,t.labels and 'Labels ON' or 'Labels OFF',232,-351,100,23,function()writeValue('labels',not t.labels)end,'Display MH/OH or spell names. Compact layout C is deliberately text-free.')
        button(panel,'Move / Preview',338,-351,120,23,function()R.Preview(module)end)
        if module=='bleed' then
            button(panel,t.rupture and 'Rupture ON' or 'Rupture OFF',18,-387,108,23,function()writeValue('rupture',not t.rupture)end)
            button(panel,t.garrote and 'Garrote ON' or 'Garrote OFF',131,-387,108,23,function()writeValue('garrote',not t.garrote)end)
            button(panel,t.unknown and 'Unknown bleeds: SHOW' or 'Unknown bleeds: HIDE',244,-387,214,23,function()writeValue('unknown',not t.unknown)end,'When Forever cannot read a bleed expiration, SHOW displays an UNKNOWN placeholder on your target; HIDE removes that placeholder. Neither mode invents a remaining duration. This does not change actual bleed detection.')
            button(panel,'Rupture color',18,-415,140,22,function()
                local color=t.ruptureColor;ColorPickerFrame:SetupColorPickerAndShow({r=color[1],g=color[2],b=color[3],hasOpacity=false,swatchFunc=function()t.ruptureColor={ColorPickerFrame:GetColorRGB()};_G.RogueMiniSuiteCombatTimers.Refresh()end})
            end)
            button(panel,'Garrote color',164,-415,140,22,function()
                local color=t.garroteColor;ColorPickerFrame:SetupColorPickerAndShow({r=color[1],g=color[2],b=color[3],hasOpacity=false,swatchFunc=function()t.garroteColor={ColorPickerFrame:GetColorRGB()};_G.RogueMiniSuiteCombatTimers.Refresh()end})
            end)
            button(panel,t.onlyMine and 'My bleeds only' or 'All casters',310,-415,147,22,function()writeValue('onlyMine',not t.onlyMine)end,'Track only your own bleed debuffs, when source information is readable.')
            button(panel,t.tickLines~=false and 'Expected ticks: ON' or 'Expected ticks: OFF',18,-449,208,24,function()
                writeValue('tickLines',t.tickLines==false)
            end,'Show predicted Rupture ticks every 2s and Garrote ticks every 3s. Lines are based on readable aura timing, NOT confirmed damage events. No fake tick timing is shown when duration is unavailable.')
            button(panel,'Tick line color',240,-449,218,24,function()
                local old={unpack(t.tickLineColor or {.90,.85,.66})}
                ColorPickerFrame:SetupColorPickerAndShow({r=old[1],g=old[2],b=old[3],hasOpacity=false,
                    swatchFunc=function()
                        writeValue('tickLineColor',{ColorPickerFrame:GetColorRGB()})
                    end,
                    cancelFunc=function()writeValue('tickLineColor',old)end})
            end,'Change the color of the thin predicted bleed tick lines. These are visual predictions, not observed combat-log ticks.')
            button(panel,'Text position: '..(t.textPosition or 'center'),18,-479,218,24,function()
                local choices={'left','center','right'};local current=t.textPosition or 'center'
                for i,v in ipairs(choices) do if v==current then writeValue('textPosition',choices[i%3+1]);break end end
            end,'Choose left, center or right for bleed text. Clicking cycles through the three positions.')
        else
            button(panel,t.mh==false and 'MH: OFF' or 'MH: ON',18,-384,140,23,function()writeValue('mh',t.mh==false)end,
                'Enable or disable the main-hand swing timer independently.')
            button(panel,t.oh==false and 'OH: OFF' or 'OH: ON',164,-384,140,23,function()writeValue('oh',t.oh==false)end,
                'Enable or disable the off-hand swing timer independently.')
            button(panel,'MH color',18,-414,140,23,function()
                local color=t.mhColor;ColorPickerFrame:SetupColorPickerAndShow({r=color[1],g=color[2],b=color[3],hasOpacity=false,swatchFunc=function()t.mhColor={ColorPickerFrame:GetColorRGB()};_G.RogueMiniSuiteCombatTimers.Refresh()end})
            end)
            button(panel,'OH color',164,-414,140,23,function()
                local color=t.ohColor;ColorPickerFrame:SetupColorPickerAndShow({r=color[1],g=color[2],b=color[3],hasOpacity=false,swatchFunc=function()t.ohColor={ColorPickerFrame:GetColorRGB()};_G.RogueMiniSuiteCombatTimers.Refresh()end})
            end)
            if t.style=='C' then
                button(panel,'1px edge color',310,-384,148,23,function()
                    local color=t.thinBorderColor or {.62,.69,.76}
                    local old={unpack(color)}
                    ColorPickerFrame:SetupColorPickerAndShow({r=old[1],g=old[2],b=old[3],hasOpacity=false,
                        swatchFunc=function()
                            t.thinBorderColor={ColorPickerFrame:GetColorRGB()}
                            _G.RogueMiniSuiteCombatTimers.Layout('swing')
                        end,
                        cancelFunc=function()
                            t.thinBorderColor=old
                            _G.RogueMiniSuiteCombatTimers.Layout('swing')
                        end})
                end,'Changes the 1-pixel edge on each minimal swing bar without changing its fill.')
            end
        end
    elseif section=='Combo Points' then
        cycleRow(panel,-58,'Visual style',comboStyles,a.visualStyle or 'shadow',function(v)writeValue('visualStyle',v)end,'Shadow preserves the original arc, other styles use lightweight graphical elements.')
        cycleRow(panel,-92,'Orientation',{'Horizontal','Vertical'},a.vertical and 'Vertical' or 'Horizontal',function(v)writeValue('vertical',v=='Vertical')end)
        cycleRow(panel,-126,'Fill order',{'Normal','Reversed'},a.reverseFill and 'Reversed' or 'Normal',function(v)writeValue('reverseFill',v=='Reversed')end)
        fieldRow(panel,-164,'Scale','scale',.25,4,.05,a.scale or 1,'Scales the entire display in five-percent increments.')
        fieldRow(panel,-201,'Height / pip size','height',8,300,2,a.height or 40,'Adjusts arc height or individual pip size.')
        fieldRow(panel,-238,'Spacing','spacing',0,30,1,a.spacing or 4,'Gap between five points in non-arc styles.')
        fieldRow(panel,-275,'Arc width','width',20,500,5,a.width or 150,'Only used by the original Shadow Arc.')
        fieldRow(panel,-312,'Arc rotation','rotation',0,360,5,a.rotation or 0,'Only used by the original Shadow Arc.')
        button(panel,a.enabled and 'Enabled' or 'Disabled',18,-357,120,25,function()a.enabled=not a.enabled;R.Refresh()end)
        button(panel,'Change Color',148,-357,125,25,function()
            local picker=ColorPickerFrame;local old={unpack(a.color)}
            picker:SetupColorPickerAndShow({r=old[1],g=old[2],b=old[3],hasOpacity=false,
                swatchFunc=function()a.color={picker:GetColorRGB()};R.Refresh()end,
                cancelFunc=function()a.color=old;R.Refresh()end})
        end)
        button(panel,'Move combo display',284,-357,176,25,function()R.Preview('combo')end)
    elseif section=='General' then
        label(panel,'Screen alignment',18,-53,'GameFontNormal')
        local cfg=db.positioning
        button(panel,cfg.grid and 'Grid: ON' or 'Grid: OFF',18,-74,145,25,function()
            cfg.grid=not cfg.grid;updateGrid();rebuild()
        end,'Draws a non-interactive grid over the screen. Automatically hidden during combat.')
        label(panel,'Grid cell size (pixels)',18,-116)
        local value=label(panel,tostring(cfg.spacing)..' px',405,-116)
        local cellSlider=CreateFrame('Slider',nil,panel,'OptionsSliderTemplate')
        cellSlider:SetPoint('TOPLEFT',panel,'TOPLEFT',185,-111)
        cellSlider:SetSize(155,18);cellSlider:SetMinMaxValues(8,120)
        cellSlider:SetValueStep(1);cellSlider:SetObeyStepOnDrag(false);cellSlider:SetValue(cfg.spacing)
        if cellSlider.Low then cellSlider.Low:SetText('') end
        if cellSlider.High then cellSlider.High:SetText('') end
        if cellSlider.Text then cellSlider.Text:SetText('') end
        local function setGridSpacing(v)
            v=math.floor(math.max(8,math.min(120,v))+.5)
            cfg.spacing=v;value:SetText(v..' px');updateGrid()
        end
        cellSlider:SetScript('OnValueChanged',function(_,v) setGridSpacing(v) end)
        button(panel,'-',348,-107,23,22,function()
            setGridSpacing(cfg.spacing-1);cellSlider:SetValue(cfg.spacing)
        end)
        button(panel,'+',377,-107,23,22,function()
            setGridSpacing(cfg.spacing+1);cellSlider:SetValue(cfg.spacing)
        end)
        sectionRule(panel,-148)
        label(panel,'Individual bar customization',18,-164,'GameFontNormal')
        cycleRow(panel,-189,'Select tracker',targetLabels,chosenTarget().label,function(v)
            cfg.selected=v;rebuild()
        end,'Choose an individual tracker. Appearance changes affect only that tracker where supported.')
        local selected=chosenTarget()
        label(panel,'Selected: '..selected.label,18,-228)
        button(panel,'Preview selected',274,-224,190,24,R.PreviewSelected,
            'Unlock and preview only the selected tracker.')
        local function selectAppearanceSettings()
            local target=chosenTarget()
            local settings=target.type=='core' and db[target.key]
                or target.type=='row' and db[target.module]
                or target.type=='energy' and db.energy
                or target.type=='abilities' and db.abilityTimers
                or target.type=='arc' and db.arc
            return target,settings
        end
        local function pickSelectedColor(kind)
            local target,settings=selectAppearanceSettings()
            if not settings then return end
            local key=kind=='text' and 'textColor' or 'borderColor'
            local original
            if kind=='border' and target.type=='row' then
                settings.rowBorderColors=settings.rowBorderColors or {}
                original=settings.rowBorderColors[target.key]
            elseif kind=='border' and target.type=='core' then
                key='barBorderColor';original=settings[key]
            else original=settings[key] end
            local old=original and {unpack(original)} or (kind=='text' and {1,1,1} or {.43,.52,.63})
            local function setColor(color)
                if kind=='border' and target.type=='row' then
                    settings.rowBorderColors[target.key]=color
                else settings[key]=color end
                if kind=='border' then
                    if target.type=='row' and _G.RogueMiniSuiteCombatTimers then
                        _G.RogueMiniSuiteCombatTimers.Layout(target.module)
                    elseif target.type=='core' and _G.RogueMiniSuiteCore then
                        _G.RogueMiniSuiteCore.Place(target.key)
                    elseif target.type=='energy' and _G.RogueMiniSuiteEnergy then
                        _G.RogueMiniSuiteEnergy.Configure('borderColor',color)
                    elseif target.type=='abilities' and _G.RogueMiniSuiteAbilityTimers then
                        _G.RogueMiniSuiteAbilityTimers.Configure('borderColor',color)
                    end
                else
                    if target.type=='abilities' and _G.RogueMiniSuiteAbilityTimers then
                        _G.RogueMiniSuiteAbilityTimers.Layout()
                    end
                    R.Refresh(true)
                end
            end
            ColorPickerFrame:SetupColorPickerAndShow({r=old[1],g=old[2],b=old[3],hasOpacity=false,
                swatchFunc=function()
                    local r,g,b=ColorPickerFrame:GetColorRGB();setColor({r,g,b})
                end,
                cancelFunc=function()setColor(old)end})
        end
        button(panel,'Text color',18,-270,190,25,function()pickSelectedColor('text')end,
            'Choose the numeric and label text color for the selected tracker.')
        -- Exact screen-pixel nudging, grouped in a compact directional pad.
        button(panel,'Up',319,-261,64,25,function()R.NudgeSelected(0,1)end,'Move one physical pixel up')
        button(panel,'Left',252,-291,64,25,function()R.NudgeSelected(-1,0)end,'Move one physical pixel left')
        button(panel,'Down',319,-291,64,25,function()R.NudgeSelected(0,-1)end,'Move one physical pixel down')
        button(panel,'Right',386,-291,64,25,function()R.NudgeSelected(1,0)end,'Move one physical pixel right')
        local borderSettings,borderKey
        if selected.type=='core' and db[selected.key] and db[selected.key].style=='bar' then
            borderSettings=db[selected.key];borderKey='barBorder'
        elseif selected.type=='row' then
            borderSettings=db[selected.module]
            if borderSettings then
                borderSettings.rowBorders=borderSettings.rowBorders or {}
                borderKey=selected.key
            end
        elseif selected.type=='energy' then borderSettings=db.energy;borderKey='border'
        elseif selected.type=='abilities' then borderSettings=db.abilityTimers;borderKey='border' end
        if borderSettings then
            local enabled
            if selected.type=='row' then
                enabled=borderSettings.rowBorders[borderKey]
                if enabled==nil then enabled=borderSettings.border~=false end
            else enabled=borderSettings[borderKey]~=false end
            button(panel,'Border: '..(enabled and 'ON' or 'OFF'),18,-302,92,25,function()
                if selected.type=='row' then
                    borderSettings.rowBorders[borderKey]=not enabled
                    if _G.RogueMiniSuiteCombatTimers then _G.RogueMiniSuiteCombatTimers.Layout(selected.module) end
                elseif selected.type=='core' then
                    borderSettings[borderKey]=not enabled
                    if _G.RogueMiniSuiteCore then _G.RogueMiniSuiteCore.Place(selected.key) end
                elseif selected.type=='abilities' then
                    borderSettings[borderKey]=not enabled
                    if _G.RogueMiniSuiteAbilityTimers then _G.RogueMiniSuiteAbilityTimers.Configure('border',not enabled) end
                else
                    borderSettings[borderKey]=not enabled
                    if _G.RogueMiniSuiteEnergy then _G.RogueMiniSuiteEnergy.Configure('border',not enabled) end
                end
                rebuild()
            end,'Toggle the 1-physical-pixel border of this selected bar and icon.')
            button(panel,'Border color',116,-302,92,25,function()pickSelectedColor('border')end,
                'Choose the selected bar and icon outline color independently.')
        end
        label(panel,'Nudge: 1 physical pixel / click',247,-335)
        sectionRule(panel,-363)
        button(panel,previews.all and 'Lock all timers' or 'Move / preview all timers',18,-382,212,25,R.PreviewAll,
            'Show all trackers with simulated durations to position them.')
        button(panel,(db.minimap and db.minimap.hide) and 'Minimap: HIDDEN' or 'Minimap: SHOWN',243,-382,215,25,function()
            db.minimap=db.minimap or {minimapPos=135};db.minimap.hide=not db.minimap.hide
            if _G.RogueMiniSuiteCore and _G.RogueMiniSuiteCore.SetMinimapVisible then
                _G.RogueMiniSuiteCore.SetMinimapVisible(not db.minimap.hide)
            end
            R.Refresh()
        end,'The settings window remains available using /fra.')
        label(panel,'Grid is visual only; nudges snap to exact screen pixels.',18,-433)
    elseif section=='Developer' then
        label(panel,'Swing and bleed diagnostics',18,-65,'GameFontNormal')
        label(panel,'Use /fra diag to print recent swing and bleed events.',18,-111)
        button(panel,db.timerDebug and 'Timer logging: ON' or 'Timer logging: OFF',18,-157,215,27,function()
            db.timerDebug=not db.timerDebug
            if _G.RogueMiniSuiteCombatTimers then _G.RogueMiniSuiteCombatTimers.Debug(db.timerDebug) end
            R.Refresh()
        end,'Records recent swing and aura events for troubleshooting. Use /fra diag to print the report.')
        label(panel,'Poison tracking and application: Coming Soon.',18,-229)
        label(panel,'Disabled until a Rogue can verify client behavior.',18,-257)
    elseif section=='Ability Timers' then
        local AT=_G.RogueMiniSuiteAbilityTimers
        local at=db.abilityTimers
        if not AT or not at then label(panel,'Module still initializing',18,-70);return end
        local function createCheckBox(parent,checked,onToggle)
            local cb=CreateFrame('CheckButton',nil,parent,'BackdropTemplate')
            cb:SetSize(18,18)
            cb:SetBackdrop({bgFile=WHITE,edgeFile='Interface\\Tooltips\\UI-Tooltip-Border',
                edgeSize=6,insets={left=2,right=2,top=2,bottom=2}})
            local checkTex=cb:CreateTexture(nil,'ARTWORK')
            checkTex:SetTexture('Interface\\Buttons\\UI-CheckBox-Check')
            checkTex:SetPoint('TOPLEFT',cb,'TOPLEFT',-3,3)
            checkTex:SetPoint('BOTTOMRIGHT',cb,'BOTTOMRIGHT',3,-3)
            cb:SetCheckedTexture(checkTex)
            local hl=cb:CreateTexture(nil,'HIGHLIGHT')
            hl:SetTexture('Interface\\Buttons\\UI-CheckBox-Highlight')
            hl:SetBlendMode('ADD')
            hl:SetAllPoints(cb)
            local function syncStyle(isChecked)
                if isChecked then
                    cb:SetBackdropColor(.16,.24,.30,.98)
                    cb:SetBackdropBorderColor(.86,.70,.31,1)
                else
                    cb:SetBackdropColor(.08,.10,.14,.95)
                    cb:SetBackdropBorderColor(.36,.44,.52,.90)
                end
            end
            cb:SetChecked(checked==true)
            syncStyle(checked==true)
            cb:SetScript('OnClick',function(self)
                local state=self:GetChecked()==true
                syncStyle(state)
                if onToggle then onToggle(state) end
            end)
            cb.SyncStyle=syncStyle
            return cb
        end

        local tabAbil=button(panel,'Abilities',18,-48,136,24,function() abilitySubTab='abilities';rebuild() end,
            'Check or uncheck Rogue abilities to track.')
        local tabApp=button(panel,'Appearance',160,-48,136,24,function() abilitySubTab='appearance';rebuild() end,
            'Configure bars vs icons, colors, size, and growth direction.')
        if abilitySubTab=='abilities' then
            tabAbil._selected=true;tabAbil:SetBackdropColor(.34,.40,.44,1);tabAbil:SetBackdropBorderColor(.86,.70,.31,1)
        else
            tabApp._selected=true;tabApp:SetBackdropColor(.34,.40,.44,1);tabApp:SetBackdropBorderColor(.86,.70,.31,1)
        end
        button(panel,previews.abilities and 'Lock preview' or 'Move / Preview',308,-48,150,24,function() R.Preview('abilities') end,
            'Show animated preview timers and drag to move the Ability Timers group.')
        sectionRule(panel,-80)

        if abilitySubTab=='abilities' then
            button(panel,at.enabled and 'Timers: ON' or 'Timers: OFF',18,-90,110,24,function()
                writeValue('enabled',not at.enabled)
            end,'Enable or disable the Ability Timers group.')
            button(panel,'Style: '..((at.style or 'bar')=='icon' and 'Icons' or 'Bars'),134,-90,118,24,function()
                writeValue('style',(at.style or 'bar')=='bar' and 'icon' or 'bar')
            end,'Switch between progress bars and ability icons.')

            local readyHolder=CreateFrame('Button',nil,panel)
            readyHolder:SetPoint('TOPLEFT',panel,'TOPLEFT',260,-90)
            readyHolder:SetSize(198,24)
            local readyCb=createCheckBox(readyHolder,at.showReadyInCombat==true,function(checked)
                writeValue('showReadyInCombat',checked)
            end)
            readyCb:SetPoint('LEFT',readyHolder,'LEFT',4,0)
            local readyLbl=readyHolder:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
            readyLbl:SetPoint('LEFT',readyCb,'RIGHT',7,0)
            readyLbl:SetText('Show ready in combat')
            readyHolder:SetScript('OnClick',function()
                local nextVal=not (at.showReadyInCombat==true)
                readyCb:SetChecked(nextVal);readyCb.SyncStyle(nextVal)
                writeValue('showReadyInCombat',nextVal)
            end)
            readyHolder:SetScript('OnEnter',function(self)
                GameTooltip:SetOwner(self,'ANCHOR_RIGHT')
                GameTooltip:SetText('Show ready in combat')
                GameTooltip:AddLine('Shows checked abilities as ready while you are in combat. Active buffs always display first, then cooldown countdowns.',1,1,1,true)
                GameTooltip:Show()
            end)
            readyHolder:SetScript('OnLeave',function() GameTooltip:Hide() end)

            label(panel,'Abilities to track:',18,-126,'GameFontNormalSmall')
            button(panel,'All',196,-122,52,22,function()
                AT.SetAllTracked(true,at.showUnlearned==true);rebuild()
            end,'Check all visible abilities.')
            button(panel,'None',254,-122,56,22,function()
                AT.SetAllTracked(false,true);rebuild()
            end,'Uncheck all abilities.')
            button(panel,at.showUnlearned and 'Unlearned: SHOW' or 'Unlearned: HIDE',316,-122,142,22,function()
                at.showUnlearned=not at.showUnlearned;rebuild()
            end,'Show or hide Rogue abilities you have not learned yet.')

            local listBox=CreateFrame('Frame',nil,panel,'BackdropTemplate')
            listBox:SetPoint('TOPLEFT',panel,'TOPLEFT',18,-150)
            listBox:SetSize(440,330)
            backdrop(listBox,{.04,.055,.08,.96},{.31,.39,.48,.85})

            local scroll=CreateFrame('ScrollFrame',nil,listBox)
            scroll:SetPoint('TOPLEFT',listBox,'TOPLEFT',6,-6)
            scroll:SetPoint('BOTTOMRIGHT',listBox,'BOTTOMRIGHT',-22,6)
            scroll:EnableMouseWheel(true)

            local content=CreateFrame('Frame',nil,scroll)
            content:SetWidth(410)
            scroll:SetScrollChild(content)

            local scrollBar=CreateFrame('Slider',nil,listBox,'BackdropTemplate')
            scrollBar:SetPoint('TOPRIGHT',listBox,'TOPRIGHT',-5,-6)
            scrollBar:SetPoint('BOTTOMRIGHT',listBox,'BOTTOMRIGHT',-5,6)
            scrollBar:SetWidth(12)
            scrollBar:SetOrientation('VERTICAL')
            scrollBar:SetBackdrop({bgFile=WHITE,edgeFile='Interface\\Tooltips\\UI-Tooltip-Border',edgeSize=6,insets={left=2,right=2,top=2,bottom=2}})
            scrollBar:SetBackdropColor(.05,.07,.10,.95)
            scrollBar:SetBackdropBorderColor(.28,.35,.43,.8)
            local thumb=scrollBar:CreateTexture(nil,'OVERLAY')
            thumb:SetColorTexture(.48,.58,.68,.85)
            thumb:SetSize(8,28)
            scrollBar:SetThumbTexture(thumb)
            scrollBar:SetValueStep(1)

            local entries={}
            for _,entry in ipairs(AT.GetCatalog()) do
                if entry.known or entry.source=='custom' or at.showUnlearned then
                    entries[#entries+1]=entry
                end
            end

            local rowH=26
            local contentH=math.max(318,#entries*rowH+4)
            content:SetHeight(contentH)
            local maxScroll=math.max(0,contentH-318)
            scrollBar:SetMinMaxValues(0,maxScroll)
            scrollBar:SetValue(0)
            scrollBar:SetShown(maxScroll>0)
            scrollBar:SetScript('OnValueChanged',function(_,val)
                scroll:SetVerticalScroll(val)
            end)
            scroll:SetScript('OnMouseWheel',function(_,delta)
                if maxScroll<=0 then return end
                local cur=scrollBar:GetValue()
                local nextVal=math.max(0,math.min(maxScroll,cur-delta*rowH*2))
                scrollBar:SetValue(nextVal)
            end)

            if #entries==0 then
                local empty=content:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
                empty:SetPoint('TOPLEFT',content,'TOPLEFT',8,-10)
                empty:SetText('No learned abilities found. Toggle "Unlearned: SHOW" or add a Spell ID below.')
            end

            for idx,entry in ipairs(entries) do
                local row=CreateFrame('Button',nil,content)
                row:SetPoint('TOPLEFT',content,'TOPLEFT',0,-(idx-1)*rowH)
                row:SetSize(408,rowH-2)
                local rowBg=row:CreateTexture(nil,'BACKGROUND')
                rowBg:SetAllPoints(row)
                rowBg:SetColorTexture(idx%2==0 and .07 or .05,idx%2==0 and .095 or .07,idx%2==0 and .13 or .10,.65)
                local rowHl=row:CreateTexture(nil,'HIGHLIGHT')
                rowHl:SetAllPoints(row)
                rowHl:SetColorTexture(.20,.28,.38,.55)

                local checked=AT.IsTracked(entry.key)
                local cb=createCheckBox(row,checked,function(state)
                    AT.SetTracked(entry.key,state)
                end)
                cb:SetPoint('LEFT',row,'LEFT',4,0)

                local icon=row:CreateTexture(nil,'ARTWORK')
                icon:SetSize(18,18)
                icon:SetPoint('LEFT',cb,'RIGHT',8,0)
                icon:SetTexture(entry.icon or 134400)
                icon:SetTexCoord(.08,.92,.08,.92)
                if not entry.known and entry.source~='custom' then
                    icon:SetDesaturated(true);icon:SetAlpha(.6)
                end

                local nameFs=row:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
                nameFs:SetPoint('LEFT',icon,'RIGHT',8,0)
                nameFs:SetJustifyH('LEFT')
                if entry.known then
                    nameFs:SetText(entry.name)
                    nameFs:SetTextColor(.95,.95,.95,1)
                elseif entry.source=='custom' then
                    nameFs:SetText(entry.name..' |cff88a0b8(custom)|r')
                    nameFs:SetTextColor(.92,.92,.95,1)
                else
                    nameFs:SetText(entry.name..' |cff7c8690(not learned)|r')
                    nameFs:SetTextColor(.62,.66,.70,1)
                end

                if entry.source=='custom' then
                    local del=button(row,'x',382,-2,22,20,function()
                        AT.RemoveCustomSpell(entry.key)
                        abilityFeedback='Removed '..entry.name..'.'
                        rebuild()
                    end,'Remove this custom spell from the list.')
                    del:ClearAllPoints()
                    del:SetPoint('RIGHT',row,'RIGHT',-4,0)
                else
                    local tag=row:CreateFontString(nil,'OVERLAY','GameFontDisableSmall')
                    tag:SetPoint('RIGHT',row,'RIGHT',-8,0)
                    tag:SetText(entry.buffIds and 'Buff + CD' or 'Cooldown')
                    tag:SetTextColor(.56,.66,.74,.9)
                end

                row:SetScript('OnClick',function()
                    local nextState=not AT.IsTracked(entry.key)
                    cb:SetChecked(nextState);cb.SyncStyle(nextState)
                    AT.SetTracked(entry.key,nextState)
                end)
                row:SetScript('OnEnter',function(self)
                    GameTooltip:SetOwner(self,'ANCHOR_RIGHT')
                    GameTooltip:SetText(entry.name)
                    GameTooltip:AddLine('Spell ID: '..tostring(entry.activeSpellID or (entry.ids and entry.ids[1]) or '?'),.75,.85,.92)
                    if entry.buffIds then
                        GameTooltip:AddLine('Tracks active buff duration first, then cooldown.',1,1,1,true)
                    else
                        GameTooltip:AddLine('Tracks ability cooldown.',1,1,1,true)
                    end
                    GameTooltip:Show()
                end)
                row:SetScript('OnLeave',function() GameTooltip:Hide() end)
            end

            label(panel,'Add Spell ID / Name:',18,-496,'GameFontNormalSmall')
            local addBox=CreateFrame('EditBox',nil,panel,'InputBoxTemplate')
            addBox:SetSize(218,22);addBox:SetPoint('TOPLEFT',panel,'TOPLEFT',152,-491)
            addBox:SetAutoFocus(false)
            local function submitAdd()
                local text=addBox:GetText()
                addBox:ClearFocus()
                local ok,msg=AT.AddCustomSpell(text)
                abilityFeedback=msg or ''
                if ok then addBox:SetText('') end
                rebuild()
            end
            addBox:SetScript('OnEnterPressed',submitAdd)
            addBox:SetScript('OnEscapePressed',function(self) self:ClearFocus() end)
            button(panel,'Add',380,-491,78,23,submitAdd,'Add any extra spell by numeric Spell ID or exact spell name.')

            local fb=label(panel,(abilityFeedback~='' and abilityFeedback) or 'Spellbook cooldowns are discovered automatically.',18,-524,'GameFontHighlightSmall')
            fb:SetTextColor(.70,.82,.90,1)
        else
            local isBar=(at.style or 'bar')=='bar'
            cycleRow(panel,-92,'Display style',{'bar','icon'},at.style or 'bar',function(v) writeValue('style',v) end,
                'Bar shows progress bars; Icon shows ability icons with radial swipe and countdown.')
            cycleRow(panel,-124,'Growth direction',{'down','up','right','left'},at.grow or 'down',function(v) writeValue('grow',v) end,
                'Direction additional active timers stack from your anchor position.')
            if isBar then
                cycleRow(panel,-156,'Bar text',{'both','time','name','none'},at.barTextMode or 'both',function(v) writeValue('barTextMode',v) end,
                    'Choose whether bars display name + time, time only, name only, or no text.')
                fieldRow(panel,-194,'Scale','scale',.5,2.5,.05,at.scale or 1,'Overall scale of the Ability Timers group.')
                fieldRow(panel,-228,'Bar width','barWidth',60,360,2,at.barWidth or 170,'Bar width in UI units.')
                fieldRow(panel,-262,'Bar height','barHeight',12,46,1,at.barHeight or 20,'Bar height in UI units.')
                fieldRow(panel,-296,'Spacing','spacing',0,24,1,at.spacing or 4,'Gap between stacked timers.')
                button(panel,at.showIcon==false and 'Bar icon: OFF' or 'Bar icon: ON',18,-334,212,24,function()
                    writeValue('showIcon',at.showIcon==false)
                end,'Show or hide the spell icon beside each bar.')
                button(panel,at.border==false and 'Border: OFF' or 'Border: ON',243,-334,215,24,function()
                    writeValue('border',at.border==false)
                end,'Toggle the crisp 1-pixel border around bars and icons.')
            else
                cycleRow(panel,-156,'Icon shape',{'square','round'},at.iconShape or 'square',function(v) writeValue('iconShape',v) end)
                cycleRow(panel,-188,'Timer location',{'center','below'},at.iconTimerPosition or 'center',function(v) writeValue('iconTimerPosition',v) end)
                fieldRow(panel,-226,'Scale','scale',.5,2.5,.05,at.scale or 1,'Overall scale of the Ability Timers group.')
                fieldRow(panel,-260,'Icon size','iconSize',22,72,1,at.iconSize or 38,'Width and height of each ability icon.')
                fieldRow(panel,-294,'Spacing','spacing',0,24,1,at.spacing or 4,'Gap between icons.')
                fieldRow(panel,-328,'Timer font size','iconFontSize',8,24,1,at.iconFontSize or 13,'Font size of countdown text.')
                button(panel,at.clockTimer==false and 'Swipe: OFF' or 'Swipe: ON',18,-364,142,24,function()
                    writeValue('clockTimer',at.clockTimer==false)
                end,'Toggle radial cooldown sweep over icons.')
                button(panel,at.iconTimerText==false and 'Timer text: OFF' or 'Timer text: ON',166,-364,142,24,function()
                    writeValue('iconTimerText',at.iconTimerText==false)
                end,'Toggle countdown numbers on icons.')
                button(panel,at.border==false and 'Border: OFF' or 'Border: ON',314,-364,144,24,function()
                    writeValue('border',at.border==false)
                end,'Toggle the crisp 1-pixel border around square icons.')
            end
            local colorY=isBar and -376 or -406
            local function pickAbilityColor(colorKey,fallback)
                local old={unpack(at[colorKey] or fallback)}
                ColorPickerFrame:SetupColorPickerAndShow({r=old[1],g=old[2],b=old[3],hasOpacity=false,
                    swatchFunc=function() writeValue(colorKey,{ColorPickerFrame:GetColorRGB()},true) end,
                    cancelFunc=function() writeValue(colorKey,old,true) end})
            end
            button(panel,'Buff color',18,colorY,142,24,function() pickAbilityColor('buffColor',{.95,.74,.22}) end,
                'Bar fill and highlight border color while an ability buff is active.')
            button(panel,'Cooldown color',166,colorY,142,24,function() pickAbilityColor('cooldownColor',{.24,.68,.86}) end,
                'Bar fill color while an ability is on cooldown.')
            button(panel,'Ready color',314,colorY,144,24,function() pickAbilityColor('readyColor',{.22,.56,.36}) end,
                'Bar fill color when Show ready in combat is enabled.')

            local actionY=colorY-40
            button(panel,previews.abilities and 'Lock preview' or 'Move / Preview',18,actionY,212,25,function() R.Preview('abilities') end)
            button(panel,'Reset layout & colors',243,actionY,215,25,function()
                if InCombatLockdown() then announce('Reset after combat.');return end
                AT.Reset();rebuild()
            end,'Resets Ability Timers position, size, and colors while keeping your checked abilities.')
        end
    else
        local key=section=='Riposte' and 'riposte' or section=='Shank' and 'shank' or 'snd'
        local cfg=db[key]
        label(panel,'Appearance and behavior (migrated from original addon)',18,-46)
        cycleRow(panel,-77,'Display style',key=='snd' and {'icon','bar'} or {'icon','bar','text'},cfg.style,function(v)
            writeValue('style',v)
        end,'Icon shows an ability icon, Bar shows progress, Text shows readiness without a bar.')
        if cfg.style=='bar' then
            cycleRow(panel,-109,'Orientation',{'Horizontal','Vertical'},cfg.vertical and 'Vertical' or 'Horizontal',function(v)
                writeValue('vertical',v=='Vertical')
            end,'Changes bar direction.')
            cycleRow(panel,-141,'Bar icon position',{'left','right'},cfg.iconSide or 'left',function(v)
                writeValue('iconSide',v)
            end,'Position of the optional icon outside the bar. Hiding it never changes bar position.')
            cycleRow(panel,-173,'Bar fill',{'Normal','Reversed'},cfg.invertFill and 'Reversed' or 'Normal',function(v)
                writeValue('invertFill',v=='Reversed')
            end,'Changes progress direction.')
            local textMode=cfg.barTextMode or (cfg.showBarText==false and 'none' or 'name')
            cycleRow(panel,-205,'Bar text',{'name','time','none'},textMode,function(v)
                cfg.showBarText=(v~='none');writeValue('barTextMode',v)
            end,'Name: ability name; Time: countdown when available; None: no bar text.')
            cycleRow(panel,-237,'Bar text position',{'left','center','right'},cfg.barTextPosition or 'center',function(v)
                writeValue('barTextPosition',v)
            end,'Anchor bar text to the left, center or right of the bar.')
            if key=='snd' then
                button(panel,'SnD fallback CP: '..tostring(cfg.fallbackPoints or 5),18,-270,212,23,function()
                    cfg.fallbackPoints=((cfg.fallbackPoints or 5)%5)+1;R.Refresh()
                end,'Estimated combo points only when Forever restricts the actual SnD cast combo points.')
                button(panel,cfg.showIcon==false and 'Icon: OFF' or 'Icon: ON',243,-270,215,23,function()
                    writeValue('showIcon',cfg.showIcon==false)
                end,'Toggles the optional icon without shifting the bar.')
            else
                button(panel,cfg.showIcon==false and 'Icon: OFF' or 'Icon: ON',18,-270,440,23,function()
                    writeValue('showIcon',cfg.showIcon==false)
                end,'Toggles the optional icon without shifting the bar.')
            end
        elseif cfg.style=='icon' then
            cycleRow(panel,-109,'Icon shape',{'square','round'},cfg.iconShape or 'square',function(v)writeValue('iconShape',v)end,
                'Round icons have no square background.')
            button(panel,cfg.clockTimer==false and 'Radial swipe: OFF' or 'Radial swipe: ON',18,-145,212,23,
                function()writeValue('clockTimer',cfg.clockTimer==false)end,
                'Darkens the icon smoothly as the cooldown expires.')
            button(panel,cfg.iconTimerText==false and 'Timer text: OFF' or 'Timer text: ON',243,-145,215,23,
                function()writeValue('iconTimerText',cfg.iconTimerText==false)end,
                'Hides this addon’s countdown and native CooldownFrame numbers. Other add-ons may draw independent overlays.')
            cycleRow(panel,-181,'Timer location',{'center','below'},cfg.iconTimerPosition or 'center',function(v)
                writeValue('iconTimerPosition',v)
            end,'Center places the timer over the icon; Below places it beneath the icon.')
            fieldRow(panel,-217,'Timer font size','iconFontSize',8,24,1,cfg.iconFontSize or 14,
                'Size of custom timer text; client-rendered native cooldown text can use its own font settings.')
        end
        fieldRow(panel,cfg.style=='bar' and -306 or -284,'Tracker scale','scale',.5,2.5,.05,cfg.scale or 1,
            'Scale in five-percent steps; controls the actual original tracker.')
        if cfg.style=='bar' then
            fieldRow(panel,-340,'Bar length','barLength',40,500,1,cfg.barLength or 142,
                'Bar width in UI units. For vertical bars this controls bar length.')
            fieldRow(panel,-374,'Bar height','barHeight',6,80,1,cfg.barHeight or 22,
                'Bar thickness in UI units. For vertical bars this controls thickness.')
            button(panel,cfg.motionEdge and 'Moving edge: ON' or 'Moving edge: OFF',18,-406,440,23,
                function()writeValue('motionEdge',not cfg.motionEdge)end,
                'Optional thin white marker following the timer edge. OFF by default; fractional soft-edge filling stays enabled.')
        end
        local function pickCoreColor(layer)
            local default=layer=='backgroundColor' and {.04,.05,.07,.92} or key=='snd' and {.65,.42,.12,1} or {.19,.30,.28,1}
            local original=cfg[layer] or default
            local old={unpack(original)}
            local picker=ColorPickerFrame
            local function apply()
                local red,green,blue=picker:GetColorRGB()
                local alpha=picker.GetColorAlpha and picker:GetColorAlpha() or old[4] or 1
                cfg[layer]={red,green,blue,alpha}
                if _G.RogueMiniSuiteCore then _G.RogueMiniSuiteCore.Place(key) end
            end
            picker:SetupColorPickerAndShow({r=old[1],g=old[2],b=old[3],opacity=old[4] or 1,
                hasOpacity=true,swatchFunc=apply,opacityFunc=apply,
                cancelFunc=function()cfg[layer]=old;if _G.RogueMiniSuiteCore then _G.RogueMiniSuiteCore.Place(key)end end})
        end
        if cfg.style=='bar' then
            button(panel,'Bar background + opacity',18,cfg.style=='bar' and -436 or -326,212,25,function()pickCoreColor('backgroundColor')end,
                'Change background color and transparency. Uses the original backgroundColor setting.')
            button(panel,'Bar fill + opacity',243,cfg.style=='bar' and -436 or -326,215,25,function()pickCoreColor('fillColor')end,
                'Change fill color and transparency. Uses the original fillColor setting.')
        end
        if key=='snd' and cfg.style~='bar' then
            button(panel,'SnD fallback CP: '..tostring(cfg.fallbackPoints or 5),18,-310,212,24,function()
                cfg.fallbackPoints=((cfg.fallbackPoints or 5)%5)+1;R.Refresh()
            end,'Estimated combo points only when Forever restricts the actual SnD cast combo points.')
        end
        button(panel,'Move / Preview this tracker',18,cfg.style=='bar' and -473 or (key=='snd' and -360 or -340),212,25,function()R.Preview(key)end,
            'Displays and unlocks only the selected original tracker. Click again to lock.')
        button(panel,'Reset this tracker',243,cfg.style=='bar' and -473 or (key=='snd' and -360 or -340),215,25,function()
            if InCombatLockdown() then announce('Reset after combat.');return end
            if _G.RogueMiniSuiteCore and _G.RogueMiniSuiteCore.ResetModule then
                _G.RogueMiniSuiteCore.ResetModule(key)
            end
            R.Refresh()
        end,'Resets only this original tracker, not the other modules.')

    end
    -- Quiet grey-blue separators between logical settings groups. These are
    -- intentionally behind controls and placed in existing vertical gaps.
    if section=='Energy Bar' then
        sectionRule(panel,-95);sectionRule(panel,-295);sectionRule(panel,-346)
    elseif section=='Swing Timers' or section=='Bleed Timers' then
        sectionRule(panel,-337)
    elseif section=='Combo Points' then
        sectionRule(panel,-343)
    elseif section=='Riposte' or section=='Shank' or section=='Slice and Dice' then
        sectionRule(panel,-63)
    elseif section=='Developer' then
        sectionRule(panel,-203)
    end
end
local categories={'General','Riposte','Shank','Slice and Dice','Ability Timers','Combo Points','Poison Tracker','Swing Timers','Bleed Timers','Energy Bar','Developer'}
rebuild=function()
    if not window or not window:IsShown() then return end
    if window.panel then window.panel:Hide();window.panel:SetParent(nil);window.panel=nil end
    local panel=CreateFrame('Frame',nil,window);panel:SetPoint('TOPLEFT',180,-46);panel:SetSize(486,570)
    window.panel=panel;addPage(panel)
    for _,item in ipairs(UI.nav or {}) do item:SetEnabled(item.category~=section) end
end
local function createSettings()
    window=CreateFrame('Frame','RMSNewSettings',UIParent,'BackdropTemplate')
    window:SetSize(680,630);window:SetPoint('CENTER');window:SetFrameStrata('DIALOG')
    window:SetMovable(true);window:EnableMouse(true);window:RegisterForDrag('LeftButton')
    window:SetScript('OnDragStart',window.StartMoving);window:SetScript('OnDragStop',window.StopMovingOrSizing)
    backdrop(window)
    table.insert(UISpecialFrames,window:GetName())
    label(window,'RogueSuiteLite  |cff9cacb8'..getAddonVersion()..'|r',17,-12,'GameFontNormalLarge')
    local close=CreateFrame('Button',nil,window,'UIPanelCloseButton');close:SetPoint('TOPRIGHT',-5,-4)
    UI.nav={}; for i,category in ipairs(categories) do
        local labelText=category=='Poison Tracker' and 'Poison (Coming Soon)' or category
        local b=button(window,labelText,15,-49-(i-1)*38,151,29,function()if category~='Poison Tracker' then section=category;rebuild() end end,
            category=='Poison Tracker' and 'Poison application and tracking await live testing. Disabled for this release.' or nil)
        if category=='Poison Tracker' then b:SetEnabled(false);b:SetAlpha(.65) end
        b.category=category;UI.nav[#UI.nav+1]=b
    end
    label(window,'Drag sliders for live changes. Hover controls for explanations.',18,-599,'GameFontHighlightSmall')
    window:Hide()
end
function R.ToggleSettings()
    if not db then return end
    if not window then createSettings() end
    if not section or section=='Poison Tracker' then section='General' end
    if window:IsShown() then window:Hide() else window:Show();rebuild() end
end
function R.HideSettings() if window then window:Hide()end end
function R.ShowLegacy()
    if not window or not window:IsShown() then R.ToggleSettings() end
    announce('All original controls are available on their individual tracker pages.')
end
-- One authoritative preview controller. An individual action always cancels
-- General's all-tracker preview and locks all other modules first.
local function synchronizePreview()
    if _G.RogueMiniSuiteCore then
        _G.RogueMiniSuiteCore.SetPreview(previews.core==true)
        _G.RogueMiniSuiteCore.SetArcPreview(previews.combo==true)
        for _,key in ipairs({'riposte','shank','snd'}) do
            _G.RogueMiniSuiteCore.SetTrackerPreview(key,previews[key]==true)
        end
    end
    if _G.RogueMiniSuiteCombatTimers then
        _G.RogueMiniSuiteCombatTimers.Preview(previews.swing==true,'swing')
        _G.RogueMiniSuiteCombatTimers.Preview(previews.bleed==true,'bleed')
    end
    if _G.RogueMiniSuiteEnergy then _G.RogueMiniSuiteEnergy.Preview(previews.energy==true) end
    if _G.RogueMiniSuiteAbilityTimers then _G.RogueMiniSuiteAbilityTimers.Preview(previews.abilities==true) end
    -- Poison tracking/application intentionally inactive in this release.
    comboLayout()
end
function R.Preview(module)
    if InCombatLockdown() then announce('Move/preview requires leaving combat.');return end
    module=type(module)=='string' and module or (section=='Poison Tracker' and 'poison' or section=='Combo Points' and 'combo' or
        section=='Swing Timers' and 'swing' or section=='Bleed Timers' and 'bleed' or section=='Energy Bar' and 'energy' or
        section=='Ability Timers' and 'abilities' or 'core')
    if module=='poison' then announce('Poison Tracker: Coming Soon.');return end
    local enabled=previews.all or not previews[module]
    for _,key in ipairs({'core','riposte','shank','snd','combo','poison','swing','bleed','energy','abilities'}) do previews[key]=false end
    previews.all=false
    previews[module]=module~='poison' and enabled or false
    synchronizePreview()
    R.Refresh()
    announce(module..(enabled and ' preview ON: drag to position.' or ' preview OFF.'))
end
function R.PreviewAll()
    if InCombatLockdown() then announce('Preview requires leaving combat.');return end
    local enabled=not previews.all
    previews.all=enabled
    for _,key in ipairs({'core','riposte','shank','snd','combo','poison','swing','bleed','energy','abilities'}) do previews[key]=(key~='poison') and enabled or false end
    synchronizePreview()
    R.Refresh()
    announce(enabled and 'All trackers unlocked with simulated timers.' or 'All trackers locked.')
end
function R.Refresh(skipMenu)
    if not db then return end
    comboLayout()
    -- Poison UI is intentionally dormant in the public release.
    updateGrid()
    if _G.RogueMiniSuiteCore then _G.RogueMiniSuiteCore.PlaceArc() end
    if _G.RogueMiniSuiteCombatTimers then _G.RogueMiniSuiteCombatTimers.Refresh() end
    if _G.RogueMiniSuiteEnergy then _G.RogueMiniSuiteEnergy.Refresh() end
    if _G.RogueMiniSuiteAbilityTimers then _G.RogueMiniSuiteAbilityTimers.Refresh() end
    if not skipMenu then rebuild() end
end
function R.Report()
    if not db then return end
    announce('Poison tracker: Coming Soon (disabled in '..getAddonVersion()..').')
    if _G.RogueMiniSuiteCore and _G.RogueMiniSuiteCore.Report then _G.RogueMiniSuiteCore.Report() end
    if _G.RogueMiniSuiteCombatTimers then _G.RogueMiniSuiteCombatTimers.Report() end
    if _G.RogueMiniSuiteAbilityTimers then _G.RogueMiniSuiteAbilityTimers.Report() end

end
local nextTick=0
function R.Initialize(coredb)
    if db then return end
    db=coredb
    db.positioning=db.positioning or {}
    copyDefaults(db.positioning,{grid=false,spacing=8,selected='Riposte'})
    db.poison=db.poison or {};copyDefaults(db.poison,options)
    db.poison.enabled=false -- Release gate: do not reactivate a saved beta poison tracker.
    db.poison.positions=db.poison.positions or {}
    if _G.RogueMiniSuiteCombatTimers then _G.RogueMiniSuiteCombatTimers.Initialize(db);_G.RogueMiniSuiteCombatTimers.Debug(db.timerDebug) end
    if _G.RogueMiniSuiteEnergy then _G.RogueMiniSuiteEnergy.Initialize(db) end
    if _G.RogueMiniSuiteAbilityTimers then _G.RogueMiniSuiteAbilityTimers.Initialize(db) end
    db.arc.visualStyle=db.arc.visualStyle or 'shadow'
    createCombo();createSettings();R.Refresh()
    updateGrid()
    local gridEvents=CreateFrame('Frame')
    gridEvents:RegisterEvent('PLAYER_REGEN_DISABLED')
    gridEvents:RegisterEvent('PLAYER_REGEN_ENABLED')
    gridEvents:SetScript('OnEvent',function()updateGrid()end)
    -- No poison event monitor or secure poison action buttons in this release.
end
