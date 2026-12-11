#!/usr/bin/env python3
"""Build the complete four-mission campaign in a 256 KiB MMC1 cartridge."""
from pathlib import Path
import hashlib
import json
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
for executable in ('ca65', 'ld65'):
    if shutil.which(executable) is None:
        raise SystemExit(f'Missing {executable}: install the cc65 tools and add them to PATH.')

BUILD = ROOT / 'build'
RELEASE = ROOT / 'release'
BUILD.mkdir(exist_ok=True)
RELEASE.mkdir(exist_ok=True)
(ROOT / 'verification').mkdir(exist_ok=True)

MODULES = (
    'raster', 'main', 'scene', 'enemy_audio', 'railgun_audio', 'hybrid',
    'combat', 'actor', 'actor2', 'attack', 'attack2', 'pickup', 'encounter',
    'door', 'projectile', 'ranged', 'module', 'pause',
)
GENERATORS = (
    'build_scene.py', 'build_assets.py', 'build_boot.py', 'build_shutdown.py',
    'build_briefing.py', 'build_completion.py', 'build_reciprocal.py',
)
BRIDGE_SYMBOLS = (
    'campaign_reset', 'campaign_continue', 'campaign_select_runtime',
    'campaign_select_presentation', 'campaign_write_prg',
    'campaign_enter_presentation', 'campaign_resume_runtime',
)


def read_labels(path):
    return {match[2]: int(match[1], 16)
            for match in re.finditer(r'^al ([0-9A-Fa-f]+) \.([^\s]+)$',
                                     path.read_text(), re.M)}


def read_segments(path):
    return {match[1]: dict(start=int(match[2], 16), end=int(match[3], 16),
                          bytes=int(match[4], 16))
            for match in re.finditer(
                r'^(ZEROPAGE|INTERNAL|BSS|BANKDATA|BANKCODE|RODATA|BANKTAIL|'
                r'SQLOW|PAUSECODE|BOOTDATA|CODE|SPARKCODE|SPARKDATA|CAMPAIGN|HYBRIDTABLES|RASTERTABLES)\s+'
                r'([0-9A-F]{6})\s+([0-9A-F]{6})\s+([0-9A-F]{6})',
                path.read_text(), re.M)}


images = []
helpers = []
missions = []
bridges = []
runtime_labels = {}
ram_programs = []
for index in range(4):
    name = f'mission{index + 1:02}'
    folder = ROOT / name
    for generator in GENERATORS:
        subprocess.run([sys.executable, str(folder / 'tools' / generator)],
                       cwd=folder, check=True)
    subprocess.run([sys.executable, str(ROOT / 'tools/pack_presentation.py'), str(folder)], check=True)
    subprocess.run([sys.executable, str(ROOT / 'tools/build_guide.py'), str(folder)], check=True)
    modules = list(MODULES)
    if (folder / 'src/overdrive.s').exists():
        modules.append('overdrive')
    if (folder / 'src/side_door.s').exists():
        modules.append('side_door')
    if (folder / 'src/keycard.s').exists():
        modules.append('keycard')
    if (folder / 'src/access.s').exists():
        modules.append('access')
    if (folder / 'src/ram_art.s').exists():
        modules.insert(modules.index('pause'), 'ram_art')
    sources = [folder / 'src' / f'{module}.s' for module in modules]
    sources.append(ROOT / 'src/campaign.s')
    sources.append(ROOT / 'src/spark_window.s')
    objects = []
    for source in sources:
        target = BUILD / f'{name}-{source.stem}.o'
        subprocess.run([
            'ca65', '-g', '-D', 'WALKER_PURSUIT=1', '-D', f'MISSION_ID={index}',
            '-I', str(folder / 'src'), '-I', str(folder / 'assets'), '-o', str(target), str(source),
        ], cwd=folder, check=True)
        objects.append(str(target))
    intermediate = BUILD / f'{name}-linked.nes'
    labels_path = BUILD / f'{name}.lbl'
    map_path = BUILD / f'{name}.map'
    link_command = [
        'ld65', '-C', str(folder / 'src/demo.cfg'), '-o', str(intermediate),
        '-m', str(map_path), '-Ln', str(labels_path),
        '--dbgfile', str(BUILD / f'{name}.dbg'),
    ]
    if index in (0,1,3):
        # A first link locates the beginning of producer-only actor code. The
        # SPARK segment is stored in an otherwise unused intermediate bank;
        # its relocation cannot change any runtime segment's address.
        subprocess.run([*link_command, '-D', '__SPARK_START__=32768', *objects],
                       cwd=folder, check=True)
        overlay_start = read_labels(labels_path)['actor_reset']
        subprocess.run([*link_command, '-D', f'__SPARK_START__={overlay_start}', *objects],
                       cwd=folder, check=True)
    else:
        subprocess.run([*link_command, *objects], cwd=folder, check=True)
    image = intermediate.read_bytes()
    assert len(image) == 16 + 131072
    assert image[:4] == b'NES\x1a' and image[4] == 8 and image[5] == 0
    labels = read_labels(labels_path)
    runtime_labels[name] = labels
    (BUILD / f'{name}-runtime.lbl').write_text(labels_path.read_text())
    segments = read_segments(map_path)
    assert labels['campaign_mission'] == 0x7fff
    assert segments['BSS']['end'] < 0x7ff8, 'Presentation mailbox overlaps world RAM'
    upper_end = max(segments['CODE']['end'],
                    segments.get('SPARKDATA', {}).get('end', 0) if index == 2 else 0)
    assert upper_end < 0xff60
    assert segments['CAMPAIGN']['end'] < 0xfffa
    bridge = {symbol: labels[symbol] for symbol in BRIDGE_SYMBOLS}
    assert all(0xff60 <= address < 0xfffa for address in bridge.values())
    bridges.append(bridge)
    banks = [image[16 + bank * 0x4000:16 + (bank + 1) * 0x4000]
             for bank in range(8)]
    assert all(byte == 0xff for bank in banks[3:7] for byte in bank)
    if index in (0,1,3):
        overlay_end = max(segments.get(segment, {}).get('end', overlay_start-1)
                          for segment in ('SPARKCODE', 'SPARKDATA'))
        assert labels['actor_reset'] == overlay_start
        assert overlay_end < labels['projectile_nmi'], 'Spark overlay reaches NMI projectile code'
        overlay_size = overlay_end + 1 - overlay_start
        assert overlay_size > 0
        helper = bytearray(banks[0])
        helper[overlay_start-0x8000:overlay_end+1-0x8000] = banks[2][:overlay_size]
        assert helper[:overlay_start-0x8000] == banks[0][:overlay_start-0x8000]
        assert helper[overlay_end+1-0x8000:] == banks[0][overlay_end+1-0x8000:]
        helper_bank=14 if index==3 else 6+index*4
        helpers.append((helper_bank,bytes(helper), banks[7]))
        assert all(byte == 0xff for byte in banks[2][overlay_size:])
    else:
        ram_start = labels['__SPARKCODE_RUN__']
        ram_size = labels['__SPARKCODE_SIZE__']
        assert labels['__SPARKCODE_LOAD__'] == 0x8000
        assert ram_start == 0x7800 and 0 < ram_size <= 0x7ff8-ram_start
        assert segments['BSS']['end'] < ram_start
        ram_image = banks[2][:ram_size]
        assert all(byte == 0xff for byte in banks[2][ram_size:])
        (BUILD / 'mission03-spark-code.bin').write_bytes(ram_image)
        ram_programs.append(dict(mission=3,runAddress=ram_start,bytes=ram_size,
            sha256=hashlib.sha256(ram_image).hexdigest(),file='mission03-spark-code.bin',
            loadTiming='Every Mission III deployment, after state clear and before enabling rendering/NMI'))
    vectors = banks[7][-6:]
    assert int.from_bytes(vectors[2:4], 'little') == labels['campaign_reset']
    images.append((image[:16], banks[0], banks[1], banks[7]))
    scene = json.loads((folder / 'assets/scene.json').read_text())
    missions.append(dict(
        number=index + 1, source=name, runtimeLowerBank=index * 4,
        presentationLowerBank=2, memorySegments=segments,
        runtimeLowerFreeBytes=0xc000 - segments['PAUSECODE']['end'] - 1,
        discardedIntermediateDisplayAssetBytes=segments['BOOTDATA']['bytes'],
        runtimeUpperFreeBytes=0xff60 - upper_end - 1,
        sparkOverlay=(dict(bank=helper_bank,start=overlay_start,end=overlay_end,
            bytes=overlay_size,protectedFrom=labels['projectile_nmi']) if index in (0,1,3)
            else dict(bank='cartridge RAM',start=ram_start,bytes=ram_size)),
        cartridgeRAMFreeBytes=0x7ff8 - segments['BSS']['end'] - 1 - (ram_size if index==2 else 0),
        cartridgeRAMHeadroom=dict(
            ordinaryStateBytes=(ram_start if index==2 else 0x7ff8)-segments['BSS']['end']-1,
            afterExecutableCodeBytes=0x7ff8-ram_start-ram_size if index==2 else 0),
        zeroPageFreeBytes=256 - segments['ZEROPAGE']['bytes'],
        internalRAMFreeBytes=0x800 - segments['INTERNAL']['end'] - 1,
        geometry=dict(vertices=len(scene['vertices']), edges=len(scene['edges']),
                      sharedPoints=len(scene['points'])),
    ))

assert all(bridge == bridges[0] for bridge in bridges), 'Cross-mission bridge entry addresses must match'
assert all(image[0] == images[0][0] for image in images), 'Mission images must use the same NES header'
# Link the shared service against the actual mission state addresses and bridge.
(BUILD / 'runtime-addresses.json').write_text(json.dumps(runtime_labels, indent=2) + '\n')
(BUILD / 'bridge-addresses.json').write_text(json.dumps(bridges[0], indent=2) + '\n')
(BUILD / 'runtime-spark-programs.json').write_text(json.dumps(ram_programs, indent=2) + '\n')
subprocess.run([sys.executable, str(ROOT / 'tools/build_reveal_assets.py')], check=True)
subprocess.run([sys.executable, str(ROOT / 'tools/build_shared_presentation.py'),
    '--runtime-addresses', str(BUILD / 'runtime-addresses.json'),
    '--bridge-addresses', str(BUILD / 'bridge-addresses.json')], check=True)
presentation = bytearray((BUILD / 'presentation.bin').read_bytes())
assert len(presentation) == 0x8000
presentation_labels = read_labels(BUILD / 'presentation.lbl')
assert presentation_labels['presentation_entry'] == 0x8000
assert all(value == 0xff for value in presentation[0x7f60:])
presentation[0x7f60:0x7ffa] = images[0][3][0x3f60:0x3ffa]
presentation[0x7ffa:] = (presentation_labels['presentation_nmi'].to_bytes(2,'little') +
    bridges[0]['campaign_reset'].to_bytes(2,'little') +
    presentation_labels['presentation_nmi'].to_bytes(2,'little'))
# Reserve complete windows, but keep valid reset and harmless interrupt vectors.
reserved_lower = bytes([0xff]) * 0x4000
reserved_upper = bytearray(reserved_lower)
reserved_upper[0] = 0x40  # RTI for a stray pending NMI/IRQ.
reserved_upper[0x3f60:0x3ffa] = images[0][3][0x3f60:0x3ffa]
reserved_upper[-6:] = b'\x00\xc0' + bridges[0]['campaign_reset'].to_bytes(2,'little') + b'\x00\xc0'
banks = [reserved_lower, bytes(reserved_upper)] * 8
for index, (_, runtime, unused_presentation, upper) in enumerate(images):
    banks[index*4:index*4+2] = [runtime,upper]
banks[2:4] = [bytes(presentation[:0x4000]),bytes(presentation[0x4000:])]
for bank,helper,upper in helpers:
    banks[bank:bank+2] = [helper,upper]
packed=bytearray(images[0][0]);packed[4]=16
packed.extend(b''.join(banks))
assert len(packed) == 16 + 262144
# Preserve runtime debug labels while publishing shared-screen symbols for tools.
for name, labels in runtime_labels.items():
    extra=''.join(f'al {address:06X} .{symbol}\n' for symbol,address in presentation_labels.items()
                  if symbol not in labels)
    (BUILD / f'{name}.lbl').write_text((BUILD / f'{name}-runtime.lbl').read_text()+extra)

rom = RELEASE / 'cyber-furry-hunter-3d-ntsc.nes'
rom.write_bytes(packed)
digest = hashlib.sha256(packed).hexdigest()
(RELEASE / 'SHA256SUMS').write_text(f'{digest}  {rom.name}\n')
service_manifest=json.loads((BUILD / 'presentation-manifest.json').read_text())
manifest=dict(
    name='Cyber-Furry Hunter 3d', buildRole='Standalone four-mission campaign',
    playtestFilename=rom.name, variants=[dict(rom=rom.name,sha256=digest)],
    mapper=1, region='NTSC', prgRomBytes=262144, prgRamBytes=8192, chrRamBytes=8192,
    prgMode='32 KiB MMC1 windows', physicalConsoleTested=False, overclockRequired=False,
    directStartMission=1, missions=missions, bridge=bridges[0], campaignMissionAddress=0x7fff,
    presentationMailbox=dict(reason=0x7ff8,heldButtons=0x7ff9,mission=0x7fff),
    sharedPresentation=dict(lower=2,upper=3,**service_manifest),
    helperBanks=[dict(lower=6,upper=7,mission=1),dict(lower=10,upper=11,mission=2),dict(lower=14,upper=15,mission=4)],
    reservedPairs=[], remainingReservedWindowBytes=0,
    reservedPolicy='Helper pairs6/7,10/11,14/15 overlay producer-only spark code. MissionIII spark code loads from shared presentation into $7800 cartridge RAM on deployment',
    ramCode=service_manifest['ramCode'],
    musicIncluded=False,
    campaignFlow=dict(startMission=1,missionOrder=[1,2,3,4],defeat='Retry the current mission',
        timeout='Retry Mission 04',finalSuccess='Results, terminal ending, Chungus-6502 reveal, replay from Mission 01',
        transitionInput='Fresh Start press after the current screen is ready'),
    guideRotation=dict(poses=16,posePeriodRefreshes=8,loopRefreshes=128,
        axis='Vertical Y axis; horizontal 360-degree rotation',pitchDegrees=18,yawOffsetDegrees=11.25,
        preloadedItemTiles=160,nametableBytesPerPose=64,additionalGameplayRAMBytes=0,
        runtimeProjection=False,clock='Guide-only NMI counter, cleared on return/deploy'),
    coverView=dict(retained=True,default='Opaque rack',
        input='Gameplay Select toggles rack opacity; briefing Select opens System Guide',
        mechanics='Player, enemy, projectile and shot collision unchanged'),
    reveal=service_manifest['reveal'],
    checks=['verification/banking-checks.json','verification/system-guide-checks.json',
            'verification/spark-ram-restore-checks.json','verification/reveal-typewriter-jsnes.json'])
# Asset inventories describe this build, independent of which generated files
# happened to exist before a rebuild.
for index in range(1,5):
    asset_folder=ROOT/f'mission{index:02}'/'assets'
    metadata_path=asset_folder/'asset-manifest.json'
    metadata=json.loads(metadata_path.read_text())
    metadata['hashes']={p.name:hashlib.sha256(p.read_bytes()).hexdigest()
                        for p in sorted(asset_folder.glob('*.bin'))}
    metadata_path.write_text(json.dumps(metadata,indent=2)+'\n')
(RELEASE / 'build-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(f'Built {rom}\nSHA256 {digest}')
