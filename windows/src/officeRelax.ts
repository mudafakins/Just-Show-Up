// Taking it easy on the beach (Room 3): a campfire, fishing, a snow castle, swimming, and
// skating on the rink at Christmas (officePantry.ts).
// There's fishing from the boat as well. Where people stand for each, and the pictures; the same as the Mac app's OfficeRelax.swift.

import { CHRISTMAS, idiv, isIn, isPier, isSea, type P } from "./officePlan";
import { onRink } from "./officePantry";
import { type Activity, CASTLE_TOP } from "./officeShared";
import { made, mix, Pix } from "./pix";

const INK = 0x1a1830, int = Math.trunc, { sin, round } = Math;
const points = (...p: [number, number][]): P[] => p.map(([x, y]) => ({ x, y }));

export const ACTIVITIES: Activity[] = ["fire", "fish", "castle", "swim", "skate"];
export const isActivity = (s?: string): s is Activity => (ACTIVITIES as string[]).includes(s ?? "");
/** Where people stand for it, on the shared floor plan. */
export const ACT_SPOTS: Record<Activity, P[]> = {
  fire: points([134, 326], [182, 326], [144, 342], [172, 342]),
  fish: points([381, 386], [395, 390]),
  castle: points([455, 318], [505, 318], [463, 330], [497, 330]),
  swim: points([96, 362], [124, 362], [152, 362]),
  skate: points([230, 316], [330, 316], [280, 342], [280, 290], [254, 330], [306, 330]),
};
export const FIREPLACE: P = { x: 158, y: 330 }, CASTLE: P = { x: 480, y: 322 };
/** Where whoever fishes from the pier looks away from. */
export const PIER_MIDDLE = 388;
export const castleName = CHRISTMAS ? "snow castle" : "sandcastle";
/** How long the finished castle stands, how fast one left alone wears away, and how long the wave takes. */
export const CASTLE_STANDS = 45, CASTLE_FADES = 60, CASTLE_FALLS = 2.5;
export const CATCHES = ["a little fish", "a very surprised fish", "an old boot", "a crab, who waved", "a treasure chest", "a rubber duck", "a message in a bottle", "a golden fish"];
/** 0 too pale, 1 golden, 2 burnt. */
export const browned = (seconds: number) => (seconds < 5 ? 0 : seconds < 9 ? 1 : 2);

/** The water is for swimming, or for fishing if I'm in the boat. */
export function actAt(p: P, room: number): Activity | undefined {
  if (isIn({ x: 142, y: 302, w: 32, h: 30 }, p)) return "fire";
  if (room === 0 ? isSea(p) : isPier(p)) return "fish";
  if (isIn({ x: 461, y: 288, w: 38, h: 35 }, p)) return "castle";
  if (onRink(p)) return "skate";
  return room !== 0 && isSea(p) ? "swim" : undefined;
}
export const ACT_HINTS: Record<Activity, string> = {
  fire: "Click to sit by the campfire and toast a marshmallow", fish: "Click to go fishing",
  castle: `Click to help build the ${castleName}`, swim: "Click to go for a swim", skate: "Click to go skating",
};

// ------------------------------------------------------------------ the campfire

// 34 × 20 with its middle at x + 17.
export const campfire = () => made(34, 20, (m) => {
  m.ellipse(17, 14, 14, 4, 0x4a3a34);
  for (const [x, y] of [[3, 12], [8, 15], [14, 16], [20, 16], [26, 14], [28, 11], [5, 9], [25, 8]]) { m.soft(x, y - 1, 5, 4, 0x9a9aa8); m.rect(x + 1, y - 1, 2, 1, 0xc4c4d0); }
  for (let i = 0; i < 14; i++) { m.rect(10 + i, 13 - idiv(i, 3), 2, 3, 0x8a5a34); m.rect(23 - i, 13 - idiv(i, 3), 2, 3, 0x6e4228); }
});
export function flames(m: Pix, x: number, y: number, t: number) {
  for (const [c, w, h] of [[0xe8502f, 8, 17], [0xff8a2f, 6, 13], [0xffd84d, 4, 8], [0xfff3c0, 2, 4]]) for (let row = 0; row < h; row++) {
    const q = row / h, half = round(w * (1 - q * q) * (0.85 + 0.15 * sin(t * 11 + row))), sway = round(q * 2.6 * sin(t * 6 + q * 4 + w));
    m.rect(x - half + sway, y - row, half * 2, 1, c);
  }
  for (let i = 0; i < 5; i++) {
    const q = (t * 0.7 + i * 0.21) % 1;
    m.rect(x + int(9 * sin(i * 2.3 + q * 4)), y - 14 - int(q * 20), 1, 1, 0xffb84d, 1 - q);
  }
}
export const log = () => made(18, 10, (m) => { m.soft(1, 2, 16, 7, 0x8a5a34); m.rect(3, 2, 12, 1, 0xb98050); m.soft(1, 3, 5, 5, 0xe0bb8a); m.rect(3, 5, 1, 1, 0x8a5a34); });

const crust = (seconds: number) =>
  seconds < 5 ? mix(0xfffaf0, 0xffe0a0, seconds / 5) : seconds < 9 ? mix(0xf5c26a, 0xd98a3d, (seconds - 5) / 4) : mix(0x7a4a2a, 0x2a1c1a, Math.min(1, (seconds - 9) / 3));

/** A marshmallow on a stick over the fire. */
export function toasting(m: Pix, x: number, y: number, side: number, up: boolean, age: number, t: number) {
  const fx = x + side * (up ? 6 : 7), fy = y - (up ? 14 : 9), tx = FIREPLACE.x - side * 6, ty = FIREPLACE.y - 18;
  for (let i = 0; i <= 14; i++) m.rect(fx + idiv((tx - fx) * i, 14), fy + idiv((ty - fy) * i, 14), 1, 1, 0x8a5a34);
  m.soft(tx - 3, ty - 3, 7, 6, INK); m.rect(tx - 2, ty - 2, 5, 4, crust(age));
  if (age > 9) for (let i = 0; i < 3; i++) { const q = (t + i / 3) % 1; m.ellipse(tx + int(3 * sin(q * 5 + i)), ty - 5 - int(q * 12), 2, 2, 0x5a5a6a, 0.6 * (1 - q)); }
}
export function drawBite(m: Pix, x: number, y: number, how: number, small: boolean) {
  m.soft(x - 3, y - 3, small ? 5 : 7, 6, INK); m.rect(x - 2, y - 2, small ? 3 : 5, 4, crust([2, 7, 12][Math.max(0, Math.min(2, how))]));
  if (how === 1) { m.rect(x + 4, y - 6, 1, 3, 0xffe066); m.rect(x + 3, y - 5, 3, 1, 0xffe066); }
}

// ------------------------------------------------------------------ fishing

export function drawAlert(m: Pix, x: number, y: number) {
  m.soft(x - 5, y, 11, 12, INK); m.soft(x - 4, y + 1, 9, 10, 0xffd84d); m.rect(x, y + 2, 2, 5, 0xe8505b); m.rect(x, y + 8, 2, 2, 0xe8505b);
}
export function drawRod(m: Pix, x: number, y: number, side: number, deep: number, item: string, age: number, t: number) {
  const got = item.startsWith("got"), pulled = got && age < 0.8, hx = x + side * 7, hy = y - 11, tx = x + side * (pulled ? 14 : 23), ty = y - (pulled ? 36 : 27);
  for (let i = 0; i <= 16; i++) m.rect(hx + idiv((tx - hx) * i, 16), hy + idiv((ty - hy) * i, 16), i < 5 ? 2 : 1, 1, i < 5 ? 0x3d2418 : 0x8a5a34);
  if (got) return;
  const bite = item === "bite", out = item === "wait" ? Math.min(1, age * 2.2) : 1;
  const bx = tx + int(side * 5 * out), by = ty + int((y + deep - ty) * out) + (bite ? 2 + (int(t * 10) % 2) : round(sin(t * 2.4)));
  for (let i = 0; i <= 12; i++) m.rect(tx + idiv((bx - tx) * i, 12), ty + idiv((by - ty) * i, 12), 1, 1, 0xffffff, 0.6);
  m.rect(bx - 1, by - 1, 3, 2, 0xe8505b); m.rect(bx - 1, by + 1, 3, 1, 0xffffff);
  if (out >= 1) { const r = bite ? 5 + (int(t * 9) % 3) : 3; m.rect(bx - r, by + 2, r * 2 + 1, 1, 0xffffff, bite ? 0.8 : 0.4); }
}

/** What came up on the hook. */
export function drawPrize(m: Pix, x: number, y: number, n: number) {
  m.soft(x - 10, y - 8, 21, 16, INK); m.soft(x - 9, y - 7, 19, 14, n === 7 ? 0xfff0b0 : 0xffffff);
  const fish = (c: number) => {
    m.ellipse(x - 1, y, 6, 4, INK); m.ellipse(x - 1, y, 5, 3, c); m.rect(x + 4, y - 3, 3, 7, INK); m.rect(x + 5, y - 2, 1, 5, c); m.rect(x - 4, y - 1, 1, 1, INK); m.rect(x - 1, y - 2, 3, 1, 0xffffff, 0.5);
  };
  switch (n) {
    case 0: return fish(0x5fb8ea);
    case 1: fish(0xff8fab); m.rect(x - 5, y - 3, 3, 3, 0xffffff); return m.rect(x - 4, y - 2, 1, 1, INK);
    case 2: m.rect(x - 4, y - 5, 5, 8, INK); m.rect(x - 4, y + 1, 10, 4, INK); m.rect(x - 3, y - 4, 3, 7, 0x8a5a34); return m.rect(x - 3, y + 1, 8, 2, 0x8a5a34);
    case 3: m.ellipse(x, y + 1, 5, 3, 0xe8503f); m.rect(x - 7, y - 4, 3, 3, 0xe8503f); m.rect(x + 5, y - 5, 3, 3, 0xe8503f); m.rect(x - 2, y - 3, 1, 2, INK); return m.rect(x + 2, y - 3, 1, 2, INK);
    case 4: m.rect(x - 6, y - 4, 13, 9, INK); m.rect(x - 5, y - 3, 11, 3, 0xc98f56); m.rect(x - 5, y + 1, 11, 3, 0x9a6238); return m.rect(x - 1, y - 1, 3, 3, 0xffd84d);
    case 5: m.ellipse(x, y + 2, 6, 3, 0xffd84d); m.ellipse(x - 3, y - 2, 3, 3, 0xffd84d); m.rect(x - 8, y - 2, 3, 2, 0xff8a3d); return m.rect(x - 4, y - 3, 1, 1, INK);
    case 6: m.rect(x - 5, y - 2, 9, 5, 0x7fd6a8); m.rect(x + 4, y - 1, 3, 3, 0x7fd6a8); m.rect(x + 7, y - 1, 1, 3, 0x9a6238); return m.rect(x - 3, y - 1, 5, 3, 0xfff4e0);
    default: fish(0xffc02f); m.rect(x - 7, y - 5, 1, 3, 0xff9f2f); return m.rect(x - 8, y - 4, 3, 1, 0xff9f2f);
  }
}

// ------------------------------------------------------------------ the castle

function sand(m: Pix, x: number, y: number, w: number, h: number) {
  const c = CHRISTMAS ? [0x6a86b0, 0xe6f0fc, 0xffffff, 0xb9cfe8] : [0x9a7440, 0xe6c07a, 0xf8dfa4, 0xcfa35e];
  m.rect(x - 1, y - 1, w + 2, h + 2, c[0]); m.rect(x, y, w, h, c[1]); m.rect(x, y, w, 1, c[2]); m.rect(x + w - 2, y + 1, 2, h - 1, c[3]);
}
function teeth(m: Pix, x: number, y: number, w: number) { for (let i = 0; i < w; i += 4) sand(m, x + i, y - 3, 2, 3); }

/** Its middle at (x, y) on the ground, one more piece for each level. */
export function drawCastle(m: Pix, x: number, y: number, level: number, falling: number | undefined, t: number) {
  const sink = falling === undefined ? 0 : int(falling * 14), whole = sink === 0;
  const hole = CHRISTMAS ? 0x4f6f9c : 0x7a5a30;
  m.ellipse(x, y, 20, 4, CHRISTMAS ? 0xa9c0dc : 0xc9a566, 0.7);
  if (sink < 30 && level > 0) {
    // It slumps into the sand: what has sunk is hidden by drawing it short.
    const piece = (px: number, top: number, w: number, h: number) => {
      const up = Math.min(h, top + h - (y - 34) - sink);
      if (up > 0 && h - sink > 0) sand(m, px, Math.min(y - 1, top + sink), w, Math.max(1, Math.min(h, y - (top + sink))));
    };
    if (level >= 5) piece(x - 8, y - 16, 17, 16);
    if (level >= 6) piece(x - 5, y - 25, 11, 12);
    if (level >= 9 && whole) teeth(m, x - 5, y - 25, 11);
    if (level >= 3) piece(x - 17, y - 17, 9, 17);
    if (level >= 4) piece(x + 9, y - 17, 9, 17);
    if (level >= 7 && whole) teeth(m, x - 17, y - 17, 9);
    if (level >= 8 && whole) teeth(m, x + 9, y - 17, 9);
    if (level >= 2) piece(x - 14, y - 8, 29, 8);
    piece(x - 18, y - 4, 37, 4);
    if (level >= 10 && whole) { m.rect(x - 2, y - 8, 5, 8, hole); m.rect(x - 1, y - 9, 3, 1, hole); }
    if (level >= 11 && whole) {
      for (const [dx, dy] of [[-13, -12], [13, -12], [0, -19]]) m.rect(x + dx, y + dy, 2, 3, hole);
      m.rect(x - 9, y - 4, 3, 2, 0xffb3a1); m.rect(x + 7, y - 4, 3, 2, 0xffffff);
    }
    if (level >= CASTLE_TOP && whole) {
      m.rect(x, y - 38, 1, 13, 0x6e4228);
      for (let i = 0; i < 7; i++) m.rect(x + 1 + i, y - 38 + round(sin(t * 6 - i)), 1, 5, i % 4 < 2 ? 0xe8505b : 0xfff4e0);
    }
  } else if (level === 0 && falling === undefined) { sand(m, x - 6, y - 3, 13, 3); m.rect(x - 3, y - 5, 7, 2, CHRISTMAS ? 0xffffff : 0xe6c07a); }
  if (falling === undefined) return;
  // The wave
  const up = 32 * sin(Math.min(1, falling / CASTLE_FALLS) * Math.PI);
  for (let dx = -38; dx < 39; dx += 2) {
    const q = dx / 39, reach = up * (1 - q * q) + 1.5 * sin(dx * 0.3 + t * 5);
    if (reach <= 1) continue;
    const top = y + 20 - int(reach);
    m.rect(x + dx, top, 2, y + 20 - top, 0x5fb4d8, 0.7); m.rect(x + dx, top, 2, 2, 0xffffff);
    if (reach > 9) m.rect(x + dx, top + 5 + (idiv(dx, 2) % 2), 2, 1, 0xffffff, 0.45);
  }
}
export function drawDust(m: Pix, x: number, y: number, age: number) {
  for (let i = 0; i < 6; i++) { const d = age * 22; m.rect(x + int(((i - 3) * d) / 4), y - int(d) + int(age * age * 40), 2, 2, CHRISTMAS ? 0xffffff : 0xe6c07a, 1 - age / 0.7); }
}

// ------------------------------------------------------------------ swimming

/** The sea closing round someone's shoulders. */
export function drawRipple(m: Pix, x: number, y: number, t: number) {
  const r = 11 + round(1.5 * sin(t * 2));
  m.rect(x - r, y, r * 2, 1, 0xffffff, 0.75); m.rect(x - r - 3, y + 2, r * 2 + 6, 1, 0xffffff, 0.35);
}
export function drawSplash(m: Pix, x: number, y: number, age: number) {
  for (let i = 0; i < 14; i++) {
    const out = (i - 6.5) * 4.4, up = 34 + ((i * 31) % 17);
    m.rect(int(x + out * age * 1.6), int(y - up * age * 1.5 + 60 * age * age), 2, 2, i % 3 === 0 ? 0xffffff : 0x9fe4f0, 1 - age * 0.7);
  }
}
