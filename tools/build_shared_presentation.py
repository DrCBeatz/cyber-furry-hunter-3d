#!/usr/bin/env python3
"""Link one losslessly deduplicated presentation service for all linked missions.

The output is exactly one 32 KiB MMC1 window. Its final160 bytes are reserved
for the campaign bridge/vectors, overlaid by the outer ROM packer. No gameplay
code or persistent state is allocated here.
"""
from pathlib import Path
import argparse
import hashlib
import json
import re
import shutil
import subprocess

ROOT=Path(__file__).resolve().parents[1]
PRESENTATION=ROOT/'presentation'
BUILD=ROOT/'build'
MISSIONS=('mission01','mission02','mission03','mission04')


def rle(data):
    result=bytearray()
    at=0
    while at<len(data):
        end=at+1
        while end<len(data) and data[end]==data[at] and end-at<255:
            end+=1
        result.extend((end-at,data[at]));at=end
    result.append(0)
    return bytes(result)


def unrle(encoded):
    """Strict service decoder counterpart: reject unterminated/trailing streams."""
    out=bytearray()
    at=0
    while at<len(encoded):
        count=encoded[at];at+=1
        if count==0:
            assert at==len(encoded),'RLE data follows the terminator'
            return bytes(out)
        assert at<len(encoded),'RLE count lacks a value'
        out.extend([encoded[at]]*count);at+=1
    raise AssertionError('RLE stream lacks its terminator')


def asset_source(mission, filename):
    folder=ROOT/mission/'assets'
    if filename.endswith('.rle'):
        source=folder/filename.replace('.rle','.bin')
        if source.exists():return source.read_bytes()
        match=re.fullmatch(r'(guide-page[0-3])-chr-([ab])\.rle',filename)
        assert match, f'No raw comparison source for {mission}/{filename}'
        art=(folder/(match[1]+'-chr.bin')).read_bytes()
        assert len(art)==2560
        return art[:1280] if match[2]=='a' else art[1280:]
    source=(folder/filename).read_bytes()
    if filename=='chr.bin':
        assert len(source)==8192
        return source[:4096]
    return source


def validate_shared_inputs(files):
    """Fail explicitly if a future mission needs independent metadata/art."""
    common=['palette.bin','boot-chr.rle','presentation-palette.bin',
            'boot-nametable.rle','boot-lines.bin','shutdown-nametable.rle']
    common.extend(f for f in files if f.startswith('guide-page'))
    for filename in common:
        first=(ROOT/MISSIONS[0]/'assets'/filename).read_bytes()
        for mission in MISSIONS[1:]:
            assert (ROOT/mission/'assets'/filename).read_bytes()==first, (
                f'{mission}/{filename} now differs; add mission selection before sharing it')
    metadata={}
    for basename in ('boot','shutdown','completion'):
        first=(ROOT/MISSIONS[0]/'assets'/f'{basename}.inc').read_text()
        stripped=re.sub(rf'^{basename}_event_data_(?:lo|hi):.*\n','',first,flags=re.M)
        for mission in MISSIONS[1:]:
            current=(ROOT/mission/'assets'/f'{basename}.inc').read_text()
            assert re.sub(rf'^{basename}_event_data_(?:lo|hi):.*\n','',current,flags=re.M)==stripped, (
                f'{mission}/{basename}.inc changes shared cadence or metadata')
        count=int(re.search(rf'^{basename.upper()}_EVENT_COUNT=(\d+)$',first,re.M)[1])
        starts=[int(v) for v in re.findall(rf'<\({basename}_lines\+(\d+)\)',first)]
        assert len(starts)==count
        offset=starts[0]
        assert starts==list(range(offset,offset+count*32,32)), 'Rows must be contiguous32-byte events'
        assert offset==(64 if basename=='completion' else 0)
        for mission in MISSIONS:
            current=(ROOT/mission/'assets'/f'{basename}.inc').read_text()
            assert [int(v) for v in re.findall(rf'<\({basename}_lines\+(\d+)\)',current)]==starts
            assert [int(v) for v in re.findall(rf'>\({basename}_lines\+(\d+)\)',current)]==starts
            assert len((ROOT/mission/'assets'/f'{basename}-lines.bin').read_bytes())==offset+count*32
        metadata[basename]=(count,offset)
    guide=(ROOT/MISSIONS[0]/'assets/guide.inc').read_bytes()
    for mission in MISSIONS[1:]:
        assert (ROOT/mission/'assets/guide.inc').read_bytes()==guide, f'{mission} has independent guide metadata'
    return metadata,len(common)


def labels(path):
    return {m[2]:int(m[1],16) for m in re.finditer(r'^al ([0-9A-Fa-f]+) \.([^\s]+)$',path.read_text(),re.M)}


def emit_table(name,exprs,op=''):
    return f'{name}: .byte '+','.join(op+str(x) for x in exprs)+'\n'


def ending_assets():
    """A factual campaign receipt in the established terminal presentation.

    No runtime counters are fabricated or accumulated here. Reaching the
    ending through the campaign requires all three component missions and
    successful Mission04 extraction; each objective already gates its result.
    The ending adds no gameplay art, font tiles, music or persistent RAM.
    """
    font_manifest=json.loads((ROOT/'mission01/assets/boot-manifest.json').read_text())
    fonts=font_manifest['colorFont']
    fixed=[dict(row=2,text='CHUNGUS-6502',color='red'),
           dict(row=3,text='FINAL SYSTEM REPORT',color='white')]
    lines=[dict(row=7,text='FSI CORE OFFLINE',color='red'),
           dict(row=9,text='RAM / GPU / CPU RECOVERED',color='white'),
           dict(row=11,text='EXTRACTION CONFIRMED',color='white'),
           dict(row=14,text='MISSION COMPLETE',color='red'),
           dict(row=18,text='CREATED BY',color='white'),
           dict(row=20,text='DR C BEATZ',color='red'),
           dict(row=23,text='THANK YOU FOR PLAYING',color='white'),
           dict(row=27,text='START TO REVEAL CHUNGUS',color='white')]
    nametable=bytearray(1024)
    fixed_data=bytearray()
    typed_data=bytearray()
    for line in fixed+lines:
        text=line['text']
        column=(32-len(text))//2
        assert 2<=column and column+len(text)<=30
        encoded=bytes(fonts[line['color']][ch] for ch in text)
        line.update(column=column,encoded=list(encoded),
                    address=0x2000+line['row']*32+column)
        nametable[line['row']*32+column:line['row']*32+column+len(encoded)]=encoded
        if line in fixed:
            row=bytearray(32)
            row[column:column+len(encoded)]=encoded
            fixed_data.extend(row)
        else:
            line['dataOffset']=64+len(typed_data)
            typed_data.extend(encoded)
    assert len(fixed_data)==64
    data=bytes(fixed_data+typed_data)
    frame=0
    for index,line in enumerate(lines):
        first=1 if index==0 else frame+11
        frame=first+2*(len(line['encoded'])-1)
        line.update(firstCharacterRefresh=first,lastCharacterRefresh=frame)
    manifest={
        'role':'Campaign-only terminal ending after successful Mission04 results',
        'font':fonts['white'],'colorFont':fonts,'fixed':fixed,'lines':lines,
        'characterEveryRefreshes':2,'interLineBlankRefreshes':10,
        'readyRefresh':frame,'maximumVisibleTransferBytes':1,
        'nmiDuringSequence':False,'musicIncluded':False,
        'palette':font_manifest['presentationPalette'],
        'requiresFreshStart':True,'heldStartDuringTypingCannotSkip':True,
        'nextScreen':'Animated Chungus-6502 portrait reveal',
        'replayDestination':'Fresh Start from the reveal returns to Mission01 briefing after clearing gameplay state',
        'stateBasis':'Normal campaign completion gates component recovery and successful extraction; no invented aggregate statistics',
        'credit':'Dr C Beatz','assetBytes':len(data),
        'expectedNametableSha256':hashlib.sha256(nametable).hexdigest()}
    (PRESENTATION/'ending-assets.bin').write_bytes(data)
    (PRESENTATION/'ending-nametable.bin').write_bytes(nametable)
    (PRESENTATION/'ending-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    tables='ENDING_CHARACTER_DELAY=1\nENDING_LINE_DELAY=10\n'
    tables+=f'ENDING_LINE_COUNT={len(lines)}\n'
    tables+='ending_fixed=ending_assets\nending_lines=ending_assets+64\n'
    exprs=[f"(ending_assets+{line['dataOffset']})" for line in lines]
    tables+=emit_table('ending_data_lo',exprs,'<')+emit_table('ending_data_hi',exprs,'>')
    tables+=emit_table('ending_address_lo',[line['address']&255 for line in lines])
    tables+=emit_table('ending_address_hi',[line['address']>>8 for line in lines])
    tables+=emit_table('ending_character_count',[len(line['encoded']) for line in lines])
    return data,tables,manifest


def build(runtime_addresses, bridge_addresses):
    BUILD.mkdir(exist_ok=True)
    address_data=json.loads(Path(runtime_addresses).read_text())
    bridge=json.loads(Path(bridge_addresses).read_text())
    resume=bridge['campaign_resume_runtime']
    if isinstance(resume,str):resume=int(resume,0)
    (PRESENTATION/'bridge-addresses.inc').write_text(f'; Generated fixed bridge entry.\ncampaign_resume_runtime=${resume:04x}\n')
    files=['palette.bin','nametable.bin','chr.bin','boot-chr.rle','presentation-palette.bin',
           'boot-nametable.rle','boot-lines.bin','shutdown-nametable.rle','shutdown-lines.bin',
           'briefing-nametable.rle','completion-lines.bin']
    for page in range(4):
        files.extend(f'guide-page{page}-{suffix}' for suffix in ('poses.bin','nametable.rle','chr-a.rle','chr-b.rle'))
    metadata,common_count=validate_shared_inputs(files)
    entries=[];by_content={};refs={};packed=bytearray();rle_checks=0
    for mission in MISSIONS:
        for filename in files:
            source=asset_source(mission,filename)
            encoded=(ROOT/mission/'assets'/filename).read_bytes()
            if filename in ('chr.bin','nametable.bin'):encoded=rle(source)
            if filename.endswith('.rle') or filename in ('chr.bin','nametable.bin'):
                assert unrle(encoded)==source, f'{mission}/{filename} does not decode byte-identically'
                assert unrle(rle(source))==source
                rle_checks+=1
            if filename.endswith('nametable.rle') or filename=='nametable.bin':assert len(source)==1024
            if filename in ('chr.bin','boot-chr.rle'):assert len(source)==4096
            if filename.endswith('palette.bin'):assert len(source)==32
            if filename.endswith('-poses.bin'):assert len(source)==16*64
            identity=encoded
            if identity not in by_content:
                entry=len(entries);by_content[identity]=entry
                entries.append({'id':entry,'offset':len(packed),'bytes':len(encoded),'sha256':hashlib.sha256(encoded).hexdigest()})
                packed.extend(encoded)
            refs[(mission,filename)]=by_content[identity]
    ending_data,ending_tables,ending_manifest=ending_assets()
    ending_offset=len(packed)
    ending_entry=len(entries)
    entries.append({'id':ending_entry,'offset':ending_offset,'bytes':len(ending_data),
                    'sha256':hashlib.sha256(ending_data).hexdigest(),
                    'role':'Campaign ending text'})
    refs[('campaign','ending-assets.bin')]=ending_entry
    packed.extend(ending_data)
    ram_programs=json.loads((BUILD/'runtime-spark-programs.json').read_text())
    assert len(ram_programs)==1 and ram_programs[0]['mission']==3
    ram_program=ram_programs[0]
    ram_data=(BUILD/ram_program['file']).read_bytes()
    assert len(ram_data)==ram_program['bytes']
    assert hashlib.sha256(ram_data).hexdigest()==ram_program['sha256']
    ram_offset=len(packed)
    entries.append({'id':len(entries),'offset':ram_offset,'bytes':len(ram_data),
                    'sha256':ram_program['sha256'],'role':'Mission III RAM-resident spark code'})
    packed.extend(ram_data)
    (PRESENTATION/'assets.bin').write_bytes(packed)
    def asset(mission,filename):return f"shared_assets+{entries[refs[(mission,filename)]]['offset']}"
    def table_for(name,filename):
        exprs=[f'({asset(m,filename)})' for m in MISSIONS]
        return emit_table(name+'_lo',exprs,'<')+emit_table(name+'_hi',exprs,'>')
    text='; Generated from the live mission assets. All byte-identical assets share storage.\n'
    for mission in MISSIONS:
        for alias,filename in [('initial_chr','chr.bin'),('initial_nametable','nametable.bin'),('briefing_nametable','briefing-nametable.rle'),('shutdown_lines','shutdown-lines.bin'),('completion_lines','completion-lines.bin')]:
            text+=f'.export {mission}_{alias}\n{mission}_{alias}={asset(mission,filename)}\n'
    for alias,filename in [('initial_palette','palette.bin'),('boot_chr','boot-chr.rle'),('presentation_palette','presentation-palette.bin'),('boot_nametable','boot-nametable.rle'),('boot_lines','boot-lines.bin'),('shutdown_nametable','shutdown-nametable.rle'),('shutdown_lines','shutdown-lines.bin'),('briefing_nametable','briefing-nametable.rle'),('completion_lines','completion-lines.bin')]:
        text+=f'{alias}={asset(MISSIONS[0],filename)}\n'
    for name,filename in [('runtime_chr','chr.bin'),('runtime_nt','nametable.bin'),('briefing_nt','briefing-nametable.rle'),('completion_lines','completion-lines.bin')]:text+=table_for(name,filename)
    for basename,(count,offset) in metadata.items():
        source=(ROOT/'mission01/assets'/f'{basename}.inc').read_text()
        if basename!='boot':
            source=re.sub(rf'^{basename}_event_data_(?:lo|hi):.*\n','',source,flags=re.M)
            exprs=[f'({asset(m,basename+"-lines.bin")}+{offset+i*32})' for m in MISSIONS for i in range(count)]
            source+=emit_table(basename+'_event_data_lo',exprs,'<')+emit_table(basename+'_event_data_hi',exprs,'>')
            source+=emit_table(basename+'_mission_offset',[i*count for i in range(len(MISSIONS))])
        text+=source
    guide=(ROOT/'mission01/assets/guide.inc').read_text()
    def replace_guide(match):
        return match[1]+'='+asset(MISSIONS[0],Path(match[2]).name)+'\n'
    guide=re.sub(r'^(\w+): \.incbin "([^"]+)"\n',replace_guide,guide,flags=re.M)
    text+=guide
    counters=['module_count','kill_count','player_hp','pickup_count']
    flat=[]
    for m in MISSIONS:
        values=address_data[m]
        flat.extend(values[k] if isinstance(values[k],int) else int(values[k],0) for k in counters)
    text+=emit_table('stat_address_lo',[v&255 for v in flat])+emit_table('stat_address_hi',[v>>8 for v in flat])
    text+=emit_table('stat_mission_offset',[i*4 for i in range(len(MISSIONS))])
    encounters=[address_data[m]['encounter_state'] for m in MISSIONS]
    text+=emit_table('encounter_address_lo',[v&255 for v in encounters])+emit_table('encounter_address_hi',[v>>8 for v in encounters])
    text+=f'ending_assets=shared_assets+{ending_offset}\n'+ending_tables
    text+=('.export mission03_spark_code\n'
           f'mission03_spark_code=shared_assets+{ram_offset}\n')
    (PRESENTATION/'ram-code-constants.inc').write_text(
        '; Generated before assembly: required by the deployment copy loop.\n'
        '.export MISSION03_SPARK_RUN,MISSION03_SPARK_SIZE\n'
        f"MISSION03_SPARK_RUN=${ram_program['runAddress']:04x}\n"
        f"MISSION03_SPARK_SIZE={ram_program['bytes']}\n")
    text+='shared_assets: .incbin "assets.bin"\n'
    (PRESENTATION/'generated-assets.inc').write_text(text)
    ca65=shutil.which('ca65')
    ld65=shutil.which('ld65')
    assert ca65 and ld65, 'Install cc65 and add ca65/ld65 to PATH'
    subprocess.run([ca65,'-g','-I',str(PRESENTATION),str(PRESENTATION/'service.s'),'-o',str(BUILD/'presentation.o')],check=True)
    subprocess.run([ld65,'-C',str(PRESENTATION/'service.cfg'),str(BUILD/'presentation.o'),'-o',str(BUILD/'presentation.bin'),'-Ln',str(BUILD/'presentation.lbl'),'-m',str(BUILD/'presentation.map'),'--dbgfile',str(BUILD/'presentation.dbg')],check=True)
    syms=labels(BUILD/'presentation.lbl')
    assert syms['shared_presentation_entry']==0x8000
    assert len((BUILD/'presentation.bin').read_bytes())==32768
    used=syms['presentation_end']-0x8000
    assert used<=0x7f60
    reveal_manifest=json.loads((PRESENTATION/'reveal-assets.json').read_text())
    reveal_asset_bytes=syms['reveal_assets_end']-syms['reveal_assets_start']
    assert reveal_asset_bytes>0
    asset_bytes=len(packed)+reveal_asset_bytes
    manifest={'role':'Four-mission campaign presentation, terminal ending and animated Chungus reveal; gameplay bank windows remain isolated',
      'entry':0x8000,'nmi':syms['presentation_nmi'],'usedBytes':used,'assetBytes':asset_bytes,
      'codeAndTablesBytes':used-asset_bytes,'freeBeforeBridgeBytes':0x7f60-used,
      'reservedBridgeBytes':160,'missionCount':len(MISSIONS),'assetReferences':len(refs),'uniqueAssets':len(entries),
      'validation':{'losslessRLEStreams':rle_checks,'sharedAssetsComparedAcrossAllMissions':common_count,
                    'sharedEventMetadataChecked':['boot','shutdown','completion','guide']},
      'chrAndNametableEncoding':'Lossless count/value RLE; count0 terminates',
      'ending':ending_manifest,'reveal':reveal_manifest,
      'ramCode':[dict(ram_program,sourceCpuAddress=syms['mission03_spark_code'],
                     sourceRomOffset=16+2*16384+syms['mission03_spark_code']-0x8000,
                     storage='Shared presentation bank pair; copied raw into cartridge RAM at deployment')],
      'revealTiming':{'clock':'Reveal-only NMI counter; foreground performs bounded vblank writes',
                      'presentationKind':4,'clockAddress':syms['reveal_clock'],
                      'seenClockAddress':syms['reveal_seen_clock'],
                      'otherPresentations':'Guide uses a separate counter under kind5; other presentation modes leave NMI disabled'},
      'guideTiming':{'clock':'Guide-only NMI counter; foreground performs64 bounded nametable writes per pose',
                     'presentationKind':5,'clockAddress':syms['guide_clock'],
                     'seenClockAddress':syms['guide_seen_clock'],
                     'posePeriodRefreshes':8,'loopRefreshes':128},
      'sharedMissionAssetBytes':ending_offset,'endingAssetBytes':len(ending_data),
      'revealAssetBytes':reveal_asset_bytes,'packedSharedAssetBytes':len(packed),
      'entries':entries,'references':[{'mission':m,'file':f,'entry':e} for (m,f),e in refs.items()],
      'sha256BeforeBridge':hashlib.sha256((BUILD/'presentation.bin').read_bytes()).hexdigest()}
    (BUILD/'presentation-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print(json.dumps({k:manifest[k] for k in ['usedBytes','assetBytes','codeAndTablesBytes','freeBeforeBridgeBytes','uniqueAssets']}))
    return manifest


if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--runtime-addresses',type=Path,default=BUILD/'runtime-addresses.json')
    parser.add_argument('--bridge-addresses',type=Path,default=BUILD/'bridge-addresses.json')
    args=parser.parse_args()
    build(args.runtime_addresses,args.bridge_addresses)
