/** Mission III executable-WRAM image must survive gameplay and reload on retry. */
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {machine,root,out,sha} from './kernel_harness.mjs';
const manifest=JSON.parse(readFileSync(resolve(root,'release/build-manifest.json'))),desc=manifest.ramCode[0];
const rom=readFileSync(resolve(root,'release',manifest.playtestFilename)),image=rom.subarray(desc.sourceRomOffset,desc.sourceRomOffset+desc.bytes);
assert.equal(image.length,desc.bytes);assert.equal(desc.runAddress,0x7800);assert(desc.runAddress+desc.bytes<=0x7ff8);
const m=machine('mission03'),{nes,labels:l}=m;
const actual=()=>Buffer.from(m.cpu.mem.slice(desc.runAddress,desc.runAddress+desc.bytes));
assert.deepEqual(actual(),image,'Normal Mission III deployment loads the exact linked code image');
// A test-only sentinel proves the normal death/retry path reloads, rather than
// merely preserving a previous intact image. No spark is fired while corrupted.
m.cpu.mem[desc.runAddress]^=0xff;assert.notDeepEqual(actual(),image);
m.set('player_hp',0);m.set('encounter_state',0);m.cpu.REG_SP=0x1ff;m.cpu.REG_PC=l.main-1;
nes.ppu.updateControlReg1(0x80);nes.ppu.updateControlReg2(0x0e);
let frame=0,shutdown=false,retryPressed=false,briefing=false,deployed=false,release=0;
for(;frame<1000;frame++){
 const kind=m.cpu.mem[0x7ff8],init=m.get('init_done');let start=false;
 if(!shutdown&&kind===1&&init===0&&m.get('shutdown_ready')===1){shutdown=true;release=0;}
 if(shutdown&&!retryPressed){release++;start=release>=4;if(release>=7){retryPressed=true;release=0;start=false;}}
 if(retryPressed&&!briefing&&init===0&&m.get('briefing_ready')===1){briefing=true;release=0;}
 if(briefing){release++;start=release>=4&&release<8;}
 nes[start?'buttonDown':'buttonUp'](1,3);nes.frame();
 if(briefing&&m.get('init_done')===1&&m.get('encounter_state')===0){deployed=true;break;}
}
assert(shutdown&&retryPressed&&briefing&&deployed,'Normal death screen, fresh Start retry and fresh Start briefing deployment complete');
assert.equal(m.cpu.mem[0x7fff],2);assert.equal(m.get('player_hp'),3);assert.deepEqual(actual(),image,'Normal retry restored exact code after clearing cartridge RAM');
for(let i=0;i<60;i++)nes.frame();assert.deepEqual(actual(),image,'Steady gameplay preserves executable RAM');
const report={passed:true,romSHA256:m.sha,runAddress:desc.runAddress,bytes:desc.bytes,imageSHA256:sha(image),frames:frame,normalEntry:true,deathRetry:true,corruptionSentinelRestored:true,steadyRefreshes:60,scope:'Unmodified release ROM and normal mission entry/death/retry flow. Explicit fatal-HP fixture and one test-only WRAM sentinel; controller input handles retry and deployment. No spark executes while the sentinel is present.'};
writeFileSync(resolve(out,'spark-ram-restore-checks.json'),JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify(report,null,2));
