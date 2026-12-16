-- Rogue Mini Suite Energy Bar - WoW Forever secret-safe player power display.
-- The game owns the power value and native StatusBar interpolation.
local _, class = UnitClass('player')
if class ~= 'ROGUE' then return end
local E = {}
_G.RogueMiniSuiteEnergy = E
local WHITE = 'Interface\\Buttons\\WHITE8X8'
local PIX = _G.RMSPixelRender
local config, frame, bar, textValue, border, preview, started
local defaults = {enabled=true,width=190,height=16,scale=1,x=0,y=-115,reverse=false,showText=true,
    textMode='value',color={.91,.77,.25},background={.055,.075,.11,.9},border=true,smooth=true}
local function valid(v)
    return v~=nil and (not issecretvalue or not issecretvalue(v))
end
local function assignDefaults(to,from)
    for k,v in pairs(from) do
        if to[k]==nil then
            if type(v)=='table' then to[k]={unpack(v)} else to[k]=v end
        end
    end
end
local function guarded(fn,...)
    local ok,r=pcall(fn,...)
    if ok then return r end
end
local function interp()
    if config and config.smooth and Enum and Enum.StatusBarInterpolation then
        return Enum.StatusBarInterpolation.ExponentialEaseOut
    end
end
local function renderPower()
    if not bar or not config then return end
    if preview then
        local energy=math.floor(65+30*math.sin((GetTime()-started)*.85))
        bar:SetMinMaxValues(0,100)
        if interp() then guarded(bar.SetValue,bar,energy,interp()) else guarded(bar.SetValue,bar,energy) end
        if config.showText then textValue:SetText(tostring(energy)) end
        return
    end
    local maxPower=guarded(UnitPowerMax,'player',3)
    if maxPower~=nil then guarded(bar.SetMinMaxValues,bar,0,maxPower) end
    local power=guarded(UnitPower,'player',3)
    if power~=nil then
        -- Do NOT inspect or calculate with power; may be a secret in Forever combat.
        if interp() then
            local ok=pcall(bar.SetValue,bar,power,interp())
            if not ok then guarded(bar.SetValue,bar,power) end
        else guarded(bar.SetValue,bar,power) end
        if config.showText and config.textMode=='value' then guarded(textValue.SetText,textValue,power) end
    end
    if config.showText and config.textMode=='percent' and UnitPowerPercent then
        local pct=guarded(UnitPowerPercent,'player',3)
        if pct~=nil then guarded(textValue.SetFormattedText,textValue,'%d%%',pct) end
    end
end
local function place()
    if not frame or not config then return end
    frame:SetScale(config.scale)
    frame:SetSize(config.width,config.height)
    frame:ClearAllPoints();frame:SetPoint('CENTER',UIParent,'CENTER',config.x,config.y)
    bar:ClearAllPoints()
    local inset=config.border and PIX.Pixel(frame) or 0
    bar:SetPoint('TOPLEFT',frame,'TOPLEFT',inset,-inset);bar:SetPoint('BOTTOMRIGHT',frame,'BOTTOMRIGHT',-inset,inset)
    if bar.SetReverseFill then guarded(bar.SetReverseFill,bar,config.reverse) end
    local c=config.color;bar:SetStatusBarColor(c[1],c[2],c[3],1)
    local bg=config.background;frame:SetBackdropColor(bg[1],bg[2],bg[3],bg[4] or 1)
    -- Tooltip border artwork varies with height and UI scale. Four real
    -- physical-pixel rectangles give a stable 1-pixel rim at 16/17/18/19px.
    frame:SetBackdropBorderColor(0,0,0,0)
    if border then
        PIX.AlignBorder(border,frame,config.width,config.height,config.borderColor or {.43,.52,.63})
        for _,edge in ipairs(border) do edge:SetShown(config.border==true) end
    end
    textValue:SetShown(config.showText)
    local tc=config.textColor or {1,1,1}
    textValue:SetTextColor(tc[1],tc[2],tc[3],1)
    frame:SetShown(config.enabled or preview)
    frame:EnableMouse(preview)
    renderPower()
end
local function create()
    frame=CreateFrame('Frame','RMSEnergyTracker',UIParent,'BackdropTemplate')
    frame:SetBackdrop({bgFile=WHITE,edgeFile='Interface\\Tooltips\\UI-Tooltip-Border',edgeSize=9,insets={left=2,right=2,top=2,bottom=2}})
    frame:SetFrameStrata('MEDIUM');frame:SetMovable(true);frame:SetClampedToScreen(true)
    frame:RegisterForDrag('LeftButton')
    frame:SetScript('OnDragStart',function(self) if preview and not InCombatLockdown() then self:StartMoving() end end)
    frame:SetScript('OnDragStop',function(self)
        self:StopMovingOrSizing()
        if not preview or InCombatLockdown() then return end
        local x,y=self:GetCenter();local cx,cy=UIParent:GetCenter()
        if valid(x) and valid(y) and valid(cx) and valid(cy) then
            config.x=x-cx
            config.y=y-cy
            place()
        end
    end)
    bar=CreateFrame('StatusBar',nil,frame)
    bar:SetStatusBarTexture(WHITE)
    bar:SetMinMaxValues(0,100)
    -- StatusBar is its own frame: artwork draw-layer alone cannot reliably
    -- keep a parent FontString above it. Use a higher frame-level overlay.
    local textOverlay=CreateFrame('Frame',nil,frame)
    textOverlay:SetFrameLevel(bar:GetFrameLevel()+5)
    textOverlay:SetAllPoints(frame)
    textOverlay:EnableMouse(false)
    border={}
    for i=1,4 do border[i]=textOverlay:CreateTexture(nil,'OVERLAY') end
    textValue=textOverlay:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall')
    textValue:SetPoint('CENTER',textOverlay,'CENTER',0,0)
    -- Frequent events mirror the continuous player Energy updates on Forever.
    frame:RegisterUnitEvent('UNIT_POWER_FREQUENT','player')
    frame:RegisterUnitEvent('UNIT_POWER_UPDATE','player')
    frame:RegisterUnitEvent('UNIT_MAXPOWER','player')
    frame:RegisterEvent('PLAYER_ENTERING_WORLD')
    frame:RegisterEvent('PLAYER_REGEN_ENABLED')
    frame:SetScript('OnEvent',function(_,event,unit)
        if event=='PLAYER_ENTERING_WORLD' then place() else renderPower() end
    end)
    -- Maintain a frame-rate visual refresh even if the client sends only coarse
    -- UNIT_POWER_UPDATE events. Never perform arithmetic on the Energy value.
    -- Keep this at most ~60 Hz to limit CPU usage.
    local elapsed=0
    frame:SetScript('OnUpdate',function(_,dt)
        elapsed=elapsed+dt
        local interval=preview and (1/30) or (1/60)
        if elapsed>=interval then
            elapsed=elapsed%interval
            renderPower()
        end
    end)
end
function E.Initialize(db)
    db.energy=db.energy or {};config=db.energy;assignDefaults(config,defaults)
    preview=false;started=GetTime();create();place()
end
function E.Configure(key,value)
    if not config then return end
    config[key]=value;place()
end
function E.Preview(value)
    if InCombatLockdown() then return end
    preview=not not value;started=GetTime();place()
end
function E.Refresh() if config then place() end end
