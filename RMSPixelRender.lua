-- Physical-pixel geometry helpers adapted from the Wrack HUD 0.4.13-beta2
-- rendering approach. Only static chrome snaps to pixels. Animated positions
-- are deliberately fractional, so a countdown does not jump in 1px steps.
RMSPixelRender = RMSPixelRender or {}
local P = RMSPixelRender
function P.Scale(parent)
 local effective=(parent and parent:GetEffectiveScale()) or 1
 local root=UIParent:GetEffectiveScale() or 1
 local rootWidth=UIParent:GetWidth() or 0
 if type(GetPhysicalScreenSize)=='function' and root>0 and rootWidth>0 then
  local ok,w=pcall(GetPhysicalScreenSize)
  if ok and type(w)=='number' and w>0 then return (w/rootWidth)*(effective/root) end
 end
 return effective>0 and effective or 1
end
function P.Pixel(parent) return 1/math.max(.01,P.Scale(parent)) end
-- Snap UIParent-relative positions to the actual physical pixel lattice.
-- Positions are expressed in UIParent units, not individual tracker units.
function P.SnapScreen(value)
 local scale=P.Scale(UIParent)
 return math.floor(value*scale+.5)/scale
end
-- The saved position is the CENTER of a scaled tracker. Snap the lower-left
-- corner instead: unlike rounding the center, this handles odd bar widths and
-- fractional UIParent centers without producing half-pixel border offsets.
function P.SnapCentered(x,y,width,height,trackScale)
 local cx,cy=UIParent:GetCenter()
 if not cx or not cy then return x,y end
 local sx,sy=(width or 0)*(trackScale or 1),(height or 0)*(trackScale or 1)
 return P.SnapScreen(cx+x-sx/2)-cx+sx/2,
        P.SnapScreen(cy+y-sy/2)-cy+sy/2
end
function P.NudgeCentered(x,y,width,height,trackScale,dx,dy)
 local cx,cy=UIParent:GetCenter()
 if not cx or not cy then return x,y end
 local sx,sy=(width or 0)*(trackScale or 1),(height or 0)*(trackScale or 1)
 local pixel=P.Pixel(UIParent)
 local left=P.SnapScreen(cx+x-sx/2)+(dx or 0)*pixel
 local bottom=P.SnapScreen(cy+y-sy/2)+(dy or 0)*pixel
 return P.SnapScreen(left)-cx+sx/2,
        P.SnapScreen(bottom)-cy+sy/2
end
function P.AlignBorder(lines,parent,width,height,rgb)
 if not parent or not lines then return end
 local scale=P.Scale(parent)
 local px=1/scale
 local originX,originTop=parent:GetLeft() or 0,parent:GetTop() or 0
 local w,h=width or parent:GetWidth(),height or parent:GetHeight()
 if not w or not h then return end
 local function pixel(v) return math.floor(v*scale+.5) end
 local l,r=pixel(originX),pixel(originX+w)
 local t,b=pixel(originTop),pixel(originTop-h)
 local rw,rh=r-l,t-b
 if rw<2 or rh<2 then
  for _,edge in ipairs(lines) do edge:Hide() end
  return
 end
 local function segment(tex,x,y,pw,ph)
  tex:ClearAllPoints()
  tex:SetPoint('TOPLEFT',parent,'TOPLEFT',x/scale-originX,y/scale-originTop)
  tex:SetSize(math.max(1,pw)*px,math.max(1,ph)*px)
  tex:SetColorTexture(rgb[1],rgb[2],rgb[3],1)
  tex:Show()
 end
 segment(lines[1],l,t,rw,1)
 segment(lines[2],l,b+1,rw,1)
 segment(lines[3],l,t-1,1,rh-2)
 segment(lines[4],r-1,t-1,1,rh-2)
end


-- Soft-edge timer fill: complete physical pixels plus an alpha-weighted
-- fractional leading pixel. Static border geometry is left to the host layout.
-- This is only used with *readable* timer fractions. A native duration/statusbar
-- remains the fallback when Forever returns secret duration values.
function P.DrawFraction(bar, fraction, rgb, markerEnabled)
 if not bar or type(fraction)~='number' or fraction~=fraction then return end
 fraction=math.max(0,math.min(1,fraction))
 local w,h=bar:GetWidth(),bar:GetHeight()
 if not w or not h or w<=0 or h<=0 then return end
 local scale=P.Scale(bar)
 if scale<=0 then return end
 local px=1/scale
 if not bar.rmsSoftFill then
  bar.rmsSoftFill=bar:CreateTexture(nil,'ARTWORK')
  bar.rmsSoftFill:SetTexture('Interface\\Buttons\\WHITE8X8')
  bar.rmsSoftEdge=bar:CreateTexture(nil,'ARTWORK')
  bar.rmsSoftEdge:SetTexture('Interface\\Buttons\\WHITE8X8')
  bar.rmsCursor=bar:CreateTexture(nil,'OVERLAY')
  bar.rmsCursor:SetColorTexture(1,1,1,.8)
 end
 local c=rgb or {1,1,1,1}
 bar.rmsSoftFill:SetVertexColor(c[1] or 1,c[2] or 1,c[3] or 1,c[4] or 1)
 bar.rmsSoftEdge:SetVertexColor(c[1] or 1,c[2] or 1,c[3] or 1,c[4] or 1)
 local vertical=bar:GetOrientation()=='VERTICAL'
 local reverse=bar.GetReverseFill and bar:GetReverseFill() or false
 -- Fractional coverage interpolates the slow edge *without* changing timing.
 local span=(vertical and h or w)*scale
 local complete=math.floor(span*fraction)
 local residual=span*fraction-complete
 local fullSize=complete/scale
 local offset=fullSize
 local base=bar.rmsSoftFill
 local edge=bar.rmsSoftEdge
 local cursor=bar.rmsCursor
 base:ClearAllPoints();edge:ClearAllPoints();cursor:ClearAllPoints()
 if vertical then
  local anchor=reverse and 'TOP' or 'BOTTOM'
  base:SetPoint(anchor,bar,anchor,0,0)
  base:SetSize(w,math.max(.001,fullSize))
  edge:SetPoint(anchor,bar,anchor,0,(reverse and -1 or 1)*offset)
  edge:SetSize(w,px)
  cursor:SetPoint(anchor,bar,anchor,0,(reverse and -1 or 1)*math.min(h,span*fraction/scale))
  cursor:SetSize(w,px)
 else
  local anchor=reverse and 'RIGHT' or 'LEFT'
  base:SetPoint(anchor,bar,anchor,0,0)
  base:SetSize(math.max(.001,fullSize),h)
  edge:SetPoint(anchor,bar,anchor,(reverse and -1 or 1)*offset,0)
  edge:SetSize(px,h)
  cursor:SetPoint(anchor,bar,anchor,(reverse and -1 or 1)*math.min(w,span*fraction/scale),0)
  cursor:SetSize(px,h)
 end
 base:SetShown(complete>0)
 edge:SetAlpha(residual)
 edge:SetShown(residual>.0001 and fraction<1)
 cursor:SetShown(markerEnabled==true and fraction>0 and fraction<1)
 if bar.GetStatusBarTexture then
  local texture=bar:GetStatusBarTexture()
  if texture then texture:SetAlpha(0) end
 end
 bar.rmsSoftActive=true
end
function P.ReleaseFraction(bar)
 if not bar or not bar.rmsSoftActive then return end
 for _,key in ipairs({'rmsSoftFill','rmsSoftEdge','rmsCursor'}) do
  if bar[key] then bar[key]:Hide() end
 end
 if bar.GetStatusBarTexture then
  local texture=bar:GetStatusBarTexture()
  if texture then texture:SetAlpha(1) end
 end
 bar.rmsSoftActive=false
end


-- Stable numeric labels: fixed digit positions, but punctuation occupies only
-- its natural width. The old 12 equally-wide cells made 5.6 look like 5 . 6.
-- A two-digit integral area keeps 11.1 -> 10.9 and 9.9 -> 10.0 aligned.
local function timerPattern(text)
 local sign,integer,dec,suffix=text:match('^(~?)(%d+)%.(%d)(s?)$')
 if integer then return 'decimal',sign,integer,dec,suffix end
 local minutes,seconds=text:match('^(%d+):(%d%d)$')
 if minutes then return 'clock','',minutes,seconds,'' end
 local number,secondsSuffix=text:match('^(%d+)(s?)$')
 if number then return 'integer','',number,'',secondsSuffix end
 return nil
end
local function configureCells(label,holder)
 local font,size,flags=label:GetFont()
 size=size or 12
 if holder.font==font and holder.fontSize==size and holder.fontFlags==flags then return end
 local sample=holder.sample
 if not sample then
  sample=holder:CreateFontString(nil,'OVERLAY')
  holder.sample=sample
 end
 if font then sample:SetFont(font,size,flags) else sample:SetFontObject('GameFontHighlightSmall') end
 local maxDigit=0
 for i=0,9 do
  sample:SetText(tostring(i))
  maxDigit=math.max(maxDigit,sample:GetStringWidth() or 0)
 end
 sample:SetText('.')
 local dot=sample:GetStringWidth() or 0
 sample:SetText(':')
 local colon=sample:GetStringWidth() or 0
 sample:SetText('s')
 local suffix=sample:GetStringWidth() or 0
 -- Never add arbitrary padding between glyphs; equal-width digit cells alone
 -- prevent digit-to-digit jitter. At tiny UI scales, retain legibility.
 holder.digitWidth=math.max(3,maxDigit)
 holder.dotWidth=math.max(1,dot)
 holder.colonWidth=math.max(1,colon)
 holder.suffixWidth=math.max(2,suffix)
 holder.font,holder.fontSize,holder.fontFlags=font,size,flags
 for _,ch in ipairs(holder.cells) do
  if font then ch:SetFont(font,size,flags) else ch:SetFontObject('GameFontHighlightSmall') end
 end
 sample:SetText('')
end
function P.TimerLabel(label,value,compact,iconFrame,below)
 if not label then return end
 local text=type(value)=='string' and value or tostring(value or '')
 local kind,sign,integer,tail,suffix=timerPattern(text)
 if not kind then
  if label.rmsTimerCells then label.rmsTimerCells:Hide() end
  label:SetText(text)
  return
 end
 local holder=label.rmsTimerCells
 if not holder then
  local parent=label:GetParent()
  holder=CreateFrame('Frame',nil,parent)
  holder:SetFrameLevel(parent:GetFrameLevel()+8)
  holder:SetPoint('CENTER',label,'CENTER',0,0)
  holder.cells={}
  for i=1,8 do
   local ch=holder:CreateFontString(nil,'OVERLAY')
   ch:SetJustifyH('CENTER')
   holder.cells[i]=ch
  end
  label.rmsTimerCells=holder
 end
 configureCells(label,holder)
 -- Only the icon variant uses a closer optical tracking; bar timers keep
 -- the original spacing. Never alter numeric value or timebase to smooth text.
 local dw=compact and math.max(3,holder.digitWidth*.84) or holder.digitWidth
 local dotWidth=compact and math.max(1,holder.dotWidth*.90) or holder.dotWidth
 local colonWidth=holder.colonWidth
 local widths,chars={},{}
 if kind=='decimal' then
  local digits=math.max(2,#integer)
  for i=1,digits do widths[#widths+1]=dw; chars[#chars+1]='' end
  for i=1,#integer do chars[digits-#integer+i]=integer:sub(i,i) end
  widths[#widths+1]=dotWidth; chars[#chars+1]='.'
  widths[#widths+1]=dw; chars[#chars+1]=tail
 elseif kind=='clock' then
  local digits=math.max(2,#integer)
  for i=1,digits do widths[#widths+1]=dw; chars[#chars+1]='' end
  for i=1,#integer do chars[digits-#integer+i]=integer:sub(i,i) end
  widths[#widths+1]=colonWidth; chars[#chars+1]=':'
  for i=1,#tail do widths[#widths+1]=dw;chars[#chars+1]=tail:sub(i,i) end
 else
  local digits=math.max(3,#integer)
  for i=1,digits do widths[#widths+1]=dw;chars[#chars+1]='' end
  for i=1,#integer do chars[digits-#integer+i]=integer:sub(i,i) end
 end
 if suffix~='' then widths[#widths+1]=holder.suffixWidth;chars[#chars+1]=suffix end
 if sign~='' then
  table.insert(widths,1,dw);table.insert(chars,1,sign)
 end
 local total=0
 for _,w in ipairs(widths) do total=total+w end
 holder:SetSize(total,holder.fontSize+5)
 -- Icon labels use compact fixed glyph advances, not the bar-label footprint.
 -- The leading integer slot stays reserved for stable 11.1 -> 10.9 motion,
 -- but its EMPTY area must not count toward optical centering for 0.8 / 8.7.
 -- Recenter only when the number of integer digits changes, never per digit.
 local leadingBlank=0
 if compact and kind=='decimal' and #integer==1 then leadingBlank=dw end
 local opticalOffset=-leadingBlank*.5
 if iconFrame then
  local anchor=below and 'ICON_BELOW' or 'ICON_CENTER'
  if holder.anchor~=anchor or holder.iconFrame~=iconFrame or holder.iconOffset~=opticalOffset then
   holder:ClearAllPoints()
   if below then
    holder:SetPoint('TOP',iconFrame,'BOTTOM',opticalOffset,-6)
   else
    holder:SetPoint('CENTER',iconFrame,'CENTER',opticalOffset,0)
   end
   holder.anchor=anchor
   holder.iconFrame=iconFrame
   holder.iconOffset=opticalOffset
  end
 else
  local justify=label.GetJustifyH and label:GetJustifyH() or 'CENTER'
  local anchor=justify=='LEFT' and 'LEFT' or justify=='RIGHT' and 'RIGHT' or 'CENTER'
  if holder.anchor~=anchor or holder.iconFrame then
   holder:ClearAllPoints();holder:SetPoint(anchor,label,anchor,0,0);holder.anchor=anchor
   holder.iconFrame=nil
   holder.iconOffset=nil
  end
 end
 holder:SetShown(label:IsShown())
 label:SetText('')
 local r,g,b,a=label:GetTextColor()
 local x=0
 for i,ch in ipairs(holder.cells) do
  if widths[i] then
   ch:ClearAllPoints()
   ch:SetSize(widths[i],holder.fontSize+5)
   ch:SetPoint('LEFT',holder,'LEFT',x,0)
   ch:SetText(chars[i])
   ch:SetTextColor(r or 1,g or 1,b or 1,a or 1)
   ch:Show()
   x=x+widths[i]
  else
   ch:Hide()
  end
 end
end

-- Icon countdowns deliberately use ONE FontString, not compressed glyph cells.
-- Squeezing cell advances below the font's actual glyph width caused overlap,
-- fragmented dots, and detached-looking characters at small icon sizes.
-- A centered, fixed-size label retains natural kerning and stays anchored to
-- the icon. Bar timers continue using their separate stable-digit layout.
function P.IconTimerLabel(label,value,iconFrame,below)
 if not label or not iconFrame then return end
 if label.rmsTimerCells then label.rmsTimerCells:Hide() end
 local font,fontSize,flags=label:GetFont()
 fontSize=fontSize or 14
 local width=math.max(64,(iconFrame:GetWidth() or 44)+24)
 local anchorChanged=label.rmsIconAnchor~=iconFrame or label.rmsIconBelow~=below
    or label.rmsIconWidth~=width or label.rmsIconFontSize~=fontSize
 if anchorChanged then
  label:ClearAllPoints()
  label:SetSize(width,fontSize+8)
  label:SetJustifyH('CENTER')
  label:SetJustifyV('MIDDLE')
  label:SetPoint(below and 'TOP' or 'CENTER',iconFrame,below and 'BOTTOM' or 'CENTER',0,below and -2 or 0)
  label.rmsIconAnchor=iconFrame
  label.rmsIconBelow=below
  label.rmsIconWidth=width
  label.rmsIconFontSize=fontSize
 end
 local text=type(value)=='string' and value or tostring(value or '')
 -- A decimal becomes the fixed center reference, with natural-width glyphs
 -- on either side. No compressed cells or changing whole-string width.
 local before,after=text:match('^(%-?%d+)%.(%d+)$')
 if before then
  if not label.rmsDecimalParts then
   local parent=label:GetParent()
   local dot=parent:CreateFontString(nil,'OVERLAY')
   local lhs=parent:CreateFontString(nil,'OVERLAY')
   local rhs=parent:CreateFontString(nil,'OVERLAY')
   lhs:SetJustifyH('RIGHT');rhs:SetJustifyH('LEFT')
   label.rmsDecimalParts={lhs,dot,rhs}
  end
  local lhs,dot,rhs=unpack(label.rmsDecimalParts)
  if anchorChanged or label.rmsDecimalFont~=font or label.rmsDecimalFontSize~=fontSize or label.rmsDecimalFlags~=flags then
   for _,piece in ipairs(label.rmsDecimalParts) do
    if font then piece:SetFont(font,fontSize,flags) else piece:SetFontObject('GameFontHighlightSmall') end
   end
   dot:ClearAllPoints()
   dot:SetPoint(below and 'TOP' or 'CENTER',iconFrame,below and 'BOTTOM' or 'CENTER',0,below and -2 or 0)
   -- Shift the *anchor points*, not the glyph widths: a small optical tighten.
   -- Widths and fonts remain natural, avoiding the beta.2/beta.4 fragmentation.
   local tight=(P.Pixel and P.Pixel(iconFrame)) or 1
   lhs:ClearAllPoints();lhs:SetPoint('RIGHT',dot,'LEFT',tight,0)
   rhs:ClearAllPoints();rhs:SetPoint('LEFT',dot,'RIGHT',-tight,0)
   label.rmsDecimalFont=font;label.rmsDecimalFontSize=fontSize;label.rmsDecimalFlags=flags
  end
  local r,g,b,a=label:GetTextColor()
  for _,piece in ipairs(label.rmsDecimalParts) do
   piece:SetTextColor(r or 1,g or 1,b or 1,a or 1)
   piece:Show()
  end
  lhs:SetText(before);dot:SetText('.');rhs:SetText(after)
  label:Hide()
 else
  if label.rmsDecimalParts then
   for _,piece in ipairs(label.rmsDecimalParts) do piece:Hide() end
  end
  if label:GetText()~=text then label:SetText(text) end
  label:Show()
 end
end

-- Always hide the sibling digit frame when hiding its owning FontString.
function P.HideTimerLabel(label)
 if not label then return end
 if label.rmsTimerCells then label.rmsTimerCells:Hide() end
 if label.rmsDecimalParts then for _,piece in ipairs(label.rmsDecimalParts) do piece:Hide() end end
 label:Hide()
end
