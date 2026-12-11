/** Pending NMI at every shared-screen bank-switch write must return safely. */
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {machine,root,out} from './kernel_harness.mjs';
const cases=[];let romSHA256;
function serial(m,value){for(let bit=0;bit<5;bit++)m.nes.mmap.write(0xe000,(value>>bit)&1);}
function step(m){m.cpu.irqRequested=false;m.cpu.nmiPending=false;m.cpu.nmiRaised=false;m.cpu.nmiImmediate=false;return m.cpu.emulate();}
function pendingNmi(m){
 const c=m.cpu,pc=c.REG_PC,sp=c.REG_SP,status=c.getStatus(),registers=[c.REG_ACC,c.REG_X,c.REG_Y],mapper=[m.nes.mmap.regBuffer,m.nes.mmap.regBufferCounter];
 const ret=pc+1;c.push(ret>>8);c.push(ret&255);c.push(status&0xef);c.F_INTERRUPT=1;c.REG_PC=(c.mem[0xfffa]|(c.mem[0xfffb]<<8))-1;
 let cycles=0,count=0;do{cycles+=step(m);assert.ok(++count<100,'Disarmed pending NMI returns quickly');}while(c.REG_PC!==pc||(c.REG_SP&255)!==(sp&255));
 assert.deepEqual([c.REG_ACC,c.REG_X,c.REG_Y],registers,'Pending NMI preserves registers');
 assert.equal(c.getStatus()&0xcf,status&0xcf,'Pending NMI preserves arithmetic flags');
 assert.deepEqual([m.nes.mmap.regBuffer,m.nes.mmap.regBufferCounter],mapper,'Pending NMI preserves partial MMC1 transaction');
 return cycles;
}
for(const mission of ['mission01','mission02','mission03','mission04']){
 const m=machine(mission),index=Number(mission.slice(-2))-1,runtime=index*4;
 romSHA256??=m.sha;assert.equal(romSHA256,m.sha);
 let active=runtime;const load=m.nes.mmap.loadRomBank.bind(m.nes.mmap);m.nes.mmap.loadRomBank=(bank,address)=>{if(address===0x8000)active=bank;return load(bank,address);};
 for(const direction of ['enter','resume'])for(let injectAfterWrite=1;injectAfterWrite<=5;injectAfterWrite++){
  serial(m,direction==='enter'?runtime:2);
  m.set('init_done',0);m.cpu.mem[0x7fff]=index;m.cpu.mem[0x7ff8]=2;m.cpu.mem[0x7ff9]=0x50;
  const entry=direction==='enter'?'campaign_enter_presentation':'campaign_resume_runtime',destination=direction==='enter'?0x8000:m.labels.runtime_resume;
  const c=m.cpu;c.REG_SP=0x1ff;c.REG_PC=m.labels[entry]-1;c.REG_ACC=0x77;c.REG_X=0x88;c.REG_Y=0x99;c.F_INTERRUPT=1;
  let writes=0,injected=false,serialNow=false,cycles=0,nmiCycles=0,instructions=0;
  const originalWrite=c.write.bind(c);c.write=(address,value)=>{if(address>=0x2000&&address<0x8000)assert.fail('Bank bridge/pending NMI must not touch PPU/APU or live RAM');const result=originalWrite(address,value);if(address===0xe000){writes++;serialNow=true;}return result;};
  while(c.REG_PC+1!==destination){
   serialNow=false;cycles+=step(m);assert.ok(++instructions<200,'Shared bridge reaches its explicit tail destination');
   if(serialNow&&writes===injectAfterWrite&&!injected){nmiCycles=pendingNmi(m);injected=true;}
  }
  c.write=originalWrite;assert.ok(injected);assert.equal(writes,5);assert.equal(c.REG_SP&255,255,'No bank-local return remains on stack');
  assert.equal(active,direction==='enter'?2:runtime);assert.equal(c.mem[0x7fff],index);assert.equal(c.mem[0x7ff8],2);
  if(direction==='resume')assert.equal(c.REG_ACC,0x50,'Held controller state reaches runtime entry intact');
  cases.push({mission,direction,injectAfterWrite,cycles,nmiCycles,landedBank:active,landedAddress:destination});
 }
}
const report={passed:true,romSHA256,cases,scope:'Forty actual6502 bridge calls across four missions with a pending NMI injected after each MMC1 serial write, including the write which changes both mapped banks. Confirms intact registers/flags, partial transactions, held controller state, stack, and runtime/service tail destinations with world NMI disarmed.'};
writeFileSync(resolve(out,'shared-interrupt-checks.json'),JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify({...report,cases:cases.length},null,2));
