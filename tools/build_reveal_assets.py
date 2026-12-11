#!/usr/bin/env python3
"""Package the approved native Chungus portrait without regenerating its art.

The original CHR, nametable, palette and visor states live in reveal-source.
White victory text and the replay prompt use the native boot font, with one
matching original @ glyph. Original art and every visor state stay byte-exact.
"""
from pathlib import Path
import hashlib
import json
import struct
import zlib

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'presentation'
SOURCE = OUT / 'reveal-source'
ART_TILES = 206
PROMPT = ((24, 24, 'START'), (24, 26, 'REPLAY'))
MESSAGE = ((2, 3, 'YOU SAVED'), (2, 5, 'HUMANITY'),
           (20, 3, 'AND KICKED'), (20, 5, 'CYBER-FURRY'), (24, 7, '@$$'))
CUSTOM_GLYPHS = {
    '@': ('00111000', '01000100', '01011100', '01010100',
          '01011100', '01000000', '00111100', '00000000'),
}
TEXT_INITIAL_DELAY = 30
TEXT_CHARACTER_INTERVAL = 2
TEXT_LINE_INTERVAL = 11
TEXT_PHRASE_INTERVAL = 120
TEXT_PROMPT_DELAY = 30


def digest(data):
    return hashlib.sha256(data).hexdigest()


def pack(data):
    result = bytearray()
    offset = 0
    while offset < len(data):
        count = 1
        while count < 255 and offset + count < len(data) and data[offset + count] == data[offset]:
            count += 1
        result.extend((count, data[offset]))
        offset += count
    result.append(0)
    return bytes(result)


def unpack(data):
    result = bytearray()
    offset = 0
    while data[offset]:
        count, value = data[offset:offset + 2]
        result.extend([value] * count)
        offset += 2
    assert offset == len(data) - 1
    return bytes(result)


def decode(chr_data, nametable, palette):
    """Decode real NES two-bit tiles and16px attribute quadrants to colors."""
    pixels = bytearray(256 * 240)
    for y in range(240):
        for x in range(256):
            tile = nametable[(y // 8) * 32 + x // 8]
            position = tile * 16 + (y & 7)
            bit = 7 - (x & 7)
            color = ((chr_data[position] >> bit) & 1) | (((chr_data[position + 8] >> bit) & 1) << 1)
            attr = nametable[960 + (y // 32) * 8 + x // 32]
            selection = (attr >> (((y // 16) & 1) * 4 + ((x // 16) & 1) * 2)) & 3
            pixels[y * 256 + x] = palette[selection * 4 + color] if color else palette[0]
    return pixels


def select_palette(nametable, x, y, selection):
    index = 960 + (y // 32) * 8 + x // 32
    shift = ((y // 16) & 1) * 4 + ((x // 16) & 1) * 2
    nametable[index] = (nametable[index] & ~(3 << shift)) | selection << shift


def save_png(path, pixels, colors, scale=1):
    """Dependency-free, nearest-neighbor preview of decoded NES pixels."""
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    rows = bytearray()
    for y in range(240):
        row = b'\0' + b''.join(bytes(colors[pixels[y * 256 + x]]) * scale for x in range(256))
        rows.extend(row * scale)
    data = b'\x89PNG\r\n\x1a\n'
    data += chunk(b'IHDR', struct.pack('>IIBBBBB', 256 * scale, 240 * scale, 8, 2, 0, 0, 0))
    data += chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b'')
    path.write_bytes(data)


def save_gif(path, frames, colors, ticks):
    """Exact five-color GIF; short literal LZW groups keep encoding simple."""
    color_ids = list(colors)
    indices = {color: index for index, color in enumerate(color_ids)}
    palette = b''.join(bytes(colors[color]) for color in color_ids).ljust(24, b'\0')
    data = bytearray(b'GIF89a' + struct.pack('<HHBBB', 256, 240, 0xf2, 0, 0) + palette)
    data.extend(b'\x21\xff\x0bNETSCAPE2.0\x03\x01\0\0\0')
    for pixels in frames:
        delay = round(ticks * 100 / 60)
        data.extend(b'\x21\xf9\x04' + struct.pack('<BHB', 4, delay, 0) + b'\0')
        data.extend(b'\x2c' + struct.pack('<HHHHB', 0, 0, 256, 240, 0) + b'\x03')
        # Min-code size3 gives clear8/end9. Clearing after four literals
        # keeps the dictionary below16, so every code is exactly four bits.
        codes = []
        for start in range(0, len(pixels), 4):
            codes.append(8)
            codes.extend(indices[color] for color in pixels[start:start + 4])
        codes.append(9)
        if len(codes) & 1:
            codes.append(0)
        packed = bytes(codes[index] | (codes[index + 1] << 4) for index in range(0, len(codes), 2))
        for start in range(0, len(packed), 255):
            block = packed[start:start + 255]
            data.append(len(block))
            data.extend(block)
        data.append(0)
    data.append(0x3b)
    path.write_bytes(data)


def generate():
    provenance = json.loads((SOURCE / 'provenance.json').read_text())
    sources = {name: (SOURCE / name).read_bytes() for name in provenance['files']}
    for name, data in sources.items():
        assert digest(data) == provenance['files'][name]['sha256'], f'Approved source changed: {name}'
    original_chr = sources['chr.bin']
    original_nt = sources['nametable.bin']
    original_palette = sources['palette.bin']
    visor = json.loads(sources['visor.json'])
    original_info = json.loads(sources['assets.json'])
    assert len(original_chr) == 8192 and len(original_nt) == 1024 and len(original_palette) == 16
    assert original_info['tiles_used'] == ART_TILES
    assert original_chr[ART_TILES * 16:] == bytes(8192 - ART_TILES * 16)
    assert all(original_palette[n] == 0x0f for n in (0, 4, 8, 12))
    assert original_palette[3] == 0x30
    assert len(visor['frames']) == visor['frame_count']
    assert all(len(frame) == len(visor['update_offsets']) for frame in visor['frames'])

    font_path = ROOT / 'mission01/assets/boot-chr.bin'
    font_manifest_path = ROOT / 'mission01/assets/boot-manifest.json'
    font_chr = font_path.read_bytes()
    font_manifest = json.loads(font_manifest_path.read_text())
    # Keep the accepted replay prompt's tile IDs stable, then append only the
    # additional message glyphs. Spaces reuse the original transparent tile0.
    prompt_glyphs = sorted(set(''.join(text for _, _, text in PROMPT)))
    message_glyphs = set(''.join(text for _, _, text in MESSAGE)) - {' '}
    glyphs = prompt_glyphs + sorted(message_glyphs - set(prompt_glyphs))
    font_map = {letter: ART_TILES + index for index, letter in enumerate(glyphs)}
    font_map[' '] = 0
    assert ART_TILES + len(glyphs) <= 256
    chr_data = bytearray(original_chr)
    assert original_chr[:16] == bytes(16), 'The original tile0 must remain blank'
    for letter, tile_id in font_map.items():
        if letter == ' ':
            continue
        if letter in CUSTOM_GLYPHS:
            shape = bytes(int(row, 2) for row in CUSTOM_GLYPHS[letter])
        else:
            source_id = font_manifest['font'][letter]
            source = font_chr[source_id * 16:(source_id + 1) * 16]
            assert source[8:] == bytes(8), 'Boot font is expected to use one opaque color'
            shape = source[:8]
        # Palette0 slot3 is approved white. Preserve every font pixel exactly.
        chr_data[tile_id * 16:(tile_id + 1) * 16] = shape * 2
    nametable = bytearray(original_nt)
    def write_text(runs):
        region = set()
        for column, row, text in runs:
            assert 1 <= column and column + len(text) <= 31 and 1 <= row <= 28
            for offset, letter in enumerate(text):
                nametable[row * 32 + column + offset] = font_map[letter]
                x, y = (column + offset) * 8, row * 8
                select_palette(nametable, x, y, 0)
                region.update(py * 256 + px for py in range(y, y + 8) for px in range(x, x + 8))
        return region
    prompt_region = write_text(PROMPT)
    message_region = write_text(MESSAGE)
    assert prompt_region.isdisjoint(message_region)
    text_region = prompt_region | message_region
    palette = original_palette + bytes([0x0f] * 16)
    assert chr_data[:ART_TILES * 16] == original_chr[:ART_TILES * 16]

    # Keep the approved final layout as the reference, but load a portrait
    # with blank text cells. Attributes already have their final values, so
    # every live update is a bounded nametable tile write.
    initial_nt = bytearray(nametable)
    for column, row, text in MESSAGE + PROMPT:
        for offset in range(len(text)):
            initial_nt[row * 32 + column + offset] = 0
    text_events = []
    refresh = TEXT_INITIAL_DELAY
    for line, (column, row, text) in enumerate(MESSAGE):
        for offset, letter in enumerate(text):
            if offset + 1 < len(text):
                wait = TEXT_CHARACTER_INTERVAL
            elif line + 1 == len(MESSAGE):
                wait = TEXT_PROMPT_DELAY
            elif line == 1:
                wait = TEXT_PHRASE_INTERVAL
            else:
                wait = TEXT_LINE_INTERVAL
            text_events.append(dict(index=len(text_events), refresh=refresh,
                nt_offset=row * 32 + column + offset, tile=font_map[letter],
                character=letter, next_wait=wait))
            refresh += wait
    text_completion_refresh = text_events[-1]['refresh']
    prompt_ready_refresh = text_completion_refresh + TEXT_PROMPT_DELAY
    assert refresh == prompt_ready_refresh
    prompt_events = [dict(refresh=prompt_ready_refresh,
        nt_offset=row * 32 + column + offset, tile=font_map[letter], character=letter)
        for column, row, text in PROMPT for offset, letter in enumerate(text)]
    restored_nt = bytearray(initial_nt)
    for event in text_events + prompt_events:
        restored_nt[event['nt_offset']] = event['tile']
    assert restored_nt == nametable, 'Typing events must reconstruct the exact accepted final layout'
    assert 0 < len(text_events) < 256 and 0 < len(prompt_events) < 256
    assert max(event['next_wait'] for event in text_events) < 256

    rgb = {int(key): tuple(value) for key, value in provenance['preview_rgb_by_nes_color'].items()}
    previews = []
    changed_pixels = []
    prompt_changed_pixels = []
    message_changed_pixels = []
    for frame in visor['frames']:
        old_nt, new_nt, empty_nt = bytearray(original_nt), bytearray(nametable), bytearray(initial_nt)
        for offset, value in zip(visor['update_offsets'], frame):
            old_nt[offset] = new_nt[offset] = empty_nt[offset] = value
        old_pixels = decode(original_chr, old_nt, original_palette)
        new_pixels = decode(chr_data, new_nt, palette)
        assert decode(chr_data, empty_nt, palette) == old_pixels, 'Initial text blanking changed the approved portrait'
        changed = {index for index, (old, new) in enumerate(zip(old_pixels, new_pixels)) if old != new}
        # Decode the whole screen after all attribute edits. This protects art
        # outside the text tiles even when a16px attribute quadrant is shared.
        assert changed <= text_region, 'Text changed portrait or another background pixel'
        assert all(old_pixels[index] == 0x0f and new_pixels[index] == 0x30 for index in changed)
        assert all(old_pixels[index] == 0x0f for index in text_region), 'Text overlaps approved artwork'
        changed_pixels.append(len(changed))
        prompt_changed_pixels.append(len(changed & prompt_region))
        message_changed_pixels.append(len(changed & message_region))
        previews.append(new_pixels)
    assert len(set(changed_pixels)) == 1
    assert set(prompt_changed_pixels) == {163}, 'Accepted replay prompt pixels changed'

    binaries = {'reveal-chr.bin': bytes(chr_data), 'reveal-nt.bin': bytes(nametable),
                'reveal-initial-nt.bin': bytes(initial_nt), 'reveal-palette.bin': palette}
    for name, data in list(binaries.items()):
        (OUT / name).write_bytes(data)
        compressed = pack(data)
        assert unpack(compressed) == data
        packed_name = name.replace('.bin', '.rle')
        (OUT / packed_name).write_bytes(compressed)
        binaries[packed_name] = compressed
    offsets = visor['update_offsets']
    frames = visor['frames']
    include = [
        '; Generated from approved native assets in reveal-source; no portrait re-encoding.',
        f'REVEAL_FRAME_COUNT = {len(frames)}',
        f'REVEAL_UPDATE_COUNT = {len(offsets)}',
        f'REVEAL_TICKS_PER_FRAME = {visor["ticks_per_frame"]}',
        f'REVEAL_TEXT_COUNT = {len(text_events)}',
        f'REVEAL_TEXT_INITIAL_DELAY = {TEXT_INITIAL_DELAY}',
        f'REVEAL_PROMPT_COUNT = {len(prompt_events)}',
        'reveal_chr: .incbin "reveal-chr.rle"',
        'reveal_nt: .incbin "reveal-initial-nt.rle"',
        'reveal_palette: .incbin "reveal-palette.bin"',
        'reveal_addr_hi: .byte ' + ','.join(str((0x2000 + value) >> 8) for value in offsets),
        'reveal_addr_lo: .byte ' + ','.join(str((0x2000 + value) & 255) for value in offsets),
        'reveal_frame_lo: .byte ' + ','.join(f'<(reveal_frames+{index * len(offsets)})' for index in range(len(frames))),
        'reveal_frame_hi: .byte ' + ','.join(f'>(reveal_frames+{index * len(offsets)})' for index in range(len(frames))),
        'reveal_frames:',
    ]
    include.extend('.byte ' + ','.join(map(str, frame)) for frame in frames)
    def event_table(name, events, key):
        values = [event[key] for event in events]
        if key == 'nt_offset':
            include.append(name + '_hi: .byte ' + ','.join(str((0x2000 + value) >> 8) for value in values))
            include.append(name + '_lo: .byte ' + ','.join(str(value & 255) for value in values))
        else:
            include.append(name + ': .byte ' + ','.join(map(str, values)))
    event_table('reveal_text_addr', text_events, 'nt_offset')
    event_table('reveal_text_tiles', text_events, 'tile')
    event_table('reveal_text_waits', text_events, 'next_wait')
    event_table('reveal_prompt_addr', prompt_events, 'nt_offset')
    event_table('reveal_prompt_tiles', prompt_events, 'tile')
    (OUT / 'reveal-assets.inc').write_text('\n'.join(include) + '\n')
    save_png(OUT / 'reveal-preview.png', previews[0], rgb)
    save_png(OUT / 'reveal-preview-4x.png', previews[0], rgb, 4)
    save_gif(OUT / 'reveal-preview.gif', previews, rgb, visor['ticks_per_frame'])
    text_table_bytes = 4 * len(text_events) + 3 * len(prompt_events)
    include_bytes = len(binaries['reveal-chr.rle']) + len(binaries['reveal-initial-nt.rle']) + 32 + 2 * len(offsets) + 2 * len(frames) + sum(map(len, frames)) + text_table_bytes
    manifest = dict(
        source='presentation/reveal-source', source_note=provenance['source_note'],
        original_sources=provenance['files'], screen=[256, 240], art_tiles=ART_TILES,
        font_tiles=len(glyphs), tiles_used=ART_TILES + len(glyphs), tile_capacity=256,
        palette_count=4, sprite_palette='All16 entries $0F (black); screen uses background only.',
        files={name: dict(bytes=len(data), sha256=digest(data)) for name, data in binaries.items()},
        raw_chr_file='reveal-chr.bin', raw_nt_file='reveal-nt.bin', raw_palette_file='reveal-palette.bin',
        chr_file='reveal-chr.rle', nt_file='reveal-initial-nt.rle', palette_file='reveal-palette.bin',
        initial_raw_nt_file='reveal-initial-nt.bin', initial_nt_file='reveal-initial-nt.rle',
        final_raw_nt_file='reveal-nt.bin', final_nt_file='reveal-nt.rle',
        rle_format='count,value pairs; count1..255; final zero count', included_bytes=include_bytes,
        compressedAssetBytes=len(binaries['reveal-chr.rle']) + len(binaries['reveal-initial-nt.rle']),
        paletteBytes=32, animationTableBytes=2 * len(offsets) + 2 * len(frames) + sum(map(len, frames)),
        textTableBytes=text_table_bytes,
        typing=dict(initial_delay_refreshes=TEXT_INITIAL_DELAY,
            character_interval_refreshes=TEXT_CHARACTER_INTERVAL,
            line_interval_refreshes=TEXT_LINE_INTERVAL,
            phrase_interval_refreshes=TEXT_PHRASE_INTERVAL,
            post_message_pause_refreshes=TEXT_PROMPT_DELAY,
            spaces_consume_interval=True, events=text_events, prompt_events=prompt_events,
            text_completion_refresh=text_completion_refresh,
            prompt_ready_refresh=prompt_ready_refresh,
            completion_refresh=prompt_ready_refresh,
            completion_refresh_meaning='Compatibility alias for prompt_ready_refresh; the message itself finishes at text_completion_refresh',
            schedule_origin='First reveal clock NMI after display setup is refresh1',
            delay_semantics='Each wait is the exact interval to the next event; line and phrase waits replace the normal character interval',
            input='Start ignored during typing, the post-message pause, and the prompt publication refresh; a later fresh press is required',
            maximum_simultaneous_tile_writes=len(offsets) + 1 + len(prompt_events)),
        font=dict(source='mission01/assets/boot-chr.bin', source_sha256=digest(font_chr),
                  manifest='mission01/assets/boot-manifest.json', manifest_sha256=digest(font_manifest_path.read_bytes()),
                  tiles=font_map, foreground_palette=0, foreground_index=3, foreground_nes_color=0x30,
                  source_shape_preserved=True,
                  custom_glyphs={letter: dict(rows=list(rows), bytes=[int(row, 2) for row in rows],
                      source='Original5x7 glyph matching the native boot font; eighth row blank')
                      for letter, rows in CUSTOM_GLYPHS.items()}),
        prompt=[dict(column=column, row=row, text=text) for column, row, text in PROMPT],
        message=[dict(column=column, row=row, text=text) for column, row, text in MESSAGE],
        message_text=dict(left='YOU SAVED HUMANITY', right='AND KICKED CYBER-FURRY @$$'),
        prompt_changed_pixels_per_frame=prompt_changed_pixels,
        message_changed_pixels_per_frame=message_changed_pixels,
        text_changed_pixels_per_frame=changed_pixels, original_art_tiles_preserved=True,
        original_portrait_pixels_preserved_all_frames=True, animation=visor,
        preview_files=['reveal-preview.png', 'reveal-preview-4x.png', 'reveal-preview.gif'],
        preview_rgb_by_nes_color=provenance['preview_rgb_by_nes_color'],
    )
    (OUT / 'reveal-assets.json').write_text(json.dumps(manifest, indent=2) + '\n')
    return manifest


if __name__ == '__main__':
    result = generate()
    print(json.dumps({key: result[key] for key in ('tiles_used', 'included_bytes', 'prompt_changed_pixels_per_frame')}, indent=2))
