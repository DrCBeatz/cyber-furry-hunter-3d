#!/usr/bin/env python3
"""Decode guide CHR/nametables for an offline preview at nominal NTSC cadence."""
from pathlib import Path
import json
from build_reveal_assets import decode, save_gif, save_png

ROOT = Path(__file__).resolve().parents[1]
assets = ROOT/'mission01/assets'
guide = json.loads((assets/'guide-manifest.json').read_text())
page = guide['pages'][3]
art = (assets/page['rawCHRFile']).read_bytes()
chr_data = bytearray((assets/'boot-chr.bin').read_bytes())
for i, tile in enumerate(guide['tileIds']):
    chr_data[tile*16:tile*16+16] = art[i*16:i*16+16]
maps = (assets/page['poseMapFile']).read_bytes()
frames = []
for pose in range(guide['poseCount']):
    nt = bytearray((assets/page['nametableFile']).read_bytes())
    for row in range(8):
        target = (guide['icon']['row']+row)*32+guide['icon']['column']
        source = pose*64+row*8
        nt[target:target+8] = maps[source:source+8]
    frames.append(decode(chr_data, nt, bytes([0, 1, 2, 3])*8))
colors = {0:(0,0,0), 1:(240,240,240), 2:(230,85,75), 3:(240,240,240)}
save_gif(ROOT/'release/guide-rotation-preview.gif', frames, colors, guide['posePeriodRefreshes'])
save_png(ROOT/'verification/guide-rotation-preview.png', frames[0], colors, 2)
print('Generated native-tile RAM page preview; live emulator checks are separate.')
