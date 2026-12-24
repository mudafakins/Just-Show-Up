// What the virtual office looks like: an original little beach house on an island, with a
// cosy studio and lounge in it, the same as the Mac app's OfficeIsland.swift.

import * as cabin from "./officeCabin";
import { type Sky, view } from "./officeCabin";
import { attic, BULBS, capped, roofSnow, snowman, treePicture } from "./officeChristmas";
import { dartboard, fourTable, stand } from "./officeGames";
import { paintRink, pantryParts } from "./officePantry";
import { ARCHWAY, ARMCHAIRS, ARMCHAIRS_LEFT, BOAT, boardAt, CHRISTMAS, COIN_STAND, COUCH, FLOOR_END, FOUR_TABLE, HEARTH, idiv, IH, ILEFT, INDOORS, ITOP, IW, left, LOW_TABLE, PANTRY, PANTRY_PARTS, PIER, POUFS, ROOM_W, shore, SOFAS, TABLE, TABLE_SEATS, tree, WALL_H } from "./officePlan";
import { arcade, boombox, fan, hoop, lamp } from "./officePlay";
import { ACT_SPOTS, campfire, CASTLE, FIREPLACE, log } from "./officeRelax";
import type { Thing } from "./officeShared";
import { CLOSE, resting } from "./officeTable";
import { made as outlined, mix, Pix, type Prop } from "./pix";

export type { Sky } from "./officeCabin";

const HOURS: [number, Sky][] = (() => {
  const night = { top: 0x22327c, bottom: 0x4d6bb4, sea: 0x2f62a0, tint: 0x0a1038, tintAmount: 0.42, night: 1 };
  const morning = { top: 0x86c5ee, bottom: 0xffd9b8, sea: 0x53bfd0, tint: 0xffa070, tintAmount: 0.12, night: 0 };
  const day = { top: 0x55b8f0, bottom: 0xc4eefa, sea: 0x35b9cc, tint: 0xffffff, tintAmount: 0, night: 0 };
  const sunset = { top: 0x7d5fb0, bottom: 0xffa56b, sea: 0x5a8fb8, tint: 0xff6a3c, tintAmount: 0.17, night: 0.25 };
  return [[0, night], [5, night], [6.5, morning], [8.5, day], [16.5, day], [18.5, sunset], [20, night], [24, night]];
})();

export function skyAt(hour: number): Sky {
  const h = Math.min(24, Math.max(0, hour)), i = Math.max(1, HOURS.findIndex(([at]) => at >= h));
  const [h0, a] = HOURS[i - 1], [h1, b] = HOURS[i], t = (h - h0) / (h1 - h0), m = (x: number, y: number) => x + (y - x) * t;
  return { top: mix(a.top, b.top, t), bottom: mix(a.bottom, b.bottom, t), sea: mix(a.sea, b.sea, t),
    tint: mix(a.tint, b.tint, t), tintAmount: m(a.tintAmount, b.tintAmount), night: m(a.night, b.night) };
}

const int = Math.trunc;
const INK = 0x2a1a24, WOOD = 0x9a6238, WOOD_DARK = 0x6e4228, WOOD_LIGHT = 0xc98f56;
const made = (w: number, h: number, draw: (m: Pix) => void) => outlined(w, h, draw, INK);
/** For what's in the rooms: a softer outline. */
const gentle = (w: number, h: number, draw: (m: Pix) => void) => outlined(w, h, draw, line);
export const ISLAND_THEMES = [
  ...(CHRISTMAS ? cabin.themes : [
    { wall: 0xf7f2e9, floor: 0xe8d5b7, rug: 0xf3ede1, accent: 0x9db592 },
    { wall: 0xf7f2e9, floor: 0xe8d5b7, rug: 0xf3ede1, accent: 0xd99a78 },
  ]),
  { wall: 0xf4d27a, floor: 0xe9f1fc, rug: 0xe09a3a, accent: 0xffe08a },
];
// The rooms: warm white, oak and oatmeal, with sage touches in the studio and clay in the lounge.
const line = 0x5c4a3c, oak = 0xd6b588, oakDark = 0xab8659, oakLight = 0xebd4ae, linen = 0xf3ecdf, oat = 0xddd0b9, stone = 0xbfb9ae, char = 0x4a433d;
const sage = 0x93ab87, sageDark = 0x6c8562, clay = 0xcc8765, clayDark = 0xa5644a;
// The boat's and the beach's colours.
const coral = 0xf2543d, cobalt = 0x2f55d4, sun = 0xffc53d, cream = 0xfff4e0, NIGHT = 0x1c1a3a;

/** The beach: snow at Christmas, sand otherwise. */
const beach = CHRISTMAS
  ? { ground: 0xe9f1fc, wet: 0xbdd2ea, light: 0xffffff, dark: 0xcfdef1, shade: 0x5f7fb4, words: 0x9db6d6, damp: 0x9fbcdc }
  : { ground: 0xf2d79c, wet: 0xd9b679, light: 0xffedc2, dark: 0xdcbc80, shade: 0x8a5a3a, words: 0xc9a566, damp: 0xc4a068 };

/** Where the sand ends at the bottom, for a column of the picture. */
function coast(x: number): number { return int(shore(x - ILEFT)) + ITOP; }

/** Where the sand begins down the sides of the house. */
function backShore(x: number): number {
  const edge = (Math.min(x, IW - 1 - x));
  return 214 - int(edge * 1.3);
}

// ------------------------------------------------------------------ Painted once for each time of day

/** Sky, sea, sand and the rooms, without the roof. */
function ground(sky: Sky): Pix {
  const m = new Pix(IW, IH);
  for (let y = 0; y < 74; y++) { m.rect(0, y, IW, 1, mix(sky.top, sky.bottom, y / 74)) }
  for (let y = 74; y < IH; y++) { m.rect(0, y, IW, 1, mix(mix(sky.sea, 0x0a3a6a, 0.35), sky.sea, Math.min(1, (y - 74) / 130))) }
  m.rect(0, 74, IW, 1, mix(sky.bottom, 0xffffff, 0.4));
    // Sun by day, moon by NIGHT
  if (sky.night < 0.6) {
    m.ellipse(46, 24, 13, 13, 0xfff3c0, 0.35); m.ellipse(46, 24, 9, 9, mix(0xfff0a8, 0xff9a5c, Math.min(1, sky.tintAmount * 5)));
  } else {
    m.ellipse(580, 22, 8, 8, 0xf6f2d8); m.ellipse(577, 20, 2, 2, 0xd9d3b4); m.ellipse(583, 25, 1, 1, 0xd9d3b4);
  }
    // The island
  for (let x = 0; x < IW; x++) {
    const from = x < 34 || x > IW - 35 ? backShore(x) : 214, to = coast(x);
    m.rect(x, from, 1, to - from, beach.ground);
    m.rect(x, from, 1, 3, 0xffffff, 0.7);
    m.rect(x, to - 9, 1, 9, beach.wet);
  }
    // Speckles, shells and tufts of grass
  for (let i = 0; i < 330; i++) {
    const x = (i * 197 + 31) % IW, y = 300 + (i * 89) % 118;
    if (y < coast(x) - 10) { m.rect(x, y, 2, 1, i % 3 === 0 ? beach.light : beach.dark) }
  }
  if (CHRISTMAS) { // drifts
    for (const [x, y, r] of [[60, 346, 26], [196, 312, 22], [150, 404, 34], [440, 372, 26], [590, 320, 20], [326, 412, 40], [556, 366, 22], [400, 396, 20]]) { m.ellipse(x, y + 1, r, 4, beach.dark); m.ellipse(x - 1, y - 1, r - 1, 4, 0xf8fbff) }
  }
  for (const [x, y] of CHRISTMAS ? [] : [[150, 408], [424, 370], [268, 412], [560, 352]]) { m.soft(x, y, 5, 4, 0xffffff); m.rect(x + 1, y + 1, 1, 2, 0xf2a3a0); m.rect(x + 3, y + 1, 1, 2, 0xf2a3a0) }
  for (const [x, y] of [[12, 344], [604, 330], [10, 262], [610, 272]]) { for (let k = 0; k < 4; k++) { m.rect(x + k * 3 - 4, y - 4 - k % 2 * 3, 1, 5 + k % 2 * 3, 0x4f9d55) } }

  m.origin(ILEFT, ITOP);
    // Shade under the eaves and round the house
  m.rect(-2, FLOOR_END, 564, 5, beach.shade, 0.35);
  for (const room of INDOORS) { paintRoom(m, room, sky) }
    // The outer walls, and the one between the rooms with its archway
  function post(x: number, w: number, from: number, to: number) { m.rect(x, from, w, to - from, INK); m.rect(x + 1, from, w - 2, to - from, WOOD); m.rect(x + 1, from, 1, to - from, WOOD_LIGHT) }
  post(0, 5, 0, FLOOR_END); post(555, 5, 0, FLOOR_END);
  const arch = ARCHWAY;
  m.rect(277, arch.from, 6, arch.to - arch.from, mix(ISLAND_THEMES[0].floor, 0x6a3c22, 0.18));
  post(277, 6, 0, ARCHWAY.from); post(277, 6, ARCHWAY.to, FLOOR_END);
  for (const y of [ARCHWAY.from - 3, ARCHWAY.to]) { m.soft(274, y, 12, 4, INK); m.rect(275, y + 1, 10, 2, WOOD_LIGHT) }
  if (CHRISTMAS) paintRink(m);
  m.origin(0, 0);
  return m;
}

/** Upright oak slats, for one wall in each room. */
function slats(m: Pix, x: number, w: number) {
  m.rect(x, 0, w, WALL_H, oakDark);
  for (let i = 0; i < w; i += 4) { m.rect(x + i, 0, Math.min(3, w - i), WALL_H, i % 12 === 0 ? mix(oak, oakLight, 0.35) : oak); m.rect(x + i, 0, 1, WALL_H, oakLight, 0.6) }
}

/** A round paper lantern on a cord: 17 wide. */
function lantern(m: Pix, x: number) {
  m.rect(x, 0, 1, 12, line); m.ellipse(x, 20, 9, 8, line); m.ellipse(x, 20, 8, 7, 0xfff6e0);
  for (const [dy, half] of [[-4, 6], [0, 7], [4, 6]]) { m.rect(x - half, 20 + dy, half * 2, 1, 0xe8d9ba) }
  m.ellipse(x - 1, 19, 3, 2, 0xffffff); m.rect(x - 2, 12, 5, 1, oakDark); m.rect(x - 2, 27, 5, 1, oakDark);
}

function paintRoom(m: Pix, room: number, sky: Sky) {
  if (CHRISTMAS) { return cabin.paint(m, room, sky); }
  const t = ISLAND_THEMES[room - 1], x = left(room), w = ROOM_W, wall = WALL_H, deep = FLOOR_END - wall;
  // Pale boards
  const seam = mix(t.floor, 0x6a3c22, 0.13);
  for (let r = 0; r <= deep / 12; r++) {
    const y = wall + r * 12, h = Math.min(12, FLOOR_END - y);
    m.rect(x, y, w, h, [t.floor, mix(t.floor, 0x7a4a2a, 0.04), mix(t.floor, 0xffffff, 0.14)][(r * 5 + room) % 3]);
    m.rect(x, y, w, 1, seam);
    for (let k = 0; k < 4; k++) { m.rect(x + (r * 47 + k * 71 + room * 13) % w, y, 1, h, seam) }
  }
  m.rect(x, wall, w, 5, 0x3a1a10, 0.2); m.rect(x, wall, 3, deep, 0x3a1a10, 0.14);
  if (room === 1) { studioRug(m, x) } else { loungeRug(m, x) }
  // Light through the window
  const glass = room === 1 ? { from: x + 22, wide: 40 } : { from: x + 80, wide: 28 };
  for (let row = 0; row < 80; row++) { m.rect(glass.from + idiv(row, 3), wall + row, glass.wide, 1, 0xfff2c0, 0.2 * (1 - sky.night) * (1 - row / 80)) }

  // The wall: warm white, with oak slats behind the board (studio) or the dartboard (lounge)
  m.rect(x, 0, w, wall, t.wall); m.rect(x, 0, w, 3, line, 0.25);
  if (room === 1) { slats(m, x + 152, 120) } else { slats(m, x, 74) }
  m.rect(x, wall - 5, w, 5, linen); m.rect(x, wall - 5, w, 1, oat); m.rect(x, wall - 1, w, 1, line);
  if (room === 1) { studioWall(m, x, sky) } else { loungeWall(m, x, sky) }
  lantern(m, x + (room === 1 ? 261 : 257));

  // The room's name, on a hanging sign
  const sx = x + (room === 1 ? 73 : 77);
  m.rect(sx + 6, 4, 1, 6, line); m.rect(sx + 27, 4, 1, 6, line);
  m.soft(sx, 10, 34, 13, line); m.soft(sx + 1, 11, 32, 11, oakLight);
  m.text(`ROOM ${room}`, sx + 6, 14, char);

  // The board, framed; what's on it is drawn live
  const b = boardAt(room);
  m.soft(b.x - 3, b.y - 3, b.w + 6, b.h + 6, line); m.rect(b.x - 2, b.y - 2, b.w + 4, b.h + 4, room === 1 ? linen : oak);
  if (room === 2) { m.rect(b.x + 30, b.y + b.h + 2, 34, 3, line); for (const [i, c] of [clay, linen, stone].entries()) { m.rect(b.x + 34 + i * 9, b.y + b.h + 1, 6, 2, c) } }
}

function studioWall(m: Pix, x: number, sky: Sky) {
  // A big studio window in oak
  m.rect(x + 18, 10, 48, 44, line); m.rect(x + 19, 11, 46, 42, oak);
  for (let y = 13; y < 51; y++) { m.rect(x + 21, y, 42, 1, view(sky, y, 13, 51)) }
  m.soft(x + 26, 18, 13, 4, 0xffffff, 0.85); m.rect(x + 48, 34, 1, 5, 0xffffff); m.rect(x + 45, 35, 3, 3, 0xffffff); m.rect(x + 44, 39, 8, 1, coral); // a far sail
  m.rect(x + 41, 11, 2, 42, oak); m.rect(x + 19, 27, 46, 2, oak); m.rect(x + 16, 53, 52, 3, line); m.rect(x + 17, 53, 50, 2, oakLight);
  // One quiet print: a sun over hills, in a few lines
  m.rect(x + 125, 24, 22, 29, line); m.rect(x + 126, 25, 20, 27, oak); m.rect(x + 127, 26, 18, 25, 0xfffcf5);
  m.ellipse(x + 138, 34, 3, 3, sage);
  for (let i = 0; i < 14; i++) { const up = int(3 * Math.sin(i / 13 * Math.PI)); m.rect(x + 129 + i, 43 - up, 1, 1, char); m.rect(x + 129 + i, 46 - idiv(up, 2), 1, 1, stone) }
}

function loungeWall(m: Pix, x: number, sky: Sky) {
  // A round window in oak
  m.ellipse(x + 94, 43, 17, 17, line); m.ellipse(x + 94, 43, 16, 16, oak);
  for (let dy = -13; dy <= 13; dy++) { const half = int(Math.sqrt((13 * 13 - (dy * dy)))); m.rect(x + 94 - half, 43 + dy, half * 2, 1, view(sky, 43 + dy, 30, 57)) }
  m.rect(x + 93, 29, 2, 28, oak); m.rect(x + 80, 42, 28, 2, oak);
}

/** Room 1: plain oatmeal with a thin border and a short fringe. */
function studioRug(m: Pix, x: number) {
  const c = ISLAND_THEMES[0].rug;
  m.rect(x + 32, 118, 208, 82, 0x3a1a10, 0.14); m.rect(x + 32, 116, 208, 82, c);
  for (let y = 118; y < 197; y += 3) { m.rect(x + 33, y, 206, 1, oat, 0.45) }
  for (const [dx, dy, w, h] of [[36, 120, 200, 1], [36, 193, 200, 1], [36, 120, 1, 74], [235, 120, 1, 74]]) { m.rect(x + dx, dy, w, h, sage) }
  for (let i = 0; i < 80; i += 4) { m.rect(x + 29, 117 + i, 3, 2, linen); m.rect(x + 240, 117 + i, 3, 2, linen) }
}

/** Room 2: the same, round, under the lounge. */
function loungeRug(m: Pix, x: number) {
  m.ellipse(x + 209, 154, 60, 42, 0x3a1a10, 0.14);
  for (const [rx, ry, c] of [[60, 42, oat], [58, 41, ISLAND_THEMES[1].rug], [53, 37, clay], [52, 36, ISLAND_THEMES[1].rug], [34, 22, oat], [33, 21, ISLAND_THEMES[1].rug]]) { m.ellipse(x + 209, 152, rx, ry, c) }
}

/** Sloped tiles with a round attic window: drawn after the clouds, so they pass behind. */
function roof(sky: Sky): Pix {
  const m = new Pix(IW, 50), tile = 0xc9503f, light = 0xe8745a, dark = 0x96362f;
  for (let y = 14; y < 47; y++) {
    const inset = 108 - idiv((y - 14) * 90, 32), row = idiv(y - 14, 6);
    m.rect(inset, y, IW - inset * 2, 1, (y - 14) % 6 === 5 ? dark : (y - 14) % 6 === 0 ? light : tile);
    for (let x = inset + 4 + row % 2 * 6; x < IW - inset - 2; x += 12) { m.rect(x, y, 1, 1, dark) }
  }
  m.rect(104, 12, IW - 208, 4, dark); m.rect(104, 11, IW - 208, 2, light);
  if (CHRISTMAS) { roofSnow(m) }
  m.rect(16, 45, IW - 32, 4, 0xfff4e0); m.rect(16, 48, IW - 32, 1, INK);
    // Attic
  for (let y = 0; y < 12; y++) { m.rect(312 - 8 - y * 2, 3 + y, 16 + y * 4, 1, y % 4 === 3 ? dark : tile) }
  m.rect(288, 15, 48, 28, INK); m.rect(289, 15, 46, 27, 0xfff4e0); m.rect(286, 14, 52, 2, dark);
  m.ellipse(312, 28, 10, 10, INK); m.ellipse(312, 28, 9, 9, WOOD_LIGHT);
  m.ellipse(312, 28, 7, 7, mix(0x9fdcf0, 0xffd873, sky.night)); m.rect(311, 21, 2, 15, WOOD_LIGHT); m.rect(305, 27, 15, 2, WOOD_LIGHT);
  if (CHRISTMAS) { attic(m) }
    // A weather vane shaped like a fish
  m.rect(160, 2, 1, 10, INK); m.soft(154, 1, 10, 5, 0xe9d9b0); m.rect(164, 0, 3, 2, 0xe9d9b0); m.rect(164, 4, 3, 2, 0xe9d9b0); m.rect(156, 2, 1, 1, INK);
  return m.outlined(INK);
}

// ------------------------------------------------------------------ Furniture, at the same spots as the office's

function buildProps(): Prop[] {
  const all: Prop[] = [];
  const add = (pic: Pix, x: number, top: number, y: number, use?: Thing) => all.push({ pic, x, top, y, use });
  const floor = FLOOR_END, front = floor - 18;
  const xmas = CHRISTMAS, pantry = pantryParts();
  for (const room of INDOORS) {
    const x = left(room), uses: Thing[] = [{ k: "coffee", n: room }, { k: "drink", n: room }, { k: "snacks", n: room }];
    for (const wx of [x, x + 152]) add(xmas ? cabin.frontWall() : frontWall(room), wx, floor - 19, floor);
    add(xmas ? cabin.lamp() : lamp(), x + 1, 52, 94, { k: "lamp", n: room });
    add(fan(), x + 255, 52, 94, { k: "fan", n: room });
    uses.forEach((use, part) => add(pantry[part], x + PANTRY.x + PANTRY_PARTS[part], PANTRY.y, front, use));
  }
  const x1 = left(1), x2 = left(2);
  // Room 1
  add(xmas ? cabin.shelf(1) : shelf(1), x1 + 196, front - 38, front, xmas ? { k: "shelf" } : undefined);
  add(hoop(), x1 + 76, 38, 73, { k: "hoop", n: 1 });
  add(xmas ? cabin.printer() : plotter(), x1 + 20, 60, 97);
  add(xmas ? cabin.drawers() : cabinets(), x1 + 138, 70, 99, xmas ? { k: "train" } : undefined);
  add(xmas ? cabin.sack() : olive(), x1 + 235, xmas ? 67 : 57, 98);
  add(xmas ? cabin.desk() : bigTable(), x1 + TABLE.x - 1, TABLE.y - 5, TABLE.y + TABLE.h);
  TABLE_SEATS.forEach((s, i) => {
    add(xmas ? cabin.stool(i, false) : stool(i % 2 === 0 ? 0xeee5d5 : 0xcfc9be, false), x1 + s - 10, TABLE.y - 13, TABLE.y - 5);
    add(xmas ? cabin.stool(i + 1, true) : stool(i % 2 === 0 ? 0xcfc9be : 0xeee5d5, true), x1 + s - 10, 171, 182);
  });
  add(stand(), x1 + COIN_STAND, front - 28, front - 1, { k: "game", game: "coin", n: 1 });
  // Room 2
  add(dartboard(), x2 + 20, 9, 73, { k: "game", game: "darts", n: 2 });
  add(arcade(), x2 + 74, 58, 98, { k: "arcade" });
  add(xmas ? cabin.couch(true) : couch(true), x2 + COUCH.x - 1, COUCH.y - 14, COUCH.y + 4);
  add(xmas ? cabin.couchArm() : couchArm(true), x2 + COUCH.x - 1, COUCH.y + 49, COUCH.y + 61);
  ARMCHAIRS.forEach((y, i) => {
    const chair = armchair(xmas ? cabin.GREEN : i === 0 ? 0xeee5d5 : 0xe3cdb8, xmas ? 0xf0e4cd : i === 0 ? clay : linen);
    add(chair.back, x2 + ARMCHAIRS_LEFT - 1, y - 26, y - 16);
    add(chair.arm, x2 + ARMCHAIRS_LEFT - 1, y + 5, y + 15);
  });
  add(resting(), CLOSE.x, CLOSE.y, 189, { k: "game", game: "tableTennis", n: 2 });
  POUFS.forEach((p, i) => add(xmas ? cabin.pouf(i) : pouf(i === 0 ? 0xeee5d5 : 0xdcb79f), x2 + p - 10, 123, 125));
  add(xmas ? cabin.lowTable() : lowTable(), x2 + LOW_TABLE.x - 1, 137, 164, xmas ? { k: "lowTable" } : undefined);
  if (xmas) add(cabin.fireplace(), x2 + HEARTH.x - 2, 65, 100, { k: "hearth" });
  add(fourTable(), x2 + FOUR_TABLE, front - 44, front - 1, { k: "game", game: "four", n: 2 });
  // Room 3
  for (const [i, s] of SOFAS.entries()) {
    add(capped(parasol(i), 3), s[0] + 5, s[1] - 24, s[1] + 15);
    add(deckChairs(i), s[0] - 3, s[1] - 6, s[1] + 17, { k: "sofa", n: i });
  }
  const fire = FIREPLACE, castle = CASTLE;
  add(campfire(), fire.x - 17, fire.y - 17, fire.y + 1, { k: "relax", act: "fire" });
  for (const s of ACT_SPOTS.fire) { add(log(), s.x - 9, s.y - 1, s.y) }
  add(new Pix(1, 1), castle.x - 1, castle.y - 2, castle.y + 1, { k: "relax", act: "castle" });
  add(boombox(), 350, 294, 330, { k: "music", n: 3 });
  add(capped(signpost(), 1), 350, 262, 297);
  add(hammock(), 506, 262, 300, { k: "bed" });
  if (CHRISTMAS) {
    add(snowman(), 82, 250, 285);
    for (let room = 1; room <= 3; room++) { const at = tree(room); add(room === 3 ? treePicture() : cabin.tree(), at.x, at.y, at.y + (room === 3 ? 39 : 61), { k: "tree", n: room }) }
  }
  add(capped(drinks(), 3), 0, 240, 285, { k: "drink", n: 3 });
  add(capped(palm(false), 1), -34, 62, 288);
  add(capped(palm(true), 1), 534, 76, 300);
    // The boat: what's behind the people in it, and the side in front of them.
  add(boatInside(), BOAT.x, 372, 376, { k: "boat" });
  add(boatSide(), BOAT.x, 394, 412, { k: "boat" });
  return all.sort((a, b) => a.y - b.y);
}

/** Room 1's table for eight, 174 × 46: light oak, with a little work on it. */
const bigTable = () => gentle(174, 46, (m) => {
  for (const x of [8, 60, 110, 161]) { m.rect(x, 28, 5, 14, oakDark); m.rect(x, 28, 2, 14, oak) }
  m.rect(4, 40, 166, 3, 0x3a1a10, 0.18);
  m.soft(1, 6, 172, 25, oakLight); m.rect(1, 27, 172, 4, oakDark); m.rect(4, 6, 166, 1, 0xfbeacb);
  for (const [y, from, wide] of [[12, 24, 40], [19, 88, 52], [24, 30, 70], [10, 130, 28]]) { m.rect(from, y, wide, 1, oak, 0.7) }; // the grain
  for (const [i, s] of TABLE_SEATS.entries()) { // an open laptop, seen from behind
    const x = s - TABLE.x + 1;
    m.soft(x - 9, 8, 18, 11, line); m.soft(x - 8, 8, 16, 9, [0xe3e0da, 0xc6c2ba][i % 2]); m.ellipse(x, 12, 1, 1, 0xffffff); m.rect(x - 10, 18, 20, 1, line);
    m.rect(x - 7, 23, 14, 3, 0xfffcf5); m.rect(x - 6, 24, 9, 1, i === 1 ? sage : stone); // a sheet for whoever sits opposite
  }
  // Between them: swatches, a pot of pencils, a sketchbook, a mug and a plant
  for (const [i, c] of [sageDark, sage, 0xc3d2b9, linen].entries()) { m.rect(40 + i * 2, 10 + i % 2, 3, 9, c) }
  m.rect(3, 12, 7, 8, stone); for (let i = 0; i < 3; i++) { m.rect(4 + i * 2, 7 + i % 2, 1, 5, [oakDark, char, sageDark][i]) }
  m.rect(79, 10, 13, 10, char); m.rect(80, 11, 11, 8, 0xfffcf5); m.rect(82, 13, 7, 1, stone); m.rect(82, 15, 5, 1, stone);
  m.rect(119, 13, 5, 6, sage); m.rect(124, 14, 2, 3, sage); m.rect(120, 13, 3, 1, 0x6e4228);
  m.rect(161, 14, 8, 6, linen); m.rect(161, 18, 8, 2, oat); m.ellipse(165, 11, 4, 4, sageDark); m.rect(164, 7, 1, 4, 0xa9c59a); m.rect(162, 10, 2, 1, 0xa9c59a);
});

/** 20 × 16, in cloth on oak legs; seen from behind it has a backrest. */
function stool(c: number, back: boolean): Pix {
  return gentle(20, 16, (m) => {
    const deep = mix(c, 0x6a5444, 0.3);
    if (back) { m.rect(4, 11, 2, 4, oakDark); m.rect(14, 11, 2, 4, oakDark); m.soft(2, 2, 16, 10, c); m.rect(4, 3, 12, 1, 0xffffff, 0.5); m.rect(2, 10, 16, 2, deep) }
    else { m.soft(1, 2, 18, 11, deep); m.soft(1, 1, 18, 9, c); m.rect(4, 2, 12, 1, 0xffffff, 0.5) }
  });
}

/** Cream over pale oak boards. */
function frontWall(room: number): Pix {
  const m = new Pix(120, 19);
  m.rect(0, 0, 120, 19, line); m.rect(0, 1, 120, 4, linen); m.rect(0, 6, 120, 12, oak);
  for (let x = 0; x < 120; x += 6) { m.rect(x, 7, 1, 11, oakDark, 0.55); m.rect(x + 1, 7, 1, 11, oakLight, 0.6) }
  m.rect(0, 6, 120, 1, line, 0.35); m.rect(0, 5, 120, 1, room === 1 ? sage : clay);
  return m;
}

/** An olive tree in a pale pot: 20 × 42. */
const olive = () => gentle(20, 42, (m) => {
  m.rect(9, 18, 2, 15, oakDark); m.rect(7, 20, 2, 1, oakDark); m.rect(11, 16, 2, 1, oakDark);
  for (const [x, y, rx, ry] of [[10, 8, 6, 5], [5, 13, 4, 4], [14, 14, 4, 4], [9, 16, 4, 3]]) { m.ellipse(x, y, rx, ry, sageDark) }
  for (let i = 0; i < 26; i++) { const x = 2 + i * 7 % 16, y = 4 + i * 5 % 14; if (Math.hypot(x - 10, y - 11) < 7) { m.rect(x, y, 2, 1, i % 3 === 0 ? 0xc3d2b9 : sage) } }
  m.rect(4, 31, 12, 2, 0xfffaf0); m.soft(5, 33, 10, 8, linen); m.rect(12, 33, 2, 7, oat);
});

/** Room 1's large printer, a poster coming out of it: 52 × 38. */
const plotter = () => gentle(52, 38, (m) => {
  for (const x of [5, 44]) { m.rect(x, 18, 3, 18, oak); m.rect(x, 18, 1, 18, oakLight) }
  m.rect(3, 34, 8, 2, oakDark); m.rect(41, 34, 8, 2, oakDark);
  m.soft(1, 4, 50, 14, 0xfdfbf6); m.rect(1, 14, 50, 4, 0xd8d2c7); m.rect(3, 7, 34, 3, char); m.rect(41, 8, 6, 2, sage); m.rect(3, 1, 44, 3, 0xe9e3d8); m.rect(10, 1, 30, 1, 0xffffff);
  m.rect(10, 16, 32, 19, 0xfffcf5); m.ellipse(26, 25, 6, 6, 0xc3d2b9); m.rect(17, 28, 18, 1, char); m.rect(19, 31, 14, 1, stone); m.rect(10, 34, 32, 1, oat);
});

/** Oak drawers for large paper, with rolls and a cutting mat on top: 96 × 29. */
const cabinets = () => gentle(96, 29, (m) => {
  for (let i = 0; i < 3; i++) {
    const x = 1 + i * 31;
    m.rect(x, 7, 32, 20, oakDark);
    for (let k = 0; k < 4; k++) { m.rect(x + 1, 8 + k * 5 - idiv(k, 3), 30, 4, oak); m.rect(x + 1, 8 + k * 5 - idiv(k, 3), 30, 1, oakLight); m.rect(x + 13, 10 + k * 5 - idiv(k, 3), 6, 1, line) }
  }
  m.rect(1, 5, 94, 3, oakLight); m.rect(3, 26, 4, 2, line); m.rect(89, 26, 4, 2, line);
  m.rect(6, 2, 24, 3, 0xffffff); m.rect(6, 4, 24, 1, oat); m.ellipse(30, 3, 1, 1, stone); m.rect(62, 3, 22, 2, sageDark); m.rect(64, 3, 18, 1, sage);
});

/** Books and boxes, in the front corner of a room: 42 × 39. */
function shelf(room: number): Pix {
  return gentle(42, 39, (m) => {
    const accent = room === 1 ? [sage, sageDark] : [clay, clayDark], books = [linen, stone, accent[0], 0xfffcf5, oat, accent[1], char];
    m.rect(1, 3, 40, 34, oak); m.rect(1, 3, 40, 2, oakLight);
    for (const [r, y] of [6, 16, 26].entries()) {
      m.rect(3, y, 36, 9, 0x8a6d4c);
      let x = 4, i = r * 5 + room;
      while (x < 34) {
        if (i % 6 === 4) { m.ellipse(x + 3, y + 5, 3, 3, books[(i + 2) % 7]); x += 9 }
        else { const w = 2 + i % 3, h = 6 + i % 3; m.rect(x, y + 9 - h, w, h, books[i % 7]); x += w + 1 }
        i += 1;
      }
    }
    m.rect(6, 1, 5, 2, sage); m.rect(28, 0, 7, 3, linen);
  });
}

/** A linen sofa from the side, its seat to the right (or left): 32 × 78, without its front arm. */
function couch(mirrored: boolean): Pix {
  const c = mirrored ? 0xcfc9be : 0xeee5d5, deep = mix(c, 0x6a5444, 0.32), light = mix(c, 0xffffff, 0.4);
  const m = gentle(32, 78, (m) => {
    m.soft(1, 1, 30, 14, deep); m.soft(1, 1, 30, 11, c); m.rect(4, 2, 24, 1, light); // the far arm
    m.rect(1, 10, 11, 62, deep); m.soft(1, 6, 10, 62, c); m.rect(3, 8, 2, 56, light); // the back
    for (const y of [16, 42]) { m.soft(10, y, 21, 26, deep); m.soft(10, y, 21, 23, light); m.rect(12, y + 1, 17, 1, 0xffffff, 0.6) }
    m.soft(9, 20, 6, 13, mirrored ? linen : clay); m.rect(10, 26, 4, 1, mirrored ? clay : linen);
    if (mirrored) { m.rect(1, 48, 12, 14, clay); for (let x = 1; x < 13; x += 3) { m.rect(x, 48, 1, 14, 0xe3b195) } for (let x = 2; x < 13; x += 2) { m.rect(x, 62, 1, 2, clay) } }; // a throw
  });
  return mirrored ? m.flipped() : m;
}
function couchArm(mirrored: boolean): Pix {
  const c = mirrored ? 0xcfc9be : 0xeee5d5;
  return gentle(32, 14, (m) => {
    m.soft(1, 1, 30, 12, mix(c, 0x6a5444, 0.32)); m.soft(1, 1, 30, 10, c); m.rect(4, 2, 24, 1, 0xffffff, 0.6); m.rect(3, 11, 4, 2, oakDark); m.rect(25, 11, 4, 2, oakDark);
  });
}

function pouf(c: number): Pix {
  return gentle(20, 17, (m) => {
    m.soft(1, 3, 18, 12, mix(c, 0x6a5444, 0.3)); m.soft(1, 1, 18, 11, c);
    for (const x of [5, 10, 14]) { m.rect(x, 2, 1, 11, mix(c, 0x6a5444, 0.18)) }
    m.rect(5, 2, 9, 1, 0xffffff, 0.5);
  });
}

/** 50 × 28: a round oak table with a bonsai, a book and a candle. */
const lowTable = () => gentle(50, 28, (m) => {
  for (const x of [10, 24, 37]) { m.rect(x, 16, 3, 10, oakDark) }
  m.ellipse(25, 13, 24, 10, oakDark); m.ellipse(25, 11, 24, 10, oakLight); m.rect(12, 16, 22, 1, oak, 0.7);
  m.rect(8, 9, 13, 8, stone); m.rect(8, 9, 12, 7, 0xfffcf5); m.rect(10, 11, 7, 1, clay); m.rect(10, 13, 5, 1, stone);
  m.rect(30, 13, 12, 3, char); m.rect(31, 13, 10, 1, 0x6a5444); m.rect(35, 8, 2, 5, 0x7a5a3c); m.rect(33, 8, 2, 1, 0x7a5a3c);
  m.ellipse(37, 5, 5, 3, sageDark); m.ellipse(31, 7, 3, 2, sageDark); m.rect(34, 3, 5, 1, sage); m.rect(29, 6, 3, 1, sage);
  m.rect(24, 5, 3, 7, linen); m.rect(25, 3, 1, 2, sun);
});

/** An armchair facing right: 32 × 32 behind whoever sits in it, and the arm in front of them. */
function armchair(c: number, cushion: number): { back: Pix; arm: Pix } {
  const deep = mix(c, 0x2a1a14, 0.32), light = mix(c, 0xffffff, 0.22);
  const back = gentle(32, 32, (m) => {
    m.soft(1, 1, 30, 10, deep); m.soft(1, 1, 30, 8, c); m.rect(4, 2, 24, 1, light);
    m.rect(1, 7, 11, 24, deep); m.soft(1, 3, 10, 27, c); m.rect(3, 5, 2, 22, light);
    m.soft(10, 9, 21, 22, deep); m.soft(10, 9, 21, 19, light); m.rect(12, 10, 17, 1, 0xffffff, 0.45);
    m.soft(9, 12, 6, 12, cushion); m.rect(10, 17, 4, 1, deep, 0.5);
  });
  const arm = gentle(32, 12, (m) => {
    m.soft(1, 1, 30, 10, deep); m.soft(1, 1, 30, 8, c); m.rect(4, 2, 24, 1, light); m.rect(3, 9, 4, 2, oakDark); m.rect(25, 9, 4, 2, oakDark);
  });
  return { back, arm };
}

const signpost = () => made(38, 36, (m) => {
  m.rect(17, 14, 4, 21, WOOD); m.rect(17, 14, 1, 21, WOOD_LIGHT);
  m.soft(1, 3, 35, 13, WOOD_LIGHT); m.rect(2, 13, 33, 2, WOOD); m.text("ROOM 3", 7, 6, 0x4a2a1c);
});

/** The boat's far side, its benches and its mast with lights: 156 × 34. The people sit in front of it. */
const boatInside = () => made(156, 34, (m) => {
  for (let x = 0; x < 154; x++) { const q = Math.abs(x - 77) / 77, up = int(7 * q * q * q); m.rect(1 + x, 9 - up, 1, 24 + up - int(6 * q), 0x6e4228); m.rect(1 + x, 9 - up, 1, 3, cream) }
  m.rect(8, 16, 138, 5, WOOD_LIGHT); m.rect(8, 20, 138, 1, WOOD);
  m.rect(18, 27, 118, 4, WOOD_LIGHT);
});
/** Its near side, striped, with a string of lights: 156 × 27. */
const boatSide = () => made(156, 27, (m) => {
  for (let x = 0; x < 154; x++) {
    const q = Math.abs(x - 77) / 77, up = int(9 * q * q * q), low = int(9 * q * q * q * q);
    for (let y = 9 - up; y < 26 - low; y++) { m.rect(1 + x, y, 1, 1, y < 12 - up ? cream : y < 19 - idiv(up, 2) ? coral : cobalt) }
  }
  for (let i = 0; i < 4; i++) { m.ellipse(38 + i * 27, 16, 3, 3, cream); m.ellipse(38 + i * 27, 16, 2, 2, i % 2 === 0 ? sun : NIGHT) }
  if (CHRISTMAS) { for (let i = 0; i < 17; i++) { m.rect(8 + i * 9 - 1, 10 + (i % 2) * 2 - (i < 2 || i > 14 ? 3 : 0), 2, 2, BULBS[i % 4]) } }
});

function fronds(m: Pix, cx: number, cy: number, length: number) {
  for (const [n, a] of [-2.9, -0.25, -2.35, -0.8, 2.85, 0.3, -1.6].entries()) {
    for (let i = 0; i < length; i++) {
      const d = i, x = cx + int(Math.cos(a) * d), y = cy + int(Math.sin(a) * d * 0.75 + d * d * 0.55 / length);
      const thick = Math.max(1, 4 - idiv(i * 4, length));
      m.rect(x, y, 2, thick, n % 2 === 0 ? 0x3f9a58 : 0x55b865);
      if (i % 4 === 1) { m.rect(x, y + thick, 1, 2, 0x2f7d4a) }
      if (i % 3 === 0) { m.rect(x, y, 1, 1, 0x9be08a) }
    }
  }
}

function palm(right: boolean): Pix {
  const m = made(58, 226, (m) => {
    for (let y = 0; y < 190; y++) {
      const x = 16 + int(9 * Math.sin(y / 190 * 1.7));
      m.rect(x, 34 + y, 7 + idiv(y, 60), 1, y % 9 < 2 ? 0x8a5a34 : 0xb98050); m.rect(x, 34 + y, 2, 1, 0xd3a06a);
    }
    fronds(m, 20, 30, 27);
    m.ellipse(17, 36, 3, 3, 0x7a4a2a); m.ellipse(24, 37, 3, 3, 0x8a5a34);
  });
  return right ? m.flipped() : m;
}

const hammock = () => made(52, 40, (m) => {
  m.rect(3, 6, 4, 31, 0x8a5a34); m.rect(45, 6, 4, 31, 0x8a5a34); m.rect(3, 6, 1, 31, 0xc98f56); m.rect(45, 6, 1, 31, 0xc98f56);
  for (let x = 7; x < 45; x++) {
    const d = (x - 26) / 19, y = 28 - int(14 * d * d);
    m.rect(x, y - (Math.abs(d) > 0.75 ? 0 : 5), 1, Math.abs(d) > 0.75 ? 1 : 9, idiv(x, 4) % 2 === 0 ? 0x3fb0c8 : 0xfff4e0);
  }
  m.soft(13, 16, 9, 6, 0xffd873);
});

function parasol(n: number): Pix {
  const a = n === 0 ? 0xe8505b : 0x3fa0c8;
  return made(56, 42, (m) => {
    m.rect(27, 12, 2, 28, 0xe9d9b0);
    for (let y = 0; y < 14; y++) {
      const half = int(26 * Math.sqrt((1 - Math.pow((13 - y) / 14, 2))));
      for (let x = -half; x < half; x++) { m.rect(28 + x, 3 + y, 1, 1, idiv(idiv(x * 14, Math.max(1, half)) + 14, 4) % 2 === 0 ? a : 0xfff4e0) }
    }
    m.rect(27, 1, 2, 2, a);
  });
}

function deckChairs(n: number): Pix {
  return made(72, 30, (m) => {
    for (const [i, x] of [5, 27, 49].entries()) {
      const c = [0xffb347, 0x4fb8a0, 0xf27a86, 0x5b9fd9][(i + n * 2) % 4];
      m.rect(x, 2, 18, 24, 0xb98050);
      for (let k = 0; k < 8; k++) { m.rect(x + 2, 3 + k * 2, 14, 2, k % 2 === 0 ? c : 0xfff4e0) }
      m.rect(x + 1, 17, 16, 6, c); m.rect(x + 1, 21, 16, 2, mix(c, 0x201030, 0.25)); m.rect(x, 24, 3, 4, 0x8a5a34); m.rect(x + 15, 24, 3, 4, 0x8a5a34);
    }
  });
}

const drinks = () => made(50, 46, (m) => {
  m.rect(4, 12, 3, 32, 0x8a5a34); m.rect(42, 12, 3, 32, 0x8a5a34);
  m.rect(3, 28, 43, 5, 0xc98f56); m.rect(5, 33, 39, 11, 0x9a6238); for (let x = 8; x < 44; x += 5) { m.rect(x, 33, 1, 11, 0x6e4228) }
  m.rect(10, 21, 4, 7, 0xff8a3d); m.rect(12, 17, 1, 4, 0xffffff); m.soft(18, 20, 7, 8, 0x58b368); m.rect(29, 19, 3, 9, 0x7fd4e8); m.rect(35, 22, 4, 6, 0xffd873);
    // Thatched roof
  for (let y = 0; y < 13; y++) { m.rect(12 - y, 2 + y, 25 + y * 2, 1, y % 4 === 3 ? 0xb58c45 : 0xe0bb6a) }
  for (let x = 1; x < 48; x += 3) { m.rect(x, 14, 2, 3, 0xd1a955) }
});

// ------------------------------------------------------------------ Moving things

function clouds(m: Pix, sky: Sky, t: number) {
  if (sky.night > 0.3) {
    for (let i = 0; i < 46; i++) {
      const x = (i * 137 + 11) % IW, y = (i * 53 + 3) % 62;
      if (y > 42 && x > ILEFT - 4 && x < IW - ILEFT + 4) { continue } // not indoors
      m.rect(x, y, 1, 1, 0xffffff, sky.night * (0.55 + 0.45 * Math.sin(t * 1.6 + i)));
    }
  }
  const c = mix(mix(0xffffff, sky.bottom, 0.25), 0x5a6aa8, sky.night * 0.6);
  for (const [i, y] of [3, 18, 33].entries()) {
    const x = int((t * (3 + i) + i * 260) % (IW + 80)) - 60;
    m.soft(x, y + 4, 44, 6, c); m.soft(x + 8, y, 16, 8, c); m.soft(x + 20, y + 2, 14, 6, c);
  }
}

/** Water drawing up the sand and back, with a pier. */
/** `swimmers` are drawn in the water, under the pier. */
function sea(m: Pix, sky: Sky, t: number, bob: number, swimmers: () => void) {
  for (let x = 0; x < IW; x += 2) {
    const d = x, line = coast(x) - 3 + int(3.5 * Math.sin(t * 0.9 + d * 0.012) + 1.5 * Math.sin(t * 1.7 + d * 0.05));
    m.rect(x, line - 3, 2, 3, beach.damp, 0.6);
    m.rect(x, line, 2, IH - line, sky.sea);
    m.rect(x, line, 2, 2, 0xffffff); m.rect(x, line + 6 + int(1.5 * Math.sin(t + d * 0.04)), 2, 1, 0xffffff, 0.4);
    if ((idiv(x, 2) * 7 + int(t * 2)) % 41 < 5) { m.rect(x, 464 + idiv(x, 2) % 3, 2, 1, 0xffffff, 0.35) }
  }
  for (let i = 0; i < 7; i++) { // glints beside the house;
    const y = 92 + i * 17, s = int(3 * Math.sin(t + i));
    m.rect(5 + s + i % 3 * 4, y, 9, 1, 0xffffff, 0.45); m.rect(604 + s - i % 3 * 3, y + 6, 9, 1, 0xffffff, 0.45);
  }
  swimmers();
    // Pier
  const pier = PIER, px = pier.x + ILEFT, py = pier.y + ITOP;
  for (const x of [px - 2, px + pier.w - 2]) { for (let y = py + 14; y < py + 52; y += 18) { m.rect(x, y, 4, 9, WOOD_DARK); m.rect(x, y, 4, 2, CHRISTMAS ? 0xffffff : WOOD_LIGHT) } }
  for (let k = 0; k < 10; k++) { m.rect(px, py + k * 5, pier.w, 5, INK); m.rect(px + 1, py + k * 5, pier.w - 2, 4, k % 2 === 0 ? WOOD_LIGHT : 0xb98050) }
    // The boat's rope
  const by = BOAT.y + ITOP + 48 + bob;
  for (let i = 0; i <= 22; i++) { m.rect(px + pier.w - 1 + i, py + 40 + int(3 * Math.sin(i / 22 * Math.PI)) + idiv((by - py - 40) * i, 22), 1, 1, 0xe9d9b0) }
}

const crab = [["#.......#", "##.o.o.##", ".#######.", "..#####..", ".#.#.#.#."], ["##.....##", ".#.o.o.#.", ".#######.", "..#####..", "#.#...#.#"]];
const turtle = ["....gggg.....", "..ggGgGgg....", ".gGggGggGg.ss", ".ggggggggggso", "..ss....ss..."];
const gull = [["#.....#", ".#...#.", "..###.."], ["..###..", ".#...#.", "#.....#"]];

/** A crab, a turtle: only decoration, so people walk over their path. */
function beachAnimals(m: Pix, t: number) {
  const stamp = (rows: string[], x: number, y: number, flipped: boolean, colours: Record<string, number>) =>
    m.picture(flipped ? rows.map((r) => [...r].reverse().join("")) : rows, x, y, colours);
    // The crab scuttles, stops, and scuttles on: back and forth along the water.
  const lap = t % 60, way = lap < 30 ? lap : 60 - lap;
  const dash = Math.floor(way / 3) * 3 + Math.min(1.2, way % 3) * 2.5;
  const moving = way % 3 < 1.2;
  const cx = 40 + int(dash * 5);
  m.rect(cx, 366, 9, 1, beach.shade, 0.3);
  stamp(crab[moving ? int(t * 10) % 2 : 0], cx, 361, false, { "#": 0xe8503f, o: 0x2a1a24 });
    // The turtle takes its time.
  const slow = t % 240, tx = 410 + int(slow < 120 ? slow * 0.6 : (240 - slow) * 0.6);
  m.rect(tx, 331, 13, 1, beach.shade, 0.3);
  stamp(turtle, tx, 326, slow >= 120, { g: 0x4f9d55, G: 0x8fd07a, s: 0xb9c97a, o: 0x2a1a24 });
}

function gulls(m: Pix, sky: Sky, t: number) {
  if (!(sky.night < 0.7)) { return }
  for (let i = 0; i < 3; i++) {
    const at = (t * 26 + i * 46) % 1500, x = int(at) - 20;
    const y = 9 + i * 7 + int(4 * Math.sin(t * 0.8 + i));
    for (const [r, row] of gull[int(t * 4 + i) % 2].entries()) { for (const [k, ch] of [...row].entries()) if (ch === "#") { m.rect(x + k * 2, y + r * 2, 2, 2, r === 1 ? 0xffffff : 0xf4fbff) } }
  }
}
// ------------------------------------------------------------------ putting it together

let props: Prop[] | undefined;
let still: { key: string; ground: Pix; roof: Pix } | undefined;
export const islandProps = () => (props ??= buildProps());

/** Everything behind the furniture and people. Leaves `m` on the floor plan's own coordinates. */
export function islandBack(m: Pix, sky: Sky, t: number, bob: number, swimmers: () => void) {
  const key = JSON.stringify(sky);
  // The still parts are repainted only when the light changes.
  if (still?.key !== key) still = { key, ground: ground(sky), roof: roof(sky) };
  m.origin(0, 0);
  m.g.drawImage(still.ground.canvas, 0, 0);
  clouds(m, sky, t);
  m.g.drawImage(still.roof.canvas, 0, 0);
  sea(m, sky, t, bob, swimmers);
  m.origin(ILEFT, ITOP);
  beachAnimals(m, t);
}

/** What goes over the furniture and people. */
export function islandFront(m: Pix, sky: Sky, t: number) {
  m.origin(0, 0);
  gulls(m, sky, t);
  m.origin(ILEFT, ITOP);
}
