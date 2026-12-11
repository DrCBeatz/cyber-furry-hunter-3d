/** Controller-only campaign traversal with dynamic bank/mission snapshots. */
import assert from "node:assert/strict";
import {createRevealProof} from "./reveal-proof.mjs";
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createHash } from "node:crypto";
import { deflateSync } from "node:zlib";
import { installMmc1BankFix } from "./jsnes_mmc1.mjs";
const installMapperCorrection=installMmc1BankFix;
import {NES,Controller} from './emulator.mjs';
const root = fileURLToPath(new URL("../", import.meta.url)),
  out = resolve(root, "verification");
mkdirSync(out, { recursive: true });
const rom = readFileSync(
  resolve(root, "release", JSON.parse(readFileSync(resolve(root,"release/build-manifest.json"))).playtestFilename),
);
const missions = [1, 2, 3, 4].map((number) => {
  const folder = resolve(root, `mission0${number}`);
  return {
    number,
    labels: Object.fromEntries(
      [
        ...readFileSync(
          resolve(root, `build/mission0${number}.lbl`),
          "utf8",
        ).matchAll(/^al ([\da-f]+) \.(.+)$/gim),
      ].map((m) => [m[2], parseInt(m[1], 16)]),
    ),
    assets: JSON.parse(
      readFileSync(resolve(folder, "assets/asset-manifest.json")),
    ),
    scene: JSON.parse(readFileSync(resolve(folder, "assets/scene.json"))),
    chr: readFileSync(resolve(folder, "assets/chr.bin")),
    bootChr: readFileSync(resolve(folder, "assets/boot-chr.bin")),
    boot: JSON.parse(readFileSync(resolve(folder, "assets/boot-manifest.json"))),
    runtimePalette: readFileSync(resolve(folder, "assets/palette.bin")),
    briefingManifest: JSON.parse(readFileSync(resolve(folder, "assets/briefing-manifest.json"))),
    briefing: readFileSync(resolve(folder, "assets/briefing-nametable.bin")),
    completion: JSON.parse(
      readFileSync(resolve(folder, "assets/completion-manifest.json")),
    ),
    objective: readFileSync(resolve(folder, "assets/objective-tiles.bin")),
  };
});
let activeBank = 0,
  frame = 0,
  stage = "boot",
  picture,
  pending = null,
  committed = null,
  flipping = false;
let presentation = "boot",
  restoring = false,
  initial = null,
  result = null,
  nmiCount = 0;
let worldChecks = 0,
  briefingChecks = 0,
  completionChecks = 0,
  paletteChecks = { boot: 0, briefing: 0, completion: 0, world: 0, shutdown: 0, ending: 0 };
let coldBootCount = 0;
let revealProof, revealFrames=0, revealCompleteFrames=0, revealReport=null;
let boostBefore = null, boostLifetime = null, boostTickChecks = 0;
const boostLifetimes = [];
const captures = [],
  checks = [],
  inputs = [],
  transitions = [],
  completions = [],
  defeats = [],
  acceptedShots = [],
  doorOpeningEvents = [],
  sideDoorEvents = [],
  accessCueEvents = [],
  feedback = [],
  pursuitPath = [];
const feedbackPictures = new Set();
const current = () => (missions[nes.cpu.mem[0x7fff]] || missions[0]);
const presentationBank = () => activeBank === 2;
const get = (n, i = 0) => nes.cpu.mem[current().labels[n] + i];
const word = (n) => get(n) + 256 * get(n, 1);
const position = () => [word("player_x") / 256, word("player_z") / 256];
const vram = (a) => nes.ppu.vramMem[nes.ppu.vramMirrorTable[a]];
function state() {
  return {
    frame,
    stage,
    mission: current().number,
    bank: activeBank,
    mode: get("encounter_state"),
    hp: get("player_hp"),
    item: get("module_count"),
    kills: get("kill_count"),
    shots: word("shot_count"),
    x: position()[0],
    z: position()[1],
    yaw: get("yaw"),
    door: get("door_open"),
    sideDoor: current().number===3?get("side_door_open"):null,
    charge: get("railgun_charge"),
    keycard: current().number === 3 ? get("keycard_count") : null,
    access:current().number===3?{seen:get("access_seen"),ticks:get("access_ticks"),pending:get("access_audio_pending"),audio:get("access_audio_ticks")}:null,
    overdrive: current().number === 2 ? {
      seconds: get("overdrive_seconds"), subticks: get("overdrive_subticks"),
      collected: get("overdrive_collected"), pending: get("overdrive_pending"),
    } : null,
    actors: ["", "2"].map((s) => ({
      hp: get("target" + s + "_hp"),
      visible: get("figure" + s + "_visible"),
      draw: get("figure" + s + "_draw"),
      pose: get("actor" + s + "_pose"),
      awake: get("attack" + s + "_awake"),
      x: word("actor" + s + "_x") / 256,
      z: word("actor" + s + "_z") / 256,
    })),
  };
}
function checkPalette(expected, phase) {
  for (let i = 0; i < 32; i++)
    assert.equal(vram(0x3f00 + i), expected[i], phase + " palette entry " + i);
  paletteChecks[phase]++;
}
function screenCheck(pixels, tiles) {
  const m = current();
  for (let i = 0; i < 1024; i++)
    assert.equal(vram(0x2000 + i), tiles[i], presentation + " nametable");
  for (let y = 0; y < 240; y++)
    for (let x = 0; x < 256; x++) {
      const tile = tiles[(y >> 3) * 32 + (x >> 3)],
        o = tile * 16 + (y & 7),
        s = 7 - (x & 7);
      const c =
        ((m.bootChr[o] >> s) & 1) | (((m.bootChr[o + 8] >> s) & 1) << 1);
      assert.equal(
        pixels[y * 256 + x],
        nes.ppu.imgPalette[c],
        presentation + " pixels",
      );
    }
}
const nes = new NES({
  onFrame(pixels) {
    picture = Uint32Array.from(pixels);
    const m = current(),
      a = m.assets;
    if (presentationBank()) {
      if (restoring || !nes.ppu.f_bgVisibility) return;
      if (presentation === "boot" && get("boot_tick") > 2)
        checkPalette(m.runtimePalette, "boot");
      if (presentation === "shutdown" && get("shutdown_ready") === 1)
        checkPalette(m.runtimePalette, "shutdown");
      if (
        presentation === "briefing" &&
        get("briefing_ready") === 1 &&
        get("init_done") === 0
      ) {
        checkPalette(m.briefingManifest.palette, "briefing");
        screenCheck(pixels, m.briefing);
        briefingChecks++;
      }
      if (presentation === "ending" && !restoring) checkPalette(m.completion.palette, "ending");
      if (presentation === "reveal" && get("reveal_ready") === 1) {
        revealFrames++;
        // The focused presentation suite verifies every typed prefix and the
        // delayed prompt. Campaign traversal checks the complete reward here.
        if (get("reveal_text_done") === 1) {
          revealCompleteFrames++;
          if (revealCompleteFrames > 2) revealProof.observe({pixels:picture,index:get("reveal_frame"),frame});
        }
      }
      if (presentation === "completion" && result) {
        const expected = Buffer.alloc(1024),
          c = m.completion;
        const text = (r, col, s, color = "white") => {
          for (let i = 0; i < s.length; i++)
            expected[r * 32 + col + i] = c.colorFont[color][s[i]];
        };
        for (const [r, s] of c.fixed)
          text(r, Math.floor((32 - s.length) / 2), s, c.fixedColor);
        for (const event of c.events) {
          if (event.frame > get("completion_tick")) continue;
          text(event.row, event.column, event.text, event.color);
          if (event.stat)
            expected[event.row * 32 + event.digitColumn] =
              c.font[String(result[event.stat])];
        }
        checkPalette(c.palette, "completion");
        screenCheck(pixels, expected);
        completionChecks++;
      }
      return;
    }
    if (presentation !== "world" || !committed || !get("display_valid")) return;
    const flashState = get("damage_flash_red");
    const flashColors = {1: 0x26, 2: 0x2a, 3: 0x27, 4: 0x28};
    assert.ok(flashState === 0 || flashState in flashColors, "Known feedback palette state");
    if (flashState === 4) assert.equal(m.number, 4, "Countdown warning belongs to Mission IV");
    checkPalette(flashState ? Array.from({length:32},(_,i)=>i%4?flashColors[flashState]:0x0f) : m.runtimePalette, "world");
    assert.equal(committed.mission, m.number);
    const base = 0x2000 + get("front_bank") * 0x800;
    for (let i = 0; i < 256; i++)
      assert.equal(
        vram(base + (6 + (i >> 4)) * 32 + 8 + (i & 15)),
        committed.tiles[i],
      );
    for (let y = 0; y < 128; y++)
      for (let x = 0; x < 128; x++)
        assert.equal(
          pixels[(y + 48) * 256 + x + 64],
          nes.ppu.imgPalette[committed.pixels[y * 128 + x]],
          "One complete rendered world snapshot",
        );
    for (let i = 0; i < 3; i++)
      assert.equal(
        vram(base + a.hudHealthOffset + i),
        a.barStates[committed.hp][i],
      );
    if (m.number < 4) {
    assert.equal(
      vram(base + (a.hudGpuOffset ?? a.hudRamOffset)),
      a.font[String(committed.item)],
    );
    assert.equal(
      vram(base + a.hudGuardsOffset),
      a.font[String(committed.kills)],
    );
    assert.equal(vram(base + a.hudGuardsOffset + 2), a.font[String(m.number === 1 ? 1 : 2)]);
    }
    if (m.number === 3) assert.equal(vram(base + a.hudCardOffset), a.font[String(committed.keycard)], "Card ownership publishes with the world HUD");
    for (let i = 0; i < a.hudWarningTileCount; i++) {
      assert.equal(vram(base + a.hudWarningOffset + i), committed.warning[i]);
    }
    for (const bank of [0x2000, 0x2800])
      for (let i = 0; i < 3; i++)
        assert.equal(
          vram(bank + a.hudChargeOffset + i),
          a.barStates[get("railgun_charge_uploaded")][i],
        );
    worldChecks++;
    if (committed.feedback >= 3) {
      const feedbackName = {3: "hit", 4: "kill", 5: "kill-follow-up", 6: "spark", 7: "spark-follow-up"}[committed.feedback];
      const name = `mission${m.number}-${feedbackName}-feedback`;
      if (!feedbackPictures.has(name)) {
        feedbackPictures.add(name);
        capture(name);
      }
    }
  },
});
nes.loadROM(rom.toString("latin1"));
nes.ppu.clipToTvSize = false;
const revealAssets=JSON.parse(readFileSync(resolve(root,"presentation/reveal-assets.json")));
revealProof=createRevealProof({nes,
  chr:readFileSync(resolve(root,"presentation",revealAssets.raw_chr_file)),
  nametable:readFileSync(resolve(root,"presentation",revealAssets.raw_nt_file)),
  palette:readFileSync(resolve(root,"presentation",revealAssets.raw_palette_file)),
  visor:revealAssets.animation,capture});
const mapperCompatibilityFix = installMapperCorrection(nes);
const loadBank = nes.mmap.loadRomBank.bind(nes.mmap);
nes.mmap.loadRomBank = (bank, address) => {
  if (address === 0x8000) {
    if (activeBank !== bank)
      transitions.push({ frame, from: activeBank, to: bank });
    activeBank = bank;
  }
  return loadBank(bank, address);
};
function rasterSnapshot() {
  const chr = current().chr;
  return Uint8Array.from({ length: 16384 }, (_, i) => {
    const x = i % 128,
      y = i >> 7,
      t = get("view_buffer", (y >> 3) * 16 + (x >> 3)),
      r =
        t >= 64 && t < 224
          ? get("pattern_buffer", (t - 64) * 8 + (y & 7))
          : chr[t * 16 + (y & 7)];
    return (r >> (7 - (x & 7))) & 1;
  });
}
const emulate = nes.cpu.emulate.bind(nes.cpu);
nes.cpu.emulate = () => {
  const pc = nes.cpu.REG_PC + 1,
    l = current().labels;
  if (presentationBank() && pc === l.boot_initialize && nes.cpu.mem[0x7ff8] === 0) {
    coldBootCount++;
  }
  if (presentationBank() && pc === l.briefing_run) {
    presentation = "briefing";
    restoring = false;
    pending = null;
    committed = null;
    initial = null;
  }
  if (presentationBank() && pc === l.briefing_finish) restoring = true;
  if (!presentationBank() && pc === l.producer_begin && !initial)
    initial = state();
  if (!presentationBank() && pc === l.completion_entry) {
    const s = state();
    assert.equal(s.item, 1);
    assert.equal(s.kills, s.mission === 1 ? 1 : 2);
    result = {
      ram: s.item,
      guards: s.kills,
      health: s.hp,
      repairs: get("pickup_count"),
    };
    completions.push({ ...s, result });
    presentation = "completion";
    restoring = true;
    pending = null;
    committed = null;
  }
  if (presentationBank() && pc === l.completion_begin) restoring = false;
  if (presentationBank() && pc === l.completion_finish) restoring = true;
  if (presentationBank() && pc === l.ending_begin) {presentation="ending";restoring=false;}
  if (presentationBank() && pc === l.ending_finish) restoring=true;
  if (presentationBank() && pc === l.reveal_run) {presentation="reveal";restoring=false;revealFrames=0;}
  if (presentationBank() && pc === l.reveal_finish) restoring=true;
  if (!presentationBank() && pc === l.shutdown_entry) {
    assert.equal(get("player_hp"), 0);
    defeats.push(state());
    presentation = "shutdown";
    restoring = true;
    pending = null;
    committed = null;
  }
  if (presentationBank() && pc === l.shutdown_begin) restoring = false;
  if (presentationBank() && pc === l.shutdown_finish) restoring = true;
  if (!presentationBank() && pc === l.producer_publish) {
    presentation = "world";
    const s = state();
    assert.equal(get("raster_overflow"), 0);
    if (s.mission === 2 && stage === "rack pursuit") {
      const actor = s.actors[0];
      assert.ok(
        actor.x >= 23 && actor.x <= 169 && actor.z >= 23 && actor.z <= 121,
      );
      assert.ok(actor.x + actor.z <= 274);
      assert.ok(
        actor.x <= 65 || actor.x >= 111 || actor.z <= 57 || actor.z >= 103,
        "Pursuing guard keeps its radius clear of the rack",
      );
      pursuitPath.push({
        frame,
        x: actor.x,
        z: actor.z,
        playerX: s.x,
        playerZ: s.z,
      });
    }
    pending = {
      ...s,
      tiles: Array.from({ length: 256 }, (_, i) => get("view_buffer", i)),
      pixels: rasterSnapshot(),
      warning: Array.from({ length: 8 }, (_, i) => get("hud_warning", i)),
      feedback: get("frame_feedback"),
    };
    if (get("frame_feedback"))
      feedback.push({
        frame,
        mission: s.mission,
        result: get("frame_feedback"),
      });
  }
  if (!presentationBank() && pc === l.nmi) {
    flipping = false;
    nmiCount++;
    boostBefore = null;
  }
  if (!presentationBank() && current().number === 2 && pc === l.railgun_reset)
    boostLifetime = null;
  if (!presentationBank() && current().number === 2 && pc === l.overdrive_tick)
    boostBefore = {remaining: get("overdrive_seconds") ? (get("overdrive_seconds") - 1) * 60 + get("overdrive_subticks") : 0,
      pending: get("overdrive_pending")};
  if (!presentationBank() && pc === l.display_flip) flipping = true;
  if (!presentationBank() && pc === l.nmi_end && boostBefore) {
    const remaining = get("overdrive_seconds") ? (get("overdrive_seconds") - 1) * 60 + get("overdrive_subticks") : 0;
    assert.equal(remaining, boostBefore.pending ? 900 : Math.max(0, boostBefore.remaining - 1));
    boostTickChecks++;
    if (boostBefore.pending) {
      boostLifetime = {startFrame: frame, startNmi: nmiCount, activeRefreshes: 0};
      boostLifetimes.push(boostLifetime);
    } else if (boostLifetime && boostBefore.remaining > 0) {
      boostLifetime.activeRefreshes++;
      if (!remaining) {
        assert.equal(boostLifetime.activeRefreshes, 900);
        boostLifetime.expiredFrame = frame;
        boostLifetime.runtimeNmis = nmiCount - boostLifetime.startNmi;
        boostLifetime.elapsedVideoRefreshes = frame - boostLifetime.startFrame;
      }
    }
    boostBefore = null;
  }
  if (!presentationBank() && pc === l.nmi_end && flipping) committed = pending;
  return emulate();
};
const write = nes.cpu.write.bind(nes.cpu);
nes.cpu.write = (address, value) => {
  const l = current().labels,
    old = nes.cpu.mem[address],
    r = write(address, value);
  if (!presentationBank() && address === l.door_open && old === 0 && value === 1)
    doorOpeningEvents.push({frame,mission:current().number,keycard:current().number===3?get("keycard_count"):null});
  if (!presentationBank() && current().number===3 && address===l.access_audio_ticks && old===0 && value===20)
    accessCueEvents.push({frame,epoch:defeats.length,keycard:get("keycard_count"),seen:get("access_seen")});
  if (!presentationBank() && current().number===3 && address===l.side_door_open && old!==value)
    sideDoorEvents.push({frame,open:value,position:position(),keycard:get("keycard_count")});
  if (
    !presentationBank() &&
    address === l.shot_pending &&
    value === 1 &&
    old === 0
  ) {
    assert.equal(get("shot_cooldown"), 72);
    const prior = acceptedShots.at(-1);
    if (
      prior &&
      prior.mission === current().number &&
      prior.epoch === completions.length + defeats.length
    )
      assert.ok(nmiCount - prior.nmi >= (current().number === 2 ? 36 : 72));
    acceptedShots.push({
      frame,
      nmi: nmiCount,
      mission: current().number,
      epoch: completions.length + defeats.length,
      boosted: current().number === 2 && get("overdrive_seconds") > 0,
    });
  }
  return r;
};
const ids = Object.fromEntries(
  ["a", "b", "start", "select", "left", "right", "up", "down"].map((k) => [
    k,
    Controller["BUTTON_" + k.toUpperCase()],
  ]),
);
function run(count, held = []) {
  for (const [k, id] of Object.entries(ids))
    nes[held.includes(k) ? "buttonDown" : "buttonUp"](1, id);
  const b = held.join(",");
  if (inputs.at(-1)?.buttons === b && inputs.at(-1).last === frame - 1)
    inputs.at(-1).last += count;
  else inputs.push({ first: frame, last: frame + count - 1, buttons: b });
  for (let i = 0; i < count; i++) {
    nes.frame();
    frame++;
    assert.equal(nes.crashed, false);
  }
}
function until(test, held = [], limit = 2400) {
  for (let i = 0; i < limit; i++) {
    if (test()) return;
    run(1, held);
  }
  throw Error(
    "Timeout " +
      JSON.stringify({
        state: state(),
        transitions,
        pc: nes.cpu.REG_PC + 1,
        mapper: {
          size: nes.mmap.prgSwitchingSize,
          area: nes.mmap.prgSwitchingArea,
        },
      }),
  );
}
function faceYaw(goal) {
  const d = () => ((goal - get("yaw") + 384) & 255) - 128;
  for (let i = 0; i < 24; i++) {
    if (Math.abs(d()) <= 2) {
      run(20);
      if (Math.abs(d()) <= 2) return;
    }
    const sign = Math.sign(d());
    until(
      () => Math.abs(d()) <= 2 || Math.sign(d()) !== sign,
      [sign > 0 ? "right" : "left"],
    );
    run(20);
  }
  throw Error("Face failed");
}
function moveTo(x, z) {
  for (let i = 0; i < 24; i++) {
    const [px, pz] = position();
    if (Math.hypot(x - px, z - pz) <= 3) {
      run(20);
      return;
    }
    faceYaw(Math.round((Math.atan2(x - px, z - pz) * 128) / Math.PI) & 255);
    const start = position(),
      h = (get("yaw") * Math.PI) / 128,
      d = Math.max(
        0,
        (x - start[0]) * Math.sin(h) + (z - start[1]) * Math.cos(h) - 2,
      );
    until(
      () =>
        (position()[0] - start[0]) * Math.sin(h) +
          (position()[1] - start[1]) * Math.cos(h) >=
        d,
      ["up"],
    );
    run(20);
  }
  throw Error("Waypoint failed");
}
function aim(slot) {
  const s = slot ? "2" : "",
    delta = () => [
      word("display_actor" + s + "_x") - word("display_x"),
      word("display_actor" + s + "_z") - word("display_z"),
    ],
    d = () => {
      const [x, z] = delta();
      return (
        (((Math.atan2(x, z) * 128) / Math.PI - get("yaw") + 384) % 256) - 128
      );
    },
    aligned = () => {
      const [x, z] = delta(),
        a = (get("display_yaw") * Math.PI) / 128,
        dep = x * Math.sin(a) + z * Math.cos(a),
        side = x * Math.cos(a) - z * Math.sin(a);
      return dep >= 1024 && Math.abs(side) <= 0.8 * Math.max(1024, dep / 16);
    };
  for (let i = 0; i < 40; i++) {
    assert.ok(get("player_hp") > 0);
    if (aligned() && Math.abs(d()) <= 2.5) {
      run(12);
      if (aligned()) return;
    }
    const sign = Math.sign(d());
    until(
      () => Math.abs(d()) <= 2 || Math.sign(d()) !== sign,
      [sign > 0 ? "right" : "left"],
    );
    run(16);
  }
  throw Error("Aim failed");
}
function kill(slot) {
  stage = "kill " + slot;
  const hp = "target" + (slot ? "2" : "") + "_hp",
    before = get("kill_count");
  for (let i = 0; get(hp) > 0 && i < 12; i++) {
    aim(slot);
    until(() => get("shot_cooldown") === 0);
    const shots = word("shot_count");
    if (slot === 0) {
      until(() => get(hp) === 0 || word("shot_count") >= shots + 3, ["b"], 420);
    } else {
      run(3, ["b"]);
      until(() => word("shot_count") > shots);
    }
    run(24);
  }
  assert.equal(get(hp), 0);
  assert.equal(get("kill_count"), before + 1);
  capture("mission" + current().number + "-kill-" + slot);
  run(200);
}
const atBriefing = () =>
  presentationBank() &&
  get("init_done") === 0 &&
  get("encounter_state") === 4 &&
  get("briefing_ready") === 1;
const atComplete = () =>
  presentationBank() &&
  presentation === "completion" &&
  get("completion_ready") === 1;
function deploy() {
  const num = current().number;
  assert.ok(atBriefing());
  run(3);
  run(3, ["start", "b"]);
  until(
    () =>
      !presentationBank() &&
      get("init_done") === 1 &&
      get("display_valid") === 1,
    ["b"],
  );
  run(36, ["b"]);
  assert.equal(word("shot_count"), 0);
  run(3);
  assert.equal(current().number, num);
  assert.equal(get("player_hp"), 3);
  assert.equal(get("railgun_charge"), 3);
  assert.equal(get("module_count"), num===4?1:0);
  assert.equal(get("kill_count"), 0);
  assert.equal(get("door_open"), 0);
  if (num === 2) {
    for (const name of ["overdrive_seconds", "overdrive_subticks", "overdrive_collected", "overdrive_pending"])
      assert.equal(get(name), 0, "Every Mission 02 deployment resets Overdrive");
  }
  if (num === 3) {
    assert.equal(get("keycard_count"), 0, "Mission 03 retry respawns the keycard");
    assert.equal(get("door_card_required"), 0);
    assert.equal(get("side_door_open"),0,"Retry closes the side airlock");
    for(const n of["access_seen","access_ticks","access_audio_pending","access_audio_ticks"])assert.equal(get(n),0,"Retry resets authorization feedback");
  }
  assert.deepEqual(position(), num===4?[216,80]:[num === 1 ? 96 : num === 2 ? 48 : 88, 36]);
  assert.deepEqual(
    [get("target_hp"), get("target2_hp")],
    num === 1 ? [0, 3] : num===4?[3,5]:[3,3],
  );
  capture("mission" + num + "-deploy-" + defeats.length);
}
function next(expected) {
  run(3);
  run(3, ["start"]);
  until(atBriefing, [], 1200);
  assert.equal(current().number, expected);
  run(30);
  capture(
    "mission" +
      expected +
      "-briefing-" +
      completions.length +
      "-" +
      defeats.length,
  );
  deploy();
}
function collectRam() {
  stage = "collect RAM";
  faceYaw(0);
  until(() => position()[0] <= 64, ["a", "left"]);
  run(24);
  until(() => get("module_count") === 1, ["up"]);
  run(48);
  capture("ram-recovered");
  until(() => position()[1] <= 56, ["down"]);
  run(24);
  until(() => position()[0] >= 96, ["a", "right"]);
  run(24);
}
function door1() {
  faceYaw(0);
  until(() => position()[1] >= 120, ["up"]);
  run(24);
  assert.equal(get("attack2_awake"), 0);
  until(() => get("display_door_open") === 1, ["up"]);
  run(24);
  until(() => get("attack2_awake") === 1, ["up"]);
  run(24);
  capture("mission1-door-guard");
}
function finish() {
  stage = "finish";
  faceYaw(0);
  if (current().number === 1) {
    if (position()[0] < 94) until(() => position()[0] >= 96, ["a", "right"]);
    if (position()[0] > 98) until(() => position()[0] <= 96, ["a", "left"]);
    run(24);
    until(() => position()[1] >= 208, ["up"]);
  } else {
    until(() => position()[1] >= 212, ["up"]);
    run(24);
    moveTo(96, 212);
  }
  run(48);
  assert.equal(current().assets.objective.states[get("encounter_objective")].startsWith("A "), true);
  run(3, ["a"]);
  until(atComplete, [], 1200);
  run(60);
  capture("mission" + current().number + "-results");
  const frozen = [
    word("published_count"),
    get("frame_counter"),
    get("completion_ram"),
    get("completion_guards"),
  ];
  run(60, ["b", "up"]);
  assert.deepEqual(
    [
      word("published_count"),
      get("frame_counter"),
      get("completion_ram"),
      get("completion_guards"),
    ],
    frozen,
  );
}
function mission3LockedDoor() {
  stage = "Mission03 locked door";
  moveTo(80,160);faceYaw(0);run(180,["up"]);run(32);
  assert.equal(get("keycard_count"),0);
  assert.equal(get("door_open"),0);
  assert.ok(position()[1] <= 172, "Locked panel blocks forward movement");
  assert.equal(get("door_card_required"),1);
  assert.equal(current().assets.objective.states[get("encounter_objective")],"ACCESS CARD REQUIRED");
  capture("mission3-access-card-required-"+defeats.length);
}
function mission3CollectCard() {
  stage = "Mission03 card and storage guard";
  moveTo(88,112);moveTo(88,80);moveTo(144,80);
  assert.equal(get("side_door_open"),0);assert.equal(get("attack_awake"),0,"Closed card-room door conceals guard");
  capture("mission3-side-door-closed-"+defeats.length);
  moveTo(160,80);until(()=>get("display_side_door_open")===1);
  until(()=>get("attack_awake")===1);kill(0);moveTo(192,80);
  moveTo(224,80);until(()=>get("keycard_count")===1);run(40);
  assert.equal(get("module_count"),0,"Card is separate from the CPU objective");
  capture("mission3-keycard-collected-"+defeats.length);
  moveTo(192,80);moveTo(144,80);moveTo(88,80);moveTo(80,112);
  faceYaw(0);until(()=>get("door_open")===1,["up"]);
  until(()=>get("access_seen")===1&&get("objective_cached",get("front_bank"))===9);
  capture("mission3-access-granted-"+defeats.length);
  run(3,["start"]);until(()=>get("pause_active")===1);
  const authFrozen=[get("access_ticks"),get("access_audio_pending"),get("access_seen"),...position(),get("frame_counter")];
  run(60,["up","b"]);
  assert.deepEqual([get("access_ticks"),get("access_audio_pending"),get("access_seen"),...position(),get("frame_counter")],authFrozen,"Pause freezes published authorization notice and pending cue");
  capture("mission3-access-paused-"+defeats.length);
  run(3);run(3,["start"]);until(()=>get("pause_active")===0);run(3);
  until(()=>position()[1]>=160,["up"]);run(24);
  assert.equal(get("keycard_count"),1,"Opening does not consume the card");
}
function clearMission4() {
  stage="Mission04 relay and core encounters";
  // The closer guard now contests the doorway. Fight from the approach
  // instead of trying to walk through its collision body before shooting.
  moveTo(184,80);moveTo(160,80);aim(0);
  assert.equal(get("attack_awake"),1,"First ranged guard engages from the entrance approach");
  until(()=>get("player_hp")<=2,[],1500);
  until(()=>get("damage_flash_red")===1,[],5);run(1);capture("mission4-damage-red");
  kill(0);
  moveTo(80,60);moveTo(40,40);run(30);assert.equal(get("pickup_count"),1);
  moveTo(80,80);moveTo(80,112);moveTo(80,148);faceYaw(0);run(100);kill(1);
  moveTo(80,192);moveTo(96,228);faceYaw(0);run(80);
  assert.equal(get("kill_count"),2);assert.equal(get("escape_active"),0);
  capture("mission4-core-ready");
}
function activateCore() {
  run(3);run(3,["a"]);until(()=>get("escape_active")===1,[],300);
  assert.equal(get("escape_seconds"),current().labels.ESCAPE_SECONDS);
  capture("mission4-countdown");
}
function mission4Timeout() {
  clearMission4();activateCore();
  const started=frame;
  until(()=>get("escape_result")===1,[],current().labels.ESCAPE_SECONDS*60+120);
  assert.ok(frame-started>=current().labels.ESCAPE_SECONDS*60-60);
  until(()=>presentation==="shutdown"&&get("shutdown_ready")===1,[],1200);
  run(30);capture("mission4-timeout");next(4);
}
function finishMission4() {
  clearMission4();activateCore();run(125);
  run(3,["start"]);until(()=>get("pause_active")===1);run(10);
  const paused=[get("escape_seconds"),get("escape_subseconds"),...position()];
  run(120,["up","b"]);assert.deepEqual([get("escape_seconds"),get("escape_subseconds"),...position()],paused);
  run(3);run(3,["start"]);until(()=>get("pause_active")===0);run(20);
  moveTo(80,192);moveTo(80,148);moveTo(80,112);moveTo(112,80);moveTo(160,80);faceYaw(64);
  until(()=>get("encounter_state")===2,["up"],1800);
  assert.equal(get("escape_result"),2);assert.ok(get("escape_seconds")>0);
  until(atComplete,[],1200);run(60);capture("mission4-results");
  run(3);run(3,["start"]);until(()=>presentation==="ending"&&get("ending_ready")===1,["start"],2000);
  run(30,["start"]);assert.equal(current().number,4);assert.equal(get("ending_ready"),1);
  capture("campaign-ending");
  run(3);run(3,["start"]);
  until(()=>presentation==="reveal"&&get("reveal_ready")===1,["start"],1200);
  until(()=>get("reveal_text_done")===1,["start"],600);
  run(300,["start"]);
  assert.equal(presentation,"reveal","Holding Start from credits must not skip the portrait");
  assert.equal(current().number,4);assert.equal(get("reveal_ready"),1);
  capture("campaign-chungus-reveal");
  revealReport=revealProof.finish();
  run(3);run(3,["start"]);until(atBriefing,["start"],1200);
  assert.equal(current().number,1);run(30,["start"]);
  assert.ok(atBriefing(),"Holding Start from the reveal must not deploy Mission I");
  for(let i=0;i<current().bootChr.length;i++)assert.equal(vram(i),current().bootChr[i],"Reveal restores briefing font CHR");
  capture("campaign-replay-briefing");deploy();
  for(let i=0;i<64*16;i++)assert.equal(vram(i),current().chr[i],"Replay restores fixed gameplay CHR");
  checkPalette(current().runtimePalette,"world");
  checks.push("Final credits require fresh Start for the portrait; the 6502 reveal scans at the authored cadence, held Start cannot skip it or deploy, and replay restores font/gameplay CHR and palettes");
}
function crc32(b) {
  let c = 0xffffffff;
  for (const v of b) {
    c ^= v;
    for (let i = 0; i < 8; i++) c = (c >>> 1) ^ (c & 1 ? 0xedb88320 : 0);
  }
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(n, b) {
  const t = Buffer.from(n),
    l = Buffer.alloc(4),
    c = Buffer.alloc(4);
  l.writeUInt32BE(b.length);
  c.writeUInt32BE(crc32(Buffer.concat([t, b])));
  return Buffer.concat([l, t, b, c]);
}
function capture(name) {
  const b = Buffer.alloc(240 * 769),
    h = Buffer.alloc(13);
  for (let y = 0; y < 240; y++)
    for (let x = 0; x < 256; x++) {
      const c = picture[y * 256 + x],
        o = y * 769 + x * 3 + 1;
      b[o] = c & 255;
      b[o + 1] = (c >> 8) & 255;
      b[o + 2] = (c >> 16) & 255;
    }
  h.writeUInt32BE(256);
  h.writeUInt32BE(240, 4);
  h[8] = 8;
  h[9] = 2;
  writeFileSync(
    resolve(out, name + ".png"),
    Buffer.concat([
      Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
      chunk("IHDR", h),
      chunk("IDAT", deflateSync(b)),
      chunk("IEND", Buffer.alloc(0)),
    ]),
  );
  captures.push({ name, ...state() });
}

run(100);
capture("mission1-power-up");
until(atBriefing, [], 900);
run(30);
assert.equal(current().number, 1);
capture("mission1-initial-briefing");
deploy();
stage = "railgun hold probe";
run(220, ["b"]);
run(80);
assert.equal(word("shot_count"), 4);
checks.push(
  "Held B respects the 72-refresh recharge and deployment requires a release",
);
stage="Mission01 FSI world sign";faceYaw(211);run(60);capture("mission1-fsi-world-sign");faceYaw(0);
collectRam();
door1();
kill(1);
finish();
next(2);
checks.push(
  "Mission 01 RAM/one-guard completion continues to Mission 02 with fresh health and charge",
);
stage = "Mission02 facing alert";
assert.equal(get("attack_awake"), 0, "Distant storage guard starts dormant");
const facingAlertPosition = position();
aim(0);
until(() => get("attack_awake") === 1, [], 300);
assert.deepEqual(position(),facingAlertPosition,"Facing the guard wakes it without approaching");
assert.equal(word("shot_count"),0,"Facing alert does not require firing");
run(3, ["b"]);
until(() => get("target_hp") === 2 && get("attack_awake") === 1, [], 180);
assert.equal(
  get("attack_awake"),
  1,
  "The sight-alerted guard remains awake after a distant hit",
);
run(30);
capture("mission2-facing-alert");
stage = "rack pursuit";
moveTo(48, 84);
until(() => get("overdrive_seconds") > 0, [], 120);
assert.equal(get("overdrive_collected"), 1);
capture("mission2-overdrive-collected");
run(3, ["start"]);
until(() => get("pause_active") === 1);
const boostPaused = [get("overdrive_seconds"), get("overdrive_subticks"), get("shot_cooldown"), ...position()];
run(120, ["up", "right", "b"]);
assert.deepEqual([get("overdrive_seconds"), get("overdrive_subticks"), get("shot_cooldown"), ...position()], boostPaused);
capture("mission2-overdrive-paused");
run(3);
run(3, ["start"]);
until(() => get("pause_active") === 0);
run(3);
checks.push("Mission 02 Overdrive is collected through movement and its duration, recharge and position freeze during pause");
faceYaw(112);
until(() => word("actor_x") <= 64 * 256, [], 4000);
run(24);
capture("mission2-guard-clears-rack");
assert.ok(
  pursuitPath.some((point) => point.x >= 111),
  "Route begins east of the rack",
);
assert.ok(
  pursuitPath.some(
    (point) =>
      point.x > 65 && point.x < 111 && (point.z <= 57 || point.z >= 103),
  ),
  "Guard traverses a clear rack end before reaching the player's side",
);
checks.push(
  "Facing the distant storage guard wakes it before a controller-fired hit; it then pursues around the rack without entering its collision bounds",
);
stage = "Mission02 death route";
until(() => get("player_hp") === 0, [], 4000);
until(
  () => presentation === "shutdown" && get("shutdown_ready") === 1,
  [],
  1200,
);
run(45);
capture("mission2-shutdown");
next(2);
checks.push(
  "Mission 02 defeat returns to its briefing with fresh actors, objectives and charge",
);
moveTo(48, 112);
until(() => get("attack_awake") === 1);
kill(0);
moveTo(144, 112);
until(() => get("module_count") === 1);
run(40);
capture("gpu-recovered");
stage = "pause";
until(() => get("shot_cooldown") === 0);
run(3, ["b"]);
run(3, ["start"]);
until(() => get("pause_active") === 1);
const paused = [
  ...position(),
  get("frame_counter"),
  word("published_count"),
  get("shot_cooldown"),
];
run(60, ["up", "right", "b"]);
assert.deepEqual(
  [
    ...position(),
    get("frame_counter"),
    word("published_count"),
    get("shot_cooldown"),
  ],
  paused,
);
capture("mission2-pause");
run(3, ["b"]);
run(3, ["start", "b"]);
const shots = word("shot_count");
run(60, ["b"]);
assert.equal(word("shot_count"), shots);
run(3);
checks.push("Pause freezes recharge and held B needs a release on resume");
moveTo(80, 112);
faceYaw(0);
until(() => position()[1] >= 150, ["up"]);
run(24);
until(() => get("attack2_awake") === 1);
kill(1);
finish();
next(3);
checks.push("Mission 02 continues to Mission 03 with a locked airlock and fresh keycard objective");
mission3LockedDoor();
mission3CollectCard();
stage="Mission03 death route";
moveTo(80,188);
until(()=>get("player_hp")===0,[],5000);
until(()=>presentation==="shutdown"&&get("shutdown_ready")===1,[],1200);
run(45);capture("mission3-shutdown");
next(3);
mission3LockedDoor();
mission3CollectCard();
until(()=>get("attack2_awake")===1);kill(1);
stage="Mission03 reusable access card";
moveTo(80,184);until(()=>get("door_open")===0,[],300);
assert.equal(get("keycard_count"),1);
const openingsBeforeRecross=doorOpeningEvents.length;
moveTo(80,170);
assert.ok(doorOpeningEvents.length>openingsBeforeRecross,"Card reopened the door during the crossing, even if it has already auto-closed again");
assert.equal(get("keycard_count"),1);
capture("mission3-keycard-reopens-airlock");
moveTo(80,196);moveTo(112,216);
until(()=>get("module_count")===1);run(40);capture("mission3-cpu-recovered");
finish();
next(4);
mission4Timeout();
finishMission4();
checks.push(
  "Mission 03 locks without its card, clears on retry, reopens after automatic closure without consuming the card, and completes only after CPU recovery and both guards",
);
stage = "Mission01 death route";
door1();
faceYaw(0);
until(() => get("player_hp") === 0, ["up"], 4000);
until(
  () => presentation === "shutdown" && get("shutdown_ready") === 1,
  [],
  1200,
);
run(45);
capture("mission1-shutdown");
next(1);
run(120);
assert.equal(defeats.length, 4);
assert.equal(
  coldBootCount,
  1,
  "Mission transitions and retries bypass the cold power-up feed",
);
assert.deepEqual(
  completions.map((c) => c.mission),
  [1, 2, 3, 4],
);
assert.equal(boostLifetimes.filter(life => life.activeRefreshes === 900 && life.expiredFrame).length, 2);
assert.ok(boostLifetimes[0].elapsedVideoRefreshes >= 1020, "Paused Overdrive lasts longer in real refreshes, retaining exactly 900 active ones");
checks.push("Two normal-input pickups each expire after exactly 900 live gameplay NMIs; pausing preserves the entire remaining duration");
checks.push(
  "Mission 01 defeat restarts Mission 01 and the boot sequence runs on cold reset",
);
for(const mission of [1,2,3,4])for(const phase of ['hit','kill','kill-follow-up'])
  assert.ok(feedbackPictures.has(`mission${mission}-${phase}-feedback`),
    'Hit, kill and follow-up pictures displayed in every mission; accepted wall sparks may add further captures');
for (const number of [1, 2, 3, 4]) {
  assert.ok(
    feedback.some((event) => event.mission === number && event.result === 5),
    "Each mission publishes the kill follow-up X",
  );
}
checks.push(
  "All four missions display hit, kill diamond and follow-up X feedback in complete published pictures",
);
for (const [phase, count] of Object.entries(paletteChecks))
  assert.ok(count > 0, phase + " palette was observed");
checks.push("Red briefing/completion text uses its presentation palette, with white boot/shutdown and white, damage-red, pickup-green, published-shot-orange or countdown-yellow gameplay palettes");
assert.equal(accessCueEvents.length,2,"One authorization cue in each Mission03 deployment, none on reopening");
assert.ok(accessCueEvents.every(e=>e.keycard===1&&e.seen===1));
const report = {
  passed: true,
  romSHA256: createHash("sha256").update(rom).digest("hex"),
  controllerOnly: true,
  mapperCompatibilityFix,
  mapperCorrectionModule: "tests/jsnes_mmc1.mjs",
  region: "NTSC",
  overclock: false,
  frames: frame,
  worldChecks,
  briefingChecks,
  completionChecks,
  paletteChecks,
  coldBootCount,
  revealReport,
  checks,
  transitions,
  completions,
  defeats,
  acceptedShots,
  doorOpeningEvents,
  sideDoorEvents,
  accessCueEvents,
  boostTickChecks,
  boostLifetimes,
  feedback,
  pursuitPath,
  feedbackPictures: [...feedbackPictures],
  captures,
  inputs,
  scope:
    "Full four-mission campaign through controller input, full-screen pixel checks, three death/retry routes, Mission04 timeout/retry and successful extraction, typed ending, exact animated portrait reveal, held/fresh-Start replay, capped held fire, pause and mission replay. ROM and RAM are observed without mutation.",
};
writeFileSync(
  resolve(out, "campaign-controller.json"),
  JSON.stringify(report, null, 2) + "\n",
);
console.log(
  JSON.stringify(
    {
      ...report,
      inputs: inputs.length,
      captures: captures.length,
      feedback: feedback.length,
    },
    null,
    2,
  ),
);
