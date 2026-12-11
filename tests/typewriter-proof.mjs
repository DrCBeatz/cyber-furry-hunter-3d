/** Complete framebuffer/prefix proof independent of the presentation renderer. */
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
const hash=b=>createHash('sha256').update(Buffer.from(b.buffer??b)).digest('hex');
export function createTypewriterProof({nes,chr,initial,palette,visor,typing,capture}){
 const cache=new Map(),seen=new Set(),prefixes=new Set(),changes=[];let count=0,lastPrefix=0,completed=false;
 function state(index,done,v){
  const key=`${index}/${done}/${v}`;if(cache.has(key))return cache.get(key);
  const nt=Buffer.from(initial);for(let i=0;i<index;i++){const e=typing.events[i];nt[e.nt_offset]=e.tile;}
  if(done)for(const e of typing.prompt_events)nt[e.nt_offset]=e.tile;
  visor.update_offsets.forEach((o,j)=>nt[o]=visor.frames[v][j]);
  const p=new Uint32Array(61440);
  for(let y=0;y<240;y++)for(let x=0;x<256;x++){
   const tx=x>>3,ty=y>>3,tile=nt[ty*32+tx],a=tile*16+(y&7),bit=7-(x&7);
   const c=((chr[a]>>bit)&1)|(((chr[a+8]>>bit)&1)<<1),attr=nt[960+(ty>>2)*8+(tx>>2)],shift=((ty&2)<<1)+(tx&2);
   p[y*256+x]=nes.ppu.palTable.curTable[palette[c?((attr>>shift)&3)*4+c:0]];
  }
  const result={nt,hash:hash(p),index,done,v,center:visor.positions[v]};cache.set(key,result);return result;
 }
 const vram=a=>nes.ppu.mirroredLoad(a);
 return{
  observe({pixels,index,textIndex,done,frame}){
   assert(textIndex<=typing.events.length);assert.equal(done?1:0,done);assert(!done||textIndex===typing.events.length);
   seen.add(index);prefixes.add(textIndex);count++;
   const expected=state(textIndex,done,index);
   for(let i=0;i<8192;i++)assert.equal(vram(i),chr[i],'CHR unchanged during typing');
   for(let i=0;i<32;i++)assert.equal(vram(0x3f00+i),palette[i],'Palette unchanged during typing');
   for(let i=0;i<1024;i++)assert.equal(vram(0x2000+i),expected.nt[i],'Nametable is exactly the current message prefix/prompt/visor');
   const h=hash(pixels);let found=null;
   for(const n of[textIndex,Math.max(0,textIndex-1)])for(const d of done?[1,0]:[0])for(let v=0;v<visor.frame_count;v++){
    const s=state(n,d,v);if(s.hash===h&&(!found||n>found.index))found=s;
   }
   assert(found,'Actual full framebuffer is an exact authored message prefix, with no outside-art changes');
   assert(found.index>=lastPrefix,'Visible message never loses earlier letters');lastPrefix=found.index;
   if(found.done&&!completed){completed=true;capture('reveal-typewriter-complete');}
   if([1,9,17,27,38].includes(found.index)&&!cache.has('capture/'+found.index)){capture('reveal-typewriter-prefix-'+found.index);cache.set('capture/'+found.index,true);}
   if(!changes.length||changes.at(-1).center!==found.center)changes.push({frame,center:found.center});
  },
  finish(){
   assert.equal(prefixes.size,typing.events.length+1,'Every prefix including spaces observed');assert(completed);assert.equal(seen.size,visor.frame_count);
   const deltas=changes.slice(1).map((c,i)=>c.center-changes[i].center);assert(deltas.some(d=>d<0)&&deltas.some(d=>d>0));assert(deltas.every(d=>Math.abs(d)===visor.step_pixels));
   for(let i=2;i<changes.length;i++)assert.equal(changes[i].frame-changes[i-1].frame,visor.ticks_per_frame,'Typing does not interrupt12-refresh visor cadence');
   return{frames:count,states:seen.size,prefixes:prefixes.size,completed:true,exactPixelsPerFrame:61440,ticksPerVisorStep:visor.ticks_per_frame,stepPixels:visor.step_pixels,changes};
  }
 };
}
