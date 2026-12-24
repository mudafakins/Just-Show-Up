// The rooms at Christmas: a snowed-in log cabin, the same as the Mac app's OfficeCabin.swift.
// Room 1 wraps presents, with a toy train on the drawers; Room 2 has a stone fireplace. Only
// pictures, in the same places as the furniture they stand in for, so everything works as it
// does the rest of the year (see CHRISTMAS in officePlan.ts).

import * as xmas from "./officeChristmas";
import { boardAt, FLOOR_END, idiv, left, type P, ROOM_W, TABLE, TABLE_SEATS, tree as treeCorner, WALL_H } from "./officePlan";
import { made as outlined, mix, Pix } from "./pix";

/** What the sky is doing at an hour of the day. `night` is 0 by day and 1 at night. */
export interface Sky { top: number; bottom: number; sea: number; tint: number; tintAmount: number; night: number }

/** The view: sky and sea, in whatever shape the window is. */
export function view(sky: Sky, y: number, from: number, to: number): number {
  const line = from + idiv((to - from) * 6, 10);
  return y < line ? mix(sky.top, sky.bottom, (y - from) / (line - from)) : mix(sky.sea, 0x0a3a6a, (0.25 * (to - y)) / (to - line));
}

const int = Math.trunc;
const line = 0x3e2a20;
const log = 0xb06c38, logLight = 0xd08e50, logDark = 0x7e4826, beam = 0x7a4a2c;
const oak = 0xcf9f66, oakLight = 0xe8c48c, oakDark = 0x9a6a3e;
const red = 0xa8323a, redLight = 0xcf5550, redDark = 0x7a2230, green = 0x2f6b47, greenLight = 0x5a9a68, greenDark = 0x1f4b35;
const cream = 0xfbf1df, wool = 0xf0e4cd, gold = 0xe8b84a, stone = 0x9c948c, stoneLight = 0xbbb2a8, stoneDark = 0x716a66, iron = 0x35302f, glow = 0xffd98a;
export const GREEN = green;
export const themes = [
  { wall: log, floor: 0xdca868, rug: green, accent: 0x86c08f },
  { wall: log, floor: 0xdca868, rug: red, accent: 0xe08a78 },
];
const made = (w: number, h: number, draw: (m: Pix) => void) => outlined(w, h, draw, line);

// ------------------------------------------------------------------ painted with the house

/** Logs lying on top of each other. */
function logs(m: Pix, x: number, y: number, w: number, h: number, each: number, seed: number) {
  for (let i = 0, top = y; top < y + h; i++, top += each) {
    const tall = Math.min(each, y + h - top), c = [log, mix(log, logDark, 0.16), mix(log, logLight, 0.22)][(i * 2 + seed) % 3];
    m.rect(x, top, w, tall, c); m.rect(x, top + 1, w, 1, logLight, 0.75); m.rect(x, top + tall - 2, w, 1, logDark, 0.55); m.rect(x, top + tall - 1, w, 1, 0x4e2f1e);
    for (let k = 0; k < idiv(w, 40); k++) {
      const at = x + (i * 53 + k * 47 + seed * 19) % Math.max(1, w - 12);
      m.rect(at, top + 3, 9, 1, logDark, 0.5);
      if ((i + k) % 4 === 0) { m.rect(at + 3, top + 3, 3, 2, logDark); m.rect(at + 4, top + 3, 1, 1, 0x4e2f1e) }
    }
  }
}

/** Woven tartan: how one thread is coloured, `k` threads in. */
function thread(k: number, base: number, dark: number, other: number): number {
  const at = (k + 480) % 24;
  return at < 7 ? dark : at === 11 ? gold : at === 15 || at === 16 ? other : at === 19 ? cream : base;
}
function tartan(x: number, y: number, base: number, dark: number, other: number): number { return mix(thread(x, base, dark, other), thread(y, base, dark, other), 0.5) }

/** Room 1's rug, and Room 2's, which is round. */
function rug(m: Pix, x: number, room: number) {
  if (room === 1) {
    m.rect(x + 32, 118, 208, 82, 0x3a1a10, 0.22);
    for (let dy = 0; dy < 82; dy++) { for (let dx = 0; dx < 208; dx++) { m.rect(x + 32 + dx, 116 + dy, 1, 1, tartan(dx, dy, green, greenDark, red)) } }
    for (const [dx, dy, w, h] of [[34, 118, 204, 1], [34, 195, 204, 1], [34, 118, 1, 78], [237, 118, 1, 78]]) { m.rect(x + dx, dy, w, h, cream, 0.7) }
    for (let i = 0; i < 80; i += 4) { m.rect(x + 29, 117 + i, 3, 2, cream); m.rect(x + 240, 117 + i, 3, 2, cream) }
  } else {
    const cx = x + 209, cy = 152;
    m.ellipse(cx, cy + 2, 60, 42, 0x3a1a10, 0.22); m.ellipse(cx, cy, 60, 42, wool); m.ellipse(cx, cy, 57, 40, redDark);
    for (let dy = -38; dy <= 38; dy++) {
      const half = int(55 * Math.sqrt((1 - Math.pow(dy / 38.5, 2))));
      for (let dx = -half; dx < half; dx++) { m.rect(cx + dx, cy + dy, 1, 1, tartan(dx, dy, red, redDark, green)) }
    }
  }
}

export function paint(m: Pix, room: number, sky: Sky) {
  const x = left(room), w = ROOM_W, wall = WALL_H, deep = FLOOR_END - wall, floor = themes[room - 1].floor;
  // Honey boards
  for (let r = 0; r <= deep / 12; r++) {
    const y = wall + r * 12, h = Math.min(12, FLOOR_END - y);
    m.rect(x, y, w, h, [floor, mix(floor, 0xb07038, 0.14), mix(floor, 0xffe2b0, 0.25)][(r * 5 + room) % 3]);
    m.rect(x, y, w, 1, 0xb98750);
    for (let k = 0; k < 4; k++) { m.rect(x + (r * 47 + k * 71 + room * 13) % w, y, 1, h, 0xb98750) }
  }
  m.rect(x, wall, w, 5, 0x3a1a10, 0.28); m.rect(x, wall, 3, deep, 0x3a1a10, 0.18);
  rug(m, x, room);
  const glass = room === 1 ? { from: x + 22, wide: 40 } : { from: x + 80, wide: 28 };
  for (let row = 0; row < 80; row++) { m.rect(glass.from + idiv(row, 3), wall + row, glass.wide, 1, 0xfff2c0, 0.2 * (1 - sky.night) * (1 - row / 80)) }

  // Log walls, a beam in each corner
  logs(m, x, 0, w, wall, 9, room);
  m.rect(x, wall - 1, w, 1, line);
  for (const bx of [x, x + w - 5]) { m.rect(bx, 0, 5, wall, beam); m.rect(bx + 1, 0, 1, wall, logLight, 0.6); m.rect(bx + (bx === x ? 5 : -1), 0, 1, wall, line, 0.6) }

  if (room === 1) {
    pane(m, x + 18, 10, 48, 44, (row) => view(sky, row, 13, 51));
    m.rect(x + 48, 34, 1, 5, 0xffffff); m.rect(x + 45, 35, 3, 3, 0xffffff); m.rect(x + 44, 39, 8, 1, 0xf2543d); // a far sail
    m.rect(x + 41, 12, 2, 40, oak); m.rect(x + 20, 27, 44, 2, oak);
  // A big wreath
    xmas.wreath(m, x + 137, 38, 8, 26);
  } else {
    m.ellipse(x + 94, 43, 17, 17, line); m.ellipse(x + 94, 43, 16, 16, oak);
    for (let dy = -13; dy <= 13; dy++) { const half = int(Math.sqrt((13 * 13 - (dy * dy)))); m.rect(x + 94 - half, 43 + dy, half * 2, 1, view(sky, 43 + dy, 30, 57)) }
    m.rect(x + 93, 29, 2, 28, oak); m.rect(x + 80, 42, 28, 2, oak);
    for (const [dx, dy, n] of [[82, 48, 5], [83, 50, 7], [85, 52, 10], [100, 51, 5], [87, 54, 14]]) { m.rect(x + dx, dy, n, 1, 0xffffff, 0.9) }; // snow in the round
    for (const [dx, dy] of [[84, 36], [86, 34], [88, 32], [101, 32], [103, 34], [104, 37]]) { m.rect(x + dx, dy, 2, 1, 0xf2fbff, 0.85) }
  }

  // The sign, a lantern and the board
  const sx = x + (room === 1 ? 73 : 77);
  m.rect(sx + 6, 4, 1, 6, line); m.rect(sx + 27, 4, 1, 6, line);
  m.soft(sx, 10, 34, 13, line); m.soft(sx + 1, 11, 32, 11, oakLight); m.rect(sx + 2, 10, 30, 1, 0xffffff); m.rect(sx + 5, 11, 7, 1, 0xffffff); m.rect(sx + 20, 11, 9, 1, 0xffffff);
  m.text(`ROOM ${room}`, sx + 6, 14, line);
  lantern(m, x + (room === 1 ? 259 : 254));
  const b = boardAt(room);
  m.soft(b.x - 3, b.y - 3, b.w + 6, b.h + 6, line); m.rect(b.x - 2, b.y - 2, b.w + 4, b.h + 4, oak); m.rect(b.x - 2, b.y - 2, b.w + 4, 1, oakLight);
  xmas.garland(m, x + 2, w - 4);
}

function pane(m: Pix, x: number, y: number, w: number, h: number, view: (y: number) => number) {
  m.rect(x, y, w, h, line); m.rect(x + 1, y + 1, w - 2, h - 2, oak); m.rect(x + 1, y + 1, w - 2, 1, oakLight);
  for (let row = y + 3; row < y + h - 3; row++) { m.rect(x + 3, row, w - 6, 1, view(row)) }
  m.soft(x + 8, y + 8, 13, 4, 0xffffff, 0.85);
  for (let i = 0; i < 7; i++) { // frost in the corners
    m.rect(x + 3, y + 3 + i, 7 - i, 1, 0xf2fbff, 0.75); m.rect(x + w - 10 + i, y + 3 + i, 7 - i, 1, 0xf2fbff, 0.75);
    m.rect(x + 3, y + h - 4 - i, 9 - i, 1, 0xffffff, 0.95); m.rect(x + w - 12 + i, y + h - 4 - i, 9 - i, 1, 0xffffff, 0.95);
  }
  m.rect(x + 3, y + h - 5, w - 6, 2, 0xffffff);
  m.rect(x - 2, y + h - 1, w + 4, 3, line); m.rect(x - 1, y + h - 1, w + 2, 2, oakLight);
}

/** An iron lantern on a chain; its flame is always lit. */
function lantern(m: Pix, x: number) {
  m.rect(x, 0, 1, 14, iron); m.rect(x - 2, 13, 5, 2, iron); m.rect(x - 4, 15, 9, 2, iron); m.rect(x - 4, 17, 9, 11, iron); m.rect(x - 3, 17, 7, 10, glow); m.rect(x, 17, 1, 10, 0xb07a3a, 0.5);
  m.rect(x - 1, 20, 3, 5, 0xfff6d8); m.rect(x - 5, 27, 11, 2, iron);
}
// ------------------------------------------------------------------ things standing about

export const lamp = () => made(14, 42, (m) => {
  m.rect(6, 13, 2, 25, iron); m.rect(3, 38, 8, 3, iron);
  m.rect(5, 1, 4, 2, iron); m.rect(3, 3, 8, 2, iron); m.rect(2, 5, 10, 9, iron); m.rect(3, 5, 8, 8, 0xb9a88a); m.rect(6, 5, 2, 8, 0x8c7c62);
});
export function lampLight(m: Pix, x: number, top: number) { m.rect(x + 3, top + 5, 8, 8, glow); m.rect(x + 5, top + 6, 4, 7, 0xfff6d8) }

export const frontWall = (): Pix => {
  const m = new Pix(120, 19);
  m.rect(0, 0, 120, 19, line); m.rect(0, 1, 120, 4, oak); m.rect(0, 1, 120, 1, oakLight);
  logs(m, 0, 5, 120, 14, 7, 1);
  for (const [x, w] of [[3, 13], [24, 8], [74, 17], [103, 11]]) { m.rect(x, 0, w, 2, 0xffffff); m.rect(x + 2, 2, w - 5, 1, 0xffffff) }
  xmas.wreath(m, 60, 10, 5, 14);
  return m;
};

/** The big printer, with a Christmas card coming out: 52 × 38. */
export const printer = () => made(52, 38, (m) => {
  for (const x of [5, 44]) { m.rect(x, 18, 3, 18, oakDark); m.rect(x, 18, 1, 18, oak) }
  m.rect(3, 34, 8, 2, line); m.rect(41, 34, 8, 2, line);
  m.soft(1, 4, 50, 14, cream); m.rect(1, 14, 50, 4, 0xd9c9ae); m.rect(3, 7, 34, 3, iron); m.rect(41, 8, 6, 2, greenLight); m.rect(3, 1, 44, 3, red); for (let x = 6; x < 46; x += 6) { m.rect(x, 1, 3, 3, cream) }
  m.rect(10, 16, 32, 19, red); m.rect(11, 17, 30, 17, redLight, 0.35);
  for (let i = 0; i < 10; i++) { m.rect(26 - idiv(i, 2), 20 + i, 1 + idiv(i, 2) * 2, 1, i % 3 === 2 ? greenLight : 0x3f9160) }
  m.rect(25, 30, 3, 2, 0x7a4a2c); m.rect(26, 18, 1, 2, gold); for (const [x, y] of [[14, 20], [18, 26], [35, 21], [38, 28], [15, 31], [33, 30]]) { m.rect(x, y, 1, 1, 0xffffff) }
});

/** Drawers in green and red, clear on top for the train: 96 × 29. */
export const drawers = () => made(96, 29, (m) => {
  for (let i = 0; i < 3; i++) {
    const x = 1 + i * 31, c = i === 1 ? green : red;
    m.rect(x, 7, 32, 20, oakDark);
    for (let k = 0; k < 4; k++) { const y = 8 + k * 5 - idiv(k, 3); m.rect(x + 1, y, 30, 4, c); m.rect(x + 1, y, 30, 1, 0xffffff, 0.25); m.rect(x + 14, y + 2, 4, 1, gold) }
  }
  m.rect(1, 5, 94, 3, oakLight); m.rect(3, 26, 4, 2, line); m.rect(89, 26, 4, 2, line);
  m.rect(2, 4, 92, 1, stoneDark); for (let x = 3; x < 93; x += 4) { m.rect(x, 5, 2, 1, oakDark) }; // the track
});

const enginePicture = () => made(16, 11, (m) => {
  m.rect(3, 4, 9, 4, red); m.rect(3, 4, 9, 1, redLight); m.rect(1, 1, 5, 7, green); m.rect(2, 2, 3, 2, glow); m.rect(9, 1, 2, 3, iron); m.rect(12, 5, 2, 3, gold);
  for (const x of [3, 7, 11]) { m.rect(x - 1, 8, 3, 2, iron); m.rect(x, 8, 1, 1, stoneLight) }
});
const wagonPictures = () => [made(12, 11, (m) => {
  m.rect(1, 5, 10, 3, green); m.rect(1, 5, 10, 1, greenLight); m.rect(2, 2, 4, 3, gold); m.rect(4, 2, 1, 3, red); m.rect(7, 1, 3, 4, redLight); m.rect(8, 1, 1, 4, cream);
  for (const x of [3, 8]) { m.rect(x - 1, 8, 3, 2, iron) }
}), made(12, 11, (m) => {
  m.rect(1, 5, 10, 3, red); m.rect(1, 5, 10, 1, redLight); m.rect(2, 1, 3, 4, 0x5f9ed8); m.rect(3, 1, 1, 4, cream); m.rect(6, 2, 4, 3, cream); m.rect(8, 2, 1, 3, green);
  for (const x of [3, 8]) { m.rect(x - 1, 8, 3, 2, iron) }
})];

let stock: { engine: Pix; engineLeft: Pix; wagons: Pix[]; wagonsLeft: Pix[] } | undefined;
function trainPictures() {
  if (stock) return stock;
  const engine = enginePicture(), wagons = wagonPictures();
  return (stock = { engine, engineLeft: engine.flipped(), wagons, wagonsLeft: wagons.map((w) => w.flipped()) });
}

/** The toy train goes to and fro along the drawers, resting at each end. */
export function train(m: Pix, x: number, top: number, t: number) {
  const { engine, engineLeft, wagons, wagonsLeft } = trainPictures();
  const way = 56, rest = 3, half = way / 7 + rest, at = t % (half * 2);
  const back = at >= half, along = Math.min(way, (back ? at - half : at) * 7), moving = along < way;
  const px = x + 1 + int(back ? way - along : along), y = top - 5;
  for (let i = 0; i < 2; i++) { m.blit(back ? wagonsLeft[i] : wagons[i], back ? px + 15 + i * 11 : px + 11 - i * 11, y) }
  m.blit(back ? engineLeft : engine, back ? px : px + 22, y);
  const chimney = back ? px + 5 : px + 32;
  for (let i = 0; i < 3; i++) { // steam
    const q = ((t * (moving ? 0.9 : 0.35) + i / 3) % (1)), r = 1 + int(q * 2);
    m.ellipse(chimney + int(q * (back ? 10 : -10) * (moving ? 1 : 0.2)), y - int(q * 9), r, r, 0xffffff, 0.75 * (1 - q));
  }
}

/** A sack full of presents, beside the drawers: 20 × 32. */
export const sack = () => made(20, 32, (m) => {
  m.rect(3, 5, 6, 8, green); m.rect(5, 5, 1, 8, gold); m.rect(10, 3, 7, 9, cream); m.rect(13, 3, 1, 9, redLight); m.rect(10, 7, 7, 1, redLight); m.rect(7, 1, 2, 9, cream); m.rect(5, 1, 3, 1, cream); m.rect(7, 3, 2, 1, redLight); m.rect(7, 6, 2, 1, redLight);
  m.soft(1, 12, 18, 19, red); m.rect(3, 15, 2, 13, redLight, 0.7); m.rect(14, 15, 3, 14, redDark, 0.6); m.soft(1, 10, 18, 4, wool); m.rect(6, 14, 7, 1, gold);
});

/** Room 1's table for eight, 174 × 46, in the middle of wrapping presents. */
export const desk = () => made(174, 46, (m) => {
  for (const x of [8, 60, 110, 161]) { m.rect(x, 28, 5, 14, oakDark); m.rect(x, 28, 2, 14, oak) }
  m.rect(4, 40, 166, 3, 0x3a1a10, 0.2);
  m.soft(1, 6, 172, 25, oakLight); m.rect(1, 27, 172, 4, oakDark); m.rect(4, 6, 166, 1, 0xf8deb0);
  m.rect(1, 19, 172, 7, red); m.rect(1, 19, 172, 1, gold); m.rect(1, 25, 172, 1, gold); // a runner, over both ends
  for (let x = 4; x < 170; x += 8) { m.rect(x, 22, 2, 1, cream); m.rect(x + 4, 23, 1, 1, cream) }
  for (const [i, s] of TABLE_SEATS.entries()) { // an open laptop, seen from behind
    const x = s - TABLE.x + 1;
    m.soft(x - 9, 8, 18, 11, line); m.soft(x - 8, 8, 16, 9, [0xe9e2d6, 0xc9c0b2][i % 2]); m.ellipse(x, 12, 1, 1, i % 2 === 0 ? red : green); m.rect(x - 10, 18, 20, 1, line);
  }
  function gift(x: number, y: number, w: number, h: number, c: number, ribbon: number) { m.rect(x - 1, y - 1, w + 2, h + 2, line); m.rect(x, y, w, h, c); m.rect(x + idiv(w, 2), y, 2, h, ribbon); m.rect(x + idiv(w, 2) - 2, y - 2, 2, 2, ribbon); m.rect(x + idiv(w, 2) + 2, y - 2, 2, 2, ribbon) }
  m.rect(3, 12, 7, 8, green); m.rect(3, 14, 7, 1, gold); for (const x of [4, 8]) { m.rect(x, 7, 1, 5, cream); m.rect(x, 9, 1, 1, redLight); m.rect(x - 1, 6, 2, 1, redLight) }; // candy canes
  gift(39, 13, 10, 9, green, gold);
  m.rect(77, 16, 18, 4, line); m.rect(78, 16, 16, 3, cream); for (let x = 79; x < 93; x += 4) { m.rect(x, 16, 2, 3, redLight) } m.rect(80, 9, 12, 6, 0x3f9160); m.rect(80, 9, 12, 1, greenLight); m.rect(85, 11, 2, 2, gold); // paper on the roll, and a sheet cut off
  gift(119, 14, 7, 7, cream, redLight); gift(128, 11, 6, 10, redLight, cream);
  m.rect(161, 14, 8, 6, gold); m.ellipse(165, 11, 5, 4, green); for (const [x, y] of [[162, 10], [165, 8], [167, 11], [164, 12]]) { m.rect(x, y, 2, 2, 0xe0404a) }; // a poinsettia
});

/** A stool with a wool cover: 20 × 16; seen from behind it has a backrest. */
export function stool(i: number, back: boolean): Pix {
  const c = i % 2 === 0 ? red : green, deep = i % 2 === 0 ? redDark : greenDark;
  return made(20, 16, (m) => {
    if (back) { m.rect(4, 11, 2, 4, oakDark); m.rect(14, 11, 2, 4, oakDark); m.soft(2, 2, 16, 10, c); m.rect(2, 10, 16, 2, deep); m.rect(3, 5, 14, 1, cream); for (let x = 4; x < 16; x += 3) { m.rect(x, 7, 1, 1, cream) } }
    else { m.soft(1, 2, 18, 11, deep); m.soft(1, 1, 18, 9, c); m.rect(2, 3, 16, 1, cream) }
  });
}

/** Books, tins and stars in the front corner, stockings over them: 42 × 39. */
export function shelf(room: number): Pix {
  return made(42, 39, (m) => {
    const books = [red, cream, green, gold, redLight, greenLight, 0x5f86a8];
    m.rect(1, 3, 40, 34, oak); m.rect(1, 3, 40, 2, oakLight);
    for (const [r, y] of [6, 16, 26].entries()) {
      m.rect(3, y, 36, 9, 0x6b4326);
      let x = 4, i = r * 5 + room;
      while (x < 34) {
        if (i % 6 === 4) { m.rect(x, y + 3, 6, 6, books[(i + 2) % 7]); m.rect(x + 3, y + 3, 1, 6, cream); m.rect(x + 1, y + 1, 4, 2, gold); x += 9 }
        else { const w = 2 + i % 3, h = 6 + i % 3; m.rect(x, y + 9 - h, w, h, books[i % 7]); x += w + 1 }
        i += 1;
      }
    }
    m.rect(5, 0, 6, 3, green); m.rect(29, 0, 5, 3, red); m.rect(3, 2, 36, 1, 0xffffff);
    xmas.stockings(m, 6, 25);
  });
}

/** Room 2's fireplace, under the board: 68 × 38. The fire is drawn live. */
export const fireplace = () => made(68, 38, (m) => {
  m.rect(5, 6, 58, 27, stone);
  for (let r = 0; r < 5; r++) { for (let c = 0; c < 7; c++) { const x = 5 + c * 9 - r % 2 * 4, w = Math.min(8, 63 - x); if (x >= 5 && w > 0) { m.rect(x, 6 + r * 6, w, 5, [stone, stoneLight, 0xa89c90, 0x8c8580][(r * 3 + c * 5) % 4]); m.rect(x, 6 + r * 6, w, 1, 0xffffff, 0.2) } } }
  m.rect(20, 13, 28, 20, line); m.rect(21, 14, 26, 19, 0x1f1614); m.rect(19, 12, 30, 2, stoneDark);
  m.rect(23, 30, 22, 2, 0x5a3520); m.rect(25, 28, 18, 2, 0x7a4a2c); m.rect(25, 28, 2, 2, oakLight); // logs
  m.rect(1, 32, 66, 5, stoneDark); m.rect(1, 32, 66, 2, stoneLight); // the hearth
  m.rect(1, 2, 66, 5, beam); m.rect(1, 2, 66, 1, logLight); // the mantel
  for (let x = 3; x < 65; x++) { const sag = int(2 * Math.abs(Math.sin(x / 10))); m.rect(x, 5 + sag, 1, 3, x % 3 === 0 ? greenLight : x % 3 === 1 ? green : greenDark); if (x % 9 === 4) { m.rect(x, 7 + sag, 2, 2, x % 2 === 0 ? 0xe0404a : gold) } }
  for (const [i, x] of [7, 14, 51, 58].entries()) { const c = i % 2 === 0 ? 0xc23a44 : 0x3f9160; m.rect(x - 1, 10, 5, 11, line); m.rect(x + 3, 16, 3, 5, line); m.rect(x, 10, 3, 3, 0xffffff); m.rect(x, 13, 3, 7, c); m.rect(x + 3, 17, 2, 3, c) }
  for (const x of [4, 32, 62]) { m.rect(x, 0, 2, 3, cream) }; // candles
});

export function fire(m: Pix, x: number, top: number, t: number) {
  const cx = x + 34, foot = top + 30;
  m.ellipse(cx, top + 24, 12, 8, 0xff8a3a, 0.28 + 0.08 * Math.sin(t * 9));
  for (let i = 0; i < 9; i++) {
    const k = i, h = int(6 + 5 * Math.abs(Math.sin(t * (3.1 + k * 0.37) + k * 1.9)) - Math.abs(k - 4) * 0.9), fx = cx - 9 + i * 2;
    m.rect(fx, foot - h, 2, h, 0xf2622e); m.rect(fx, foot - idiv(h * 2, 3), 2, idiv(h * 2, 3), 0xffa63a); if (i > 1 && i < 7) { m.rect(fx, foot - idiv(h, 3), 2, idiv(h, 3), 0xffe58a) }
  }
  for (let i = 0; i < 3; i++) { const q = ((t * 0.8 + i / 3) % (1)); m.rect(cx - 6 + i * 6 + int(2 * Math.sin(t * 3 + i)), foot - 6 - int(q * 11), 1, 1, 0xffd060, 1 - q) }
  m.ellipse(cx, top + 41, 34, 7, 0xffa040, 0.13 + 0.03 * Math.sin(t * 7)); // light on the floor
  for (const c of [4, 32, 62]) { flame(m, x + c, top, t + c) }
}

/** A candle's flame, just above (x, y); two pixels wide. */
export function flame(m: Pix, x: number, y: number, t: number) {
  const tall = 3 + (Math.sin(t * 6) + Math.sin(t * 11) > 0.6 ? 1 : 0);
  m.ellipse(x + 1, y - 2, 4, 4, 0xffc860, 0.2 + 0.05 * Math.sin(t * 5));
  m.rect(x, y - tall, 2, tall, 0xffb03a); m.rect(x, y - 2, 1, 2, 0xfff0a8);
}

/** A deep red sofa from the side, a knitted throw over it: 32 × 78, without its front arm. */
export function couch(mirrored: boolean): Pix {
  const m = made(32, 78, (m) => {
    m.soft(1, 1, 30, 14, redDark); m.soft(1, 1, 30, 11, red); m.rect(4, 2, 24, 1, redLight);
    m.rect(1, 10, 11, 62, redDark); m.soft(1, 6, 10, 62, red); m.rect(3, 8, 2, 56, redLight);
    for (const y of [16, 42]) { m.soft(10, y, 21, 26, redDark); m.soft(10, y, 21, 23, mix(red, redLight, 0.45)); m.rect(12, y + 1, 17, 1, 0xffffff, 0.35) }
    for (let dy = 0; dy < 13; dy++) { for (let dx = 0; dx < 7; dx++) { m.rect(9 + dx, 20 + dy, 1, 1, tartan(dx * 2 + 9, dy * 2, green, greenDark, cream)) } }
    m.rect(1, 46, 13, 17, wool); for (let y = 47; y < 62; y += 3) { for (let x = 2 + y % 2; x < 13; x += 3) { m.rect(x, y, 1, 2, 0xcdbb9c) } }
    for (let x = 1; x < 14; x += 2) { m.rect(x, 63, 1, 2, wool) }
  });
  return mirrored ? m.flipped() : m;
}
export const couchArm = () => made(32, 14, (m) => { m.soft(1, 1, 30, 12, redDark); m.soft(1, 1, 30, 10, red); m.rect(4, 2, 24, 1, redLight); m.rect(3, 11, 4, 2, oakDark); m.rect(25, 11, 4, 2, oakDark) });

export function pouf(i: number): Pix {
  const c = i === 0 ? wool : 0x4a855c, deep = i === 0 ? 0xc4b192 : greenDark;
  return made(20, 17, (m) => {
    m.soft(1, 3, 18, 12, deep); m.soft(1, 1, 18, 11, c);
    for (let y = 3; y < 11; y += 3) { for (let x = 3 + y % 2 * 2; x < 17; x += 4) { m.rect(x, y, 2, 1, deep, 0.7) } }
  });
}

/** 50 × 28: cocoa, cookies and a candle. */
export const lowTable = () => made(50, 28, (m) => {
  for (const x of [10, 24, 37]) { m.rect(x, 16, 3, 10, oakDark) }
  m.ellipse(25, 13, 24, 10, oakDark); m.ellipse(25, 11, 24, 10, oakLight); m.rect(12, 18, 24, 1, oak, 0.7);
  for (const [x, y, c] of [[8, 9, 0xc23a44], [36, 7, 0x3f9160]]) { m.rect(x - 1, y - 2, 8, 9, line); m.rect(x, y, 6, 6, c); m.rect(x, y - 1, 6, 1, 0x6e4228); m.rect(x + 1, y - 1, 2, 1, 0xffffff); m.rect(x + 7, y + 1, 1, 3, line); m.rect(x, y + 2, 6, 1, cream) }
  m.ellipse(27, 15, 8, 3, 0xcdbb9c); m.ellipse(27, 14, 8, 3, 0xffffff); for (const x of [21, 26, 31]) { m.rect(x, 12, 4, 3, 0xc98a4a); m.rect(x + 1, 13, 1, 1, 0xe0404a); m.rect(x + 3, 12, 1, 1, 0x3f9160) }
  m.rect(24, 5, 3, 6, cream); m.rect(23, 10, 5, 1, gold);
});

/** The rooms' tree, with a pile of presents: 38 × 62. */
export const tree = () => made(38, 62, (m) => {
  m.rect(17, 48, 5, 10, 0x6b4326);
  for (const [top, tall, wide] of [[6, 12, 7], [14, 14, 11], [24, 15, 14], [35, 16, 17]]) {
    for (let y = 0; y < tall; y++) {
      const half = 1 + idiv(y * wide, tall), edge = y >= tall - 2;
      m.rect(19 - half, top + y, half * 2, 1, edge ? 0x1f5a3c : 0x2f8f56);
      m.rect(19 - half, top + y, Math.max(1, idiv(half, 2)), 1, edge ? 0x2f8f56 : 0x58b878);
      if (y === tall - 1) { for (let k = 19 - half + 1; k < 19 + half - 1; k += 5) { m.rect(k, top + y - 1, 3, 1, 0xf2fbff) } }
    }
  }
  for (const [y, half] of [[17, 5], [28, 9], [39, 12]]) { for (let x = -half; x < half; x++) { m.rect(19 + x, y + idiv(x + half, 5), 1, 1, gold) } }; // tinsel
  m.rect(18, 1, 3, 7, 0xffd84d); m.rect(15, 3, 9, 2, 0xffd84d); m.rect(18, 3, 1, 2, 0xffffff);
  function gift(x: number, y: number, w: number, h: number, c: number, ribbon: number) { m.rect(x - 1, y - 1, w + 2, h + 2, line); m.rect(x, y, w, h, c); m.rect(x + idiv(w, 2) - 1, y, 2, h, ribbon); m.rect(x, y + 3, w, 1, ribbon); m.rect(x + idiv(w, 2) - 3, y - 2, 2, 2, ribbon); m.rect(x + idiv(w, 2) + 1, y - 2, 2, 2, ribbon) }
  gift(20, 45, 9, 8, gold, 0xe0404a); gift(2, 50, 11, 10, 0xe0404a, 0xffffff); gift(26, 51, 10, 9, 0x4b8fe0, 0xffd84d); gift(14, 53, 11, 7, cream, 0x3f9160);
});
export function treeLights(m: Pix, x: number, top: number, t: number) {
  for (const [i, p] of [[18, 11], [14, 17], [22, 20], [12, 24], [19, 26], [26, 28], [10, 33], [17, 35], [24, 37], [30, 41], [6, 45], [13, 43], [20, 42], [32, 48]].entries()) {
    const lit = (int(t * 1.5) + i) % 3 !== 0, c = xmas.BULBS[i % 4];
    if (lit) { m.ellipse(x + p[0] + 1, top + p[1] + 1, 3, 3, c, 0.25) }
    m.rect(x + p[0], top + p[1], 2, 2, lit ? c : mix(c, 0x20303a, 0.5));
  }
}
// ------------------------------------------------------------------ lights, drawn live

export interface Pool { at: P; reach: number; flat: number; strength: number }
/** Where warm light comes from in a room, on the floor plan: how far it reaches and how strong it is. */
export function pools(room: number, lampOn: boolean): Pool[] {
  const x = left(room), t = treeCorner(room);
  const p = (dx: number, y: number, reach: number, flat: number, strength: number): Pool => ({ at: { x: x + dx, y }, reach, flat, strength });
  return [
    ...(lampOn ? [p(8, 62, 62, 0.9, 0.42), p(20, 108, 50, 0.5, 0.2)] : []),
    // Lantern, tree, pantry
    p(room === 1 ? 259 : 254, 24, 46, 0.9, 0.36), p(t.x + 19 - x, t.y + 36, 58, 0.85, 0.34), p(35, 196, 56, 0.6, 0.2),
    ...(room === 1 ? [p(41, 50, 44, 0.8, 0.26), p(136, 146, 118, 0.42, 0.3), p(186, 72, 60, 0.6, 0.16)]
      : [p(208, 150, 70, 0.6, 0.3), p(100, 158, 74, 0.55, 0.24), p(44, 34, 46, 0.9, 0.2)]),
  ];
}

/** Warm fairy lights along the garland and round the board, and a candle at the window. */
export function lights(m: Pix, room: number, t: number) {
  const x = left(room), b = boardAt(room);
  let i = 0;
  function bulb(px: number, py: number) {
    const on = 0.5 + 0.5 * Math.sin(t * 1.7 + i * 2.4); i += 1;
    m.rect(px - 1, py - 1, 3, 3, 0xffc860, 0.35 * on); m.rect(px, py, 1, 1, mix(0xc98a3a, 0xfff3c0, on));
  }
  for (let px = x + 8; px < x + ROOM_W - 4; px += 9) { bulb(px, 9 + int(3 * Math.abs(Math.sin((px - x) / 21)))) }
  for (let y = b.y + 5; y < b.y + b.h; y += 9) { bulb(b.x - 2, y); bulb(b.x + b.w + 1, y) }
  for (let px = b.x + 4; px < b.x + b.w; px += 9) { bulb(px, b.y + b.h + 1) }
  if (room === 1) {
    for (const [cx, tall] of [[26, 6], [55, 5]]) { m.rect(x + cx - 1, 53 - tall, 4, tall, line); m.rect(x + cx, 53 - tall, 2, tall, cream); flame(m, x + cx, 53 - tall, t + cx) }
  }
}
/** Along the top of a shelf. */
export function shelfLights(m: Pix, x: number, top: number, t: number) {
  for (let i = 0; i < 7; i++) {
    const on = 0.5 + 0.5 * Math.sin(t * 1.9 + i * 2.1);
    m.rect(x + 3 + i * 6, top + 4 + i % 2, 2, 2, mix(0x8a5a2a, 0xffe9a0, on));
  }
}
