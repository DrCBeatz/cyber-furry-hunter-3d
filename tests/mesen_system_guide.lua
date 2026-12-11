-- Read-only guide observations added to the stock raster observer.
local guideFrames={}
local poseChanges={}
local guidePpuRegisterViolations={}
local lastPage,lastPose=nil,nil
local guideDataWrites={}
local capturedPoses={}
local guideNmiCount=0
emu.addMemoryCallback(function()
 if read(0x7ff8)==5 then guideNmiCount=guideNmiCount+1 end
end,emu.callbackType.exec,cfg.labels.presentation_nmi)
local function get(name)return read(assert(cfg.labels[name],name))end
local function guideFrame()
 local active=get('init_done')==0 and get('encounter_state')==4 and get('guide_ready')==1 and read(0x7ff8)==5 and (control&128)~=0
 local page,pose=get('guide_page'),get('guide_pose')
 local record={frame=frame,initialized=get('init_done'),encounter=get('encounter_state'),
  guide=active,page=page,pose=pose,tick=get('guide_tick'),briefing=get('briefing_ready'),mask=mask,control=control,clock=get('guide_clock'),seen=get('guide_seen_clock')}
 guideFrames[#guideFrames+1]=record
 if active then
  assert((control&128)~=0,'Guide enables its private NMI clock')
  local prior=guideFrames[#guideFrames-1]
  if prior and prior.guide and prior.page==page and prior.frame==frame-1 then assert(record.clock==(prior.clock+1)%256,'Guide clock advances each display refresh')end
  if get('guide_tick')==5 then
   local key=page*16+pose
   if not capturedPoses[key]then shotSet[frame]=true;capturedPoses[key]=true end
  end
  assert(page>=0 and page<4 and pose>=0 and pose<16,'Guide page/pose bounds')
  if page~=lastPage or pose~=lastPose then
   if page==lastPage then assert(pose==(lastPose+1)%16,'Native poses advance sequentially')end
   poseChanges[#poseChanges+1]={frame=frame,page=page,pose=pose,cycle=emu.getState()['cpu.cycleCount']}
  end
  lastPage,lastPose=page,pose
 else lastPage,lastPose=nil,nil end
end
emu.addMemoryCallback(function(address,value)
 local reg=0x2000+(address&7)
 if reg==0x2007 and (mask&24)~=0 and get('init_done')==0 and get('guide_ready')==1 and read(0x7ff8)==5 and (control&128)~=0 then
  local s=emu.getState()
  guideDataWrites[#guideDataWrites+1]={frame=frame,page=get('guide_page'),pose=get('guide_pose'),address=s['ppu.videoRamAddr']&0x3fff,value=value,line=s['ppu.scanline'],dot=s['ppu.cycle']}
 end
 if (reg==0x2000 or reg==0x2005 or reg==0x2006 or reg==0x2007) and (mask&24)~=0 then
  local s=emu.getState();local line=s['ppu.scanline']
  if line<241 or line>260 then
   guidePpuRegisterViolations[#guidePpuRegisterViolations+1]={frame=frame,address=reg,value=value,line=line,dot=s['ppu.cycle'],pc=s['cpu.pc']}
  end
 end
end,emu.callbackType.write,0x2000,0x3fff)
