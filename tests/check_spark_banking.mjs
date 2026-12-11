/** Helper-window NMI equivalence and interrupted real MMC1 transactions. */
import assert from 'node:assert/strict';
import {writeFileSync,readFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {machine,root,out} from './kernel_harness.mjs';
const report={passed:true,romSHA256:null,nmiComparisons:[],serialInterrupts:[],scope:'Actual 6502 helper calls and NMI handlers, with full lower-bank byte preservation checked independently by check_banking. This test injects an NMI after each of the ten serial PRG writes and during helper execution; interrupt vectors, audio, uploads, pause code, mapper state and trace return carry are checked.'};
function serial(m,value){for(let bit=0;bit<5;bit++)m.nes.mmap.write(0xe000,(value>>bit)&1);}
function quiet(m){for(const[n,v]of Object.entries({init_done:1,display_valid:1,encounter_state:0,player_hp:3,frame_ready:0,frame_counter:0,rate_ticks:0,buttons_live:0,buttons_pending:0,pause_ignore_buttons:0,shot_pending:0,shot_cooldown:10,railgun_charge:2,railgun_charge_uploaded:2,railgun_ready_event:0,railgun_hit_event:0,railgun_ready_ticks:0,frame_feedback:0,kill_feedback_pending:0,door_ticks:0,door_restart:0,pickup_ticks:0,pickup_sound:0,hurt_ticks:0,attack_sound:0,enemy_audio_kind:0,enemy_audio_ticks:0,pause_audio_ticks:0,noise_ticks:0,noise_restart:0,access_audio_pending:0,access_audio_ticks:0,overdrive_pending:0,overdrive_seconds:0,projectile_active:0,attack_awake:0,attack2_awake:0,target_hp:0,target2_hp:0,figure_visible:0,figure2_visible:0,escape_active:0,escape_result:0,escape_exit_request:0,escape_sound_event:0,escape_hud_dirty:0}))if(n in m.labels)m.set(n,v);}
function seedTrace(m){quiet(m);m.put16('shot_x',80*256);m.put16('shot_z',96*256);m.set('shot_yaw',0);m.set('shot_door_open',1);if('shot_side_door_open'in m.labels)m.set('shot_side_door_open',1);}
function ram(m){return [...m.cpu.mem.slice(0,0x800),...m.cpu.mem.slice(0x6000,0x8000)];}
function restoreRAM(m,s){for(let i=0;i<0x800;i++)m.cpu.mem[i]=s[i];for(let i=0;i<0x2000;i++)m.cpu.mem[0x6000+i]=s[0x800+i];}
function step(m){m.cpu.irqRequested=false;m.cpu.nmiPending=false;m.cpu.nmiRaised=false;m.cpu.nmiImmediate=false;return m.cpu.emulate();}
function interrupt(m,beforeInstruction=()=>{}){
 const c=m.cpu,pc=c.REG_PC,sp=c.REG_SP,status=c.getStatus(),regs=[c.REG_ACC,c.REG_X,c.REG_Y];
 const ret=pc+1;c.push(ret>>8);c.push(ret&255);c.push(status&0xef);c.F_INTERRUPT=1;c.REG_PC=(c.mem[0xfffa]|(c.mem[0xfffb]<<8))-1;
 let cycles=0,count=0;do{beforeInstruction();cycles+=step(m);assert.ok(++count<20000,'NMI returns to interrupted PC');}while(c.REG_PC!==pc||(c.REG_SP&255)!==(sp&255));
 assert.deepEqual([c.REG_ACC,c.REG_X,c.REG_Y],regs,'NMI preserves registers');assert.equal(c.getStatus()&0xcf,status&0xcf,'NMI preserves arithmetic flags');return cycles;
}
function captureNmi(m,pause=false){
 const writes=[],old=m.cpu.write.bind(m.cpu);m.cpu.write=(a,v)=>{if((a>=0x2000&&a<0x4000)||(a>=0x4000&&a<=0x4017))writes.push([a,v]);assert.ok(a<0x8000,'NMI never writes MMC1');return old(a,v);};
 const oldLoad=m.nes.mmap.load.bind(m.nes.mmap);let pauseLoops=0;
 if(pause){m.nes.buttonDown(1,3);m.nes.mmap.load=a=>a===0x2002?(oldLoad(a)|0x80):oldLoad(a);}
 m.cpu.REG_SP=0x1ff;m.cpu.REG_PC=0x4fff;const cycles=interrupt(m,()=>{if(pause&&m.cpu.REG_PC+1===m.labels.pause_loop){pauseLoops++;if(pauseLoops===1)m.nes.buttonUp(1,3);else m.nes.buttonDown(1,3);}});
 m.cpu.write=old;m.nes.mmap.load=oldLoad;if(pause){m.nes.buttonUp(1,3);assert.ok(pauseLoops>=2,'Pause accepted release and fresh Start');assert.equal(m.get('pause_active'),0);}
 return{cycles,writes,ram:ram(m)};
}
// Exercise every runtime which uses a producer helper window.
for(const mission of ['mission01','mission02','mission04']){
 const i=Number(mission.slice(-2))-1,m=machine(mission),manifest=JSON.parse(readFileSync(resolve(root,'release/build-manifest.json'))),helper=manifest.missions[i].sparkOverlay.bank,runtime=i*4;
 report.romSHA256??=m.sha;assert.equal(m.sha,report.romSHA256);
 let active=runtime;const load=m.nes.mmap.loadRomBank.bind(m.nes.mmap);m.nes.mmap.loadRomBank=(n,a)=>{if(a===0x8000)active=n;return load(n,a);};
 quiet(m);const clean=ram(m);
 const fixtures=['idle','full-upload','discharge','danger','projectile-impact','pause-return','pause-cycle'];
 if('escape_active' in m.labels)fixtures.push('escape-active','escape-dirty','escape-expiry','escape-exit');
 for(const fixture of fixtures){
  serial(m,runtime);restoreRAM(m,clean);quiet(m);
  if(fixture==='full-upload'){for(const[n,v]of Object.entries({frame_ready:1,back_bank:1,front_bank:0,upload_phase:0,upload_pattern:0,pattern_upload_count:160,encounter_objective:0,overdrive_objective:0,railgun_charge_uploaded:3}))if(n in m.labels)m.set(n,v);m.set('objective_cached',0,1);}
  if(fixture==='discharge'){m.set('railgun_ready_event',2);m.set('noise_ticks',10);m.set('noise_restart',1);}
  if(fixture==='danger'){m.set('attack_sound',1);m.set('enemy_audio_kind',2);m.set('enemy_audio_ticks',8);}
  if(fixture==='projectile-impact'){m.set('projectile_active',2);m.set('projectile_seen_state',2);m.set('projectile_impact_age',1);}
  if(fixture==='pause-return'){m.set('pause_audio_ticks',9);m.set('pause_audio_direction',1);}
  if(fixture.startsWith('escape-')){m.set('escape_active',1);m.set('escape_seconds',fixture==='escape-expiry'?1:30);m.set('escape_subseconds',fixture==='escape-expiry'?1:30);if(fixture==='escape-dirty'&&'escape_hud_dirty'in m.labels)m.set('escape_hud_dirty',1);if(fixture==='escape-exit')m.set('escape_exit_request',1);}
  const seeded=ram(m),normal=captureNmi(m,fixture==='pause-cycle');restoreRAM(m,seeded);serial(m,helper);const copied=captureNmi(m,fixture==='pause-cycle');
  assert.deepEqual(copied.writes,normal.writes,`${mission} ${fixture}: exact PPU/APU writes in helper window`);assert.equal(copied.cycles,normal.cycles);assert.deepEqual(copied.ram,normal.ram);
  report.nmiComparisons.push({mission,fixture,cycles:normal.cycles,registerWrites:normal.writes.length,helperBank:helper});
 }
 serial(m,runtime);seedTrace(m);m.call('spark_trace_window');const expected={x:m.word('spark_x'),z:m.word('spark_z'),height:m.get('spark_height'),surface:m.get('spark_surface'),carry:m.cpu.F_CARRY};assert.equal(expected.carry,1);
 for(const injection of [...Array.from({length:10},(_,n)=>({serial:n+1})),{helperInstruction:1},{helperInstruction:50},{helperInstruction:250}]){
  serial(m,runtime);restoreRAM(m,clean);seedTrace(m);if('escape_active' in m.labels){m.set('escape_active',1);m.set('escape_seconds',20);m.set('escape_subseconds',1);}
  const c=m.cpu;c.REG_SP=0x1ff;c.push(0x4f);c.push(0xff);c.REG_PC=m.labels.spark_trace_window-1;c.F_INTERRUPT=1;
  let writes=0,injected=false,helperInstructions=0,instructions=0,cycles=0,nmiCycles=0,serialNow=false;
  const old=c.write.bind(c);c.write=(a,v)=>{const result=old(a,v);if(a===0xe000){writes++;serialNow=true;}return result;};
  while(c.REG_PC!==0x4fff){
   serialNow=false;const inHelper=active===helper && c.REG_PC+1>=m.labels.railgun_trace && c.REG_PC+1<=manifest.missions[i].sparkOverlay.end;
   if(inHelper)helperInstructions++;
   cycles+=step(m);assert.ok(++instructions<300000,'Interrupted trace finishes');
   if(!injected&&((injection.serial&&serialNow&&writes===injection.serial)||(injection.helperInstruction&&inHelper&&helperInstructions===injection.helperInstruction))){const buffer=[m.nes.mmap.regBuffer,m.nes.mmap.regBufferCounter];nmiCycles=interrupt(m);assert.deepEqual([m.nes.mmap.regBuffer,m.nes.mmap.regBufferCounter],buffer,'NMI preserves partial MMC1 serial transaction');injected=true;}
  }
  c.write=old;assert.ok(injected);assert.equal(writes,10);assert.equal(active,runtime);assert.equal(c.REG_SP&255,255);
  assert.deepEqual({x:m.word('spark_x'),z:m.word('spark_z'),height:m.get('spark_height'),surface:m.get('spark_surface'),carry:c.F_CARRY},expected,'Interrupted trace result and carry unchanged');
  report.serialInterrupts.push({mission,...injection,cycles,nmiCycles,helperBank:helper,returnedBank:active});
 }
}
writeFileSync(resolve(out,'spark-banking-checks.json'),JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify({passed:true,romSHA256:report.romSHA256,nmiComparisons:report.nmiComparisons.length,interruptCases:report.serialInterrupts.length},null,2));
