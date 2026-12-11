/** Focused real results/credits/reveal/replay flow, using a documented RAM fixture. */
import assert from 'node:assert/strict';
import {readFileSync,writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {deflateSync} from 'node:zlib';
import {root,out,sha} from './kernel_harness.mjs';
import {installMmc1BankFix} from './jsnes_mmc1.mjs';
import {createTypewriterProof} from './typewriter-proof.mjs';
import {NES} from './emulator.mjs';
const manifest=JSON.parse(readFileSync(resolve(root,'release/build-manifest.json'))),rom=readFileSync(resolve(root,'release',manifest.playtestFilename));
const labels=n=>Object.fromEntries(readFileSync(resolve(root,'build',`mission0${n}.lbl`),'utf8').split('\n').map(s=>s.match(/^al ([\da-f]+) \.(.+)$/i)).filter(Boolean).map(m=>[m[2],parseInt(m[1],16)]));
const l=labels(4),r=labels(1),assets=JSON.parse(readFileSync(resolve(root,'presentation/reveal-assets.json')));
assert.equal(assets.typing.text_completion_refresh,255);
assert.equal(assets.typing.prompt_ready_refresh,285);
assert.equal(assets.typing.phrase_interval_refreshes,120);
assert.equal(assets.typing.post_message_pause_refreshes,30);
assert.equal(assets.typing.completion_refresh,assets.typing.prompt_ready_refresh);
assert.equal(assets.typing.events[16].refresh,71,'First message finishes at refresh 71');
assert.equal(assets.typing.events[17].refresh,191,'Second message starts after a two-second pause');
assert.equal(assets.typing.events[17].refresh-assets.typing.events[16].refresh,120);
const bytes=p=>readFileSync(resolve(root,p));
const nes=new NES();nes.loadROM(rom.toString('latin1'));installMmc1BankFix(nes);
let bank=0,phase='boot',injected=false,frame=0,picture=null,revealFrames=0,mask=0,control=0,clockNmis=0;
const get=n=>nes.cpu.mem[l[n]],replay=n=>nes.cpu.mem[r[n]],vram=a=>nes.ppu.mirroredLoad(a);
const load=nes.mmap.loadRomBank.bind(nes.mmap);nes.mmap.loadRomBank=(n,a)=>{if(a===0x8000)bank=n;return load(n,a);};
const execute=nes.cpu.emulate.bind(nes.cpu);nes.cpu.emulate=()=>{
 const pc=nes.cpu.REG_PC+1;
 if(bank===2){
  if(pc===l.presentation_nmi&&(control&128))clockNmis++;
  if(pc===l.boot_initialize&&!injected){injected=true;nes.cpu.mem[0x7fff]=3;nes.cpu.mem[0x7ff8]=3;for(const[n,v]of Object.entries({module_count:1,kill_count:2,player_hp:3,pickup_count:1}))nes.cpu.mem[l[n]]=v;}
  for(const[n,p]of Object.entries({completion_run:'completion',ending_run:'ending',reveal_run:'reveal',reveal_finish:'restoring',briefing_run:'briefing',briefing_finish:'deploying'}))if(pc===l[n]){if(n==='briefing_run')assert.equal(control,0,'Reveal NMI disabled before briefing');phase=p;}
 }
 return execute();
};
const textWrites=[],promptWrites=[];
let ppuAddress=0,ppuHigh=true;
const write=nes.cpu.write.bind(nes.cpu);nes.cpu.write=(a,v)=>{
 if(a===0x2000)control=v;if(a===0x2001)mask=v;
 if(a===0x2006){ppuAddress=ppuHigh?(v&0x3f)<<8:(ppuAddress&0xff00)|v;ppuHigh=!ppuHigh;}
 if(a===0x2007&&phase==='reveal'&&get('reveal_ready')===1&&mask===10){
  const offset=ppuAddress-0x2000;
  if(!assets.animation.update_offsets.includes(offset)){
   const message=assets.typing.events.some(e=>e.nt_offset===offset),list=message?textWrites:promptWrites,expected=(message?assets.typing.events:assets.typing.prompt_events)[list.length];
   assert(expected,'No extra live text writes');assert.equal(offset,expected.nt_offset);assert.equal(v,expected.tile);assert.equal(clockNmis,expected.refresh,'Letter/prompt publishes at exact intended refresh');assert.equal(get('reveal_clock'),expected.refresh&255,'Clock wrap preserves schedule');
   list.push({offset,tile:v,clock:clockNmis,clockByte:get('reveal_clock'),frame});
  }
  ppuAddress=(ppuAddress+1)&0x3fff;
 }
 return write(a,v);
};
function crc32(b){let c=0xffffffff;for(const v of b){c^=v;for(let i=0;i<8;i++)c=(c>>>1)^((c&1)?0xedb88320:0);}return(c^0xffffffff)>>>0;}
function chunk(n,b){const t=Buffer.from(n),len=Buffer.alloc(4),crc=Buffer.alloc(4);len.writeUInt32BE(b.length);crc.writeUInt32BE(crc32(Buffer.concat([t,b])));return Buffer.concat([len,t,b,crc]);}
function capture(name){const b=Buffer.alloc(240*769);for(let y=0;y<240;y++)for(let x=0;x<256;x++){const v=picture[y*256+x],i=y*769+x*3+1;b[i]=v&255;b[i+1]=v>>8&255;b[i+2]=v>>16&255;}const h=Buffer.alloc(13);h.writeUInt32BE(256);h.writeUInt32BE(240,4);h[8]=8;h[9]=2;writeFileSync(resolve(out,name+'.png'),Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),chunk('IHDR',h),chunk('IDAT',deflateSync(b)),chunk('IEND',Buffer.alloc(0))]));}
const proof=createTypewriterProof({nes,chr:bytes('presentation/'+assets.raw_chr_file),initial:bytes('presentation/'+assets.initial_raw_nt_file),palette:bytes('presentation/'+assets.raw_palette_file),visor:assets.animation,typing:assets.typing,capture});
nes.ui.writeFrame=pixels=>{picture=Uint32Array.from(pixels);if(phase==='reveal'&&get('reveal_ready')===1&&mask===10){revealFrames++;if(revealFrames>2)proof.observe({pixels:picture,index:get('reveal_frame'),textIndex:get('reveal_text_index'),done:get('reveal_text_done'),frame});}};
function run(n,buttons=[]){for(let i=0;i<n;i++){for(const[b,id]of Object.entries({a:0,b:1,start:3}))nes[buttons.includes(b)?'buttonDown':'buttonUp'](1,id);nes.frame();frame++;}}
function until(fn,buttons=[],limit=1200){for(let i=0;i<limit;i++){if(fn())return;run(1,buttons);}throw Error(`Timeout ${phase} ${frame}`);}
function exact(a,b,why){for(let i=0;i<b.length;i++)assert.equal(vram(a+i),b[i],why);}
until(()=>phase==='completion'&&get('completion_ready')===1);
assert(injected);assert.equal(get('completion_ram'),1);assert.equal(get('completion_guards'),2);assert.equal(get('completion_health'),3);
run(3);run(3,['start']);until(()=>phase==='ending'&&get('ending_ready')===1,['start'],1800);run(30,['start']);assert.equal(phase,'ending');exact(0x2000,bytes('presentation/ending-nametable.bin'),'Complete unchanged terminal credits');
run(3);run(3,['start']);until(()=>phase==='reveal'&&get('reveal_ready')===1,['start']);run(8,['start']);run(3);assert.equal(get('reveal_text_done'),0);
until(()=>get('reveal_text_index')===17,['start']);assert.equal(clockNmis,71);
run(20,['start']);run(3);run(3,['start']);
assert.equal(phase,'reveal','Fresh Start between messages is ignored');assert.equal(get('reveal_text_index'),17);assert.equal(get('reveal_text_done'),0);assert.equal(promptWrites.length,0);capture('reveal-between-messages');
until(()=>get('reveal_text_index')===assets.typing.events.length,['start']);
assert.equal(clockNmis,255);assert.equal(get('reveal_text_done'),0);assert.equal(promptWrites.length,0);capture('reveal-message-hold');
run(20,['start']);assert.equal(phase,'reveal');assert.equal(get('reveal_text_done'),0);
run(3);run(3,['start']);assert.equal(phase,'reveal','Fresh Start during the post-message pause is ignored');assert.equal(get('reveal_text_done'),0);assert.equal(promptWrites.length,0);
until(()=>clockNmis===assets.typing.prompt_ready_refresh-1);assert.equal(promptWrites.length,0);
run(1,['start']);assert.equal(clockNmis,285);assert.equal(phase,'reveal','Fresh Start on prompt publication cannot skip its first displayed frame');assert.equal(get('reveal_text_done'),1);
run(20,['start']);assert.equal(phase,'reveal','Held Start after prompt publication cannot skip portrait');assert.equal(nes.cpu.mem[0x7fff],3);capture('reveal-typewriter-actual');const animation=proof.finish();assert.equal(textWrites.length,41);assert.equal(promptWrites.length,11);
assert.equal(promptWrites[0].clock-textWrites.at(-1).clock,30,'Complete message stays visible for half a second before prompt');
run(3);run(3,['start']);until(()=>phase==='briefing'&&replay('briefing_ready')===1,['start']);run(30,['start']);assert.equal(phase,'briefing','Held Start cannot deploy replay');assert.equal(nes.cpu.mem[0x7fff],0);
exact(0x2000,bytes('mission01/assets/briefing-nametable.bin'),'Replay briefing');exact(0,bytes('mission01/assets/boot-chr.bin'),'Restored font');exact(0x3f00,JSON.parse(bytes('mission01/assets/briefing-manifest.json')).palette,'Restored briefing palette');
run(3);run(3,['start','b']);until(()=>bank===0&&replay('init_done')===1&&replay('display_valid')===1,['b']);run(40,['b']);assert.equal(replay('shot_count'),0,'Held fire requires release after deploy');run(3);
assert.equal(replay('player_hp'),3);assert.equal(replay('module_count'),0);assert.equal(replay('kill_count'),0);assert.equal(replay('railgun_charge'),3);exact(0x3f00,bytes('mission01/assets/palette.bin'),'Restored gameplay palette');exact(0,bytes('mission01/assets/chr.bin').subarray(0,1024),'Restored fixed gameplay CHR');capture('reveal-typewriter-replay');
const report={passed:true,romSHA256:sha(rom),frames:frame,animation,textWrites,promptWrites,textCompletionRefresh:textWrites.at(-1).clock,promptReadyRefresh:promptWrites[0].clock,phrasePauseRefreshes:textWrites[17].clock-textWrites[16].clock,postMessagePauseRefreshes:30,startDuringTypingIgnored:true,freshStartBetweenMessagesIgnored:true,freshStartDuringPauseIgnored:true,freshStartOnPromptPublicationIgnored:true,heldStartThroughCompletionCannotSkip:true,heldStartCannotDeployReplay:true,fontAndGameplayRestored:true,scope:'Unmodified release ROM. A one-time startup RAM fixture selects completed Mission IV results; all results, credits, portrait scan, held/fresh Start replay and deployment thereafter use real code/controller input. Every observed reveal frame matches the independent complete NES asset decode. This is not a full-campaign playthrough.'};
writeFileSync(resolve(out,'reveal-typewriter-jsnes.json'),JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify(report,null,2));
