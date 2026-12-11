/** Optional guide navigation, actual PPU assets, animation and runtime restoration.
 * Later-mission fixtures enter the real campaign bridge directly. Full controller
 * campaign traversal is covered separately by play_campaign.mjs / Mesen.
 */
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync, mkdirSync, readdirSync} from 'node:fs';
import {resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
import {deflateSync} from 'node:zlib';
import {installMmc1BankFix} from './jsnes_mmc1.mjs';

const root=fileURLToPath(new URL('../',import.meta.url)),out=resolve(root,'verification');
mkdirSync(out,{recursive:true});
const manifest=JSON.parse(readFileSync(resolve(root,'release/build-manifest.json')));
const rom=readFileSync(resolve(root,'release',manifest.playtestFilename));
const sha=b=>createHash('sha256').update(b).digest('hex');
import {NES,Controller} from './emulator.mjs';
const installMapperCorrection=installMmc1BankFix;
const missions=[1,2,3,4].map(number=>{
 const folder=resolve(root,`mission0${number}`),labels={};
 for(const match of readFileSync(resolve(root,`build/mission0${number}.lbl`),'utf8').matchAll(/^al ([\da-f]+) \.(.+)$/gim)) labels[match[2]]??=parseInt(match[1],16);
 const json=n=>JSON.parse(readFileSync(resolve(folder,'assets',n+'-manifest.json')));
 return {number,folder,labels,guide:json('guide'),boot:json('boot'),
  chr:readFileSync(resolve(folder,'assets/chr.bin')),bootChr:readFileSync(resolve(folder,'assets/boot-chr.bin')),
  palette:readFileSync(resolve(folder,'assets/palette.bin')),presentationPalette:readFileSync(resolve(folder,'assets/presentation-palette.bin')),
  nt:readFileSync(resolve(folder,'assets/nametable.bin')),briefing:readFileSync(resolve(folder,'assets/briefing-nametable.bin'))};
});
// Validate generated guide allocation before actual PPU output.
const guideAssetChecks=[];
for(const m of missions){
 const g=m.guide;
 assert.equal(g.poseCount,16);assert.equal(g.posePeriodRefreshes,8);assert.equal(g.poseTiles,64);
 assert.deepEqual(g.tileIds,[...Array.from({length:80},(_,i)=>48+i),...Array.from({length:80},(_,i)=>176+i)]);
 assert.equal(g.decodedCHRBytesPerPage,2560);
 assert.deepEqual(g.chrSegments,[{ppuAddress:0x0300,bytes:1280},{ppuAddress:0x0b00,bytes:1280}]);
 for(const p of g.pages){
  assert.equal(readFileSync(resolve(m.folder,'assets',p.rawCHRFile)).length,2560);
  const maps=readFileSync(resolve(m.folder,'assets',p.poseMapFile));assert.equal(maps.length,1024);
  for(const tile of maps)assert.ok(tile===0||g.tileIds.includes(tile),'Pose references only allocated CHR or blank tile');
 }
 guideAssetChecks.push({mission:m.number,poseCount:g.poseCount,period:g.posePeriodRefreshes,chrBytesPerPage:g.decodedCHRBytesPerPage,tileCount:g.tileIds.length});
}

let frame=0,activeBank=0,picture,phase='boot',restorations=0,guideChecks=0,pictureChecks=0,nmiDuringGuide=0;
const captures=[],restorationEvents=[],pageResults=[],animationTransitions=[],clockStops=[];
const current=()=>(missions[nes.cpu.mem[0x7fff]] || missions[0]);
const inPresentation=()=>activeBank === 2;
let nes;
const get=n=>nes.cpu.mem[current().labels[n]];
const vram=a=>nes.ppu.vramMem[nes.ppu.vramMirrorTable[a]];
function ppuRange(address,length){return Buffer.from(Array.from({length},(_,i)=>vram(address+i)));}
function pageData(){
 const m=current(),g=m.guide,p=g.pages[get('guide_page')];
 const chr=readFileSync(resolve(m.folder,'assets',p.rawCHRFile));
 const nt=Buffer.from(readFileSync(resolve(m.folder,'assets',p.nametableFile)));
 const pose=get('guide_pose');
 const poseMap=readFileSync(resolve(m.folder,'assets',p.poseMapFile));
 assert.equal(poseMap.length,g.poseCount*g.poseTiles,'Every pose has a complete icon tile map');
 for(let y=0;y<g.icon.heightTiles;y++)for(let x=0;x<g.icon.widthTiles;x++)
  nt[(g.icon.row+y)*32+g.icon.column+x]=poseMap[pose*g.poseTiles+y*g.icon.widthTiles+x];
 const expectedChr=Buffer.from(m.bootChr);
 for(let i=0;i<g.tileIds.length;i++) chr.copy(expectedChr,g.tileIds[i]*16,i*16,(i+1)*16);
 return {m,g,p,chr:expectedChr,nt,pose};
}
function assertGuidePPU(){
 const d=pageData();
 assert.deepEqual(ppuRange(0,4096),d.chr,'Guide CHR contains exact fonts and all sixteen preloaded item poses');
 assert.deepEqual(ppuRange(0x2000,1024),d.nt,'Guide full nametable matches current page and pose');
 assert.deepEqual(ppuRange(0x3f00,32),d.m.presentationPalette,'Guide palette');
 assert.equal(get('init_done'),0,'World simulation remains disarmed');
 assert.equal(nes.ppu.f_nmiOnVblank,1,'Guide uses its private NMI refresh clock');
 assert.equal(nes.cpu.mem[0x7ff8],5,'Clock belongs to guide presentation kind');
 guideChecks++;
 return d;
}
function checkPicture(){
 const {chr,nt}=assertGuidePPU();
 for(let y=0;y<240;y++)for(let x=0;x<256;x++){
  const tile=nt[(y>>3)*32+(x>>3)],o=tile*16+(y&7),s=7-(x&7),c=((chr[o]>>s)&1)|(((chr[o+8]>>s)&1)<<1);
  const attr=nt[960+(y>>5)*8+(x>>5)],shift=((y>>4)&1)*4+((x>>4)&1)*2,pal=(attr>>shift)&3;
  assert.equal(picture[y*256+x],nes.ppu.imgPalette[c===0?0:pal*4+c],`Rendered guide pixel ${x},${y}`);
 }
 pictureChecks++;
}
nes=new NES({onFrame:p=>{picture=Uint32Array.from(p);}});
nes.loadROM(rom.toString('latin1'));nes.ppu.clipToTvSize=false;
const mapperFix=installMapperCorrection(nes);
const loadBank=nes.mmap.loadRomBank.bind(nes.mmap);
nes.mmap.loadRomBank=(bank,address)=>{if(address===0x8000)activeBank=bank;return loadBank(bank,address);};
const emulate=nes.cpu.emulate.bind(nes.cpu);
nes.cpu.emulate=()=>{
 const pc=nes.cpu.REG_PC+1,m=current(),l=m.labels;
 if(inPresentation()&&(pc===l.briefing_run||pc===l.briefing_finish)&&phase==='guide-loading'){
  assert.equal(nes.ppu.f_nmiOnVblank,0);assert.equal(nes.cpu.mem[0x7ff8],2);assert.equal(get('guide_clock'),0);assert.equal(get('guide_seen_clock'),0);clockStops.push({mission:m.number,frame,destination:pc===l.briefing_run?'briefing':'deploy'});
 }
 if(inPresentation()&&pc===l.briefing_run)phase='briefing-loading';
 if(inPresentation()&&pc===l.guide_run)phase='guide-loading';
 if(inPresentation()&&pc===l.briefing_finish)phase='restoring';
 if(inPresentation()&&pc===l.campaign_resume_runtime){
  assert.deepEqual(ppuRange(0,8192),Buffer.concat([m.chr.subarray(0,4096),m.chr.subarray(0,4096)]),'Both gameplay CHR banks restored');
  assert.deepEqual(ppuRange(0x2000,1024),m.nt,'Gameplay first nametable restored');
  assert.deepEqual(ppuRange(0x2800,1024),m.nt,'Gameplay second nametable restored');
  assert.deepEqual(ppuRange(0x3f00,32),m.palette,'All gameplay palettes restored');
  assert.deepEqual(Buffer.from(nes.cpu.mem.slice(0,16)),Buffer.alloc(16),'Presentation scratch cleared before runtime');
  restorations++;restorationEvents.push({mission:m.number,frame});phase='world';
 }
 if(inPresentation()&&get('guide_ready')===1&&pc===l.presentation_nmi)nmiDuringGuide++;
 return emulate();
};
const buttonMap={start:Controller.BUTTON_START,select:Controller.BUTTON_SELECT,left:Controller.BUTTON_LEFT,right:Controller.BUTTON_RIGHT,b:Controller.BUTTON_B,a:Controller.BUTTON_A,up:Controller.BUTTON_UP,down:Controller.BUTTON_DOWN};
function setInput(buttons=[]){for(const[name,button]of Object.entries(buttonMap))nes[buttons.includes(name)?'buttonDown':'buttonUp'](1,button);}
function run(count,buttons=[]){setInput(buttons);for(let i=0;i<count;i++){nes.frame();frame++;}}
function until(predicate,buttons=[],limit=600){for(let i=0;i<limit;i++){if(predicate())return;run(1,buttons);}throw new Error(`Timeout ${phase}, mission ${current().number}, frame ${frame}, pc ${(nes.cpu.REG_PC+1).toString(16)}`);}
const briefing=()=>inPresentation()&&nes.cpu.mem[0x7ff8]!==5&&get('init_done')===0&&get('encounter_state')===4&&get('briefing_ready')===1;
const guide=()=>inPresentation()&&nes.cpu.mem[0x7ff8]===5&&nes.ppu.f_nmiOnVblank===1&&get('init_done')===0&&get('guide_ready')===1;
function waitPage(index,buttons=[]){until(()=>guide()&&get('guide_page')===index,buttons,120);run(3,buttons);assertGuidePPU();}
function snapshotWorld(){return Buffer.from([...nes.cpu.mem.slice(0x10,0x100),...nes.cpu.mem.slice(0x200,0x800),...nes.cpu.mem.slice(0x6000,0x8000)]);}
function crc32(b){let c=0xffffffff;for(const v of b){c^=v;for(let i=0;i<8;i++)c=(c>>>1)^((c&1)?0xedb88320:0);}return(c^0xffffffff)>>>0;}
function chunk(n,b){const t=Buffer.from(n),l=Buffer.alloc(4),c=Buffer.alloc(4);l.writeUInt32BE(b.length);c.writeUInt32BE(crc32(Buffer.concat([t,b])));return Buffer.concat([l,t,b,c]);}
function capture(name){
 checkPicture();const width=256,height=240,b=Buffer.alloc(height*(width*3+1));
 for(let y=0;y<height;y++)for(let x=0;x<width;x++){const v=picture[y*width+x],o=y*(width*3+1)+1+x*3;b[o]=v&255;b[o+1]=(v>>8)&255;b[o+2]=(v>>16)&255;}
 const h=Buffer.alloc(13);h.writeUInt32BE(width);h.writeUInt32BE(height,4);h[8]=8;h[9]=2;
 const filename=`guide-${name}.png`;writeFileSync(resolve(out,filename),Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',h),chunk('IDAT',deflateSync(b)),chunk('IEND',Buffer.alloc(0))]));if(!captures.includes(filename))captures.push(filename);
}
function deploy(buttons=['start']){
 run(3);run(3,buttons);until(()=>!inPresentation()&&get('init_done')===1&&get('display_valid')===1,buttons,600);
 run(24,buttons);assert.equal(get('player_hp'),3);assert.equal(get('shot_count'),0,'Held B carried over from menu cannot fire');run(3);
}
function enterNextMission(){
 const l=current().labels;
 nes.ppu.updateControlReg1(0);nes.ppu.updateControlReg2(0);nes.cpu.mem[l.init_done]=0;
 nes.cpu.REG_PC=l.campaign_continue-1;until(briefing,[],600);run(3);
}

until(briefing,[],600);run(3);
for(let mission=1;mission<=4;mission++){
 assert.equal(current().number,mission);
 assert.deepEqual(ppuRange(0x2000,1024),current().briefing,'Correct current briefing');
 // Holding Select opens once and never deploys or changes the guide page.
 run(4,['select']);waitPage(0,['select']);run(35,['select']);assert.equal(get('guide_page'),0);assert.ok(guide());run(3);
 const worldBefore=snapshotWorld();
 for(let page=0;page<4;page++){
  if(page){run(2,['right']);waitPage(page);}
  const seen=new Set(),pixelSeen=new Set(),changes=[];let previous=get('guide_pose'),lastChange,wrapped=false;
  for(let i=0;i<160;i++){
   run(1);const d=assertGuidePPU();seen.add(d.pose);
   if(d.pose!==previous){assert.equal(d.pose,(previous+1)%16,'Every pose advances sequentially');if(d.pose===0)wrapped=true;if(lastChange!==undefined)assert.ok(frame-lastChange===8,'Exactly eight displayed refreshes per pose');lastChange=frame;changes.push({frame,pose:d.pose});previous=d.pose;}
   if(get('guide_tick')===5&&!pixelSeen.has(d.pose)){checkPicture();pixelSeen.add(d.pose);}
   if(get('guide_tick')===5&&d.pose===0)capture(`mission${mission}-page${page}-front`);
   if(mission===1&&get('guide_tick')===5&&d.pose===4)capture(`mission${mission}-page${page}-tilt`);
  }
  assert.equal(seen.size,16,'All sixteen preloaded poses displayed');assert.equal(pixelSeen.size,16,'Exact screen pixels checked for every pose');assert.ok(wrapped,'Pose sequence wraps 15 to 0');
  pageResults.push({mission,page,name:current().guide.pages[page].name,poses:[...seen].sort((a,b)=>a-b),pixelCheckedPoses:[...pixelSeen].sort((a,b)=>a-b),wrapped,refreshes:160});animationTransitions.push({mission,page,changes});
 }
 assert.deepEqual(snapshotWorld(),worldBefore,'Guidance and animation do not run gameplay or mutate game RAM');
 // Wrap both ways; holding a direction changes one page only.
 run(2,['right']);waitPage(0,['right']);run(35,['right']);assert.equal(get('guide_page'),0);run(3);
 run(2,['left']);waitPage(3,['left']);run(35,['left']);assert.equal(get('guide_page'),3);run(3);
 // Return while Select and Start are held: neither can reopen or deploy until released.
 run(3,['b','select','start']);until(briefing,['b','select','start'],120);run(24,['b','select','start']);assert.ok(briefing(),'Return does not reopen on held Select');
 assert.equal(nes.ppu.f_nmiOnVblank,0,'B disables guide NMI before briefing');
 assert.equal(get('briefing_ready'),1,'Briefing reuses the cleared guide clock byte');assert.equal(get('guide_seen_clock'),0);
 assert.deepEqual(ppuRange(0,4096),current().bootChr,'Returning to briefing restores overwritten icon tiles');
 assert.deepEqual(ppuRange(0x2000,1024),current().briefing);run(3);
 run(3,['select']);waitPage(0);deploy();
 assert.equal(current().number,mission);assert.equal(get('pickup_count'),0);assert.equal(get('module_count'),mission===4?1:0);
 // Retry the same mission through its real presentation entry. This fixture
 // skips losing health; the full controller campaign tests the defeat route.
 const l=current().labels;nes.cpu.REG_PC=l.briefing_entry-1;until(briefing,[],600);run(3);
 run(3,['select']);waitPage(0);run(3,['b']);until(briefing,[],120);run(3);deploy(['start','b']);
 if(mission<4)enterNextMission();
}
assert.ok(nmiDuringGuide>2000,'Shared presentation NMI drives guide clock');assert.equal(restorations,8);
const report={passed:true,romSHA256:sha(rom),scope:'Real JSNES CPU/PPU and controller-driven guide navigation; direct real campaign/retry bridge fixtures for later mission entry. Full gameplay traversal is separate.',frames:frame,mapperFix,guideAssetChecks,guideChecks,pictureChecks,nmiDuringGuide,clockStops,restorations,restorationEvents,pages:pageResults,captures,animationTransitions};
writeFileSync(resolve(out,'system-guide-checks.json'),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify({...report,animationTransitions:undefined,pages:pageResults.map(p=>({mission:p.mission,page:p.page,poses:p.poses.length})),captures:captures.length},null,2));
