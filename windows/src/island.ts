// What the virtual office looks like: an original little beach house on an island, with a
// graphic design studio in it, the same as the Mac app's OfficeIsland.swift.

import { ARCHWAY, BOAT, boardAt, CHRISTMAS, COUCHES, FLOOR_END, idiv, IH, ILEFT, INDOORS, ITOP, IW, left, LOW_TABLE, PIER, POUFS, ROOM_W, shore, SOFAS, TABLE, TABLE_SEATS, tree, WALL_H } from "./officePlan";
import { attic, BULBS, capped, garland, roofSnow, snowman, stockings, treePicture, wreath } from "./officeChristmas";
import { dartboard, fourTable, net, stand } from "./officeGames";
import { arcade, boombox, fan, hoop, lamp } from "./officePlay";
import { ACT_SPOTS, campfire, CASTLE, FIREPLACE, log } from "./officeRelax";
import type { Thing } from "./officeShared";
import { made as outlined, mix, Pix, type Prop } from "./pix";

/** What the sky is doing at an hour of the day. `night` is 0 by day and 1 at night. */
export interface Sky { top: number; bottom: number; sea: number; tint: number; tintAmount: number; night: number }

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
export const ISLAND_THEMES = [
  { wall: 0xffc53d, floor: 0xe9d3ae, rug: 0x2f55d4, accent: 0x7fa6ff },
  { wall: 0xff8fae, floor: 0xe6cfae, rug: 0x5b35b5, accent: 0xffb3cb },
  { wall: 0xf4d27a, floor: 0xe9f1fc, rug: 0xe09a3a, accent: 0xffe08a },
];
// The studio's colours.
const coral = 0xf2543d, cobalt = 0x2f55d4, sun = 0xffc53d, leaf = 0x1fa37a, plum = 0x5b35b5, rose = 0xff8fae, cream = 0xfff4e0, NIGHT = 0x1c1a3a;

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
  paintCourt(m);
  m.origin(0, 0);
  return m;
}

/** A quarter of a disc: `corner` 0 to 3 is where its centre is (top left, top right, bottom left, bottom right). */
function quarter(m: Pix, x: number, y: number, size: number, corner: number, c: number) {
  for (let i = 0; i < size; i++) {
    const d = i + 0.5, long = Math.round(Math.sqrt(((size * size) - d * d))), row = corner < 2 ? y + i : y + size - 1 - i;
    m.rect(corner % 2 === 0 ? x : x + size - long, row, long, 1, c);
  }
}

/** Half a disc standing on the foot of the wall. */
function dome(m: Pix, x: number, r: number, c: number) {
  for (let i = 0; i < r; i++) { const half = Math.round(Math.sqrt(((r * r) - Math.pow(i + 0.5, 2)))); m.rect(x - half, WALL_H - 1 - i, half * 2, 1, c) }
}

function paintRoom(m: Pix, room: number, sky: Sky) {
  const t = ISLAND_THEMES[room - 1], x = left(room), w = ROOM_W, wall = WALL_H, deep = FLOOR_END - wall;
    // Pale boards
  const seam = mix(t.floor, 0x6a3c22, 0.13);
  for (let r = 0; r <= idiv(deep, 12); r++) {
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

    // The wall, in big shapes
  m.rect(x, 0, w, wall, t.wall);
  if (room === 1) {
    dome(m, x + 90, 50, coral);
    m.rect(x + 122, 0, 150, wall, cobalt);
    quarter(m, x + 232, wall - 40, 40, 3, rose); quarter(m, x + 122, 0, 28, 0, sun);
  } else {
    m.rect(x, 0, 74, wall, plum);
    for (const [r, c] of [[44, coral], [32, sun], [20, cream]]) { dome(m, x + 124, r, c) }
    m.rect(x + 136, 0, 136, wall, leaf);
    quarter(m, x + 228, 0, 44, 1, sun);
  }
  m.rect(x, 0, w, 3, NIGHT, 0.5);
  m.rect(x, wall - 5, w, 5, cream); m.rect(x, wall - 1, w, 1, INK);
  if (room === 1) { studioWall(m, x, sky) } else { loungeWall(m, x, sky) }

    // The room's name, on a hanging sign
  const sx = x + (room === 1 ? 73 : 77);
  m.rect(sx + 6, 4, 1, 6, NIGHT); m.rect(sx + 27, 4, 1, 6, NIGHT);
  m.soft(sx, 10, 34, 13, NIGHT); m.soft(sx + 1, 11, 32, 11, cream);
  m.text(`ROOM ${room}`, sx + 6, 14, NIGHT);

    // The board, framed; what's on it is drawn live
  const b = boardAt(room);
  m.soft(b.x - 3, b.y - 3, b.w + 6, b.h + 6, NIGHT); m.rect(b.x - 2, b.y - 2, b.w + 4, b.h + 4, room === 1 ? 0xffffff : cream);
  if (room === 2) { m.rect(b.x + 30, b.y + b.h + 2, 34, 3, NIGHT); for (const [i, c] of [coral, cobalt, leaf].entries()) { m.rect(b.x + 34 + i * 9, b.y + b.h + 1, 6, 2, c) } }
  if (CHRISTMAS) { garland(m, x + 2, w - 4) }
}

/** The view: sky and sea, in whatever shape the window is. */
function view(sky: Sky, y: number, from: number, to: number): number {
  const line = from + idiv((to - from) * 6, 10);
  return y < line ? mix(sky.top, sky.bottom, (y - from) / (line - from)) : mix(sky.sea, 0x0a3a6a, 0.25 * (to - y) / (to - line));
}

function studioWall(m: Pix, x: number, sky: Sky) {
    // A big studio window
  m.rect(x + 18, 10, 48, 44, NIGHT); m.rect(x + 19, 11, 46, 42, 0xffffff);
  for (let y = 13; y < 51; y++) { m.rect(x + 21, y, 42, 1, view(sky, y, 13, 51)) }
  m.soft(x + 26, 18, 13, 4, 0xffffff, 0.85); m.rect(x + 48, 34, 1, 5, 0xffffff); m.rect(x + 45, 35, 3, 3, 0xffffff); m.rect(x + 44, 39, 8, 1, coral) // a far sail;
  m.rect(x + 41, 11, 2, 42, 0xffffff); m.rect(x + 19, 27, 46, 2, 0xffffff); m.rect(x + 16, 53, 52, 3, NIGHT); m.rect(x + 17, 53, 50, 2, cream);
    // Pin-up wall: two posters and a strip of swatches
  m.rect(x + 127, 8, 22, 27, NIGHT); m.rect(x + 128, 9, 20, 25, cream); m.ellipse(x + 138, 18, 7, 7, coral); m.rect(x + 128, 24, 20, 10, sun); quarter(m, x + 128, 24, 10, 2, NIGHT);
  m.rect(x + 127, 38, 22, 20, NIGHT); m.rect(x + 128, 39, 20, 18, rose); for (let i = 0; i < 4; i++) { m.rect(x + 130 + i * 5, 41 + i * 3, 3, 14 - i * 3, i % 2 === 0 ? cobalt : cream) }
  for (const [i, c] of [coral, sun, leaf, cream, plum].entries()) { m.rect(x + 127 + i * 5, 61, 4, 5, c) }
}

function loungeWall(m: Pix, x: number, sky: Sky) {
    // A round window
  m.ellipse(x + 94, 43, 17, 17, NIGHT); m.ellipse(x + 94, 43, 16, 16, cream);
  for (let dy = -13; dy <= 13; dy++) { const half = int(Math.sqrt((13.0 * 13 - (dy * dy)))); m.rect(x + 94 - half, 43 + dy, half * 2, 1, view(sky, 43 + dy, 30, 57)) }
  m.rect(x + 93, 29, 2, 28, cream); m.rect(x + 80, 42, 28, 2, cream);
}

/** Room 1: a chequer of quarter circles under the big table. */
function studioRug(m: Pix, x: number) {
  m.rect(x + 32, 118, 208, 82, 0x3a1a10, 0.22); m.rect(x + 32, 116, 208, 82, cobalt);
  const colours = [coral, sun, cream, rose, leaf];
  for (let r = 0; r < 3; r++) { for (let c = 0; c < 8; c++) {
    const i = r * 8 + c, px = x + 34 + c * 26 - (c > 0 ? 0 : 0), py = 118 + r * 26;
    if ((r + c) % 2 === 0) { quarter(m, px, py, 24, (i * 7 + r) % 4, colours[(i * 3 + r) % 5]) } else if (i % 3 === 0) { m.ellipse(px + 12, py + 12, 7, 7, colours[(i + 2) % 5]) }
  } }
  for (let i = 0; i < 80; i += 4) { m.rect(x + 29, 117 + i, 3, 2, cream); m.rect(x + 240, 117 + i, 3, 2, cream) }
}

/** Room 2: one big rainbow of rings. */
function loungeRug(m: Pix, x: number) {
  m.ellipse(x + 136, 162, 104, 46, 0x3a1a10, 0.22);
  for (const [i, c] of [plum, coral, sun, cream, rose, plum].entries()) { m.ellipse(x + 136, 160, 104 - i * 15, 46 - i * 7, c) }
}

/** Swept clear of snow, seen from the near end. */
function paintCourt(m: Pix) {
  const from = 272, to = 358, line = 0xffffff;
  function half(y: number): number { return 42 + idiv((y - from) * 20, to - from); }
  for (let y = from - 6; y < to + 7; y++) { const h = half(y) + 14; m.rect(280 - h, y, h * 2, 1, mix(beach.dark, 0x4a8f9a, 0.35)) }
  for (let y = from; y < to; y++) { const h = half(y); m.rect(280 - h, y, h * 2, 1, idiv(y - from, 11) % 2 === 0 ? 0x2f9c8a : 0x37a895); m.rect(280 - h, y, 2, 1, line); m.rect(278 + h, y, 2, 1, line); m.rect(280 - idiv(h * 3, 4), y, 1, 1, line); m.rect(279 + idiv(h * 3, 4), y, 1, 1, line) }
  for (const y of [from, to - 2]) { m.rect(280 - half(y), y, half(y) * 2, y === from ? 1 : 2, line) }
  for (const y of [290, 332]) { m.rect(280 - idiv(half(y) * 3, 4), y, idiv(half(y) * 3, 2), 1, line) }
  m.rect(279, 290, 1, 42, line);
  if (CHRISTMAS) { for (let i = 0; i < 26; i++) { const y = from - 5 + i * 37 % 97, side = i % 2 === 0 ? 1 : -1; m.ellipse(280 + side * (half(y) + 14 + i % 3), y, 5, 2, 0xf8fbff) } }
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
  for (const room of INDOORS) {
    const x = left(room);
    for (const wx of [x, x + 152]) { add(frontWall(room), wx, floor - 19, floor) }
    add(lamp(), x + 1, 52, 94, { k: "lamp", n: room });
    add(fan(), x + 255, 52, 94, { k: "fan", n: room });
    add(coffeeMachine(), x + 3, front - 38, front, { k: "coffee", n: room });
    add(jug(), x + 17, front - 38, front, { k: "drink", n: room });
    add(shelf(room), x + (room === 1 ? 196 : 184), front - 38, front);
  }
  const x1 = left(1), x2 = left(2);
    // Room 1
  add(hoop(), x1 + 76, 38, 73, { k: "hoop", n: 1 });
  add(plotter(), x1 + 20, 60, 97);
  add(cabinets(), x1 + 138, 70, 99);
  const desk = TABLE;
  add(bigTable(), x1 + desk.x - 1, desk.y - 5, desk.y + desk.h);
  for (const [i, s] of TABLE_SEATS.entries()) {
    add(stool([coral, leaf, plum, rose][i], false), x1 + s - 10, desk.y - 13, desk.y - 5);
    add(stool([sun, cobalt, coral, leaf][i], true), x1 + s - 10, 171, 182);
  }
  add(stand(), x1 + 61, front - 28, front - 1, { k: "game", game: "coin", n: 1 });
    // Room 2
  add(dartboard(), x2 + 20, 9, 73, { k: "game", game: "darts", n: 2 });
  add(arcade(), x2 + 74, 58, 98, { k: "arcade" });
  for (const [i, s] of COUCHES.entries()) {
    add(couch(i === 1), x2 + s.x - 1, s.y - 14, s.y + 4);
    add(couchArm(), x2 + s.x - 1, s.y + 49, s.y + 61);
  }
  for (const [i, p] of POUFS.entries()) { add(pouf(i === 0 ? sun : leaf), x2 + p - 10, 131, 133) }
  add(lowTable(), x2 + LOW_TABLE.x - 1, 145, 172);
  add(fourTable(), x2 + 66, front - 44, front - 1, { k: "game", game: "four", n: 2 });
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
  add(net(), 224, 298, 309, { k: "net" });
  add(capped(signpost(), 1), 350, 262, 297);
  add(hammock(), 506, 262, 300, { k: "bed" });
  if (CHRISTMAS) {
    add(snowman(), 82, 250, 285);
    for (let room = 1; room <= 3; room++) { const at = tree(room); add(treePicture(), at.x, at.y, at.y + 39, { k: "tree", n: room }) }
  }
  add(capped(drinks(), 3), 0, 240, 285, { k: "drink", n: 3 });
  add(capped(palm(false), 1), -34, 62, 288);
  add(capped(palm(true), 1), 534, 76, 300);
    // The boat: what's behind the people in it, and the side in front of them.
  add(boatInside(), BOAT.x, 372, 376, { k: "boat" });
  add(boatSide(), BOAT.x, 394, 412, { k: "boat" });
  return all.sort((a, b) => a.y - b.y);
}

/** Room 1's table for eight, 174 × 46: a white top on coloured legs, with work all over it. */
const bigTable = () => made(174, 46, (m) => {
  for (const [x, c] of [[8, coral], [60, sun], [110, leaf], [161, coral]]) { m.rect(x, 28, 5, 14, c); m.rect(x, 28, 2, 14, mix(c, 0xffffff, 0.3)) }
  m.rect(4, 40, 166, 3, 0x3a1a10, 0.25);
  m.soft(1, 6, 172, 25, 0xfffaf0); m.rect(1, 27, 172, 4, 0xd9cdbb); m.rect(4, 6, 166, 1, 0xffffff);
  for (const [i, s] of TABLE_SEATS.entries()) { // an open laptop, seen from behind;
    const x = s - TABLE.x + 1;
    m.soft(x - 9, 8, 18, 11, NIGHT); m.soft(x - 8, 8, 16, 9, [0xc4cbe0, 0x5b6488, 0xc4cbe0, 0x5b6488][i]); m.ellipse(x, 12, 2, 2, [coral, sun, leaf, rose][i]); m.rect(x - 10, 18, 20, 1, NIGHT);
    m.rect(x - 7, 23, 14, 3, 0xe4dccb); m.rect(x - 6, 24, 9, 1, [cobalt, coral, plum, leaf][i]) // a sheet for whoever sits opposite;
  }
    // Between them: a fan of swatches, a pot of markers, a sketchbook, a mug and a plant
  for (const [i, c] of [coral, sun, leaf, cobalt].entries()) { m.rect(40 + i * 2, 10 + i % 2, 3, 9, c) }
  m.rect(3, 12, 7, 8, cobalt); for (const [i, c] of [coral, sun, leaf].entries()) { m.rect(4 + i * 2, 7 + i % 2, 1, 5, c) }
  m.rect(79, 10, 13, 10, sun); m.rect(80, 11, 11, 8, 0xffffff); m.ellipse(85, 15, 2, 2, coral);
  m.rect(119, 13, 5, 6, coral); m.rect(124, 14, 2, 3, coral); m.rect(120, 13, 3, 1, 0x6e4228);
  m.rect(161, 14, 8, 6, rose); m.ellipse(165, 11, 4, 4, leaf); m.rect(164, 7, 1, 4, 0x58c890);
});

/** 20 × 16; seen from behind it has a backrest. */
function stool(c: number, back: boolean): Pix {
  return made(20, 16, (m) => {
    const deep = mix(c, 0x201030, 0.28);
    if (back) { m.rect(4, 11, 2, 4, NIGHT); m.rect(14, 11, 2, 4, NIGHT); m.soft(2, 2, 16, 10, c); m.rect(4, 3, 12, 1, mix(c, 0xffffff, 0.4)); m.rect(2, 10, 16, 2, deep); m.ellipse(10, 6, 2, 2, deep) }
    else { m.soft(1, 2, 18, 11, deep); m.soft(1, 1, 18, 9, c); m.rect(4, 2, 12, 1, mix(c, 0xffffff, 0.4)) }
  });
}

function frontWall(room: number): Pix {
  const m = new Pix(120, 19), c = ISLAND_THEMES[room - 1].wall, stripe = room === 1 ? cobalt : leaf;
  m.rect(0, 0, 120, 19, INK); m.rect(0, 1, 120, 4, cream); m.rect(0, 6, 120, 12, c);
    // A band of triangles
  for (let i = 0; i < 10; i++) { for (let k = 0; k < 10; k++) { m.rect(i * 12 + idiv(k, 2), 7 + k, 11 - idiv(k, 2) * 2, 1, i % 2 === 0 ? stripe : coral) } }
  m.rect(0, 6, 120, 1, INK, 0.4);
  if (CHRISTMAS) { wreath(m, 60, 10, 5, 14) }
  return m;
}

/** Room 1's large printer, a poster coming out of it: 52 × 38. */
const plotter = () => made(52, 38, (m) => {
  m.rect(5, 18, 3, 18, 0x5b6488); m.rect(44, 18, 3, 18, 0x5b6488); m.rect(3, 34, 8, 2, NIGHT); m.rect(41, 34, 8, 2, NIGHT);
  m.soft(1, 4, 50, 14, 0xf4f6fb); m.rect(1, 14, 50, 4, 0xb9c2d8); m.rect(3, 7, 34, 3, NIGHT); m.rect(41, 7, 7, 4, 0x4be0a0); m.rect(3, 1, 44, 3, 0xd8deea); m.rect(10, 1, 30, 1, 0xffffff);
  m.rect(10, 16, 32, 19, cream); m.rect(10, 16, 32, 9, cobalt); m.ellipse(20, 26, 6, 6, coral); m.rect(30, 20, 8, 12, sun); m.rect(10, 34, 32, 1, 0xd9cdbb);
});

/** Drawers for large paper, with rolls and a cutting mat on top: 96 × 29. */
const cabinets = () => made(96, 29, (m) => {
  for (const [i, c] of [coral, sun, rose].entries()) {
    const x = 1 + i * 31;
    m.rect(x, 7, 32, 20, c);
    for (let k = 0; k < 4; k++) { m.rect(x + 2, 9 + k * 4, 28, 3, mix(c, 0xffffff, 0.25)); m.rect(x + 13, 10 + k * 4, 6, 1, NIGHT) }
  }
  m.rect(1, 5, 94, 3, cream); m.rect(3, 26, 4, 2, NIGHT); m.rect(89, 26, 4, 2, NIGHT);
  m.rect(6, 2, 24, 3, 0xffffff); m.rect(6, 4, 24, 1, 0xd9cdbb); m.ellipse(30, 3, 1, 1, cobalt); m.rect(62, 3, 22, 2, leaf); m.rect(64, 3, 18, 1, 0x58c890);
});

/** Books, boxes and stockings, in the front corner of a room: 42 × 39. */
function shelf(room: number): Pix {
  return made(42, 39, (m) => {
    const c = room === 1 ? coral : sun, books = [cobalt, coral, sun, leaf, rose, plum, cream];
    m.rect(1, 3, 40, 34, c); m.rect(1, 3, 40, 2, mix(c, 0xffffff, 0.45));
    for (const [r, y] of [6, 16, 26].entries()) {
      m.rect(3, y, 36, 9, mix(c, NIGHT, 0.65));
      let x = 4, i = r * 5 + room;
      while (x < 34) {
        if (i % 6 === 4) { m.ellipse(x + 3, y + 5, 3, 3, books[(i + 2) % 7]); x += 9 }
        else { const w = 2 + i % 3, h = 6 + i % 3; m.rect(x, y + 9 - h, w, h, books[i % 7]); x += w + 1 }
        i += 1;
      }
    }
    m.rect(6, 1, 5, 2, 0x58c890); m.rect(28, 0, 7, 3, rose);
    if (CHRISTMAS) { stockings(m, 6, 25) }
  });
}

/** A sofa from the side, its seat to the right (or left): 32 × 78, without its front arm. */
function couch(mirrored: boolean): Pix {
  const c = mirrored ? cobalt : coral, deep = mix(c, 0x201030, 0.3), light = mix(c, 0xffffff, 0.25);
  const m = made(32, 78, (m) => {
    m.soft(1, 1, 30, 14, deep); m.soft(1, 1, 30, 11, c); m.rect(4, 2, 24, 1, light) // the far arm
    m.rect(1, 10, 11, 62, deep); m.soft(1, 6, 10, 62, c); m.rect(3, 8, 2, 56, light) // the back
    for (const y of [16, 42]) { m.soft(10, y, 21, 26, deep); m.soft(10, y, 21, 23, light); m.rect(12, y + 1, 17, 1, 0xffffff, 0.5) }
    m.soft(9, 20, 6, 13, mirrored ? sun : leaf); m.rect(10, 26, 4, 1, cream);
  });
  return mirrored ? m.flipped() : m;
}
const couchArm = () => made(32, 14, (m) => {
  m.soft(1, 1, 30, 12, 0x8a2a3a); m.soft(1, 1, 30, 10, NIGHT); m.rect(4, 2, 24, 1, 0x5b58a0); m.rect(3, 11, 4, 2, sun); m.rect(25, 11, 4, 2, sun);
});

function pouf(c: number): Pix {
  return made(20, 17, (m) => {
    m.soft(1, 3, 18, 12, mix(c, 0x201030, 0.28)); m.soft(1, 1, 18, 11, c);
    for (const x of [5, 10, 14]) { m.rect(x, 2, 1, 11, mix(c, 0x201030, 0.18)) }
    m.rect(5, 2, 9, 1, 0xffffff, 0.5);
  });
}

/** 50 × 28: a round table with magazines, a bowl and a candle. */
const lowTable = () => made(50, 28, (m) => {
  for (const x of [10, 24, 37]) { m.rect(x, 16, 3, 10, NIGHT) }
  m.ellipse(25, 13, 24, 10, 0xd9cdbb); m.ellipse(25, 11, 24, 10, 0xfffaf0);
  m.rect(8, 8, 12, 8, cobalt); m.rect(9, 9, 10, 6, sun); m.ellipse(14, 12, 2, 2, coral); m.rect(12, 6, 11, 7, rose); m.rect(13, 8, 6, 1, NIGHT);
  m.ellipse(35, 12, 6, 4, leaf); m.ellipse(35, 11, 5, 2, 0x12694e); for (const [x, c] of [[32, coral], [35, sun], [37, coral]]) { m.rect(x, 9, 2, 2, c) }
  m.rect(26, 3, 3, 7, cream); m.rect(27, 1, 1, 2, sun);
});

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

/** A glass water jug with lemon slices, on a stool: 14 × 39, like the coffee machine beside it. */
const jug = () => made(14, 39, (m) => {
  m.soft(2, 6, 10, 18, 0xd8f3ff); m.rect(3, 11, 8, 12, 0x7fd0f0); m.rect(4, 8, 1, 12, 0xffffff); m.rect(3, 4, 8, 3, 0xc98f56);
  m.soft(6, 12, 4, 4, 0xffe066); m.soft(3, 17, 4, 4, 0xffe066); m.rect(6, 23, 2, 3, 0xc4d2dc);
  m.rect(1, 26, 12, 3, 0xc98f56); m.rect(2, 29, 3, 8, 0x8a5a34); m.rect(9, 29, 3, 8, 0x8a5a34);
});

/** Beans on top, a cup under the spout, on a cupboard. */
const coffeeMachine = () => made(14, 39, (m) => {
  m.rect(3, 2, 8, 5, 0xd8f3ff); m.rect(3, 4, 8, 3, 0x6e4228); m.rect(4, 4, 1, 1, 0x9a6238); m.rect(8, 5, 1, 1, 0x9a6238);
  m.soft(1, 7, 12, 17, 0xd9484f); m.rect(2, 7, 10, 1, 0xff8a86); m.rect(3, 9, 5, 2, 0x22284a); m.rect(10, 9, 1, 2, 0x7dffb0);
  m.rect(3, 13, 8, 9, 0x3a2430); m.rect(6, 13, 2, 3, 0xc4d2dc); m.rect(5, 18, 4, 4, 0xfff4e0); m.rect(1, 22, 12, 2, 0x8c99b8);
  m.rect(1, 25, 12, 12, 0x8a5a34); m.rect(1, 25, 12, 2, 0xc98f56); m.rect(3, 29, 8, 6, 0x6e4228); m.rect(7, 31, 1, 2, 0xe9d9b0);
});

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
