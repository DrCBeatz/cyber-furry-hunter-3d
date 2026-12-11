/** Shared presentation layout and real CPU RESET from all eight windows. */
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync, writeFileSync, mkdirSync} from 'node:fs';
import {resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {installMmc1BankFix} from './jsnes_mmc1.mjs';
const installMapperCorrection=installMmc1BankFix;
import {NES,Controller} from './emulator.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const output = resolve(root, 'verification');
mkdirSync(output, {recursive: true});
const manifest = JSON.parse(readFileSync(resolve(root, 'release/build-manifest.json')));
const rom = readFileSync(resolve(root, 'release', manifest.playtestFilename));
const digest = bytes => createHash('sha256').update(bytes).digest('hex');
const labels = [1, 2, 3, 4].map(number => {
    const symbols = {};
    // ld65 emits exported symbols first, followed by debug-local names.
    // Retain the exported reset rather than a later scoped reset label.
    for (const match of readFileSync(resolve(root, `build/mission0${number}.lbl`), 'utf8')
        .matchAll(/^al ([\da-f]+) \.(.+)$/gmi)) {
        symbols[match[2]] ??= parseInt(match[1], 16);
    }
    return symbols;
});
const bank = index => rom.subarray(16 + index * 16384, 16 + (index + 1) * 16384);
const checks = [];

assert.equal(rom.length, 16 + 262144);
assert.equal(rom.subarray(0, 4).toString('latin1'), 'NES\x1a');
assert.equal(rom[4], 16);
assert.equal(rom[5], 0);
assert.equal((rom[6] >> 4) | (rom[7] & 0xf0), 1);
assert.equal(digest(rom), manifest.variants[0].sha256);
for (const [index, mission] of manifest.missions.entries()) {
    assert.equal(labels[index].campaign_mission, 0x7fff);
    assert.ok(mission.memorySegments.BSS.end < 0x7ff8);
    assert.ok(mission.memorySegments.ZEROPAGE.end < 0x100);
    assert.ok(mission.memorySegments.INTERNAL.end < 0x800);
    for (const upper of [index * 4 + 1]) {
        const vectors = bank(upper).subarray(0x3ffa);
        assert.equal(vectors.readUInt16LE(0), labels[index].nmi);
        assert.equal(vectors.readUInt16LE(2), labels[index].campaign_reset);
        assert.equal(vectors.readUInt16LE(4), labels[index].irq);
    }
}
for (const [index, mission] of manifest.missions.entries()) {
    if (![0, 1, 3].includes(index)) continue;
    const helper = mission.sparkOverlay;
    assert.equal(helper.bank, index === 3 ? 14 : 6 + index * 4);
    assert.equal(helper.start, labels[index].actor_reset);
    assert.ok(helper.end < labels[index].projectile_nmi);
    assert.equal(helper.protectedFrom, labels[index].projectile_nmi);
    assert.equal(helper.bytes, helper.end - helper.start + 1);
    const runtime = bank(index * 4), overlay = bank(helper.bank);
    assert.deepEqual(overlay.subarray(0, helper.start - 0x8000),
        runtime.subarray(0, helper.start - 0x8000), 'All tables and scene/NMI code before overlay preserved');
    assert.deepEqual(overlay.subarray(helper.end + 1 - 0x8000),
        runtime.subarray(helper.end + 1 - 0x8000), 'Projectile NMI, Overdrive, audio and pause code after overlay preserved');
    assert.deepEqual(bank(helper.bank + 1), bank(index * 4 + 1),
        'Helper upper bank exactly duplicates current mission including NMI and reset vectors');
}
for(const upper of [3]){
    const vectors=bank(upper).subarray(0x3ffa);
    assert.equal(vectors.readUInt16LE(2), labels[0].campaign_reset, 'Every upper bank has a valid reset vector');
    for(const offset of [0,4]){
        const target=vectors.readUInt16LE(offset);
        assert.ok(target>=0x8000,'Shared/reserved interrupt target is mapped');
        const handlerBank=target<0xc000?upper-1:upper;
        if (target===labels[0].presentation_nmi) {
            assert.deepEqual(bank(handlerBank).subarray(target&0x3fff,(target&0x3fff)+20),
                Buffer.from([0x48,0xad,0xf8,0x7f,0xc9,4,0xd0,4,0xe6,labels[0].reveal_clock,0x68,0x40,
                    0xc9,5,0xd0,2,0xe6,labels[0].guide_clock,0x68,0x40]),
                'Shared NMI preserves A and increments only the matching reveal(kind4) or guide(kind5) clock, then RTI');
        } else {
            assert.equal(bank(handlerBank)[target&0x3fff],0x40,'Reserved pending interrupts return safely with RTI');
        }
    }
}
for(const lower of []){
    assert.ok(bank(lower).every(byte=>byte===0xff),'Reserved lower bank is available');
    assert.ok(bank(lower+1).subarray(1,0x3f60).every(byte=>byte===0xff),'Reserved upper bank is available except safe handler and bridge');
}
assert.notDeepEqual(bank(3),bank(1),'One independent presentation upper bank replaces mission-specific copies');
checks.push('256 KiB MMC1 image, mailbox-safe RAM, shared presentation, three bounded NMI-safe helper overlays pass');

const bridgeNames = ['campaign_reset', 'campaign_select_runtime',
    'campaign_select_presentation', 'campaign_continue', 'campaign_enter_presentation', 'campaign_resume_runtime', 'campaign_write_prg'];
for (const name of bridgeNames) for (const missionLabels of labels) assert.equal(labels[0][name], missionLabels[name]);
const bridgeStart = labels[0].campaign_reset;
assert.equal(bridgeStart, 0xff60);
const allowedOperands = new Set([
    // Destination-local reset and briefing addresses are linked per mission.
    labels[0].campaign_select_runtime - 2,
    labels[0].campaign_select_runtime - 1,
    labels[0].campaign_continue + 11,
    labels[0].campaign_continue + 12,
    labels[0].campaign_resume_runtime + 12,
    labels[0].campaign_resume_runtime + 13,
    // These immediate operands choose the current or subsequent PRG pair.
    labels[0].campaign_select_runtime + 1,
    labels[0].campaign_select_presentation + 1,
    labels[0].campaign_continue + 1,
    labels[0].campaign_continue + 6,
]);
for (let address = bridgeStart; address < 0xfffa; address++) {
    if (!allowedOperands.has(address)) {
        for (const upper of [3, 5, 7, 9, 11, 13, 15]) assert.equal(bank(1)[address - 0xc000], bank(upper)[address - 0xc000],
            'Cross-switch instruction byte at ' + address.toString(16));
    }
}
for (const index of [0, 1, 2, 3]) {
    const upper = bank(index * 4 + 1);
    const at = name => labels[index][name] - 0xc000;
    assert.equal(upper[at('campaign_select_runtime')], 0xa9);
    assert.equal(upper[at('campaign_select_runtime') + 1], index * 4);
    assert.equal(upper[at('campaign_select_presentation') + 1], 2);
    assert.equal(upper[at('campaign_enter_presentation')+1],2);
    assert.equal(upper[at('campaign_enter_presentation')+5],0x4c);
    assert.equal(upper.readUInt16LE(at('campaign_enter_presentation')+6),0x8000);
    assert.equal(upper[at('campaign_resume_runtime')+11],0x4c);
    assert.equal(upper.readUInt16LE(at('campaign_resume_runtime')+12),labels[index].runtime_resume);
    assert.equal(upper[at('campaign_continue') + 1], (index + 1) % 4);
    assert.equal(upper[at('campaign_continue') + 6], ((index + 1) % 4) * 4);
    assert.equal(upper[at('campaign_continue') + 10], 0x4c);
    assert.equal(upper.readUInt16LE(at('campaign_continue') + 11),
        labels[index].briefing_entry);
    assert.equal(upper.readUInt16LE(at('campaign_select_runtime') - 2),
        labels[index].reset);
}
checks.push('All upper banks share switch-safe instruction bytes and correct mission-local landing ports');

const resetCases = [];
let mapperCompatibilityFix = false;
for (const lowerBank of [0, 2, 4, 6, 8, 10, 12, 14]) {
    for (const partialSerialWrites of [0, 3]) {
        const nes = new NES();
        nes.loadROM(rom.toString('latin1'));
        const corrected = installMapperCorrection(nes);
        mapperCompatibilityFix = corrected || mapperCompatibilityFix;
        let activeLower = 0;
        const loadBank = nes.mmap.loadRomBank.bind(nes.mmap);
        nes.mmap.loadRomBank = (number, address) => {
            if (address === 0x8000) activeLower = number;
            return loadBank(number, address);
        };
        const serial = (address, value) => {
            for (let bit = 0; bit < 5; bit++) nes.mmap.write(address, (value >> bit) & 1);
        };
        nes.mmap.write(0x8000, 0x80);
        serial(0x8000, 0x03);
        serial(0xe000, lowerBank);
        assert.equal(activeLower, lowerBank);
        assert.equal(nes.cpu.mem[0xfffc] | (nes.cpu.mem[0xfffd] << 8), bridgeStart);
        const fill = partialSerialWrites ? 0xa5 : 0xff;
        for (let address = 0; address < 0x800; address++) nes.cpu.mem[address] = fill;
        for (let address = 0x6000; address < 0x8000; address++) nes.cpu.mem[address] = fill;
        for (let bit = 0; bit < partialSerialWrites; bit++) nes.mmap.write(0xe000, 1);
        nes.cpu.requestIrq(nes.cpu.IRQ_RESET);
        const get = name => nes.cpu.mem[labels[0][name]];
        let frames = 0;
        while (frames < 900) {
            nes.frame();
            frames++;
            assert.equal(nes.crashed, false);
            if (activeLower === 2 && get('briefing_ready') === 1 &&
                get('init_done') === 0 && get('encounter_state') === 4) break;
        }
        assert.ok(frames < 900, `Reset reaches Mission 01 briefing from bank ${lowerBank}`);
        assert.equal(nes.cpu.mem[0x7fff], 0);
        for (let count = 0; count < 3; count++) nes.frame();
        nes.buttonDown(1, Controller.BUTTON_START);
        for (let count = 0; count < 3; count++) nes.frame();
        nes.buttonUp(1, Controller.BUTTON_START);
        let deployed = 0;
        while (deployed < 900) {
            nes.frame();
            deployed++;
            if (activeLower === 0 && get('init_done') === 1 && get('display_valid') === 1) break;
        }
        assert.ok(deployed < 900);
        assert.equal(get('player_hp'), 3);
        assert.equal(get('railgun_charge'), 3);
        assert.equal(get('module_count'), 0);
        assert.equal(get('kill_count'), 0);
        assert.equal(get('target_hp'), 0);
        assert.equal(get('target2_hp'), 3);
        assert.equal(get('pickup_visible'),1);
        for (const name of ['damage_flash_ticks','damage_flash_red','damage_flash_pending']) assert.equal(get(name),0,name+' reset');
        assert.equal(get('figure_draw'),0);assert.equal(get('figure2_draw'),1);
        assert.equal(nes.cpu.mem[0x7fff], 0);
        resetCases.push({lowerBank, partialSerialWrites, ramFill: fill,
            briefingRefreshes: frames, deploymentRefreshes: deployed});
    }
}
checks.push('CPU RESET from every runtime/presentation/helper pair reaches clean Mission 01 and deploys through Start');
checks.push('Partial MMC1 serial writes and dirty RAM are cleared by the real reset path');
const report = {
    passed: true, romSHA256: digest(rom), mapperCompatibilityFix,
    checks, resetCases,
    scope: 'Static ROM layout plus sixteen mapper-state fixtures. Each fixture selects a real PRG window, seeds RAM and optionally a partial MMC1 write, then requests the CPU RESET interrupt. Gameplay deployment uses controller input. This isolates reset safety; the controller and stock-Mesen suites independently exercise ordinary mission progression.',
};
writeFileSync(resolve(output, 'banking-checks.json'), JSON.stringify(report, null, 2) + '\n');
console.log(JSON.stringify(report, null, 2));
