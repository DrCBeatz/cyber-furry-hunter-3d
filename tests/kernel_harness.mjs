/** Independent finite-cell visibility oracle and matched-scene culling audit. */
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs';
import {resolve,dirname} from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {createHash} from 'node:crypto';
import {deflateSync} from 'node:zlib';
import {installMmc1BankFix} from './jsnes_mmc1.mjs';
const installMapperCorrection=installMmc1BankFix;
const root=fileURLToPath(new URL('../',import.meta.url)),out=resolve(root,'verification');mkdirSync(out,{recursive:true});
const sha=b=>createHash('sha256').update(b).digest('hex');
import {NES,Controller} from './emulator.mjs';
export function machine(name,{deploy=true,artifactRoot=root}={}){
 const manifest=JSON.parse(readFileSync(resolve(artifactRoot,'release/build-manifest.json')));
 const folder=resolve(artifactRoot,name),rom=readFileSync(resolve(artifactRoot,'release',manifest.playtestFilename));
 assert.ok(['mission01','mission02','mission03','mission04'].includes(name));
 const labels=Object.fromEntries(readFileSync(resolve(artifactRoot,'build',name+'.lbl'),'utf8').split('\n').map(s=>s.match(/^al ([\da-f]+) \.(.+)$/i)).filter(Boolean).map(m=>[m[2],parseInt(m[1],16)]));
 // Historical fixtures use the original reset names for both ROM generations.
 for(const [previous,current] of [['scene_reset','boot_chungus'],['combat_reset','arm_targeting'],['door_reset','seal_airlock']]){
  if(!(previous in labels)&&current in labels)labels[previous]=labels[current];
 }
 const dbg=readFileSync(resolve(artifactRoot,'build',name+'.dbg'),'utf8');
 const records=kind=>dbg.split('\n').filter(l=>l.startsWith(kind+'\t')).map(l=>Object.fromEntries([...l.matchAll(/(\w+)=("[^"]*"|[^,\t]+)/g)].map(m=>[m[1],m[2].replace(/^"|"$/g,'')])));
 const module=records('mod').find(m=>m.name===name+'-scene.o');
 const scope=records('scope').find(s=>s.mod===module.id&&s.name==='position_legal');
 labels.player_position_legal=Number(records('sym').find(s=>s.id===scope.sym).val);
 for(const stem of['actor','actor2']){
  const mod=records('mod').find(m=>m.name===name+'-'+stem+'.o');
  const local=records('scope').find(s=>s.mod===mod.id&&s.name==='position_legal');
  labels[stem+'_position_legal']=Number(records('sym').find(s=>s.id===local.sym).val);
  labels[stem+'_candidate']=Number(records('sym').find(s=>s.name==='a_candidate'&&records('scope').find(c=>c.id===s.scope)?.mod===mod.id).val);
 }

 const nes=new NES();nes.loadROM(rom.toString('latin1'));
 installMapperCorrection(nes);
 const initialMission=manifest.directStartMission??1;
 const missionNumber=Number(name.slice(-2));
 const count=manifest.missions?.length??3;
 const loadMissionLabels=number=>Object.fromEntries(readFileSync(resolve(artifactRoot,'build',`mission${String(number).padStart(2,'0')}.lbl`),'utf8').split('\n').map(s=>s.match(/^al ([\da-f]+) \.(.+)$/i)).filter(Boolean).map(m=>[m[2],parseInt(m[1],16)]));
 bootToRuntime(nes,loadMissionLabels(initialMission));
 for(let current=initialMission;current!==missionNumber;){
  // Direct fixtures follow the real continuation bridge; controller tests
  // exercise actual screens and input without changing machine state.
  const next=current%count+1;
  nes.ppu.updateControlReg1(0);nes.ppu.updateControlReg2(0);
  const previousLabels=loadMissionLabels(current),nextLabels=loadMissionLabels(next);
  nes.cpu.mem[previousLabels.init_done]=0;
  nes.cpu.REG_PC=previousLabels.campaign_continue-1;
  bootToRuntime(nes,nextLabels);
  current=next;
 }
 assert.equal(nes.cpu.mem[0x7fff],missionNumber-1);
 // Existing helper suites inspect active-world routines. Enter the mission
 // through its normal Start control, while controller suites inspect briefing.
 if(deploy&&'encounter_deploy' in labels&&!('briefing_ready' in labels)){
  nes.buttonDown(1,Controller.BUTTON_START);for(let i=0;i<3;i++)nes.frame();
  nes.buttonUp(1,Controller.BUTTON_START);for(let i=0;i<60;i++)nes.frame();
 }
 nes.ppu.updateControlReg1(0);nes.ppu.updateControlReg2(0);
 const cpu=nes.cpu,get=(n,i=0)=>cpu.mem[labels[n]+i],set=(n,v,i=0)=>{assert.ok(n in labels,n);cpu.mem[labels[n]+i]=v&255;},word=(n,i=0)=>get(n,i)+256*get(n,i+1),put16=(n,v,i=0)=>{set(n,v,i);set(n,v>>8,i+1);};
 function call(entry,a=0,x=0){cpu.REG_ACC=a;cpu.REG_X=x;cpu.REG_SP=0x1ff;cpu.push(0x4f);cpu.push(0xff);cpu.REG_PC=labels[entry]-1;cpu.F_INTERRUPT=1;let cycles=0,instructions=0;const lines=[];
  while(cpu.REG_PC!==0x4fff){if(cpu.REG_PC+1===labels.render_line)lines.push([get('scene_edge_index'),...['line_x1','line_y1','line_x2','line_y2'].map(n=>get(n))]);cpu.irqRequested=false;cpu.nmiPending=false;cpu.nmiRaised=false;cpu.nmiImmediate=false;cycles+=cpu.emulate();assert.ok(++instructions<3000000,entry+' returns');}
  assert.equal(cpu.REG_SP&255,255);return{cycles,lines};
 }
 // Direct-routine suites can request a clean mission-state fixture after the
 // actual full-screen presentation has been entered through its Start control.
 // This kernel state is separate from the bank-one briefing pixel tests.
 if(!deploy&&'briefing_ready' in labels){
  for(const name of ['scene_reset','combat_reset','actor_reset','actor2_reset',
   'attack_reset','attack2_reset','projectile_reset','pickup_reset','module_reset',
   'encounter_reset','door_reset'])if(name in labels)call(name);
  if('enemy_audio' in labels)call('enemy_audio');
 }
 const chr=readFileSync(resolve(folder,'assets/chr.bin'));
 function pixels(){const p=Buffer.alloc(16384);for(let y=0;y<128;y++)for(let x=0;x<128;x++){const tile=get('view_buffer',(y>>3)*16+(x>>3)),v=tile>=64&&tile<224?get('pattern_buffer',(tile-64)*8+(y&7)):chr[tile*16+(y&7)];p[y*128+x]=(v>>(7-(x&7)))&1;}return p;}
 return{name,folder,nes,cpu,labels,sha:sha(rom),get,set,word,put16,call,pixels,scene:JSON.parse(readFileSync(resolve(folder,'assets/scene.json')))};
}
export function prepare(m,p,disabled,enemies=2){
 for(const[n,v]of[['player_x',p.x],['player_z',p.z],['actor_x',p.ax??m.scene.figure.x],['actor_z',p.az??m.scene.figure.z],['actor2_x',p.bx??m.scene.figure2.x],['actor2_z',p.bz??m.scene.figure2.z]])m.put16(n,Math.round(v*256));
 for(const[n,v]of[['yaw',p.yaw],['actor_pose',p.ap??1],['actor2_pose',p.bp??2],['figure_visible',enemies>=1],['figure_draw',enemies>=1],['figure2_visible',enemies>=2],['figure2_draw',enemies>=2],['target_hp',enemies>=1?3:0],['target2_hp',enemies>=2?3:0],['pickup_visible',1],['box_hidden',1],['shot_feedback',0],['frame_feedback',0]])if(n in m.labels)m.set(n,Number(v));
 // Historical pixel fixtures isolate accepted geometry after RAM retrieval.
 // Mission-specific fixtures pass moduleTaken:0 to include the new panel.
 if('module_count' in m.labels)m.set('module_count',p.moduleTaken??1);
 if('scene_cull_disabled'in m.labels)m.set('scene_cull_disabled',disabled);
 if('rp_depth'in m.labels)m.put16('rp_depth',0);
 if('door_open' in m.labels)m.set('door_open',p.open??1);
 if('side_door_open' in m.labels)m.set('side_door_open',p.sideOpen??1);
}
export function render(m){const r=m.call('render_scene'),reticle=m.call('draw_reticle');const geometry={mask:'scene_visible_rooms'in m.labels?m.get('scene_visible_rooms'):null,transforms:'scene_transformed_points'in m.labels?m.get('scene_transformed_points'):null,projected:'scene_projected_vertices'in m.labels?m.get('scene_projected_vertices'):null};const resolveTiles=m.call('hybrid_resolve');assert.equal(m.get('raster_overflow'),0,'Bounded tile pool');return{cycles:r.cycles+reticle.cycles+resolveTiles.cycles,renderCycles:r.cycles,lines:r.lines,pixels:m.pixels(),...geometry,tiles:m.get('pattern_count')};}
function crc32(b){let c=0xffffffff;for(const v of b){c^=v;for(let i=0;i<8;i++)c=(c>>>1)^((c&1)?0xedb88320:0);}return(c^0xffffffff)>>>0;}
function chunk(n,b){const t=Buffer.from(n),l=Buffer.alloc(4),c=Buffer.alloc(4);l.writeUInt32BE(b.length);c.writeUInt32BE(crc32(Buffer.concat([t,b])));return Buffer.concat([l,t,b,c]);}
export function png(p,file){const b=Buffer.alloc(128*385);for(let y=0;y<128;y++)for(let x=0;x<128;x++){const o=y*385+x*3+1;b[o]=b[o+1]=b[o+2]=255*p[y*128+x];}const h=Buffer.alloc(13);h.writeUInt32BE(128);h.writeUInt32BE(128,4);h[8]=8;h[9]=2;writeFileSync(file,Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',h),chunk('IDAT',deflateSync(b)),chunk('IEND',Buffer.alloc(0))]));}

export {root,out,sha};

// Complete the real power-on path before direct-routine fixtures take over.
// The introductory boot text can outlast the historical120-refresh delay.
export function bootToRuntime(nes,labels){
 assert.ok(Number.isInteger(labels.init_done),'Runtime initialization flag is exported');
 let frames=0,briefingReleased=0,briefingPressed=false;
 while(frames<900){
  const waiting='briefing_ready' in labels&&nes.cpu.mem[labels.init_done]===0&&
   nes.cpu.mem[labels.encounter_state]===4&&nes.cpu.mem[labels.briefing_ready]===1;
  if(waiting){
   if(briefingReleased<3){nes.buttonUp(1,Controller.BUTTON_START);briefingReleased++;}
   else{nes.buttonDown(1,Controller.BUTTON_START);briefingPressed=true;}
  }
  nes.frame();frames++;
  if(briefingPressed&&nes.cpu.mem[labels.init_done]===1)nes.buttonUp(1,Controller.BUTTON_START);
  const initialized=nes.cpu.mem[labels.init_done]===1;
  const published=labels.published_count===undefined||
   nes.cpu.mem[labels.published_count]+256*nes.cpu.mem[labels.published_count+1]>0;
  if(frames>=120&&initialized&&published)return frames;
 }
 throw Error('Power-on, fresh-Start briefing deployment and first picture finish within900refreshes');
}

// Body joints retain their gameplay roles as the head contour gains vertices.
export function bodySegments(machine,picture){
 const segments=[];
 for(const key of ['figure','figure2']){
  const actor=machine.scene[key];
  for(const line of picture.lines){
   if(line[0]<actor.edgeStart||line[0]>=actor.edgeEnd)continue;
   const [a,b]=actor.edges[line[0]-actor.edgeStart];
   if(a<4||a>13||b<4||b>13)continue;
   segments.push([key,a,b,...line.slice(1)]);
  }
 }
 return segments.sort((a,b)=>JSON.stringify(a).localeCompare(JSON.stringify(b)));
}
