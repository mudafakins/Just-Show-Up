// The pantry in each room (coffee, water and a rack of snacks on one long counter), and the
// ice rink that lies on the beach at Christmas.

import { CHRISTMAS, INDOORS, idiv, isIn, left, type P } from "./officePlan";
import { Pix, mix } from "./pix";

/** What's on the rack, from the top shelf down. What someone nibbles travels as their `drink`. */
export type Snack = "chips" | "cookies" | "popcorn";
export const SNACKS: Snack[] = ["chips", "cookies", "popcorn"];
export const SNACK_HINTS: Record<Snack, string> = { chips: "a bag of chips", cookies: "some cookies", popcorn: "some popcorn" };

/** The counter, from a room's left edge, and where its three parts begin. */
export const PANTRY = { x: 1, y: 178, w: 68, h: 54 }, PANTRY_PARTS = [0, 26, 43, 68];
function pantryPart(p: P): { room: number; part: number } | undefined {
  const room = INDOORS.find((n) => isIn({ ...PANTRY, x: left(n) + PANTRY.x }, p));
  if (room === undefined) return undefined;
  const x = Math.trunc(p.x) - left(room) - PANTRY.x;
  return { room, part: x < PANTRY_PARTS[1] ? 0 : x < PANTRY_PARTS[2] ? 1 : 2 };
}
const roomOf = (p: P, part: number) => { const at = pantryPart(p); return at?.part === part ? at.room : undefined; };
export const pantryCoffeeAt = (p: P) => roomOf(p, 0);
export const pantryWaterAt = (p: P) => roomOf(p, 1);
export function snackAt(p: P): { room: number; snack: Snack } | undefined {
  const room = roomOf(p, 2);
  return room === undefined ? undefined : { room, snack: p.y < 191 ? "chips" : p.y < 201 ? "cookies" : "popcorn" };
}

const line = 0x3e2a20, gold = 0xe8b84a, cream = 0xfbf1df;

const drawWhole = (): Pix => {
  const m = new Pix(68, 54), xmas = CHRISTMAS;
  const oak = xmas ? 0xcf9f66 : 0xd6b588, light = xmas ? 0xe8c48c : 0xebd4ae, dark = xmas ? 0x9a6a3e : 0xab8659;
  const paint = xmas ? 0xa8323a : 0xf3ecdf, deep = xmas ? 0x7a2230 : 0xddd0b9, body = xmas ? 0x2f6b47 : 0x4a433d;
  // The counter: doors in the middle, open ends with mugs and wood
  m.rect(1, 35, 66, 18, dark); m.rect(1, 32, 66, 3, light); m.rect(1, 34, 66, 1, oak);
  for (const x of [3, 24, 45]) { m.rect(x, 37, 20, 13, paint); m.rect(x, 37, 20, 1, 0xffffff, 0.35); m.rect(x + 9, 37, 2, 13, deep); m.rect(x, 49, 20, 1, deep); m.rect(x + 7, 42, 1, 3, gold); m.rect(x + 12, 42, 1, 3, gold) }
  m.rect(3, 51, 62, 2, line);
  if (xmas) { for (let x = 1; x < 67; x++) { const sag = Math.trunc(2.4 * Math.abs(Math.sin(x / 7))); m.rect(x, 34 + sag, 1, 2, x % 3 === 0 ? 0x5a9a68 : x % 3 === 1 ? 0x2f6b47 : 0x1f4b35); if (x % 11 === 5) { m.rect(x, 36 + sag, 2, 2, x % 2 === 0 ? 0xe0404a : gold) } } }
  // The coffee machine, mugs warming on top
  m.soft(2, 11, 22, 21, body); m.rect(3, 12, 20, 1, 0xffffff, 0.3); m.rect(2, 9, 22, 2, 0xc4cbd4);
  for (const [x, c] of [[3, 0xe8505b], [9, cream], [15, 0x5f9ed8]]) { m.rect(x, 5, 5, 4, c); m.rect(x + 5, 6, 1, 2, c); m.rect(x, 5, 5, 1, 0xffffff, 0.4) }
  m.rect(4, 14, 18, 4, 0xd8dee6); m.ellipse(8, 16, 1, 1, 0xe0404a); m.ellipse(18, 16, 1, 1, 0x4be08a); m.rect(11, 15, 4, 2, 0x22284a);
  m.rect(5, 19, 16, 10, 0x241c1c); m.rect(8, 19, 4, 3, 0xaab2bd); m.rect(15, 19, 4, 3, 0xaab2bd); m.rect(6, 22, 5, 1, 0x7a4a2c) ; // the group heads
  m.rect(15, 24, 4, 4, cream); m.rect(19, 25, 1, 2, cream); m.rect(4, 29, 18, 2, 0xaab2bd);
  // The water dispenser, a big bottle upside down on it
  m.soft(28, 2, 12, 13, 0x7fc4ec); m.rect(30, 3, 2, 10, 0xd8f3ff); m.rect(28, 6, 12, 1, 0x5fa8d8); m.rect(28, 10, 12, 1, 0x5fa8d8); m.rect(31, 14, 6, 2, 0x5fa8d8);
  m.soft(27, 16, 14, 16, 0xf6f2ea); m.rect(38, 17, 2, 14, 0xd9d2c4); m.rect(30, 19, 3, 3, 0x4b8fe0); m.rect(35, 19, 3, 3, 0xe0404a); m.rect(29, 23, 10, 6, 0xc9c2b4); m.rect(32, 24, 4, 5, 0xd8f3ff); m.rect(29, 29, 10, 1, 0x9c948c);
  // The rack: chips, cookies in jars, popcorn
  m.rect(45, 2, 22, 30, dark); m.rect(46, 3, 20, 28, 0x5a3823); m.rect(44, 1, 24, 2, light);
  for (const y of [12, 22]) { m.rect(45, y, 22, 1, light) }
  for (const [i, c] of [0xf2b63d, 0xd8433f, 0x3f8fd0, 0x5aa65a].entries()) { const x = 47 + i * 5; m.rect(x, 4, 4, 8, c); m.rect(x, 4, 4, 1, 0xfff6d8); m.rect(x, 11, 4, 1, 0xfff6d8); m.ellipse(x + 2, 8, 1, 1, 0xfff0a8) }
  for (const x of [47, 57]) { m.rect(x, 14, 8, 8, 0xd8e6ea); m.rect(x + 1, 13, 6, 1, 0xc23a44); for (let k = 0; k < 4; k++) { m.rect(x + 1 + k % 2 * 3, 16 + idiv(k, 2) * 3, 3, 2, 0xc98a4a); m.rect(x + 2 + k % 2 * 3, 16 + idiv(k, 2) * 3, 1, 1, 0x6b3d20) } }
  for (let i = 0; i < 3; i++) { const x = 47 + i * 7; m.rect(x, 25, 5, 6, cream); m.rect(x, 25, 1, 6, 0xd8433f); m.rect(x + 2, 25, 1, 6, 0xd8433f); m.rect(x + 4, 25, 1, 6, 0xd8433f); m.rect(x, 23, 5, 2, 0xfff0b8); m.rect(x + 1, 23, 1, 1, 0xf2cf6a) }
  return m.outlined(line);
};

let cut: Pix[] | undefined;
/** 68 × 54, cut in three so each part can light up by itself. */
export function pantryParts(): Pix[] {
  if (cut) return cut;
  const whole = drawWhole();
  return (cut = [0, 1, 2].map((i) => {
    const m = new Pix(PANTRY_PARTS[i + 1] - PANTRY_PARTS[i], whole.h);
    m.blit(whole, -PANTRY_PARTS[i], 0);
    return m;
  }));
}

/** In someone's hand, its top left at (x, y), like a cup. */
export function drawSnack(m: Pix, x: number, y: number, kind: Snack) {
  if (kind === "chips") {
    m.rect(x - 1, y - 1, 8, 9, line); m.rect(x, y, 6, 7, 0xf2b63d); m.rect(x, y, 6, 1, 0xfff6d8); m.rect(x, y + 6, 6, 1, 0xfff6d8); m.ellipse(x + 3, y + 3, 2, 1, 0xd8433f);
  } else if (kind === "cookies") {
    m.rect(x - 1, y, 8, 7, line); m.rect(x, y + 1, 6, 5, 0xc98a4a); m.rect(x + 1, y + 2, 1, 1, 0x5a3320); m.rect(x + 4, y + 2, 1, 1, 0x5a3320); m.rect(x + 2, y + 4, 1, 1, 0x5a3320);
  } else {
    m.rect(x - 1, y + 1, 8, 7, line); m.rect(x, y + 2, 6, 5, cream);
    for (const k of [0, 2, 4]) m.rect(x + k, y + 2, 1, 5, 0xd8433f);
    m.rect(x, y - 1, 6, 3, 0xfff0b8); m.rect(x + 1, y - 2, 2, 1, 0xfff0b8); m.rect(x + 4, y, 1, 1, 0xf2cf6a);
  }
}
/** Crumbs, while they munch. */
export function drawCrumbs(m: Pix, x: number, y: number, t: number) {
  for (let i = 0; i < 3; i++) { const q = (t * 2.2 + i / 3) % 1; m.rect(x - 3 + i * 3, y + Math.trunc(q * 7), 1, 1, 0xf2cf6a, 1 - q); }
}

// ------------------------------------------------------------------ the rink

export const RINK = { x: 280, y: 316, wide: 60, deep: 40 };
const int = Math.trunc;
export const onRink = (p: P) => CHRISTMAS && Math.hypot((p.x - RINK.x) / (RINK.wide + 5), (p.y - RINK.y) / (RINK.deep + 5)) < 1;

/** Where whoever began at the `i`th place glides, the same on every screen. */
export function skater(i: number, t: number): { at: P; goesRight: boolean } {
  const way = i % 2 === 0 ? 1 : -1, a = way * t * (0.75 + i * 0.07) + i * 1.7;
  const r = 0.72 - (i % 3) * 0.13 + 0.09 * Math.sin(t * 0.37 + i * 2);
  return { at: { x: RINK.x + Math.cos(a) * RINK.wide * r, y: RINK.y + Math.sin(a) * RINK.deep * r }, goesRight: -Math.sin(a) * way > 0 };
}

/** Ice with a rim of shovelled snow. */
export function paintRink(m: Pix) {
  const { x: cx, y: cy, wide: rx, deep: ry } = RINK;
  m.ellipse(cx, cy + 3, rx + 9, ry + 7, 0xa9c0de); m.ellipse(cx, cy, rx + 9, ry + 7, 0xffffff); m.ellipse(cx, cy + 1, rx + 4, ry + 3, 0xc4d6ec);
  for (let i = 0; i < 44; i++) {
    const a = (i / 44) * 2 * Math.PI;
    m.ellipse(cx + int(Math.cos(a) * (rx + 7)), cy + int(Math.sin(a) * (ry + 5)), 4 + ((i * 7) % 3), 3 + (i % 2), i % 3 === 0 ? 0xeaf2fc : 0xffffff);
  }
  for (let dy = -ry; dy <= ry; dy++) {
    const half = int(rx * Math.sqrt(1 - (dy / ry) ** 2));
    m.rect(cx - half, cy + dy, half * 2, 1, mix(0xa8d8f0, 0xd4eefa, (dy + ry) / (ry * 2)));
  }
  // Shine
  for (const [x, y, w] of [[-34, -20, 22], [-12, -26, 14], [14, -10, 26], [-44, 4, 18], [6, 16, 20], [-22, 24, 16]])
    for (let k = 0; k < w; k++) m.rect(cx + x + k, cy + y - idiv(k, 4), 2, 1, 0xf4fcff, 0.7);
  // Loops left by skates
  for (let k = 0; k < 150; k++) {
    const a = (k / 150) * 2 * Math.PI, c = Math.cos(a), s = Math.sin(a);
    m.rect(cx + int(c * 42), cy + int(s * 27), 1, 1, 0xffffff, 0.75); m.rect(cx - 10 + int(c * 20), cy + 3 + int(s * 12), 1, 1, 0xffffff, 0.6); m.rect(cx + 22 + int(c * 13), cy - 5 + int(s * 8), 1, 1, 0xffffff, 0.6);
  }
}

/** Small lamps in the snow round it. */
const LAMPS = Array.from({ length: 14 }, (_, i) => {
  const a = ((i + 0.5) / 14) * 2 * Math.PI;
  return { x: int(RINK.x + Math.cos(a) * (RINK.wide + 8)), y: int(RINK.y + Math.sin(a) * (RINK.deep + 6)) };
});
export function drawRinkLights(m: Pix, t: number) {
  LAMPS.forEach((p, i) => {
    const on = 0.65 + 0.35 * Math.sin(t * 1.6 + i * 1.9);
    m.ellipse(p.x + 1, p.y - 2, 4, 4, 0xffc860, 0.28 * on); m.rect(p.x, p.y - 3, 2, 4, 0x6b4326); m.rect(p.x, p.y - 4, 2, 2, mix(0xc98a3a, 0xfff3c0, on));
  });
}
/** Blades under someone's boots, and a fresh line on the ice behind them. */
export function drawSkates(m: Pix, x: number, y: number, i: number, t: number) {
  for (let k = 1; k < 14; k++) { const p = skater(i, t - k * 0.07).at; m.rect(int(p.x), int(p.y) + 1, 2, 1, 0xffffff, 0.8 * (1 - k / 14)); }
  for (const side of [-5, 1]) { m.rect(x + side, y, 5, 1, 0xe8f2fa); m.rect(x + side, y + 1, 5, 1, 0x5a6b80); }
}
