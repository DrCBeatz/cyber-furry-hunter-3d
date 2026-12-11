-- Read-only stock-timing emulator observer; only controller inputs change game state.
local cfg=assert(loadfile(assert(os.getenv('NATIVE_TEST_CONFIG'))))()
local frame,mask,control=0,0,0
local records,shots,interrupts,returnHooks={},{},{},{}
local nmiMaxDepth=0
local previousRaster=nil
local function read(a)return emu.read(a,emu.memType.nesDebug)end
local function stamp(s)s=s or emu.getState();return {frame=frame,cycle=s['cpu.cycleCount'],line=s['ppu.scanline'],dot=s['ppu.cycle'],pc=s['cpu.pc']}end
local function fresh()return {frame=frame,ppuDataWrites=0,renderingOffPpuDataWrites=0,visibleRenderingEnabledPpuDataWrites=0,preRenderRenderingEnabledPpuDataWrites=0,postRenderRenderingEnabledPpuDataWrites=0,vblankRenderingEnabledPpuDataWrites=0,visibleForcedBlankDots=0,maskWrites={},nmi={},writeSamples={}}end
local stats=fresh()
local function json(v)
 local kind=type(v);if kind=='number'or kind=='boolean'then return tostring(v)end
 if kind=='string'then return string.format('%q',v)end;if kind=='nil'then return 'null'end
 local out={};if v[1]~=nil or next(v)==nil then for _,x in ipairs(v)do out[#out+1]=json(x)end;return '['..table.concat(out,',')..']'end
 for k,x in pairs(v)do out[#out+1]=json(tostring(k))..':'..json(x)end;return '{'..table.concat(out,',')..'}'
end
local function raster(s)
 local line=s['ppu.scanline'];if line<0 then line=line+cfg.scanlines end
 local pos=line*341+s['ppu.cycle'];local cycle=s['cpu.cycleCount'];local total=cfg.scanlines*341
 if previousRaster and (mask&24)==0 then
  local raw=pos-previousRaster.pos
  local elapsed=raw+math.floor(((cycle-previousRaster.cycle)*cfg.ppuCpuRatio-raw)/total+0.5)*total
  local start=previousRaster.pos
  while elapsed>0 do
   local n=math.min(elapsed,total-start)
   stats.visibleForcedBlankDots=stats.visibleForcedBlankDots+math.max(0,math.min(start+n,240*341)-math.max(start,0))
   elapsed=elapsed-n;start=0
  end
 end
 previousRaster={pos=pos,cycle=cycle}
end
local function hookReturn(address)
 if returnHooks[address]then return end;returnHooks[address]=true
 emu.addMemoryCallback(function()
  local s=emu.getState();local r=interrupts[#interrupts]
  if r and r.returnAddress==address and r.returnSp==s['cpu.sp']then
   r.finish=stamp(s);r.cyclesIncludingRti=s['cpu.cycleCount']-r.begin.cycle
   stats.nmi[#stats.nmi+1]=r;table.remove(interrupts)
  end
 end,emu.callbackType.exec,address)
end
emu.addMemoryCallback(function()
 local s=emu.getState();local sp=s['cpu.sp'];local address=read(0x100+((sp+2)&255))+256*read(0x100+((sp+3)&255))
 interrupts[#interrupts+1]={begin=stamp(s),returnAddress=address,returnSp=(sp+3)&255}
 nmiMaxDepth=math.max(nmiMaxDepth,#interrupts);hookReturn(address)
end,emu.callbackType.exec,cfg.nmi)
emu.addMemoryCallback(function(address,value)
 local reg=0x2000+(address&7)
 if reg==0x2000 then control=value end
 if reg==0x2001 then local s=emu.getState();raster(s);stats.maskWrites[#stats.maskWrites+1]={time=stamp(s),old=mask,value=value};mask=value end
 if reg==0x2007 then
  local s=emu.getState();local line=s['ppu.scanline'];stats.ppuDataWrites=stats.ppuDataWrites+1
  local kind
  if(mask&24)==0 then kind='renderingOffPpuDataWrites'
  elseif line>=0 and line<240 then kind='visibleRenderingEnabledPpuDataWrites'
  elseif line==240 then kind='postRenderRenderingEnabledPpuDataWrites'
  elseif line<0 or line==cfg.scanlines-1 then kind='preRenderRenderingEnabledPpuDataWrites'
  else kind='vblankRenderingEnabledPpuDataWrites'end
  stats[kind]=stats[kind]+1
  if not stats.firstWrite then stats.firstWrite={time=stamp(s),kind=kind,mask=mask}end
  stats.lastWrite={time=stamp(s),kind=kind,mask=mask}
  if line>=0 and line<240 and #stats.writeSamples<4 then stats.writeSamples[#stats.writeSamples+1]={time=stamp(s),kind=kind,mask=mask,ppuAddress=s['ppu.videoRamAddr']}end
 end
end,emu.callbackType.write,0x2000,0x3fff)
emu.addEventCallback(function()
 local input={a=false,b=false,start=false,select=false,up=false,down=false,left=false,right=false}
 for _,e in ipairs(cfg.inputs)do if frame>=e.first and frame<=e.last then for b in e.buttons:gmatch('%S+')do input[b]=true end end end
 emu.setInput(input,0)
end,emu.eventType.inputPolled)
local shotSet={};for _,n in ipairs(cfg.shots)do shotSet[n]=true end
local function dump(name,a,n,m)local f=assert(io.open(cfg.output..'/'..name,'wb'));for i=0,n-1 do f:write(string.char(emu.read(a+i,m or emu.memType.nesDebug)))end;f:close()end
emu.addEventCallback(function()
 local s=emu.getState();raster(s);stats.endTime=stamp(s);stats.maskAtEnd=mask;records[#records+1]=stats
 if shotSet[frame]or frame==cfg.frames-1 then
  local name=string.format('frame-%04d',frame);local r={frame=frame,time=stamp(s),rgb=name..'.rgb',png=name..'.png',ram=name..'-ram.bin',wram=name..'-wram.bin',ppu=name..'-ppu.bin',oam=name..'-oam.bin'}
  dump(r.ram,0,2048);dump(r.wram,0x6000,8192);dump(r.ppu,0,0x4000,emu.memType.nesPpuMemory);dump(r.oam,0,256,emu.memType.nesSpriteRam)
  local f=assert(io.open(cfg.output..'/'..r.rgb,'wb'));local buffer=emu.getScreenBuffer()
  for y=0,239 do local row={};for x=0,255 do local p=buffer[y*256+x+1];row[#row+1]=string.char((p>>16)&255,(p>>8)&255,p&255)end;f:write(table.concat(row))end;f:close();shots[#shots+1]=r
 end
 frame=frame+1;stats=fresh()
 if frame>=cfg.frames then
  local f=assert(io.open(cfg.output..'/observed.json','w'));f:write(json({frames=frame,frameRecords=records,screenshots=shots,maxNmiDepth=nmiMaxDepth,unfinishedNmi=#interrupts}));f:close();emu.stop(0)
 end
end,emu.eventType.endFrame)
