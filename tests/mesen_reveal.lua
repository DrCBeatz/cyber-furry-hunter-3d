local cfg=assert(loadfile(assert(os.getenv('CHUNGUS_QA'))))()
local l,r,visor=cfg.labels,cfg.replayLabels,cfg.visor
local frame,mask,control=0,0,0
local phase='boot'
local revealRunning=false
local finished,injected=false,false
local nativeMapper={shift=0,count=0,prg=0}
local input={}
local seenStates,seenPositions={},{}
local first,greenCount,oldCenter,lastChange
local revealFrames,liveWrites,lastLine,lastDot=0,0,0,0
local textWrites,promptWrites=0,0
local textCompletionNmi,promptReadyNmi=0,0
local firstMessageCompleteNmi,secondMessageStartNmi=0,0
local nativeColors=nil
local prefixes,seenPrefixes={},{}
local leftward,rightward=false,false
local clockNmis=0
local function rd(a)return emu.read(a,emu.memType.nesDebug)end
local function wr(a,v)emu.write(a,v,emu.memType.nesDebug)end
local function get(n)return rd(l[n])end
local function replay(n)return rd(r[n])end
local function word(n)return replay(n)+256*rd(r[n]+1)end
local function ppu(a)return emu.read(a,emu.memType.nesPpuMemory)end
local function count(t)local n=0;for _ in pairs(t)do n=n+1 end;return n end
local function finish(ok,why)
 if finished then return end;finished=true
 local f=assert(io.open(cfg.output..'/status.txt','w'))
 f:write(ok and 'PASS\n' or 'FAIL\n',why or '', '\nframes=',frame,'\nreveal_frames=',revealFrames,
  '\nobserved_states=',count(seenStates),'\nobserved_positions=',count(seenPositions),'\nreveal_ppu_writes=',liveWrites,
  '\ntext_writes=',textWrites,'\nprompt_writes=',promptWrites,'\ntext_completion_refresh=',textCompletionNmi,'\nprompt_ready_refresh=',promptReadyNmi,'\npost_message_pause_refreshes=',promptReadyNmi-textCompletionNmi,'\nobserved_prefixes=',count(seenPrefixes),'\nreveal_clock_nmis=',clockNmis,'\nlatest_ppu_scanline=',lastLine,'\nlatest_ppu_dot=',lastDot,'\nleftward_motion=',leftward and 1 or 0,'\nrightward_motion=',rightward and 1 or 0,'\n')
 f:write('phrase_pause_refreshes=',secondMessageStartNmi-firstMessageCompleteNmi,'\n')
 f:close();emu.stop(ok and 0 or 1)
end
local function guard(fn)return function(...)
 if finished then return end
 local ok,e=pcall(fn,...);if not ok then finish(false,tostring(e))end
end end
local function hook(name,fn)emu.addMemoryCallback(guard(function()if nativeMapper.prg==2 then fn()end end),emu.callbackType.exec,l[name])end
emu.addMemoryCallback(guard(function(address,value)
 if value&128~=0 then nativeMapper.shift=0;nativeMapper.count=0;return end
 nativeMapper.shift=nativeMapper.shift|((value&1)<<nativeMapper.count);nativeMapper.count=nativeMapper.count+1
 if nativeMapper.count==5 then
  if address>=0xe000 then nativeMapper.prg=nativeMapper.shift&14 end
  nativeMapper.shift=0;nativeMapper.count=0
 end
end),emu.callbackType.write,0x8000,0xffff)
hook('boot_initialize',function()
 if injected then return end;injected=true
 -- Explicit completed-Mission-IV fixture. The release ROM and PC are unmodified.
 wr(0x7fff,3);wr(0x7ff8,3)
 wr(l.module_count,1);wr(l.kill_count,2);wr(l.player_hp,3);wr(l.pickup_count,1)
end)
hook('completion_run',function()phase='completion'end)
hook('ending_run',function()phase='ending'end)
hook('reveal_run',function()phase='reveal';revealRunning=false end)
hook('reveal_loop',function()revealRunning=true end)
hook('reveal_finish',function()phase='restoring';revealRunning=false end)
local nmiEntry=nil
hook('presentation_nmi',function()
 nmiEntry={clock=get('reveal_clock'),kind=rd(0x7ff8),state=emu.getState()}
 if control&128~=0 then assert(phase=='reveal','NMI clock enabled only during reveal');clockNmis=clockNmis+1 end
end)
emu.addMemoryCallback(guard(function()
 if nativeMapper.prg~=2 or not nmiEntry then return end
 local expected=(nmiEntry.clock+(nmiEntry.kind==4 and 1 or 0))%256
 assert(get('reveal_clock')==expected,'Counter advances only for reveal presentation kind')
 local s=emu.getState()
 for _,reg in ipairs({'cpu.a','cpu.x','cpu.y'})do assert(s[reg]==nmiEntry.state[reg],'Shared NMI preserves '..reg)end
 nmiEntry=nil
end),emu.callbackType.exec,l.presentation_nmi+11)
hook('briefing_run',function()assert(control==0,'NMI disabled before briefing/runtime reset');phase='briefing'end)
hook('briefing_finish',function()phase='deploying'end)
emu.addMemoryCallback(guard(function(address,value)
 local before=mask
 if address==0x2000 then control=value end
 if address==0x2001 then mask=value end
 if not revealRunning or before&8==0 then return end
 assert(control==128,'Reveal uses its isolated NMI clock')
 assert(mask&16==0,'Reveal sprites stay disabled')
 local s=emu.getState();local line,dot=s['ppu.scanline'],s['ppu.cycle']
 assert(line>=241 and line<=260,'Reveal live PPU write inside NTSC vblank')
 if line>lastLine or line==lastLine and dot>lastDot then lastLine,lastDot=line,dot end
 if address==0x2007 then
  local target=s['ppu.videoRamAddr']&0x3fff;local allowed=false
  for _,offset in ipairs(visor.update_offsets)do if target==0x2000+offset then allowed=true end end
  if not allowed then
   local message=false;for _,event in ipairs(cfg.typing.events)do if target==0x2000+event.nt_offset then message=true end end
   local event=message and cfg.typing.events[textWrites+1]or cfg.typing.prompt_events[promptWrites+1]
   assert(event and target==0x2000+event.nt_offset and value==event.tile,'Only the next expected glyph/prompt cell is written')
   assert(clockNmis==event.refresh,'Exact typewriter publication refresh '..clockNmis..' expected '..event.refresh)
   if message then textWrites=textWrites+1 else promptWrites=promptWrites+1 end
   if message and textWrites==17 then firstMessageCompleteNmi=clockNmis end
   if message and textWrites==18 then secondMessageStartNmi=clockNmis end
   if message and textWrites==#cfg.typing.events then textCompletionNmi=clockNmis end
   if not message and promptWrites==1 then promptReadyNmi=clockNmis end
  end
  liveWrites=liveWrites+1
 end
end),emu.callbackType.write,0x2000,0x2007)
local function exact(base,bytes,why)for i,v in ipairs(bytes)do assert(ppu(base+i-1)==v,why..' at '..(i-1))end end
local function save(name)
 local bytes={};for _,v in ipairs(emu.getScreenBuffer())do bytes[#bytes+1]=string.char((v>>16)&255,(v>>8)&255,v&255)end
 local f=assert(io.open(cfg.output..'/'..name..'.rgb','wb'));f:write(table.concat(bytes));f:close()
end
local function inScan(x,y)local b=visor.scan_bounds;return x>=b[1]and x<b[3]and y>=b[2]and y<b[4]end
local function checkReveal()
 if phase~='reveal' or get('reveal_ready')~=1 or mask~=10 then return end
 revealFrames=revealFrames+1;if revealFrames<3 then return end
 local index=get('reveal_frame');assert(index<visor.frame_count);seenStates[index]=true
 local textIndex=get('reveal_text_index');seenPrefixes[textIndex]=true
 local expected={table.unpack(cfg.nametable)}
 for i=1,textIndex do local e=cfg.typing.events[i];expected[e.nt_offset+1]=e.tile end
 if get('reveal_text_done')==1 then
  assert(textIndex==#cfg.typing.events)
  for _,e in ipairs(cfg.typing.prompt_events)do expected[e.nt_offset+1]=e.tile end
 end
 for i,offset in ipairs(visor.update_offsets)do expected[offset+1]=visor.frames[index+1][i]end
 exact(0x2000,expected,'Reveal nametable');exact(0,cfg.chr,'Reveal CHR');exact(0x3f00,cfg.palette,'Reveal palette')
 local pixels=emu.getScreenBuffer();first=first or pixels
 local function colorAt(nt,x,y)
  local tx,ty=x//8,y//8;local tile=nt[ty*32+tx+1];local a=tile*16+(y&7);local bit=7-(x&7)
  local c=((cfg.chr[a+1]>>bit)&1)|(((cfg.chr[a+9]>>bit)&1)<<1)
  local attr=nt[960+(ty//4)*8+tx//4+1];local shift=((ty&2)<<1)+(tx&2)
  return cfg.palette[(c==0 and 0 or((attr>>shift)&3)*4+c)+1]
 end
 if not nativeColors then
  nativeColors={}
  for i,v in ipairs(pixels)do local c=colorAt(expected,(i-1)%256,(i-1)//256);if nativeColors[c]then assert(nativeColors[c]==v)else nativeColors[c]=v end end
 end
 for i,v in ipairs(pixels)do assert(v==nativeColors[colorAt(expected,(i-1)%256,(i-1)//256)],'Native actual pixel equals complete expected typed prefix')end
 if(textIndex==1 or textIndex==9 or textIndex==17 or textIndex==27 or textIndex==38)and not prefixes[textIndex]then prefixes[textIndex]=true;save('typed-prefix-'..textIndex)end
 local green={}
 for i,v in ipairs(pixels)do
  local x,y=(i-1)%256,(i-1)//256
  if not inScan(x,y)then -- Full prefix/pixel proof above includes the growing text.
  else
   local red,g,b=(v>>16)&255,(v>>8)&255,v&255
   if g>red*1.3 and g>b*1.3 then
    assert(x>=visor.lens_bounds[1]+visor.margin_pixels and x<visor.lens_bounds[3]-visor.margin_pixels,'Inset green scan')
    green[#green+1]=x
   end
  end
 end
 assert(#green>0);greenCount=greenCount or #green;assert(#green==greenCount)
 local sum=0;for _,x in ipairs(green)do sum=sum+x end;local center=sum/#green
 if oldCenter and center~=oldCenter then
  assert(math.abs(center-oldCenter)==visor.step_pixels,'Two-pixel scan movement')
  if lastChange then assert(frame-lastChange==visor.ticks_per_frame,'Twelve-refresh scan cadence: observed '..(frame-lastChange)..' at frame '..frame..' prior '..lastChange..' center '..center..' old '..oldCenter)end
  leftward=leftward or center<oldCenter;rightward=rightward or center>oldCenter;lastChange=frame
 end
 oldCenter=center
 if not seenPositions[center]then seenPositions[center]=true;save('reveal-position-'..string.format('%.1f',center))end
end
local function run(n,buttons)
 for _=1,n do
  input={};for _,b in ipairs(buttons or {})do input[b]=true end
  coroutine.yield()
 end
end
local function untilTrue(test,buttons,limit)
 for _=1,limit or 1200 do if test()then return end;run(1,buttons)end
 error('Timeout in '..phase..' frame '..frame)
end
local pilot=coroutine.create(function()
 untilTrue(function()return phase=='completion'and get('completion_ready')==1 end)
 run(3);save('final-results');assert(rd(0x7fff)==3)
 assert(get('completion_ram')==1 and get('completion_guards')==2 and get('completion_health')==3)
 run(3,{'start'});untilTrue(function()return phase=='ending'and get('ending_ready')==1 end,{'start'},1800)
 run(30,{'start'});assert(phase=='ending','Held Start cannot skip credits');exact(0x2000,cfg.ending,'Complete credits');save('credits')
 run(3);run(3,{'start'});untilTrue(function()return phase=='reveal'and get('reveal_ready')==1 end,{'start'})
 run(8,{'start'});run(3);assert(get('reveal_text_done')==0)
 untilTrue(function()return get('reveal_text_index')==17 end,{'start'});assert(clockNmis==71)
 run(20,{'start'});run(3);run(3,{'start'})
 assert(phase=='reveal'and get('reveal_text_index')==17 and get('reveal_text_done')==0 and promptWrites==0,'Fresh Start between messages is ignored');save('between-messages')
 untilTrue(function()return get('reveal_text_index')==#cfg.typing.events end,{'start'})
 assert(clockNmis==255 and get('reveal_text_done')==0 and promptWrites==0,'Message complete but prompt still hidden');save('message-hold')
 run(20,{'start'});assert(phase=='reveal'and get('reveal_text_done')==0)
 run(3);run(3,{'start'});assert(phase=='reveal'and get('reveal_text_done')==0 and promptWrites==0,'Fresh Start during post-message pause is ignored')
 untilTrue(function()return clockNmis==cfg.typing.prompt_ready_refresh-1 end);assert(promptWrites==0)
 run(1,{'start'});assert(clockNmis==285 and phase=='reveal'and get('reveal_text_done')==1,'Fresh Start on prompt publication cannot skip its first displayed frame')
 run(20,{'start'});assert(phase=='reveal'and rd(0x7fff)==3,'Held Start after prompt publication cannot skip reveal');save('reveal');assert(textWrites==41 and promptWrites==11 and count(seenPrefixes)==42)
 assert(textCompletionNmi==255 and promptReadyNmi==285 and promptReadyNmi-textCompletionNmi==30,'Half-second post-message pause')
 assert(firstMessageCompleteNmi==71 and secondMessageStartNmi==191,'Two-second gap between messages')
 assert(count(seenStates)==visor.frame_count and leftward and rightward,'All reveal phases and directions observed')
 assert(clockNmis>=300,'Reveal advances on hardware NMI refreshes')
 run(3);run(3,{'start'});untilTrue(function()return phase=='briefing'and replay('briefing_ready')==1 end,{'start'})
 run(30,{'start'});assert(phase=='briefing'and rd(0x7fff)==0,'Held Start cannot deploy replay')
 exact(0x2000,cfg.briefing,'Mission I briefing');exact(0,cfg.font,'Restored font CHR');exact(0x3f00,cfg.presentationPalette,'Restored briefing palette');save('replay-briefing')
 run(3);run(3,{'start','b'});untilTrue(function()return nativeMapper.prg==0 and replay('init_done')==1 and replay('display_valid')==1 end,{'b'})
 run(40,{'b'});assert(word('shot_count')==0,'Deployment-held fire requires release');run(3)
 assert(replay('player_hp')==3 and replay('module_count')==0 and replay('kill_count')==0 and replay('railgun_charge')==3,'Fresh gameplay state')
 assert(word('player_x')==96*256 and word('player_z')==36*256,'Mission I spawn')
 exact(0x3f00,cfg.runtimePalette,'Restored gameplay palette')
 for i=1,64*16 do assert(ppu(i-1)==cfg.runtimeChr[i],'Restored fixed gameplay CHR')end
 save('replay-deployed');finish(true)
end)
emu.addEventCallback(guard(function()emu.setInput(input,0)end),emu.eventType.inputPolled)
emu.addEventCallback(guard(function()
 frame=frame+1;checkReveal()
 local ok,message=coroutine.resume(pilot);if not ok then error(message)end
 if frame>4000 then error('Native reveal fixture exceeded frame limit')end
end),emu.eventType.endFrame)
