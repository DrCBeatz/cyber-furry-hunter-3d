#!/usr/bin/env python3
"""Build four optional guide pages from the game's simple vector item shapes.

Only a menu asset generator: poses are pre-rendered at build time. Runtime
selects sixty-four tile IDs, with no world projection or gameplay allocation.
"""
from pathlib import Path
import json
import math
import struct
import sys
import zlib

ROOT = Path(__file__).resolve().parents[1]
POSE_COUNT = 16
POSE_TILES = 64
ICON_SIZE = 64
TILE_IDS = list(range(48, 128)) + list(range(176, 256))
ICON = dict(column=12, row=8, widthTiles=8, heightTiles=8)
PERIOD = 8


def rle(data):
    """Count/value pairs, zero count terminates; every nonzero count is literal."""
    result = bytearray()
    i = 0
    while i < len(data):
        value = data[i]
        count = 1
        while i + count < len(data) and data[i + count] == value and count < 255:
            count += 1
        result += bytes((count, value))
        i += count
    result.append(0)
    return result


def segment(a, b):
    return (a, b)


def flat_segments(points, edges):
    return [segment((*points[a], 0), (*points[b], 0)) for a, b in edges]


# Same symbolic vocabulary as the in-world art: three-axis repair cross,
# three-stroke lightning bolt, clipped-corner access card and short RAM board.
REPAIR = [segment((0,-11,0),(0,11,0)),
          segment((-9,0,0),(9,0,0)), segment((0,0,-9),(0,0,9))]
OVERDRIVE = flat_segments([(6,12),(-6,0),(6,0),(-6,-12)], [(0,1),(1,2),(2,3)])
CARD = flat_segments([(-8,-11),(8,-11),(8,5),(2,11),(-8,11)],
                     [(0,1),(1,2),(2,3),(3,4),(4,0)])
RAM = flat_segments([(-13,-5),(13,-5),(13,5),(-13,5),
                     (-6,-1),(-6,3),(6,3),(6,-1),(-6,-5),(-6,-3),(6,-5),(6,-3)],
                    [(0,1),(1,2),(2,3),(3,0),(4,5),(5,6),(6,7),(7,4),(8,9),(10,11)])
PAGES = [
    dict(name='Repair', title='REPAIR',
         captions=['RESTORES 1 INTEGRITY', 'STAYS IF ALREADY AT FULL', 'WALK INTO IT TO COLLECT'], segments=REPAIR,
         source='Three perpendicular cross lines from scene healthItem'),
    dict(name='Overdrive', title='OVERDRIVE',
         captions=['FASTER RAILGUN RECHARGE', 'BOOST LASTS 15 SECONDS', 'WALK INTO IT TO ACTIVATE'], segments=OVERDRIVE,
         source='Three-stroke lightning bolt from Mission02 overdrive'),
    dict(name='Access card', title='ACCESS CARD',
         captions=['UNLOCKS SECURED DOORS', 'KEEP IT FOR THIS MISSION', 'DOORS OPEN ON APPROACH'], segments=CARD,
         source='Clipped-corner upright card from Mission03 keycard'),
    dict(name='Recovered components', title='RECOVERED COMPONENTS',
         captions=['RECOVER THE MISSION PART', 'RAM / GPU / CPU', 'REQUIRED TO SHUT DOWN NODE'], segments=RAM,
         source='RAM board outline, one chip and two contacts from Mission01'),
]


def line(pixels, x0, y0, x1, y1):
    dx, sx = abs(x1-x0), 1 if x0 < x1 else -1
    dy, sy = -abs(y1-y0), 1 if y0 < y1 else -1
    error = dx + dy
    while True:
        assert 0 <= x0 < ICON_SIZE and 0 <= y0 < ICON_SIZE, (x0,y0)
        pixels[y0*ICON_SIZE+x0] = 1
        if x0 == x1 and y0 == y1:
            return
        e = 2*error
        if e >= dy:
            error += dy
            x0 += sx
        if e <= dx:
            error += dx
            y0 += sy


def pose(segments, phase, repair=False):
    theta = phase * 2*math.pi/POSE_COUNT
    # A constant-speed turn about the vertical axis. Half a step keeps the
    # planar bolt/card/board from landing on an exactly edge-on frame.
    yaw = theta + math.pi/POSE_COUNT
    pitch = math.radians(18)
    cy, sy, cp, sp = math.cos(yaw), math.sin(yaw), math.cos(pitch), math.sin(pitch)
    def project(point):
        x,y,z = point
        x,z = x*cy + z*sy, -x*sy + z*cy
        y,z = y*cp - z*sp, y*sp + z*cp
        scale = 90/(90+z) * ICON_SIZE/32
        center = (ICON_SIZE-1)/2
        return round(center+x*scale), round(center-y*scale)
    pixels = bytearray(ICON_SIZE*ICON_SIZE)
    for a,b in segments:
        line(pixels,*project(a),*project(b))
    tiles = bytearray()
    for ty in range(ICON_SIZE//8):
        for tx in range(ICON_SIZE//8):
            for y in range(8):
                tiles.append(sum(pixels[(ty*8+y)*ICON_SIZE+tx*8+x] << (7-x) for x in range(8)))
            tiles.extend(bytes(8))
    return pixels, tiles


def png(path, width, height, rgb):
    def chunk(kind, content):
        return struct.pack('>I',len(content))+kind+content+struct.pack('>I',zlib.crc32(kind+content)&0xffffffff)
    scanlines = b''.join(b'\0'+bytes(rgb[y*width*3:(y+1)*width*3]) for y in range(height))
    path.write_bytes(b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',width,height,8,2,0,0,0))+
                     chunk(b'IDAT',zlib.compress(scanlines))+chunk(b'IEND',b''))


def build(folder):
    assets = folder/'assets'
    font_manifest = json.loads((assets/'boot-manifest.json').read_text())
    font = font_manifest['font']
    red = font_manifest['colorFont']['red']
    boot_chr = (assets/'boot-chr.bin').read_bytes()
    assert not set(TILE_IDS)&set(font.values()) and not set(TILE_IDS)&set(red.values())
    assert len(TILE_IDS)==160
    pages = []
    include = '; Generated System Guide pages and pre-rendered item poses.\n'
    include += f'GUIDE_PAGE_COUNT=4\nGUIDE_POSE_COUNT={POSE_COUNT}\nGUIDE_POSE_PERIOD={PERIOD}\n'
    include += f'GUIDE_POSE_PAGE_SHIFT={int(math.log2(POSE_COUNT))}\n'
    for label, suffix in [('guide_nt','nt'),('guide_chr_a','chr_a'),('guide_chr_b','chr_b')]:
        for part, prefix in [('lo','<'),('hi','>')]:
            include += label+'_'+part+': .byte '+','.join(f'{prefix}guide_page{i}_{suffix}' for i in range(4))+'\n'
    for part,prefix in [('lo','<'),('hi','>')]:
        include += 'guide_pose_'+part+':\n'
        for page in range(4):
            include += '    .byte '+','.join(f'{prefix}(guide_page{page}_poses+{pose*POSE_TILES})' for pose in range(POSE_COUNT))+'\n'
    preview_rgb = bytearray(256*240*3*4)
    # Vertical contact sheet of complete screens, native256x240 each.
    for index, page in enumerate(PAGES):
        name = f'guide-page{index}'
        unique = {}
        maps = bytearray()
        poses = []
        blank = bytes(16)
        for phase in range(POSE_COUNT):
            pixels, tiles = pose(page['segments'],phase,index==0)
            for offset in range(0,len(tiles),16):
                tile = bytes(tiles[offset:offset+16])
                if tile == blank:
                    maps.append(0)
                else:
                    if tile not in unique:
                        assert len(unique)<len(TILE_IDS), (page['name'],'Item tile budget')
                        unique[tile] = TILE_IDS[len(unique)]
                    maps.append(unique[tile])
            poses.append(pixels)
        art = bytearray(b''.join(unique))
        art.extend(bytes(len(TILE_IDS)*16-len(art)))
        assert len(art)==len(TILE_IDS)*16 and len(maps)==POSE_COUNT*POSE_TILES
        fields = [(2,'SYSTEM GUIDE','red'), (4,f'{index+1} / 4','white'),
                  (6,page['title'],'red'), (17,page['captions'][0],'white'),
                  (19,page['captions'][1],'white'),(21,page['captions'][2],'white'),
                  (24,'L/R  CHANGE PAGE','white'), (26,'B  BACK TO BRIEFING','white'),
                  (27,'START TO DEPLOY','white')]
        nt = bytearray(1024)
        for row,text,color in fields:
            assert len(text)<=28 and all(c in font for c in text),text
            column = (32-len(text))//2
            for i,c in enumerate(text):
                nt[row*32+column+i] = (red if color=='red' else font)[c]
        for row in range(8):
            nt[(ICON['row']+row)*32+ICON['column']:(ICON['row']+row)*32+ICON['column']+8] = maps[row*8:row*8+8]
        (assets/(name+'-poses.bin')).write_bytes(maps)
        include += f'guide_page{index}_poses: .incbin \"../assets/{name}-poses.bin\"\n'
        (assets/(name+'-chr.bin')).write_bytes(art)
        (assets/(name+'-nametable.bin')).write_bytes(nt)
        streams = dict(nt=(name+'-nametable.rle',rle(nt)),
                       chr_a=(name+'-chr-a.rle',rle(art[:1280])),
                       chr_b=(name+'-chr-b.rle',rle(art[1280:])))
        for suffix,(filename,data) in streams.items():
            (assets/filename).write_bytes(data)
            include += f'guide_page{index}_{suffix}: .incbin "../assets/{filename}"\n'
        pages.append(dict(index=index,name=page['name'],title=page['title'],captions=page['captions'],
                          fields=[dict(row=row,column=(32-len(text))//2,text=text,color=color) for row,text,color in fields],
                          nametableFile=name+'-nametable.bin',rawCHRFile=name+'-chr.bin',poseMapFile=name+'-poses.bin',uniqueNonblankTiles=len(unique),
                          nametableRLEFile=streams['nt'][0],chrARLEFile=streams['chr_a'][0],chrBRLEFile=streams['chr_b'][0],
                          rleBytes={k:len(v[1]) for k,v in streams.items()},
                          distinctPoses=len(set(bytes(p) for p in poses)),geometrySource=page['source'],
                          lineCount=len(page['segments']),segments=page['segments']))
        screen_chr = bytearray(boot_chr)
        for i,tile in enumerate(TILE_IDS):
            screen_chr[tile*16:tile*16+16] = art[i*16:i*16+16]
        palette = [(0,0,0),(240,240,240),(230,85,75),(240,240,240)]
        for y in range(240):
            for x in range(256):
                tile = nt[(y//8)*32+x//8]
                o = tile*16 + y%8
                c = ((screen_chr[o]>>(7-x%8))&1)|(((screen_chr[o+8]>>(7-x%8))&1)<<1)
                at = ((index*240+y)*256+x)*3
                preview_rgb[at:at+3] = bytes(palette[c])
    (assets/'guide.inc').write_text(include)
    manifest = dict(name='SYSTEM GUIDE',pageCount=4,poseCount=POSE_COUNT,poseTiles=POSE_TILES,
                    tileIds=TILE_IDS,icon=ICON,posePeriodRefreshes=PERIOD,
                    animation='Continuous 360-degree horizontal yaw; fixed 18-degree pitch',
                    yawDegrees=[(phase+0.5)*360/POSE_COUNT for phase in range(POSE_COUNT)],
                    pitchDegrees=18,loopRefreshes=POSE_COUNT*PERIOD,
                    decodedCHRBytesPerPage=len(TILE_IDS)*16,
                    chrSegments=[dict(ppuAddress=0x0300,bytes=1280),dict(ppuAddress=0x0b00,bytes=1280)],
                    rle='Pairs of count1..255,value; count0 terminates',
                    pages=pages,totalCompressedBytes=sum(sum(p['rleBytes'].values()) for p in pages),
                    pointerAndPoseTableBytes=24+4*POSE_COUNT*2+4*POSE_COUNT*POSE_TILES,
                    controls=dict(open='Select from briefing',page='Left / Right',back='B',deploy='Start'),
                    worldSimulation=False,runtime3DProjection=False)
    (assets/'guide-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    # The PNG is an offline proof of the exact NES font and generated CHR pixels.
    png(assets/'guide-pages-preview.png',256,960,preview_rgb)
    # Native poses enlarged by integer scale for inspection, four item rows.
    width,height,scale=POSE_COUNT*72*2,4*72*2,2
    rgb=bytearray(width*height*3)
    for row,page in enumerate(PAGES):
        for phase in range(POSE_COUNT):
            pixels,_=pose(page['segments'],phase,row==0)
            for y in range(ICON_SIZE):
                for x in range(ICON_SIZE):
                    if pixels[y*ICON_SIZE+x]:
                        for yy in range(scale):
                            for xx in range(scale):
                                at=(((row*72+y+4)*scale+yy)*width+(phase*72+x+4)*scale+xx)*3
                                rgb[at:at+3]=b'\xf0\xf0\xf0'
    png(assets/'guide-poses-preview.png',width,height,rgb)
    print(f'{folder.name}: System Guide assets {manifest["totalCompressedBytes"]} compressed bytes +{manifest["pointerAndPoseTableBytes"]} pose/table bytes; poses {[p["distinctPoses"] for p in pages]}')

if __name__=='__main__':
    if len(sys.argv)!=2:
        raise SystemExit('usage: build_guide.py MISSION_FOLDER')
    build(Path(sys.argv[1]).resolve())
