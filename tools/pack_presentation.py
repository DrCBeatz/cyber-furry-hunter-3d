#!/usr/bin/env python3
"""Losslessly compress sparse font and existing screens in the presentation bank."""
from pathlib import Path
import sys

def pack(data):
    out = bytearray()
    i = 0
    while i < len(data):
        run = 1
        while run < 255 and i+run < len(data) and data[i+run] == data[i]:
            run += 1
        out.extend((run, data[i]))
        i += run
    out.append(0)
    return bytes(out)

if __name__ == '__main__':
    assets = Path(sys.argv[1]) / 'assets'
    for name in ('boot-chr', 'boot-nametable', 'shutdown-nametable', 'briefing-nametable'):
        source = (assets / (name+'.bin')).read_bytes()
        compressed = pack(source)
        (assets / (name+'.rle')).write_bytes(compressed)
        print(f'{name}: {len(source)} -> {len(compressed)} bytes')
