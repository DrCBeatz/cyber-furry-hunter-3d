#!/usr/bin/env python3
"""Stock Mesen reveal test: explicit final-results RAM fixture, then controller flow."""
from pathlib import Path
import hashlib,json,os,re,shutil,struct,subprocess,tempfile,zlib
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'verification/mesen-reveal';OUT.mkdir(parents=True,exist_ok=True)
manifest=json.loads((ROOT/'release/build-manifest.json').read_text())
ROM=ROOT/'release'/manifest['playtestFilename']
MESEN=Path(shutil.which(os.environ.get('MESEN_BIN','Mesen')) or os.environ.get('MESEN_BIN','Mesen'))
if not MESEN.is_file():raise FileNotFoundError('Set MESEN_BIN to the Mesen executable, or put Mesen on PATH.')
def lua(v):
 if isinstance(v,str):return json.dumps(v)
 if isinstance(v,dict):return '{'+','.join('['+lua(k)+']='+lua(x)for k,x in v.items())+'}'
 if isinstance(v,list):return '{'+','.join(map(lua,v))+'}'
 return str(v)
def labels(n):
 out={}
 for a,k in re.findall(r'^al ([0-9a-fA-F]+) \.(\S+)',(ROOT/f'build/mission0{n}.lbl').read_text(),re.M):out.setdefault(k,int(a,16))
 return out
def binary(file):return list((ROOT/file).read_bytes())
digest=hashlib.sha256(ROM.read_bytes()).hexdigest()
# Asset filenames are authored in the checked-in reveal metadata.
assets=json.loads((ROOT/'presentation/reveal-assets.json').read_text())
assert assets['typing']['text_completion_refresh']==255
assert assets['typing']['prompt_ready_refresh']==285
assert assets['typing']['phrase_interval_refreshes']==120
assert assets['typing']['post_message_pause_refreshes']==30
assert assets['typing']['completion_refresh']==assets['typing']['prompt_ready_refresh']
assert assets['typing']['events'][16]['refresh']==71
assert assets['typing']['events'][17]['refresh']==191
assert assets['typing']['events'][17]['refresh']-assets['typing']['events'][16]['refresh']==120
cfg={'output':str(OUT),'labels':labels(4),'replayLabels':labels(1),
     'visor':assets['animation'],
     'chr':binary('presentation/'+assets['raw_chr_file']),
     'nametable':binary('presentation/'+assets['initial_raw_nt_file']),
     'finalNametable':binary('presentation/'+assets['final_raw_nt_file']),
     'typing':assets['typing'],
     'palette':binary('presentation/'+assets['raw_palette_file']),
     'ending':binary('presentation/ending-nametable.bin'),
     'briefing':binary('mission01/assets/briefing-nametable.bin'),
     'font':binary('mission01/assets/boot-chr.bin'),
     'runtimeChr':binary('mission01/assets/chr.bin'),
     'runtimePalette':binary('mission01/assets/palette.bin'),
     'presentationPalette':json.loads((ROOT/'mission01/assets/briefing-manifest.json').read_text())['palette']}
(OUT/'config.lua').write_text('return '+lua(cfg)+'\n')
settings={'Version':'2.2.1','Nes':{'Port1':{'Type':'NesController'},'Region':'Ntsc','ConsoleType':'Nes001',
 'DisableGameDatabase':True,'RamPowerOnState':'AllZeros','PpuExtraScanlinesBeforeNmi':0,'PpuExtraScanlinesAfterNmi':0,
 'RandomizeCpuPpuAlignment':False,'RandomizeMapperPowerOnState':False,'RemoveSpriteLimit':False,'AdaptiveSpriteLimit':False},
 'Emulation':{'RunAheadFrames':0},'Debug':{'ScriptWindow':{'ScriptTimeout':30,'AllowIoOsAccess':True}}}
(OUT/'status.txt').unlink(missing_ok=True)
with tempfile.TemporaryDirectory(prefix='chungus-reveal-native-')as temp:
 temp=Path(temp);exe=temp/'Mesen';shutil.copy2(MESEN,exe);(temp/'settings.json').write_text(json.dumps(settings))
 with(OUT/'stdout.txt').open('w')as log:
  result=subprocess.run([str(exe),'--testRunner','--timeout=180','--enableStdout','--doNotSaveSettings',
   '--nes.region=Ntsc','--nes.ppuExtraScanlinesBeforeNmi=0','--nes.ppuExtraScanlinesAfterNmi=0',
   '--nes.removeSpriteLimit=false','--nes.adaptiveSpriteLimit=false','--debug.scriptWindow.allowIoOsAccess=true',
   str(ROOT/'tests/mesen_reveal.lua'),str(ROM)],cwd=temp,env=dict(os.environ,CHUNGUS_QA=str(OUT/'config.lua')),
   stdout=log,stderr=subprocess.STDOUT,timeout=210)
status=(OUT/'status.txt').read_text();print(status)
for raw in OUT.glob('*.rgb'):
 data=raw.read_bytes();assert len(data)==256*240*3
 def chunk(t,p):return struct.pack('>I',len(p))+t+p+struct.pack('>I',zlib.crc32(t+p)&0xffffffff)
 png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',256,240,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(b''.join(b'\0'+data[y*768:(y+1)*768]for y in range(240))))+chunk(b'IEND',b'')
 raw.with_suffix('.png').write_bytes(png)

assert hashlib.sha256(ROM.read_bytes()).hexdigest()==digest,'Release ROM unchanged'
passed=result.returncode==0 and status.startswith('PASS\n')
report={'passed':passed,'romSHA256':digest,'region':'NTSC','overclock':False,'spriteLimitDisabled':False,
 'metrics':{k:int(v)for k,v in re.findall(r'^(\w+)=(\d+)$',status,re.M)},
 'scope':'Unmodified release ROM; at first shared boot entry, a documented RAM fixture selects Mission IV final results with module=1, guards=2, health=3 and repairs=1. Real results/credits/reveal/replay code and controller input thereafter. This is a focused native presentation/restart check, not a native full-campaign playthrough.'}
(OUT/'report.json').write_text(json.dumps(report,indent=2)+'\n')
assert passed,'Native reveal proof failed'
