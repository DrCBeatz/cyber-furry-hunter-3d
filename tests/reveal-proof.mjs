/** Independent PPU/decoded-frame proof for the integrated ending portrait. */
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
const hash=a=>createHash('sha256').update(Buffer.from(a.buffer??a)).digest('hex');
export function createRevealProof({nes,chr,nametable,palette,visor,capture}) {
 const seen=new Set(),images=new Set(),changes=[];
 let count=0;
 const inside=(x,y)=>x>=visor.scan_bounds[0]&&x<visor.scan_bounds[2]&&y>=visor.scan_bounds[1]&&y<visor.scan_bounds[3];
 const states=visor.frames.map((tiles,index)=>{
  const nt=Buffer.from(nametable),pixels=new Uint32Array(61440);let green=[];
  visor.update_offsets.forEach((offset,j)=>nt[offset]=tiles[j]);
  for(let y=0;y<240;y++)for(let x=0;x<256;x++){
   const tx=x>>3,ty=y>>3,tile=nt[ty*32+tx],o=tile*16+(y&7),bit=7-(x&7);
   const c=((chr[o]>>bit)&1)|(((chr[o+8]>>bit)&1)<<1);
   const a=nt[960+(ty>>2)*8+(tx>>2)],shift=((ty&2)<<1)+(tx&2);
   const color=palette[c?((a>>shift)&3)*4+c:0];
   pixels[y*256+x]=nes.ppu.palTable.curTable[color];
   if(color===visor.nes_green&&inside(x,y))green.push(x);
  }
  assert(green.length>0);assert(Math.min(...green)>=visor.lens_bounds[0]+visor.margin_pixels);
  assert(Math.max(...green)<visor.lens_bounds[2]-visor.margin_pixels);
  return {nt,pixels,hash:hash(pixels),center:green.reduce((a,b)=>a+b,0)/green.length,count:green.length,index};
 });
 for(const state of states){
  assert.equal(state.count,states[0].count);
  assert.equal(state.center-states[0].center,visor.positions[state.index]-visor.positions[0]);
  for(let i=0;i<61440;i++)if(!inside(i%256,i>>8))assert.equal(state.pixels[i],states[0].pixels[i],'Reveal animation leaves all other pixels unchanged');
 }
 const vram=a=>nes.ppu.mirroredLoad(a);
 return {
  observe({pixels,index,frame}) {
   assert(index<states.length);seen.add(index);count++;
   for(let i=0;i<chr.length;i++)assert.equal(vram(i),chr[i],'Reveal CHR loaded exactly');
   for(let i=0;i<palette.length;i++)assert.equal(vram(0x3f00+i),palette[i],'Reveal palette loaded exactly');
   for(let i=0;i<1024;i++)assert.equal(vram(0x2000+i),states[index].nt[i],'Reveal nametable and attributes');
   const fingerprint=hash(pixels),state=states.find(s=>s.hash===fingerprint);
   assert(state,'Actual reveal pixels match one complete intended frame, including caption and 6502');
   if(!images.has(fingerprint)){images.add(fingerprint);capture('reveal-position-'+visor.positions[state.index]);}
   if(!changes.length||changes.at(-1).center!==state.center)changes.push({frame,center:state.center});
  },
  finish(){
   assert.equal(seen.size,visor.frame_count);assert(changes.length>visor.frame_count);
   const deltas=changes.slice(1).map((v,i)=>v.center-changes[i].center);
   assert(deltas.some(x=>x>0)&&deltas.some(x=>x<0));
   assert(deltas.every(x=>Math.abs(x)===visor.step_pixels));
   for(let i=2;i<changes.length;i++)assert.equal(changes[i].frame-changes[i-1].frame,visor.ticks_per_frame,'Reveal moves at the authored cadence');
   return {frames:count,states:seen.size,positions:images.size,ticksPerStep:visor.ticks_per_frame,stepPixels:visor.step_pixels,minimumMargin:visor.margin_pixels,exactPixelsPerFrame:61440,changes};
  }
 };
}
