#!/usr/bin/env python3
"""Controller-only System Guide pages and animation at stock NTSC Mesen timing."""
from pathlib import Path
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT=Path(__file__).resolve().parents[1]
import native_support as base
out=ROOT/'verification/mesen-system-guide'
out.mkdir(parents=True,exist_ok=True)
release_manifest=json.loads((ROOT/'release/build-manifest.json').read_text())
rom=ROOT/'release'/release_manifest['playtestFilename']
digest=base.digest(rom)
labels={name:int(address,16) for address,name in re.findall(r'^al ([0-9A-Fa-f]+) \.(\S+)$',(ROOT/'build/mission01.lbl').read_text(),re.M)}
# Hold menu buttons for six refreshes, separated by release. Includes forward
# and reverse page wrap, B back to briefing, reopening and direct Start deploy.
inputs=[dict(first=a,last=a+5,buttons=b) for a,b in [
 (300,'select'),(600,'right'),(900,'right'),(1200,'right'),
 (1500,'left'),(1520,'right'),(1540,'right'),(1560,'left'),
 (1580,'b'),(1620,'select'),(1680,'start')]]
shots=[275,340,640,940,1240,1515,1535,1555,1575,1605,1650,1890]
cfg=dict(output=str(out),region='Ntsc',scanlines=262,ppuCpuRatio=3,frames=1900,nmi=labels['nmi'],labels=labels,inputs=inputs,shots=shots)
settings={'Version':'2.2.1','Nes':{'Port1':{'Type':'NesController'},'Region':'Ntsc','ConsoleType':'Nes001','DisableGameDatabase':True,'EnableHdPacks':False,'RamPowerOnState':'AllZeros','PpuExtraScanlinesBeforeNmi':0,'PpuExtraScanlinesAfterNmi':0,'RandomizeCpuPpuAlignment':False,'RandomizeMapperPowerOnState':False,'RemoveSpriteLimit':False,'AdaptiveSpriteLimit':False},'Emulation':{'RunAheadFrames':0},'Debug':{'ScriptWindow':{'ScriptTimeout':30,'AllowIoOsAccess':True}}}
base.save(out/'config.json',cfg)
base.save(out/'mesen-settings.json',settings)
observer=base.OBSERVER.read_text()
a=observer.index('local function hookReturn')
b=observer.index('emu.addMemoryCallback(function(address,value)',a)
observer=observer[:a]+observer[b:]
a=observer.index('emu.addEventCallback(function()\n local s=emu.getState();raster(s);stats.endTime')
observer=observer[:a]+(ROOT/'tests/mesen_system_guide.lua').read_text()+'\n'+observer[a:]
observer=observer.replace(' if shotSet[frame]or frame==cfg.frames-1 then',' guideFrame()\n if shotSet[frame]or frame==cfg.frames-1 then')
observer=observer.replace('frames=frame,frameRecords=records','frames=frame,guideFrames=guideFrames,poseChanges=poseChanges,guidePpuRegisterViolations=guidePpuRegisterViolations,guideDataWrites=guideDataWrites,guideNmiCount=guideNmiCount,frameRecords=records')
(out/'observer.lua').write_text(observer)
with tempfile.TemporaryDirectory(prefix='system-guide-mesen-') as temporary:
 temporary=Path(temporary)
 exe=temporary/'Mesen';shutil.copy2(base.MESEN,exe)
 base.save(temporary/'settings.json',settings)
 (temporary/'config.lua').write_text('return '+base.lua(cfg)+'\n')
 with (out/'stdout.txt').open('w') as log:
  result=subprocess.run([str(exe),'--testRunner','--timeout=240','--enableStdout','--doNotSaveSettings','--nes.region=Ntsc','--nes.ppuExtraScanlinesBeforeNmi=0','--nes.ppuExtraScanlinesAfterNmi=0','--nes.removeSpriteLimit=false','--nes.adaptiveSpriteLimit=false','--debug.scriptWindow.allowIoOsAccess=true','--debug.scriptWindow.scriptTimeout=30',str(out/'observer.lua'),str(rom)],cwd=temporary,env=dict(os.environ,NATIVE_TEST_CONFIG=str(temporary/'config.lua')),stdout=log,stderr=subprocess.STDOUT,timeout=260)
assert result.returncode==0,(out/'stdout.txt').read_text()
data=json.loads((out/'observed.json').read_text())
assert base.digest(rom)==digest,'ROM was not changed during verification'
frames={x['frame']:x for x in data['guideFrames']}
assert frames[275]['briefing']==1 and not frames[275]['guide']
assert frames[1605]['briefing']==1 and not frames[1605]['guide'],'B returns to briefing'
assert frames[1650]['guide'] and frames[1650]['page']==0,'Select reopens at first page'
assert frames[1890]['initialized']==1,'Start from guide enters world'
for frame,page in [(340,0),(640,1),(940,2),(1240,3),(1515,2),(1535,3),(1555,0),(1575,3)]:
 assert frames[frame]['guide'] and frames[frame]['page']==page,(frame,frames[frame])
assets=ROOT/'mission01/assets'
manifest=json.loads((assets/'guide-manifest.json').read_text())
assert manifest['poseCount']==16 and manifest['posePeriodRefreshes']==8
assert manifest['decodedCHRBytesPerPage']==2560
boot_chr=(assets/'boot-chr.bin').read_bytes()
checked=[]
for shot in data['screenshots']:
 base.png(out/shot['png'],(out/shot['rgb']).read_bytes())
 state=frames[shot['frame']];ppu=(out/shot['ppu']).read_bytes()
 if state['guide']:
  page=manifest['pages'][state['page']];pose=state['pose']
  expected=bytearray((assets/page['nametableFile']).read_bytes())
  maps=(assets/page['poseMapFile']).read_bytes()
  tiles=maps[pose*64:(pose+1)*64]
  for y in range(8):expected[(8+y)*32+12:(8+y)*32+20]=bytes(tiles[y*8:y*8+8])
  assert ppu[0x2000:0x2400]==expected,(shot['frame'],'Guide nametable exact')
  art=(assets/page['rawCHRFile']).read_bytes()
  assert len(art)==2560
  chr_expected=bytearray(boot_chr)
  for i,tile in enumerate(manifest['tileIds']):chr_expected[tile*16:tile*16+16]=art[i*16:i*16+16]
  assert ppu[:4096]==chr_expected,(shot['frame'],'Guide font and item CHR exact')
  assert ppu[0x3f00:0x3f20]==(assets/'presentation-palette.bin').read_bytes()
  checked.append(dict(frame=shot['frame'],page=state['page'],pose=pose,png=shot['png']))
 elif state['briefing'] and not state['initialized']:
  assert ppu[:4096]==boot_chr,'Briefing restores font including erased guide slots'
  assert ppu[0x2000:0x2400]==(assets/'briefing-nametable.bin').read_bytes()
 elif state['initialized']:
  assert ppu[0x3f00:0x3f20]==(assets/'palette.bin').read_bytes(),'Gameplay palette restored'
# Every page/pose gets an actual current-frame capture at guide_tick5.
for page in range(4):
 poses={s['pose'] for s in checked if s['page']==page}
 assert poses==set(range(16)),(page,poses)
# Monochrome/red guide palette: establish native RGB for each NES color using
# an actual stable frame, then demand the same mapping for all captured pixels.
native_rgb={}
for shot in data['screenshots']:
 state=frames[shot['frame']]
 if not state['guide'] or state['tick']!=5:continue
 ppu=(out/shot['ppu']).read_bytes();rgb=(out/shot['rgb']).read_bytes()
 for y in range(240):
  for x in range(256):
   tile=ppu[0x2000+(y>>3)*32+(x>>3)];off=tile*16+(y&7);bit=7-(x&7)
   c=((ppu[off]>>bit)&1)|(((ppu[off+8]>>bit)&1)<<1)
   attr=ppu[0x23c0+(y>>5)*8+(x>>5)];shift=((y>>4)&1)*4+((x>>4)&1)*2
   pi=0 if c==0 else ((attr>>shift)&3)*4+c
   color=ppu[0x3f00+pi];actual=rgb[(y*256+x)*3:(y*256+x+1)*3]
   if color not in native_rgb:native_rgb[color]=actual
   assert actual==native_rgb[color],(shot['frame'],x,y,'Native pixels match exact PPU tile/palette decode')
writes=data['guideDataWrites'];batches={}
for w in writes:
 icon=manifest['icon'];row,col=divmod(w['address']-0x2000,32)
 assert icon['row']<=row<icon['row']+8 and icon['column']<=col<icon['column']+8,w
 maps=(assets/manifest['pages'][w['page']]['poseMapFile']).read_bytes()
 index=w['pose']*64+(row-icon['row'])*8+col-icon['column']
 assert w['value']==maps[index],w
 batches.setdefault((w['frame'],w['page'],w['pose']),[]).append(w)
assert batches and all(len(v)==64 for v in batches.values()),[(k,len(v))for k,v in batches.items()]
assert all(241<=w['line']<=260 for w in writes),'All live pose writes fit NTSC vblank'
for page in range(4):
 observed=[x for x in data['poseChanges'] if x['page']==page]
 assert any(a['pose']==15 and b['pose']==0 for a,b in zip(observed,observed[1:])),'Sequence wraps15to0'
for page,lo,hi in [(0,320,590),(1,620,890),(2,920,1190),(3,1220,1490)]:
 observed={x['pose'] for x in data['guideFrames'] if x['guide'] and x['page']==page and lo<=x['frame']<=hi}
 assert observed==set(range(16)),(page,observed)
changes=data['poseChanges'];intervals=[]
for a,b in zip(changes,changes[1:]):
 if a['page']==b['page'] and b['pose']==(a['pose']+1)%16 and b['frame']-a['frame']<30:
  intervals.append(b['frame']-a['frame'])
# Private guide NMI clock must advance each pose every eight real refreshes.
assert intervals and all(x==8 for x in intervals),intervals
outside=sum(sum(f[k] for k in ('visibleRenderingEnabledPpuDataWrites','preRenderRenderingEnabledPpuDataWrites','postRenderRenderingEnabledPpuDataWrites')) for f in data['frameRecords'])
assert outside==0,outside
assert not data['guidePpuRegisterViolations'],data['guidePpuRegisterViolations']
assert data['guideNmiCount']>1000
assert frames[1605]['control']&128==0 and frames[1605]['clock']==1 and frames[1605]['seen']==0,'Guide NMI disabled; briefing reuses cleared clock byte as ready1; seen remains0'
report=dict(passed=True,guideNmiCount=data['guideNmiCount'],romSHA256=digest,mesenSHA256=base.digest(base.MESEN),controllerOnly=True,region='NTSC',overclock=False,frames=data['frames'],guideScreens=checked,poseRefreshIntervals=base.distribution(intervals),poseTimingNote='Private guide NMI clock: exactly8 display refreshes perpose; no gameplay timing change.',poseChanges=changes,renderingEnabledPPUDataWritesOutsideVblank=outside,renderingEnabledPPURegisterWritesOutsideVblank=len(data['guidePpuRegisterViolations']),restoration=['B returns exact briefing font and nametable','Start restores gameplay palette and initializes mission'],livePoseWriteBatches=len(batches),livePoseWrites=len(writes),latestLivePoseWrite=max((w['line'],w['dot'])for w in writes),nativePixelCheckedPoses=64,scope='Cold boot, all four guide pages and all sixteen poses, forward/back page wrap, B briefing return, reopening and direct Start deployment. All PPU register writes observed at stock NTSC timing.')
base.save(out/'summary.json',report)
print(json.dumps({key:report[key] for key in ('passed','romSHA256','frames','poseRefreshIntervals','renderingEnabledPPUDataWritesOutsideVblank','renderingEnabledPPURegisterWritesOutsideVblank')},indent=2))
