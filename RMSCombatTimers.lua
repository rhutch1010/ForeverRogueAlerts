-- Rogue Mini Suite combat timers (Forever): conservative, secret-safe read paths.
-- Native player swing events are authoritative; target aura reads can be unavailable in combat.
local _, class = UnitClass('player')
if class ~= 'ROGUE' then return end
local T = {}
_G.RogueMiniSuiteCombatTimers = T
local WHITE='Interface\\Buttons\\WHITE8X8'
local PIX=_G.RMSPixelRender
local settings, debug=nil, false
local preview={swing=false,bleed=false}
local previewStarted={swing=0,bleed=0}
local defaults={
 swing={enabled=true,mh=true,oh=true,style='A',vertical=false,reverse=false,icons=false,labels=true,text='elapsed',width=250,height=15,spacing=5,scale=1,x=25,y=-175,warning=.3,mhColor={.94,.63,.23},ohColor={.58,.38,.94},border=true,edge=true,thinBorderColor={.62,.69,.76}},
 bleed={enabled=true,style='A',vertical=false,reverse=false,icons=true,labels=true,text='remaining',width=200,height=15,spacing=6,scale=1,x=25,y=-270,warning=3,rupture=true,garrote=true,unknown=false,onlyMine=true,ruptureColor={.86,.19,.24},garroteColor={.76,.47,.22},border=true,tickLines=true,tickLineColor={.90,.85,.66},bleedTextMode='time',textPosition='center'}
}
local config={};local state={mh={},oh={}};local auras={};local castFallbacks={};local pendingCasts={};local bars={};local groups={};local records={};local nextAura=0
local targetEpoch=0;local lastAuraRestricted=false;local comboPoints,comboTime
local knownPlayerAuraIDs={};local recentAddedAuraIDs={};local recentUpdatedAuraIDs={}
local hasBaselinePlayerAuras=false;local lastPlayerIDsReadable=false;local lastPlayerAuraCount=0
local lastTargetAuraEventAt,lastTargetImmuneAt
local spellList={
 {key='rupture',name='Rupture',ids={1943,8639,8640,11273,11274,11275},texture=132302},
 {key='garrote',name='Garrote',ids={703,8631,8632,8633,11289,11290},texture=132297},
}
local spellKeyByID={};local spellKeyByName={}
for _,spell in ipairs(spellList) do
 for _,id in ipairs(spell.ids) do spellKeyByID[id]=spell.key end
 spellKeyByName[spell.name]=spell.key
 if C_Spell and C_Spell.GetSpellName then
  local ok,locName=pcall(C_Spell.GetSpellName,spell.ids[1])
  if ok and type(locName)=='string' and locName~='' then spellKeyByName[locName]=spell.key end
 end
end
local function accessible(v) return v~=nil and (not issecretvalue or not issecretvalue(v)) end
local function number(v) return accessible(v) and type(v)=='number' and v==v and v or nil end
local function matchSpellKey(spellId,spellName)
 if accessible(spellId) and spellKeyByID[spellId] then return spellKeyByID[spellId] end
 if accessible(spellName) and type(spellName)=='string' and spellKeyByName[spellName] then return spellKeyByName[spellName] end
 if accessible(spellId) and C_Spell and C_Spell.GetSpellName then
  local ok,locName=pcall(C_Spell.GetSpellName,spellId)
  if ok and accessible(locName) and type(locName)=='string' and spellKeyByName[locName] then
   spellKeyByID[spellId]=spellKeyByName[locName]
   return spellKeyByName[locName]
  end
 end
end
local function log(line) if not debug then return end records[#records+1]=string.format('%.2f %s',GetTime(),line);if #records>80 then table.remove(records,1) end end
local function defaultsInto(t,d) for k,v in pairs(d) do if t[k]==nil then if type(v)=='table' then t[k]={unpack(v)}else t[k]=v end end end end
local function currentTarget() local ok,v=pcall(UnitGUID,'target');if ok and accessible(v) then return v end end
local function targetValid() local ok,v=pcall(UnitExists,'target');return ok and accessible(v) and v==true end
local function targetAlive()
 if not targetValid() then return false end
 local okDead,dead=pcall(UnitIsDeadOrGhost,'target')
 if okDead and accessible(dead) and dead then return false end
 return true
end
local function durationFor(hand)
 local ok,mh,oh=pcall(UnitAttackSpeed,'player');if not ok then return nil end
 return number(hand=='mh' and mh or oh)
end
local function createRow(parent,key)
 local frame=CreateFrame('Frame',nil,parent,'BackdropTemplate');frame:SetBackdrop({bgFile=WHITE,edgeFile='Interface\\Tooltips\\UI-Tooltip-Border',edgeSize=9,insets={left=2,right=2,top=2,bottom=2}})
 frame:SetBackdropColor(.035,.045,.06,.62);frame:SetBackdropBorderColor(.27,.31,.36,.62)
 local icon=frame:CreateTexture(nil,'ARTWORK');icon:SetTexCoord(.08,.92,.08,.92)
 local bar=CreateFrame('StatusBar',nil,frame);bar:SetStatusBarTexture(WHITE);bar:SetMinMaxValues(0,1)
 local back=frame:CreateTexture(nil,'BACKGROUND');back:SetColorTexture(.04,.045,.065,.94);back:SetAllPoints(bar)
 local label=frame:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');label:SetJustifyH('LEFT')
 local remaining=frame:CreateFontString(nil,'OVERLAY','GameFontHighlightSmall');remaining:SetJustifyH('RIGHT')
 local low=frame:CreateTexture(nil,'ARTWORK');low:SetColorTexture(1,.2,.17,.15);low:SetAllPoints(bar);low:Hide()
 -- Separate overlay frame ensures the labels and cursor stay above status bar fill.
 local overlay=CreateFrame('Frame',nil,frame)
 overlay:SetFrameLevel(bar:GetFrameLevel()+5)
 label:SetParent(overlay);remaining:SetParent(overlay)
 local edge=overlay:CreateTexture(nil,'OVERLAY');edge:SetColorTexture(1,1,1,.95)
 -- Four crisp, single-pixel lines. Unlike the inherited tooltip border, these
 -- are independent from the animated fill and remain visible at all progress values.
 local thinEdges={}
 for i=1,4 do
  local line=overlay:CreateTexture(nil,'OVERLAY')
  thinEdges[i]=line
 end
 local iconEdges={}
 for i=1,4 do
  local line=overlay:CreateTexture(nil,'OVERLAY')
  iconEdges[i]=line
 end
 return {frame=frame,icon=icon,bar=bar,background=back,label=label,remaining=remaining,low=low,overlay=overlay,edge=edge,thinEdges=thinEdges,iconEdges=iconEdges,tickMarkers={},tickSignature=nil,key=key}
end
local function createGroup(module,keys)
 local f=CreateFrame('Frame','RMS'..module..'Timers',UIParent,'BackdropTemplate')
 f:SetBackdrop({bgFile=WHITE,edgeFile='Interface\\Tooltips\\UI-Tooltip-Border',edgeSize=10,insets={left=2,right=2,top=2,bottom=2}})
 f:SetBackdropColor(.035,.045,.06,0);f:SetBackdropBorderColor(.37,.44,.50,0)
 f:SetMovable(true);f:SetClampedToScreen(true);f:EnableMouse(true);f:RegisterForDrag('LeftButton')
 f:SetScript('OnDragStart',function(self) if preview[module] and not InCombatLockdown() then self:StartMoving() end end)
 f:SetScript('OnDragStop',function(self)
  self:StopMovingOrSizing();if not preview[module] or InCombatLockdown() then return end
  local x,y=self:GetCenter();local cx,cy=UIParent:GetCenter()
  if number(x) and number(y) and number(cx) and number(cy) then
   -- Keep all positions expressed in UIParent coordinates at scale 1.
   config[module].x=x-cx;config[module].y=y-cy
   T.Layout(module)
  end
 end)
 f:SetFrameStrata('MEDIUM')
 groups[module]=f;bars[module]={}
 for _,key in ipairs(keys) do
  local row=createRow(f,key);bars[module][key]=row
  row.frame:EnableMouse(true);row.frame:RegisterForDrag('LeftButton')
  row.frame:SetScript('OnDragStart',function()
   if preview[module] and not InCombatLockdown() then f:StartMoving() end
  end)
  row.frame:SetScript('OnDragStop',function()
   if preview[module] and not InCombatLockdown() then
    f:StopMovingOrSizing()
    local x,y=f:GetCenter();local cx,cy=UIParent:GetCenter()
    if number(x) and number(y) and number(cx) and number(cy) then
     config[module].x=x-cx;config[module].y=y-cy;T.Layout(module)
    end
   end
  end)
 end
end
local function formatTime(t)
 if not t then return '?' end
 if t>=60 then return string.format('%d:%02d',math.floor(t/60),math.floor(t%60)) end
 return string.format('%.1f',math.max(0,t))
end
local function barData(module,key,now)
 if preview[module] then
  local elapsed=math.max(0,now-(previewStarted[module] or now))
  if module=='swing' then
   local duration=key=='mh' and 2.6 or 1.8
   local offset=key=='mh' and 0 or .6
   return duration-((elapsed+offset)%duration),duration,true
  end
  local duration=key=='rupture' and 16 or 18
  local offset=key=='rupture' and 5.6 or 12.1
  return duration-((elapsed+offset)%duration),duration,true
 end
 if module=='swing' then
  local s=state[key];if not s.started or not s.duration then return nil,nil,false end
  local rem=s.started+s.duration-now
  if rem<0 then return nil,s.duration,false end
  return rem,s.duration,true
 end
 if not targetAlive() then return nil,nil,false end
 local a=auras[key]
 if a and a.targetEpoch==targetEpoch then
  -- Always prefer the live engine LuaDurationObject (reflects actual server
  -- duration including talents, combo points, and refreshes) over any estimate.
  if a.durationObj then
   if a.durationObj.HasExpired then
    local okExp,expired=pcall(a.durationObj.HasExpired,a.durationObj)
    if okExp and accessible(expired) and expired==true then
     return nil,nil,false
    end
   end
   local okRem,rem
   if a.durationObj.GetRemainingDuration then okRem,rem=pcall(a.durationObj.GetRemainingDuration,a.durationObj) end
   local okTot,tot
   if a.durationObj.GetTotalDuration then okTot,tot=pcall(a.durationObj.GetTotalDuration,a.durationObj) end
   if okRem and okTot and number(rem) and number(tot) and tot>0 then
    if rem>=0 then return rem,tot,true,nil,false,a.refreshEpoch end
    return nil,nil,false
   end
   return nil,nil,true,a.durationObj,false,a.refreshEpoch
  end
  if a.expires and number(a.expires) and a.duration and number(a.duration) then
   local rem=a.expires-now
   if rem>=0 then return rem,a.duration,true,nil,a.isEstimate,a.refreshEpoch end
  end
 end
 return nil,nil,false
end
-- A predicted tick marker is anchored to the aura's reported start time.
-- It is not a confirmed damage event; no marker is drawn without reliable timing.
-- All markers are created once and only repositioned when geometry/timing changes.
local function updateBleedTicks(row,key,c,total,active,aura)
 local lines=row.tickMarkers
 local allowed=c.tickLines~=false and active and total and total>0
 local interval=key=='garrote' and 3 or 2
 local start
 if preview.bleed then
  start=0 -- preview bars use their reported total duration as the timing cycle
 elseif aura and not aura.isEstimate and number(aura.expires) and number(aura.duration) then
  start=aura.expires-aura.duration
 else
  allowed=false
 end
 if not allowed then
  for _,line in ipairs(lines) do line:Hide() end
  row.tickSignature=nil
  return
 end
 local width,height=row.bar:GetWidth(),row.bar:GetHeight()
 if not width or not height or width<=0 or height<=0 then return end
 local vertical=c.vertical==true
 local reverse=c.reverse==true
 local scale=PIX and PIX.Scale and PIX.Scale(row.bar) or row.bar:GetEffectiveScale()
 if not scale or scale<=0 then scale=1 end
 local pixel=1/scale
 local red,green,blue=unpack(c.tickLineColor or {.90,.85,.66})
 -- In the client auras can be refreshed without the underlying timing changing.
 local signature=table.concat({tostring(total),tostring(start),tostring(width),tostring(height),tostring(vertical),tostring(reverse),tostring(pixel),tostring(red),tostring(green),tostring(blue)},':')
 if signature==row.tickSignature then return end
 row.tickSignature=signature
 local count=math.min(60,math.max(0,math.ceil(total/interval)-1))
 for n=1,count do
  local line=lines[n]
  if not line then
   line=row.overlay:CreateTexture(nil,'ARTWORK')
   lines[n]=line
  end
  -- Tick n follows (aura expiry - aura duration) + n * interval.
  -- Bar fill is remaining time / duration, so the marker is located
  -- at the remaining-time fraction when this tick is expected.
  local frac=1-(n*interval/total)
  line:ClearAllPoints()
  line:SetColorTexture(red,green,blue,.75)
  if vertical then
   local y=(reverse and (1-frac) or frac)*height
   line:SetPoint('BOTTOM',row.bar,'BOTTOM',0,y)
   line:SetSize(width,pixel)
  else
   local x=(reverse and (1-frac) or frac)*width
   line:SetPoint('LEFT',row.bar,'LEFT',x,0)
   line:SetSize(pixel,height)
  end
  line:Show()
 end
 for n=count+1,#lines do lines[n]:Hide() end
end
local function refreshRow(module,key,now)
 local row=bars[module][key];if not row then return end
 local c=config[module];local remain,total,active,durationObj,isEstimate,durationEpoch=barData(module,key,now)
 local listed=(c[key]~=false)
 row.frame:SetShown(c.enabled and listed and (preview[module] or active or (module=='bleed' and c.unknown and targetValid()) or (module=='swing' and c.showIdle)))
 -- A row may stay visible in an unknown/idle state without a valid timer.
 -- Its independently drawn border must not imply an active timer.
 local borderEnabled=c.rowBorders and c.rowBorders[key]
 if borderEnabled==nil then borderEnabled=c.border~=false end
 local chromeVisible=borderEnabled and row.frame:IsShown() and (active or preview[module])
 if row.thinEdges then
  for _,edge in ipairs(row.thinEdges) do edge:SetShown(chromeVisible==true) end
 end
 if row.iconEdges then
  local showIcon=chromeVisible and row.icon and row.icon:IsShown()
  for _,edge in ipairs(row.iconEdges) do edge:SetShown(showIcon==true) end
 end
 if not row.frame:IsShown() then
  row.lastDurationObj=nil
  row.lastDurationEpoch=nil
  if module=='bleed' then
   for _,line in ipairs(row.tickMarkers) do line:Hide() end
   row.tickSignature=nil
  end
  return
 end
 local color= module=='swing' and (key=='mh' and c.mhColor or c.ohColor) or (key=='rupture' and c.ruptureColor or c.garroteColor)
 local r,g,b=unpack(color)
 local warning=active and remain~=nil and remain<=c.warning
 local cr,cg,cb=warning and 1 or r,warning and .2 or g,warning and .18 or b
 if row.lastR~=cr or row.lastG~=cg or row.lastB~=cb then
  row.bar:SetStatusBarColor(cr,cg,cb);row.lastR,row.lastG,row.lastB=cr,cg,cb
 end
 -- Swing bars GROW as the swing advances; bleed bars count DOWN.
 local fraction=0
 if durationObj then
  if row.lastDurationObj~=durationObj or row.lastDurationEpoch~=durationEpoch then
   if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(row.bar) end
   local barTex=row.bar.GetStatusBarTexture and row.bar:GetStatusBarTexture()
   if barTex then barTex:SetAlpha(1) end
   local interp=Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
   local dir=Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1
   row.bar:SetTimerDuration(durationObj,interp,dir)
   row.lastDurationObj=durationObj
   row.lastDurationEpoch=durationEpoch
  end
 else
  row.lastDurationObj=nil
  row.lastDurationEpoch=nil
  fraction=(active and remain and total and total>0) and math.max(0,math.min(1,(module=='swing' and (total-remain) or remain)/total)) or 0
  if PIX and PIX.DrawFraction and active and remain and total and total>0 then
   PIX.DrawFraction(row.bar,fraction,{cr,cg,cb,1},false)
  else
   if PIX and PIX.ReleaseFraction then PIX.ReleaseFraction(row.bar) end
   row.bar:SetValue(fraction)
  end
 end
 if module=='bleed' then
  updateBleedTicks(row,key,c,total,active and not durationObj,auras[key])
 end
 if not row.iconInitialized then
  row.icon:SetTexture(module=='swing' and (key=='mh' and 135640 or 135641) or (key=='rupture' and 132302 or 132297))
  row.iconInitialized=true
 end
 local labelText=c.labels and (key=='mh' and 'MH' or key=='oh' and 'OH' or key=='rupture' and 'Rupture' or 'Garrote') or ''
 if labelText~=row.lastLabel then row.label:SetText(labelText);row.lastLabel=labelText end
 local showRemaining=c.style~='C' and (module=='bleed' and (c.bleedTextMode or 'time')~='none' or module~='bleed' and c.text~='none') and c.width>=75
 local wantSecretTime=showRemaining and durationObj and ((module=='bleed' and (c.bleedTextMode or 'time')=='time') or (module~='bleed' and c.text~='none'))
 local usedSecretText=false
 if wantSecretTime and durationObj.GetRemainingDuration then
  local okRem,rem=pcall(durationObj.GetRemainingDuration,durationObj)
  if okRem and rem~=nil then
   if row.remaining.rmsTimerCells then row.remaining.rmsTimerCells:Hide() end
   row.remaining:Show()
   local okFmt=pcall(row.remaining.SetFormattedText,row.remaining,'%.1f',rem)
   if okFmt then
    usedSecretText=true
    row.lastText=nil
   end
  end
 end
 if not usedSecretText then
  local txt=''
  if c.text~='none' then
   if not active then txt=module=='bleed' and 'UNKNOWN' or '--'
   elseif durationObj then txt=''
   elseif c.text=='elapsed' then txt=formatTime(total-remain)
   elseif c.text=='both' then txt=formatTime(remain)..' / '..formatTime(total)
   else txt=(isEstimate and '~' or '')..formatTime(remain) end
  end
  if module=='bleed' then
   local mode=c.bleedTextMode or 'time'
   if mode=='name' then txt=key=='rupture' and 'Rupture' or 'Garrote'
   elseif mode=='none' then txt='' end
  end
  if txt~=row.lastText then
   if PIX and PIX.TimerLabel then PIX.TimerLabel(row.remaining,txt) else row.remaining:SetText(txt) end
   row.lastText=txt
  end
  if showRemaining then
   row.remaining:Show()
   if row.remaining.rmsTimerCells and txt~='' then row.remaining.rmsTimerCells:Show() end
  else
   if PIX and PIX.HideTimerLabel then PIX.HideTimerLabel(row.remaining) else row.remaining:Hide() end
  end
 end
 -- Bleed text is exclusive: Time / Name / None uses only row.remaining.
 row.label:SetShown(module~='bleed' and c.style~='C' and c.labels and (c.style=='B' or c.width>=125))
 row.low:SetShown(warning and true or false)
 if module=='swing' and row.edge and c.edge~=false then
  local width=row.bar:GetWidth();local height=row.bar:GetHeight()
  local pixel=PIX.Pixel(row.bar)
  row.edge:ClearAllPoints()
  if c.vertical then
   row.edge:SetSize(width,pixel)
   row.edge:SetPoint("BOTTOM",row.bar,"BOTTOM",0,(c.reverse and (1-fraction) or fraction)*height)
  else
   row.edge:SetSize(pixel,height)
   row.edge:SetPoint("LEFT",row.bar,"LEFT",(c.reverse and (1-fraction) or fraction)*width,0)
  end
  row.edge:SetShown(active and fraction>0 and fraction<1)
 else row.edge:Hide() end
end
function T.Layout(module)
 local c=config[module];local parent=groups[module];if not c or not parent then return end
 local vertical=c.vertical
 local compact=c.style=='B'
 local thin=c.style=='C'
 local wide=c.width
 local tall=thin and math.max(4,c.height) or compact and math.max(6,math.min(c.height,12)) or c.height
 local sep=c.spacing or 0 -- Zero is a valid setting; no minimum forced.
 c.rowOffsets=c.rowOffsets or {}
 local iconOn=c.icons and c.style=='A'
 local defaultBorderOn=(c.border~=false)
 local defaultInset=defaultBorderOn and ((PIX and PIX.Pixel and PIX.Pixel(UIParent)) or 1) or 0
 local iconVisual=defaultBorderOn and math.max(1,tall-2*defaultInset) or tall
 local layoutSide=iconOn and iconVisual+4 or 0
 local gutter=compact and 26 or 0
 local rightGutter=compact and (c.text~='none' and 42 or 3) or 0
 local fw=wide+layoutSide+gutter+rightGutter
 local fh=tall
 local pad=compact and 5 or 0
 if compact and vertical then
  fw=tall+2
  fh=wide+24+(c.text~='none' and 20 or 0)
 end
 parent:SetSize(vertical and 2*fw+sep+2*pad or fw+2*pad,vertical and fh+2*pad or 2*fh+sep+2*pad)
 parent:SetScale(c.scale);parent:ClearAllPoints()
 parent:SetPoint('CENTER',UIParent,'CENTER',c.x/c.scale,c.y/c.scale)
 parent:EnableMouse(preview[module]==true)
 -- Neither B nor C draws a combined container. The individual tracks stand alone.
 parent:SetBackdropColor(0,0,0,0)
 parent:SetBackdropBorderColor(0,0,0,0)
 for i,key in ipairs(module=='swing' and {'mh','oh'} or {'rupture','garrote'}) do
  local row=bars[module][key];local frame=row.frame
  frame:SetSize(fw,fh);frame:ClearAllPoints()
  frame:EnableMouse(preview[module]==true)
  local ro=c.rowOffsets[key] or {}
  local dx=(ro.x or 0)/(c.scale or 1);local dy=(ro.y or 0)/(c.scale or 1)
  if vertical then frame:SetPoint('LEFT',parent,'LEFT',(i-1)*(fw+sep)+pad+dx,dy)
  else frame:SetPoint('TOPLEFT',parent,'TOPLEFT',pad+dx,-pad-(i-1)*(fh+sep)+dy) end
  row.icon:SetShown(iconOn)
  row.icon:ClearAllPoints()
  row.bar:ClearAllPoints();row.bar:SetSize(wide,tall)
  -- A: inset the fill inside the framed row, rather than painting over its border.
  -- B: the shared parent supplies the border; C: ultrathin lines have no inset.
  local borderOn=(c.rowBorders and c.rowBorders[key])
  if borderOn==nil then borderOn=c.border~=false end
  local inset=borderOn and ((PIX and PIX.Pixel and PIX.Pixel(frame)) or 1) or (thin and 1 or ((not compact and tall>=8) and 2 or 0))
  local iconSize=borderOn and math.max(1,tall-2*inset) or tall
  row.icon:SetSize(iconSize,iconSize)
  row.icon:SetPoint('LEFT',frame,'LEFT',1+math.max(0,math.floor((tall-iconSize)/2+.5)),0)
  row.bar:SetSize(wide-2*inset,math.max(1,tall-2*inset))
  if compact and vertical then
   row.bar:SetSize(math.max(1,tall-2),wide)
   row.bar:SetPoint('TOP',frame,'TOP',0,-21)
  else
   row.bar:SetPoint('LEFT',frame,'LEFT',layoutSide+gutter+inset,0)
  end
  row.bar:SetOrientation(vertical and 'VERTICAL' or 'HORIZONTAL')
  row.bar:SetReverseFill(c.reverse == true)
  row.overlay:ClearAllPoints();row.overlay:SetAllPoints(row.bar)
  local tc=c.textColor or {.95,.95,.95}
  row.label:SetTextColor(tc[1],tc[2],tc[3],1)
  row.remaining:SetTextColor(tc[1],tc[2],tc[3],1)
  row.tickSignature=nil
  row.label:ClearAllPoints();row.remaining:ClearAllPoints()
  if compact then
   if vertical then
    row.label:SetPoint('TOP',frame,'TOP',0,-1)
    row.remaining:SetPoint('TOP',row.bar,'BOTTOM',0,-4)
    row.remaining:SetJustifyH('CENTER')
   else
    row.label:SetPoint('LEFT',frame,'LEFT',4,0)
    row.remaining:SetPoint('LEFT',row.bar,'RIGHT',5,0)
    row.remaining:SetJustifyH('LEFT')
   end
  elseif not thin then
   row.label:SetPoint(c.reverse and 'RIGHT' or 'LEFT',row.bar,c.reverse and 'RIGHT' or 'LEFT',c.reverse and -4 or 4,0)
   local pos=module=='bleed' and (c.textPosition or 'center') or 'center'
   local point=pos=='left' and 'LEFT' or pos=='right' and 'RIGHT' or 'CENTER'
   local textInset=(PIX and PIX.Pixel and PIX.Pixel(row.bar)) or 1
   row.remaining:SetPoint(point,row.bar,point,pos=='left' and textInset or pos=='right' and -textInset or 0,0)
   row.remaining:SetJustifyH(point)
  end
  if module=='bleed' and compact and not vertical then
   row.remaining:ClearAllPoints()
   local pos=c.textPosition or 'center'
   local point=pos=='left' and 'LEFT' or pos=='right' and 'RIGHT' or 'CENTER'
   local textInset=(PIX and PIX.Pixel and PIX.Pixel(row.bar)) or 1
   row.remaining:SetPoint(point,row.bar,point,pos=='left' and textInset or pos=='right' and -textInset or 0,0)
   row.remaining:SetJustifyH(point)
  end
  -- Classic tooltip chrome only belongs to A. B uses bare bars; C uses
  -- precisely 1px custom-color edges with no ornate tooltip border.
  -- All styles share the same 1-physical-pixel bar outline as Energy.
  -- Row-specific overrides preserve independent MH/OH and Rupture/Garrote controls.
  frame:SetBackdropBorderColor(0,0,0,0)
  frame:SetBackdropColor(.035,.045,.06,compact and 0 or (thin and 1 or .62))
  local tint=(c.rowBorderColors and c.rowBorderColors[key]) or ((thin and module=='swing') and (c.thinBorderColor or {.62,.69,.76}) or {.43,.52,.63})
  row.borderLastX,row.borderLastY,row.borderLastW,row.borderLastH=nil,nil,nil,nil
  if borderOn and PIX and PIX.AlignBorder then
   PIX.AlignBorder(row.thinEdges,row.bar,row.bar:GetWidth(),row.bar:GetHeight(),tint)
   if row.iconEdges and iconOn then
    PIX.AlignBorder(row.iconEdges,row.icon,row.icon:GetWidth(),row.icon:GetHeight(),tint)
   end
  end
  for _,line in ipairs(row.thinEdges) do line:SetShown(borderOn==true) end
  if row.iconEdges then
   for _,line in ipairs(row.iconEdges) do line:SetShown(borderOn==true and iconOn==true) end
  end
 end
 T.Refresh(module)
end
-- Layout is often called before WoW finishes propagating scaled parent
-- coordinates. Verify absolute border edges after layout and while dragging,
-- but only rebuild the four textures when a screen-pixel coordinate changes.
local function updateBorderIfMoved(module,key)
 local c=config[module]
 local row=bars[module] and bars[module][key]
 if not c or not row or not row.bar or not PIX or not PIX.AlignBorder then return end
 local enabled=c.rowBorders and c.rowBorders[key]
 if enabled==nil then enabled=c.border~=false end
 if not enabled then return end
 local f=row.bar
 local left,top,w,h=f:GetLeft(),f:GetTop(),f:GetWidth(),f:GetHeight()
 if not left or not top or not w or not h then return end
 local scale=PIX.Scale(f)
 local x=math.floor(left*scale+.5)
 local y=math.floor(top*scale+.5)
 local rw=math.floor((left+w)*scale+.5)
 local rh=math.floor((top-h)*scale+.5)
 if x==row.borderLastX and y==row.borderLastY and
    rw==row.borderLastW and rh==row.borderLastH then return end
 row.borderLastX,row.borderLastY,row.borderLastW,row.borderLastH=x,y,rw,rh
 local thin=c.style=='C'
 local tint=(c.rowBorderColors and c.rowBorderColors[key]) or ((thin and module=='swing') and (c.thinBorderColor or {.62,.69,.76}) or {.43,.52,.63})
 PIX.AlignBorder(row.thinEdges,f,w,h,tint)
 if row.iconEdges and row.icon and row.icon:IsShown() then
  PIX.AlignBorder(row.iconEdges,row.icon,row.icon:GetWidth(),row.icon:GetHeight(),tint)
 end
end
function T.Refresh(module)
 if not config.swing then return end
 if not module or module=='swing' then
  updateBorderIfMoved('swing','mh');updateBorderIfMoved('swing','oh')
 end
 if not module or module=='bleed' then
  updateBorderIfMoved('bleed','rupture');updateBorderIfMoved('bleed','garrote')
 end
 local now=GetTime()
 if not module or module=='swing' then for _,k in ipairs({'mh','oh'}) do refreshRow('swing',k,now) end end
 if not module or module=='bleed' then for _,k in ipairs({'rupture','garrote'}) do refreshRow('bleed',k,now) end end
end
local function rescaleSwing()
 local now=GetTime()
 for _,hand in ipairs({'mh','oh'}) do
  local duration=durationFor(hand);local s=state[hand]
  if duration and duration>0 then
   if s.duration and s.duration>0 and s.started then
    local progress=math.max(0,math.min(1,(now-s.started)/s.duration))
    s.started=now-progress*duration
   end
   s.duration=duration
  end
 end
end
local function resetTargetState(bumpEpoch)
 if bumpEpoch then targetEpoch=targetEpoch+1 end
 auras={};castFallbacks={};pendingCasts={}
 knownPlayerAuraIDs={};recentAddedAuraIDs={};recentUpdatedAuraIDs={}
 hasBaselinePlayerAuras=false;lastPlayerIDsReadable=false;lastPlayerAuraCount=0
 lastAuraRestricted=false;lastTargetAuraEventAt=nil;lastTargetImmuneAt=nil
end
local function readAura(unit,index,filter)
 if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
  local ok,result=pcall(C_UnitAuras.GetAuraDataByIndex,unit,index,filter or 'HARMFUL')
  if not ok then return nil,'restricted' end
  if result==nil then return nil end
  if not accessible(result) or (canaccesstable and not canaccesstable(result)) then
   return nil,'restricted'
  end
  if type(result)=='table' then return result end
 end
 return nil
end
local function scanPlayerAuraIDs()
 local ids={}
 local count=0
 if C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs then
  local ok,list=pcall(C_UnitAuras.GetUnitAuraInstanceIDs,'target','HARMFUL|PLAYER')
  if ok and list~=nil and accessible(list) and (not canaccesstable or canaccesstable(list)) and type(list)=='table' then
   local readable=true
   for _,id in ipairs(list) do
    if accessible(id) then
     ids[id]=true;count=count+1
    else
     readable=false
    end
   end
   if readable then return ids,count,true end
  end
 end
 if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
  local readable=true
  for i=1,40 do
   local aura,err=readAura('target',i,'HARMFUL|PLAYER')
   if err then readable=false;break end
   if not aura then break end
   if accessible(aura.auraInstanceID) then
    ids[aura.auraInstanceID]=true;count=count+1
   else
    readable=false
   end
  end
  return ids,count,readable
 end
 return ids,0,false
end
local function tryAuraDuration(auraInstanceID)
 if not accessible(auraInstanceID) or not C_UnitAuras or not C_UnitAuras.GetAuraDuration then return nil end
 local okDur,durObj=pcall(C_UnitAuras.GetAuraDuration,'target',auraInstanceID)
 if okDur and durObj then return durObj end
 return nil
end
local function refreshAuras(isInit)
 if not targetAlive() then resetTargetState(false);return end
 local now=GetTime()
 local playerIDs,playerCount,playerIDsReadable=scanPlayerAuraIDs()
 if not isInit and hasBaselinePlayerAuras and playerIDsReadable then
  for id in pairs(playerIDs) do
   if not knownPlayerAuraIDs[id] then
    recentAddedAuraIDs[id]=now
   end
  end
 end
 if playerIDsReadable then
  knownPlayerAuraIDs=playerIDs
  hasBaselinePlayerAuras=true
 end
 for id,ts in pairs(recentAddedAuraIDs) do
  if (now-ts)>0.6 or (playerIDsReadable and not playerIDs[id]) then recentAddedAuraIDs[id]=nil end
 end
 for id,ts in pairs(recentUpdatedAuraIDs) do
  if (now-ts)>0.6 or (playerIDsReadable and not playerIDs[id]) then recentUpdatedAuraIDs[id]=nil end
 end
 local found={};local restricted=false;local playerRestricted=false;local nonBleedIDs={}
 local filter=config.bleed.onlyMine and 'HARMFUL|PLAYER' or 'HARMFUL'
 if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
  for i=1,40 do
   local aura,err=readAura('target',i,filter)
   if err then
    restricted=true
    if filter=='HARMFUL|PLAYER' then playerRestricted=true end
    break
   end
   if not aura then break end
   local key=matchSpellKey(aura.spellId,aura.name)
   local aid=accessible(aura.auraInstanceID) and aura.auraInstanceID or nil
   if key then
    local mine=(not config.bleed.onlyMine)
     or (filter=='HARMFUL|PLAYER')
     or (accessible(aura.isFromPlayerOrPlayerPet) and aura.isFromPlayerOrPlayerPet)
     or (accessible(aura.sourceUnit) and (aura.sourceUnit=='player' or aura.sourceUnit=='pet'))
    if mine then
     local duration=number(aura.duration);local expires=number(aura.expirationTime)
     if duration and duration>0 and expires then
      found[key]={targetEpoch=targetEpoch,duration=duration,expires=expires,auraInstanceID=aid,source='aura'}
     elseif aura.auraInstanceID~=nil then
      local durObj=tryAuraDuration(aura.auraInstanceID)
      if durObj then
       local reused=durObj
       local existing=auras[key]
       if existing and existing.targetEpoch==targetEpoch and existing.durationObj
          and aid and existing.auraInstanceID==aid then
        reused=existing.durationObj
       end
       found[key]={targetEpoch=targetEpoch,durationObj=reused,auraInstanceID=aid,source='durationObj'}
      else
       restricted=true
       if filter=='HARMFUL|PLAYER' then playerRestricted=true end
      end
     else
      restricted=true
      if filter=='HARMFUL|PLAYER' then playerRestricted=true end
     end
    end
   elseif not accessible(aura.spellId) and not accessible(aura.name) then
    restricted=true
    if filter=='HARMFUL|PLAYER' then playerRestricted=true end
   elseif aid then
    nonBleedIDs[aid]=true
   end
  end
  if not playerRestricted and filter~='HARMFUL|PLAYER' and (next(pendingCasts)~=nil or next(castFallbacks)~=nil) then
   for i=1,40 do
    local aura,err=readAura('target',i,'HARMFUL|PLAYER')
    if err then playerRestricted=true;break end
    if not aura then break end
    if not accessible(aura.spellId) and not accessible(aura.name) then playerRestricted=true;break end
   end
  end
 end
 if playerRestricted and playerCount==0 then
  playerIDsReadable=false
 end
 lastPlayerIDsReadable=playerIDsReadable
 lastPlayerAuraCount=playerCount
 for k,fb in pairs(castFallbacks) do
  local expired=fb.expires and fb.expires<=now
  if fb.durationObj and fb.durationObj.HasExpired then
   local okExp,isExp=pcall(fb.durationObj.HasExpired,fb.durationObj)
   if okExp and accessible(isExp) and isExp==true then expired=true end
  end
  if fb.targetEpoch~=targetEpoch or expired or found[k] then
   castFallbacks[k]=nil
  elseif playerIDsReadable and playerCount==0 then
   castFallbacks[k]=nil
  elseif fb.auraInstanceID and playerIDsReadable and not playerIDs[fb.auraInstanceID] then
   castFallbacks[k]=nil
  elseif not playerRestricted then
   castFallbacks[k]=nil
  end
 end
 for k,pc in pairs(pendingCasts) do
  if pc.targetEpoch~=targetEpoch or (now-pc.castAt)>0.45 then
   pendingCasts[k]=nil
  elseif found[k] then
   pendingCasts[k]=nil
  elseif playerRestricted then
   local recentImmune=lastTargetImmuneAt and math.abs(lastTargetImmuneAt-pc.castAt)<=0.25
   if recentImmune then
    pendingCasts[k]=nil
    log('rejected pending '..k..' (immune)')
   else
    local otherKey=(k=='rupture') and 'garrote' or 'rupture'
    local claimedOther=(found[otherKey] and found[otherKey].auraInstanceID) or (castFallbacks[otherKey] and castFallbacks[otherKey].auraInstanceID)
    local matchedID,bestDelta
    if playerIDsReadable then
     for id,addedAt in pairs(recentAddedAuraIDs) do
      if playerIDs[id] and id~=claimedOther and not nonBleedIDs[id] then
       local delta=math.abs(addedAt-pc.castAt)
       if delta<=0.40 and (not bestDelta or delta<bestDelta) then
        matchedID,bestDelta=id,delta
       end
      end
     end
     if not matchedID then
      local existingFb=castFallbacks[k]
      local existingID=existingFb and existingFb.auraInstanceID
      if existingID and playerIDs[existingID] then
       local updAt=recentUpdatedAuraIDs[existingID]
       if (updAt and math.abs(updAt-pc.castAt)<=0.40)
          or (lastTargetAuraEventAt and math.abs(lastTargetAuraEventAt-pc.castAt)<=0.40) then
        matchedID=existingID
       end
      end
     end
    end
    local confirmed=(matchedID~=nil)
    if not confirmed and not playerIDsReadable and lastTargetAuraEventAt and math.abs(lastTargetAuraEventAt-pc.castAt)<=0.35 then
     confirmed=true
    end
    if confirmed then
     if matchedID then recentAddedAuraIDs[matchedID]=nil;recentUpdatedAuraIDs[matchedID]=nil end
     local durObj=matchedID and tryAuraDuration(matchedID) or nil
     local dur,exp,isEst
     if durObj then
      -- Use the real engine LuaDurationObject (accounts for all talents, CP,
      -- and refreshes). Never fall back to hardcoded base durations when a
      -- real aura duration object is available.
      local okRem,rem
      if durObj.GetRemainingDuration then okRem,rem=pcall(durObj.GetRemainingDuration,durObj) end
      local okTot,tot
      if durObj.GetTotalDuration then okTot,tot=pcall(durObj.GetTotalDuration,durObj) end
      if okRem and okTot and number(rem) and number(tot) and tot>0 then
       dur=tot;exp=now+rem;isEst=false
      else
       dur=nil;exp=nil;isEst=false
      end
     else
      dur=pc.duration
      exp=pc.castAt+dur
      isEst=true
     end
     local prevEpoch=castFallbacks[k] and castFallbacks[k].refreshEpoch or 0
     castFallbacks[k]={
      targetEpoch=targetEpoch,
      duration=dur,
      expires=exp,
      castAt=pc.castAt,
      isEstimate=isEst,
      auraInstanceID=matchedID,
      durationObj=durObj,
      refreshEpoch=prevEpoch+1,
      source=durObj and 'aura-durObj' or (matchedID and 'cast+id' or 'cast'),
     }
     pendingCasts[k]=nil
     log('confirmed bleed '..k..' id='..tostring(matchedID)..' durObj='..tostring(durObj~=nil)..' dur='..tostring(dur))
    end
   end
  end
 end
 for k,fb in pairs(castFallbacks) do
  if not found[k] and fb.targetEpoch==targetEpoch then
   if fb.durationObj or (fb.expires and fb.expires>now) then
    found[k]=fb
   end
  end
 end
 if restricted then
  -- Preserve previously confirmed values on the same target when aura reads are restricted.
  for k,old in pairs(auras) do
   if old.targetEpoch==targetEpoch and not found[k] then
    local droppedByID=old.auraInstanceID and playerIDsReadable and not playerIDs[old.auraInstanceID]
    local droppedByEmpty=(old.source=='cast' or old.source=='cast+id' or old.source=='aura-durObj') and playerIDsReadable and playerCount==0
    if not droppedByID and not droppedByEmpty then
     if (old.expires and number(old.expires) and old.expires>now) or old.durationObj then
      found[k]=old
     end
    end
   end
  end
  log('target aura scan restricted: retaining confirmed timers')
 end
 lastAuraRestricted=restricted
 auras=found
end
local function rememberComboPoints()
 if not UnitPower or not Enum or not Enum.PowerType then return end
 local ok,points=pcall(UnitPower,'player',Enum.PowerType.ComboPoints)
 if ok and number(points) and points>=1 and points<=5 then
  comboPoints,comboTime=points,GetTime()
 end
end
local function recordBleedCast(spellID)
 if not targetAlive() then return end
 local key=matchSpellKey(spellID,nil)
 if not key then return end
 local now=GetTime()
 local duration,isEstimate
 if key=='garrote' then
  duration=18
  isEstimate=false
 else
  local recentCP=comboTime and (now-comboTime)<2 and comboPoints
  local cp=recentCP or (settings and settings.snd and settings.snd.fallbackPoints) or 5
  comboPoints,comboTime=nil,nil
  duration=6+2*cp
  isEstimate=(recentCP==nil)
 end
 pendingCasts[key]={
  targetEpoch=targetEpoch,
  duration=duration,
  castAt=now,
  isEstimate=isEstimate,
 }
 log('bleed cast pending '..key..' dur='..tostring(duration))
 refreshAuras(false)
 T.Refresh('bleed')
 if C_Timer and C_Timer.After then
  C_Timer.After(0.1,function() refreshAuras(false);T.Refresh('bleed') end)
  C_Timer.After(0.45,function() refreshAuras(false);T.Refresh('bleed') end)
 end
end
function T.Preview(value,module)
 if module ~= 'swing' and module ~= 'bleed' then return end
 preview[module]=value==true
 if preview[module] then previewStarted[module]=GetTime() end
 T.Layout(module)
end
function T.Configure(module,key,value)
 if not config[module] or config[module][key]==nil then return end
 config[module][key]=value
 if module=='bleed' then refreshAuras() end
 T.Layout(module)
end
-- Fine positioning uses per-row offsets in UIParent coordinates; dragging the
-- overall group remains unchanged and existing saved group positions still work.
function T.NudgeRow(module,key,dx,dy)
 if not config[module] then return false end
 if module=='swing' and key~='mh' and key~='oh' then return false end
 if module=='bleed' and key~='rupture' and key~='garrote' then return false end
 local c=config[module];c.rowOffsets=c.rowOffsets or {}
 local offset=c.rowOffsets[key] or {x=0,y=0};c.rowOffsets[key]=offset
 local row=bars[module] and bars[module][key]
 local px=(PIX and PIX.Pixel and PIX.Pixel(UIParent)) or 1
 local left=row and row.bar and row.bar:GetLeft()
 local bottom=row and row.bar and row.bar:GetBottom()
 local snapX=left and PIX and PIX.SnapScreen and (PIX.SnapScreen(left)-left) or 0
 local snapY=bottom and PIX and PIX.SnapScreen and (PIX.SnapScreen(bottom)-bottom) or 0
 offset.x=(offset.x or 0)+snapX+dx
 offset.y=(offset.y or 0)+snapY+dy
 -- Saved row offsets remain in UIParent units and represent whole screen pixels.
 T.Layout(module)
 return true
end
function T.Debug(enabled) debug=enabled and true or false end
function T.Report()
 local guid=currentTarget() or (targetValid() and 'secret' or 'none')
 print('|cff57dec5RMS timers|r MH '..tostring(state.mh.duration)..' OH '..tostring(state.oh.duration)..' target '..tostring(guid)..' restricted='..tostring(lastAuraRestricted)..' playerAuras='..tostring(lastPlayerAuraCount)..' idsReadable='..tostring(lastPlayerIDsReadable))
 for _,k in ipairs({'rupture','garrote'}) do local a=auras[k];print('  '..k..' '..(a and ('source='..tostring(a.source)..' id='..tostring(a.auraInstanceID)..' expires='..tostring(a.expires)..' duration='..tostring(a.duration)..' durObj='..tostring(a.durationObj~=nil)) or 'unavailable')) end
 for i=math.max(1,#records-12),#records do print('  '..records[i]) end
end
function T.Initialize(db)
 if settings then return end
 settings=db;settings.swing=settings.swing or {};settings.bleed=settings.bleed or {}
 for key,def in pairs(defaults) do defaultsInto(settings[key],def);config[key]=settings[key] end
 createGroup('swing',{'mh','oh'});createGroup('bleed',{'rupture','garrote'})
 T.Layout('swing');T.Layout('bleed');rescaleSwing();refreshAuras(true)
 local events=CreateFrame('Frame')
 for _,event in ipairs({'PLAYER_SWING','PLAYER_SWING_RANGE_UPDATE','UNIT_ATTACK_SPEED','PLAYER_TARGET_CHANGED','PLAYER_REGEN_ENABLED','PLAYER_REGEN_DISABLED'}) do pcall(events.RegisterEvent,events,event) end
 pcall(events.RegisterUnitEvent,events,'UNIT_AURA','target')
 pcall(events.RegisterUnitEvent,events,'UNIT_COMBAT','target')
 events:SetScript('OnEvent',function(_,event,...)
  if event=='PLAYER_SWING' then
   local dur,hand=...
   if not number(dur) or dur<=0 or not number(hand) then log('swing secret/invalid');return end
   if hand==0 or hand==1 then
    local key=hand==0 and 'mh' or 'oh'
    local s=state[key];s.duration=dur;s.started=GetTime()
    log(key..' swing '..tostring(dur))
   end
  elseif event=='UNIT_ATTACK_SPEED' then rescaleSwing()
  elseif event=='PLAYER_TARGET_CHANGED' then resetTargetState(true);rememberComboPoints();refreshAuras(true)
  elseif event=='UNIT_AURA' then
   local unit,updateInfo=...
   if unit=='target' then
    local now=GetTime()
    lastTargetAuraEventAt=now
    if updateInfo~=nil and accessible(updateInfo) and (not canaccesstable or canaccesstable(updateInfo)) and type(updateInfo)=='table' then
     local added=updateInfo.addedAuras
     if added~=nil and accessible(added) and (not canaccesstable or canaccesstable(added)) and type(added)=='table' then
      for _,aura in ipairs(added) do
       if type(aura)=='table' and accessible(aura) and (not canaccesstable or canaccesstable(aura)) and accessible(aura.auraInstanceID) then
        recentAddedAuraIDs[aura.auraInstanceID]=now
       end
      end
     end
     local upd=updateInfo.updatedAuraInstanceIDs
     if upd~=nil and accessible(upd) and (not canaccesstable or canaccesstable(upd)) and type(upd)=='table' then
      for _,id in ipairs(upd) do
       if accessible(id) then
        recentUpdatedAuraIDs[id]=now
        -- Re-fetch the live LuaDurationObject when an active bleed aura is refreshed or extended by talents/abilities.
        for k,fb in pairs(castFallbacks) do
         if fb.auraInstanceID==id and fb.targetEpoch==targetEpoch then
          local freshDur=tryAuraDuration(id)
          if freshDur then
           fb.durationObj=freshDur
           fb.refreshEpoch=(fb.refreshEpoch or 0)+1
           local okRem,rem
           if freshDur.GetRemainingDuration then okRem,rem=pcall(freshDur.GetRemainingDuration,freshDur) end
           local okTot,tot
           if freshDur.GetTotalDuration then okTot,tot=pcall(freshDur.GetTotalDuration,freshDur) end
           if okRem and okTot and number(rem) and number(tot) and tot>0 then
            fb.duration=tot;fb.expires=now+rem;fb.isEstimate=false
           else
            fb.duration=nil;fb.expires=nil;fb.isEstimate=false
           end
          end
         end
        end
       end
      end
     end
     local rem=updateInfo.removedAuraInstanceIDs
     if rem~=nil and accessible(rem) and (not canaccesstable or canaccesstable(rem)) and type(rem)=='table' then
      for _,id in ipairs(rem) do
       if accessible(id) then recentAddedAuraIDs[id]=nil;recentUpdatedAuraIDs[id]=nil end
      end
     end
    end
    refreshAuras(false)
   end
  elseif event=='UNIT_COMBAT' then
   local unit,combatEvent,_,_,schoolMask=...
   if unit=='target' and accessible(combatEvent) and combatEvent=='IMMUNE' then
    local mask=number(schoolMask)
    if not mask or mask==0 or mask==1 or (bit and bit.band and bit.band(mask,1)~=0) then
     local now=GetTime()
     lastTargetImmuneAt=now
     log('target physical/bleed immune mask='..tostring(mask))
     for k,pc in pairs(pendingCasts) do
      if pc.targetEpoch==targetEpoch and math.abs(now-pc.castAt)<=0.35 then
       pendingCasts[k]=nil
       log('cancelled pending '..k..' (immune)')
      end
     end
     for k,fb in pairs(castFallbacks) do
      if fb.targetEpoch==targetEpoch and (now-(fb.castAt or 0))<=0.25 then
       castFallbacks[k]=nil
       if auras[k] and auras[k].source~='aura' then auras[k]=nil end
       log('revoked fallback '..k..' (immune)')
      end
     end
    end
   end
  elseif event=='PLAYER_REGEN_ENABLED' or event=='PLAYER_REGEN_DISABLED' then refreshAuras(false)
  end
  T.Refresh()
 end)
 local playerEvents=CreateFrame('Frame')
 pcall(playerEvents.RegisterUnitEvent,playerEvents,'UNIT_SPELLCAST_SUCCEEDED','player')
 pcall(playerEvents.RegisterUnitEvent,playerEvents,'UNIT_POWER_UPDATE','player')
 playerEvents:SetScript('OnEvent',function(_,event,_,_,spellID)
  if event=='UNIT_POWER_UPDATE' then rememberComboPoints()
  elseif event=='UNIT_SPELLCAST_SUCCEEDED' then recordBleedCast(spellID) end
 end)
 events:SetScript('OnUpdate',function(_,elapsed)
  -- Visual position follows every rendered frame; only aura scans are throttled.
  T.Refresh()
  nextAura=nextAura+elapsed
  if nextAura>1.5 and not InCombatLockdown() then nextAura=0;refreshAuras(false) end
 end)
end
